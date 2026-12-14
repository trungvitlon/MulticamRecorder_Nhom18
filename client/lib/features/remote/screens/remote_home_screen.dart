import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:uuid/uuid.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/screens/account_settings_screen.dart';
import '../../room/services/room_service.dart';
import '../../videos/services/upload_manager.dart';
import '../../videos/screens/video_gallery_screen.dart';

class RemoteHomeScreen extends StatefulWidget {
  final VoidCallback onSignedOut;

  const RemoteHomeScreen({super.key, required this.onSignedOut});

  @override
  State<RemoteHomeScreen> createState() => _RemoteHomeScreenState();
}

class _RemoteHomeScreenState extends State<RemoteHomeScreen> with WidgetsBindingObserver {
  static const _uuid = Uuid();
  static const int _minStorageBytes = 500 * 1024 * 1024; // 500 MB

  final _codeCtrl = TextEditingController();
  final _cameraNameCtrl = TextEditingController();

  bool _grantControl = false;
  bool _isLoading = false;
  String? _errorMsg;

  // Trạng thái phòng
  bool _isJoined = false;
  String _roomId = '';
  String _roomCode = '';
  String _roomName = '';
  String _sessionId = '';
  String _memberId = '';
  String _myCameraName = '';

  // Camera & WebRTC
  io.Socket? _socket;
  String? _hostSocketId;
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  MediaStream? _localStream;
  RTCPeerConnection? _peerConnection;
  bool _isCamOn = false;
  bool _isFrontCam = false;
  bool _isTogglingCam = false;

  // Đồng bộ định kỳ & Hàng đợi lệnh
  Timer? _syncTimer;
  Timer? _recordTimer;
  bool _isAppInBackground = false;
  int _nextSyncSeconds = 3;
  final Set<String> _executedCommandIds = {};
  String? _lastCommandId;
  int _clockOffsetMs = 0; // server_time - local_time

  // Trạng thái quay video MP4
  String _recordingState = 'idle'; // idle | recording | saved | failed
  int _elapsedMs = 0;
  DateTime? _recordStartTime;
  String? _currentLocalVideoUid;
  String? _savedFileName;
  MediaRecorder? _mediaRecorder;
  String? _savedFilePath;
  String _uploadState = 'none'; // none | uploading | uploaded | failed
  int _uploadPercent = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraNameCtrl.text = TokenStorage.getDefaultDeviceName();
    _loadSavedDeviceName();
    _localRenderer.initialize();
  }

  Future<void> _loadSavedDeviceName() async {
    final customName = await TokenStorage.getCustomDeviceName();
    if (customName == null || customName.trim().isEmpty || !mounted) return;
    final trimmed = customName.trim();
    if (_isJoined) {
      if (trimmed != _myCameraName) {
        setState(() {
          _myCameraName = trimmed;
          _cameraNameCtrl.text = trimmed;
        });
        _socket?.emit('REMOTE_RENAME', {'cameraName': trimmed});
      }
    } else {
      setState(() => _cameraNameCtrl.text = trimmed);
    }
  }

  // Tạm dừng sync khi ứng dụng vào nền, chạy lại khi quay lại app
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _isAppInBackground = true;
      _syncTimer?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      _isAppInBackground = false;
      if (_isJoined) _scheduleNextSync(delaySeconds: 1);
    }
  }

  Future<void> _handleJoinRoom() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    final camName = _cameraNameCtrl.text.trim();

    if (code.length != 6 || camName.isEmpty) {
      setState(() => _errorMsg = 'Vui lòng nhập tên camera và đủ 6 ký tự mã mời');
      return;
    }
    if (!_grantControl) {
      setState(() => _errorMsg = 'Bạn bắt buộc phải đồng ý cấp quyền điều khiển quay cho Controller');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final res = await RoomService.joinRoom(
        inviteCode: code,
        cameraName: camName,
        grantControl: _grantControl,
      );

      if (res['code'] == '1000') {
        final data = res['data'];
        _roomId = data['room_id'] ?? '';
        _roomCode = code;
        _roomName = data['room_name'] ?? 'Phòng $code';
        _memberId = data['member_id'] ?? '';
        _myCameraName = camName;
        _sessionId = 'S$code';

        _connectSocket();
        _scheduleNextSync(delaySeconds: 1);

        if (mounted) {
          setState(() {
            _isJoined = true;
            _isLoading = false;
          });
        }
      } else {
        setState(() {
          _errorMsg = res['message'] ?? 'Không thể tham gia phòng';
          _isLoading = false;
        });
      }
    } catch (_) {
      setState(() {
        _errorMsg = 'Không thể kết nối tới Server';
        _isLoading = false;
      });
    }
  }

  void _connectSocket() {
    _socket?.dispose();
    _socket = io.io(
      ApiConstants.baseUrl,
      io.OptionBuilder().setTransports(['websocket']).disableAutoConnect().build(),
    );

    _socket!.onConnect((_) {
      _socket!.emit('REMOTE_JOIN_SOCKET', {
        'roomCode': _roomCode,
        'memberId': _memberId,
        'cameraName': _myCameraName,
        'batteryLevel': 95,
      });
    });

    _socket!.on('HOST_INFO', (data) {
      _hostSocketId = data['hostSocketId'];
    });

    // Nhận lệnh đẩy tức thì (< 1 giây) qua Socket
    _socket!.on('COMMAND_PUSH', (cmd) {
      if (cmd is Map) {
        _processCommand(Map<String, dynamic>.from(cmd), DateTime.now().toUtc());
      }
    });

    // Nhận lệnh bật/tắt camera xem trước từ Controller (chưa quay)
    _socket!.on('REMOTE_ALL_CAMS_CMD', (data) async {
      if (_recordingState == 'recording') return;
      final wantOn = data['turnOn'] == true;
      if (wantOn && !_isCamOn) {
        await _toggleCamera();
      } else if (!wantOn && _isCamOn) {
        await _toggleCamera();
      }
    });

    // Nhận thông báo bị Controller loại hoặc đóng phòng
    _socket!.on('MEMBER_KICKED', (data) async {
      if (data['member_id'] == _memberId) {
        if (_recordingState == 'recording') await _stopLocalRecording();
        await _exitRoomLocally(reason: data['reason'] ?? 'Bạn đã bị loại khỏi phòng');
      }
    });

    _socket!.on('ROOM_CLOSED', (data) async {
      if (_recordingState == 'recording') await _stopLocalRecording();
      await _exitRoomLocally(reason: 'Controller đã đóng phòng quay');
    });

    _socket!.on('WEBRTC_SIGNAL', (data) async {
      final signal = data['signal'];
      if (signal == null || _peerConnection == null) return;

      if (signal['type'] == 'answer') {
        await _peerConnection!.setRemoteDescription(
          RTCSessionDescription(signal['sdp'], 'answer'),
        );
      } else if (signal['type'] == 'candidate') {
        await _peerConnection!.addCandidate(RTCIceCandidate(
          signal['candidate'],
          signal['sdpMid'],
          signal['sdpMLineIndex'],
        ));
      }
    });

    _socket!.connect();
  }

  // Bộ đếm nhịp sync tuân theo next_sync_in từ Server
  void _scheduleNextSync({int? delaySeconds}) {
    _syncTimer?.cancel();
    if (!_isJoined || _isAppInBackground) return;
    _syncTimer = Timer(Duration(seconds: delaySeconds ?? _nextSyncSeconds), _performSyncDevice);
  }

  Future<void> _performSyncDevice() async {
    if (!_isJoined || _isAppInBackground) return;
  
    try {
      // Giả lập đọc dung lượng trống (mặc định 12GB - trên máy thật có thể gắn plugin disk_space)
      const int storageFreeBytes = 12884901888;

      final res = await RoomService.syncDevice(
        batteryLevel: 95,
        storageFree: storageFreeBytes,
        recordingState: _recordingState,
        elapsedMs: _elapsedMs,
        localVideoUid: _currentLocalVideoUid,
        uploadState: _uploadState,
        uploadPercent: _uploadPercent,
        lastCommandId: _lastCommandId,
      );

      if (res['code'] == '1000' && res['data'] != null) {
        final data = res['data'];
        
        // 1. Tính độ lệch đồng hồ (clock_offset) từ server_time
        final serverTimeStr = data['server_time'];
        final serverTime = serverTimeStr != null ? DateTime.tryParse(serverTimeStr)?.toUtc() : DateTime.now().toUtc();
        if (serverTime != null) {
          _clockOffsetMs = serverTime.millisecondsSinceEpoch - DateTime.now().toUtc().millisecondsSinceEpoch;
        }
        
        // 2. Cập nhật session_id & nhịp next_sync_in từ server
        _sessionId = data['room_status']?['session_id'] ?? _sessionId;
        _nextSyncSeconds = int.tryParse(data['next_sync_in']?.toString() ?? '3') ?? 3;
        
        // 3. Đọc và thực thi hàng đợi pending_commands
        final commands = List<dynamic>.from(data['pending_commands'] ?? []);
        for (final rawCmd in commands) {
          if (rawCmd is Map) {
            await _processCommand(Map<String, dynamic>.from(rawCmd), serverTime ?? DateTime.now().toUtc());
          }
        }

        // 4. Nếu bị thu hồi phiên (session_revoked == "1") -> tự rời về chế độ độc lập
        if (data['session_revoked'] == '1' && _isJoined) {
          if (_recordingState == 'recording') await _stopLocalRecording();
          await _exitRoomLocally(reason: 'Phiên điều khiển đã bị thu hồi');
          return;
        }
      }
    } catch (_) {}

    _scheduleNextSync();
  }

  // Xử lý lệnh nhận được (chống trùng & bỏ qua lệnh quá 30 giây)
  Future<void> _processCommand(Map<String, dynamic> cmd, DateTime referenceServerTime) async {
    final cmdId = cmd['command_id']?.toString();
    final type = cmd['type']?.toString();
    final issuedAtStr = cmd['issued_at']?.toString();

    if (cmdId == null || type == null) return;
    if (_executedCommandIds.contains(cmdId)) return; // Chống trùng lặp
    
    // Bỏ qua lệnh cũ hơn 30 giây
    if (issuedAtStr != null) {
      final issuedAt = DateTime.tryParse(issuedAtStr)?.toUtc();
      if (issuedAt != null && referenceServerTime.difference(issuedAt).inSeconds.abs() > 30) {
        return;
      }
    }
    
    _executedCommandIds.add(cmdId);
    _lastCommandId = cmdId;
    
    if (type == 'start_record') {
      await _startLocalRecording();
    } else if (type == 'stop_record') {
      await _stopLocalRecording();
    } else if (type == 'leave_room') {
      if (_recordingState == 'recording') await _stopLocalRecording();
      await _exitRoomLocally(reason: cmd['payload']?['reason'] ?? 'Đã rời phòng');
    }
  }

  // Pipeline Quay MP4 + Kiểm tra 500 MB + Đặt tên file chuẩn
  Future<void> _startLocalRecording() async {
    if (_recordingState == 'recording') return;
  
    // 1. Kiểm tra dung lượng trống dưới 500 MB
    const int currentStorageFree = 12884901888;
    if (currentStorageFree < _minStorageBytes) {
      setState(() => _recordingState = 'failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cảnh báo: Dung lượng trống dưới 500 MB, không thể quay!'), backgroundColor: HustColors.recRed),
        );
      }
      return;
    }

    // 2. Tự bật camera nếu lúc nhận lệnh cam đang tắt
    if (!_isCamOn || _localStream == null) {
      await _toggleCamera();
      if (_localStream == null) return;
    }

    // 3. Sinh local_video_uid & tên file chuẩn: <recorded_at>__<camera_name>__<session_id>__<local_video_uid>.mp4
    final uid = _uuid.v4().substring(0, 8);
    final recordedAt = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[:\-]'), '').split('.').first;
    final safeCamName = _myCameraName.replaceAll(RegExp(r'\s+'), '_');
    final baseName = '${recordedAt}__${safeCamName}__${_sessionId}__$uid';

    _currentLocalVideoUid = uid;
    _savedFileName = '$baseName.mp4';

    // 4. Bắt đầu ghi hình MP4 trên thiết bị (Mobile dùng MediaRecorder tới thư mục app)
    if (!kIsWeb) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        final filePath = '${dir.path}/$_savedFileName';
        _savedFilePath = filePath;
        _mediaRecorder = MediaRecorder();
        await _mediaRecorder!.start(filePath, videoTrack: _localStream!.getVideoTracks().first);
      } catch (_) {}
    }

    _recordStartTime = DateTime.now();
    _elapsedMs = 0;
    setState(() => _recordingState = 'recording');

    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_recordStartTime != null && mounted) {
        setState(() {
          _elapsedMs = DateTime.now().difference(_recordStartTime!).inMilliseconds;
        });
      }
    });
  }

  Future<void> _stopLocalRecording() async {
    if (_recordingState != 'recording') return;
    _recordTimer?.cancel();
  
    if (!kIsWeb && _mediaRecorder != null) {
      try {
        await _mediaRecorder!.stop();
      } catch (_) {}
      _mediaRecorder = null;
    }

    if (!kIsWeb && _savedFilePath != null && _savedFileName != null) {
      final deviceId = await TokenStorage.getOrCreateDeviceId();
      UploadManager.uploadRecordedVideo(
        filePath: _savedFilePath!,
        fileName: _savedFileName!,
        metadata: {
          'room_id': _roomId,
          'local_video_uid': _currentLocalVideoUid ?? '',
          'device_id': deviceId,
          'camera_name': _myCameraName,
          'session_id': _sessionId,
          'recorded_at': DateTime.now().toUtc().toIso8601String(),
          'duration_ms': _elapsedMs,
          'resolution': '1920x1080',
          'fps': '30',
        },
        onProgress: (state, percent, msg) {
          if (mounted) {
            setState(() {
              _uploadState = state;
              _uploadPercent = percent;
            });
          }
        },
      );
    }

    if (mounted) {
      setState(() => _recordingState = 'saved');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã lưu clip: $_savedFileName (offset: ${_clockOffsetMs}ms)'),
          backgroundColor: HustColors.readyGreen,
        ),
      );
    }
  }

  // Bật / Tắt Camera thật và truyền trực tiếp sang Controller
  Future<void> _toggleCamera() async {
    if (_isTogglingCam) return;
    _isTogglingCam = true;
    try {
      if (_isCamOn) {
        // TẮT CAMERA
        _localStream?.getTracks().forEach((t) => t.stop());
        await _localStream?.dispose();
        _localStream = null;
        _localRenderer.srcObject = null;
        await _peerConnection?.close();
        _peerConnection = null;

        setState(() => _isCamOn = false);
        _socket?.emit('REMOTE_CAM_STATE', {'isCamOn': false});
      } else {
        // BẬT CAMERA
        try {
          final constraints = {
            'audio': false,
            'video': {'facingMode': _isFrontCam ? 'user' : 'environment'}
          };
          _localStream = await navigator.mediaDevices.getUserMedia(constraints);
          _localRenderer.srcObject = _localStream;

          setState(() => _isCamOn = true);
          _socket?.emit('REMOTE_CAM_STATE', {'isCamOn': true});

          if (_hostSocketId != null) {
            await _startWebRtcStream();
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Không thể mở camera: $e'), backgroundColor: HustColors.recRed),
            );
          }
        }
      }
    } finally {
      _isTogglingCam = false;
    }
  }

  Future<void> _startWebRtcStream() async {
    await _peerConnection?.close();
    _peerConnection = await createPeerConnection({
      'sdpSemantics': 'unified-plan',
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'}
      ]
    });

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
    }

    _peerConnection!.onIceCandidate = (candidate) {
      if (candidate.candidate != null && _hostSocketId != null) {
        _socket?.emit('WEBRTC_SIGNAL', {
          'targetSocketId': _hostSocketId,
          'signal': {
            'type': 'candidate',
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          }
        });
      }
    };

    final offer = await _peerConnection!.createOffer();
    await _peerConnection!.setLocalDescription(offer);

    _socket?.emit('WEBRTC_SIGNAL', {
      'targetSocketId': _hostSocketId,
      'signal': {'type': 'offer', 'sdp': offer.sdp}
    });
  }

  // Lật camera cục bộ (không gọi API, không gửi Socket)
  Future<void> _flipCamera() async {
    setState(() => _isFrontCam = !_isFrontCam);
    //_socket?.emit('REMOTE_CAM_STATE', {'lens': _isFrontCam ? 'FRONT' : 'BACK'});

    if (_isCamOn && _localStream != null) {
      final videoTrack = _localStream!.getVideoTracks().first;
      try {
        await Helper.switchCamera(videoTrack);
      } catch (_) {
        // Fallback nếu trên Web không hỗ trợ switchCamera trực tiếp -> bật lại luồng mới
        await _toggleCamera();
        await _toggleCamera();
      }
    }
  }

  Future<void> _handleLeaveRoom() async {
    setState(() => _isLoading = true);
    try {
      if (_roomId.isNotEmpty) await RoomService.leaveRoom(roomId: _roomId);
    } catch (_) {}
    if (_recordingState == 'recording') await _stopLocalRecording();
    _socket?.emit('REMOTE_LEAVE_SOCKET');
    await _exitRoomLocally();
  }

  Future<void> _exitRoomLocally({String? reason}) async {
    _syncTimer?.cancel();
    _recordTimer?.cancel();
    _localStream?.getTracks().forEach((t) => t.stop());
    await _localStream?.dispose();
    _localStream = null;
    _localRenderer.srcObject = null;
    await _peerConnection?.close();
    _peerConnection = null;
    _socket?.disconnect();

    if (mounted) {
      setState(() {
        _isJoined = false;
        _isCamOn = false;
        _recordingState = 'idle';
        _elapsedMs = 0;
        _roomId = '';
        _roomCode = '';
        _isLoading = false;
      });
      if (reason != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(reason), backgroundColor: HustColors.amber),
        );
      }
    }
  }

  String _formatElapsed(int ms) {
    final totalSec = ms ~/ 1000;
    final m = String.fromCharCode(48 + (totalSec ~/ 60) ~/ 10) + String.fromCharCode(48 + (totalSec ~/ 60) % 10);
    final s = String.fromCharCode(48 + (totalSec % 60) ~/ 10) + String.fromCharCode(48 + (totalSec % 60) % 10);
    return '$m:$s';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _recordTimer?.cancel();
    _codeCtrl.dispose();
    _cameraNameCtrl.dispose();
    _localStream?.getTracks().forEach((t) => t.stop());
    _localStream?.dispose();
    _peerConnection?.close();
    _localRenderer.dispose();
    _socket?.dispose();
    super.dispose();
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('REMOTE CAMERA', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        actions: [
          IconButton(
            icon: const Icon(Icons.video_library_outlined),
            tooltip: 'Thư viện video của tôi',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => VideoGalleryScreen(
                    isController: false,
                    activeUploadState: _uploadState,
                    activeUploadPercent: _uploadPercent,
                  ),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AccountSettingsScreen(onSignedOut: widget.onSignedOut)),
              );
              await _loadSavedDeviceName();
            },
          ),
        ],
      ),
      body: _isJoined ? _buildControlledView() : _buildJoinForm(),
    );
  }

  Widget _buildJoinForm() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.qr_code_scanner_rounded, size: 56, color: HustColors.hustRed),
              const SizedBox(height: 16),
              const Text('Tham gia phòng quay', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 24),
              if (_errorMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: HustColors.recRed.withValues(alpha: 0.12),
                    border: Border.all(color: HustColors.recRed),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(_errorMsg!, style: const TextStyle(color: HustColors.recRed, fontSize: 13)),
                ),
              ],
              TextField(
                controller: _cameraNameCtrl,
                decoration: const InputDecoration(labelText: 'Tên góc máy (Camera Name)'),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _codeCtrl,
                maxLength: 6,
                textCapitalization: TextCapitalization.characters,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 8, fontFamily: 'monospace'),
                decoration: const InputDecoration(labelText: 'Mã mời 6 ký tự', counterText: ''),
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: HustColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _grantControl ? HustColors.readyGreen : HustColors.border),
                ),
                child: CheckboxListTile(
                  value: _grantControl,
                  activeColor: HustColors.hustRed,
                  onChanged: (val) => setState(() => _grantControl = val ?? false),
                  title: const Text('Cấp quyền điều khiển quay từ xa', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Cho phép Controller điều khiển Bắt đầu/Dừng quay (Bắt buộc).', style: TextStyle(fontSize: 12, color: HustColors.textSecondary)),
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _isLoading ? null : _handleJoinRoom,
                child: _isLoading
                    ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                    : const Text('THAM GIA PHÒNG'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControlledView() {
    final isRecording = _recordingState == 'recording';

    return Column(
      children: [
        // BANNER ĐỎ + NÚT RỜI PHÒNG
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          color: HustColors.recRed,
          child: Row(
            children: [
              const Icon(Icons.radio_button_checked, color: Colors.white, size: 16),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'ĐANG ĐƯỢC ĐIỀU KHIỂN TỪ XA',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.25),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: _isLoading ? null : _handleLeaveRoom,
                icon: const Icon(Icons.exit_to_app, size: 16),
                label: const Text('Rời phòng', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),

        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_roomName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    if (isRecording)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: HustColors.recRed, borderRadius: BorderRadius.circular(20)),
                        child: Text('● REC ${_formatElapsed(_elapsedMs)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      )
                    else
                      Text(_myCameraName, style: const TextStyle(color: HustColors.readyGreen, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 12),

                Expanded(
                  child: Container(
                    width: double.infinity,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: isRecording ? HustColors.recRed : (_isCamOn ? HustColors.hustRed : HustColors.border), width: 2),
                    ),
                    child: _isCamOn
                        ? RTCVideoView(_localRenderer, mirror: _isFrontCam, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                        : const Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.videocam_off_rounded, size: 60, color: HustColors.textSecondary),
                                SizedBox(height: 10),
                                Text('Camera đang tắt', style: TextStyle(fontWeight: FontWeight.bold)),
                                SizedBox(height: 4),
                                Text('Bấm "Bật Camera" để phát hình và sẵn sàng quay', style: TextStyle(color: HustColors.textSecondary, fontSize: 12)),
                              ],
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 16),

                // Nút Bật/Tắt Cam & Lật Cam cục bộ (Nút Quay bị khóa vì Controller đang điều khiển)
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: _isCamOn ? HustColors.surface : HustColors.hustRed),
                        onPressed: isRecording ? null : _toggleCamera,
                        icon: Icon(_isCamOn ? Icons.videocam_off : Icons.videocam),
                        label: Text(_isCamOn ? 'TẮT CAMERA' : 'BẬT CAMERA'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      height: 52,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: HustColors.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: isRecording ? null : _flipCamera,
                        icon: const Icon(Icons.flip_camera_ios, color: HustColors.textPrimary),
                        label: Text(_isFrontCam ? 'Trước' : 'Sau', style: const TextStyle(color: HustColors.textPrimary)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}