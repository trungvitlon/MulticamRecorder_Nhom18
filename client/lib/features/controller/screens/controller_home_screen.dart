import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/screens/account_settings_screen.dart';
import '../../room/services/room_service.dart';
import '../widgets/meet_camera_grid.dart';
import '../../videos/screens/video_gallery_screen.dart';

class ControllerHomeScreen extends StatefulWidget {
  final VoidCallback onSignedOut;
  final bool allowBackToDashboard;

  const ControllerHomeScreen({
    super.key,
    required this.onSignedOut,
    this.allowBackToDashboard = false,
  });

  @override
  State<ControllerHomeScreen> createState() => _ControllerHomeScreenState();
}

class _ControllerHomeScreenState extends State<ControllerHomeScreen> with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _isActionBusy = false;
  bool _showQrPanel = true;
  bool _showRemoteSidebar = true; // Trạng thái Đóng / Mở danh sách bên phải
  String? _errorMsg;
  
  String _roomId = '';
  String _inviteCode = '';
  bool _isRoomRecording = false;
  String? _currentRevision;
  int _nextSyncSeconds = 3;
  bool _isAppInBackground = false;
  Timer? _syncTimer;
  bool _allCamsOn = false;
  Timer? _roomClockTimer;
  int _roomElapsedSeconds = 0;

  io.Socket? _socket;
  List<dynamic> _remotes = [];
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();

  final Map<String, RTCPeerConnection> _peerConnections = {};
  final Map<String, RTCVideoRenderer> _renderers = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadOrCreateRoom();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _isAppInBackground = true;
      _syncTimer?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      _isAppInBackground = false;
      if (_roomId.isNotEmpty) _scheduleNextSync(delaySeconds: 1);
    }
  }

  Future<void> _loadOrCreateRoom() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
      _currentRevision = null;
    });

    try {
      final res = await RoomService.createRoom();
      if (res['code'] == '1000') {
        _roomId = res['data']['room_id'] ?? '';
        _inviteCode = res['data']['invite_code'] ?? '';

        // Gọi get_room_members 1 lần lúc mở màn hình
        final membersRes = await RoomService.getRoomMembers(roomId: _roomId, index: 0, count: 20);
        if (membersRes['code'] == '1000') {
          final initialMembers = List<dynamic>.from(membersRes['data']['members'] ?? []);
          _remotes = initialMembers.map((m) => {
            'memberId': m['member_id'],
            'cameraName': m['camera_name'],
            'batteryLevel': int.tryParse(m['battery_level'].toString()) ?? 100,
            'storageFree': int.tryParse(m['storage_free'].toString()) ?? 0,
            'recordingState': m['recording_state'] ?? 'idle',
            'elapsedMs': 0,
            'isOnline': m['is_online'] == '1',
            'isCamOn': false,
          }).toList();
        }

        _connectSocket();
        _scheduleNextSync(delaySeconds: 2);
        if (mounted) setState(() => _isLoading = false);
      } else {
        if (mounted) {
          setState(() {
            _errorMsg = res['message'] ?? 'Không thể tạo phòng';
            _isLoading = false;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMsg = 'Không thể kết nối tới Server';
          _isLoading = false;
        });
      }
    }
  }

  // Nhịp sync_room tuân theo next_sync_in & truyền ?since=revision
  void _scheduleNextSync({int? delaySeconds}) {
    _syncTimer?.cancel();
    if (_roomId.isEmpty || _isAppInBackground) return;
    _syncTimer = Timer(Duration(seconds: delaySeconds ?? _nextSyncSeconds), _performSyncRoom);
  }

  Future<void> _performSyncRoom() async {
    if (_roomId.isEmpty || _isAppInBackground) return;

    try {
      final res = await RoomService.syncRoom(roomId: _roomId, since: _currentRevision);
      if (res['code'] == '1000' && res['data'] != null && mounted) {
        final data = res['data'];
        _currentRevision = data['revision']?.toString() ?? _currentRevision;
        _nextSyncSeconds = int.tryParse(data['next_sync_in']?.toString() ?? '3') ?? 3;
        _isRoomRecording = data['room']?['status'] == 'recording';

        final syncedMembers = List<dynamic>.from(data['members'] ?? []);
        if (syncedMembers.isNotEmpty) {
          setState(() {
            // Giữ lại socketId & isCamOn đang có trên RAM WebRTC khi trộn với telemetry từ sync_room
            final Map<String, Map<String, dynamic>> oldByMemberId = {
              for (final r in _remotes)
                if (r['memberId'] != null) r['memberId'].toString(): Map<String, dynamic>.from(r)
            };

            _remotes = syncedMembers.map((m) {
              final id = m['member_id'].toString();
              final old = oldByMemberId[id] ?? {};
              return {
                ...old,
                'memberId': id,
                'cameraName': m['camera_name'],
                'isOnline': m['is_online'] == '1',
                'batteryLevel': int.tryParse(m['battery_level'].toString()) ?? 100,
                'storageFree': int.tryParse(m['storage_free'].toString()) ?? 0,
                'recordingState': m['recording_state'] ?? 'idle',
                'elapsedMs': int.tryParse(m['elapsed_ms'].toString()) ?? 0,
                'uploadState': m['upload_state'] ?? 'none',
                'uploadPercent': int.tryParse(m['upload_percent'].toString()) ?? 0,
              };
            }).toList();
          });
        } else {
          setState(() {});
        }
      }
    } catch (_) {}

    _scheduleNextSync();
  }

  void _connectSocket() {
    _socket?.dispose();
    _socket = io.io(
      ApiConstants.baseUrl,
      io.OptionBuilder().setTransports(['websocket']).disableAutoConnect().build(),
    );

    _socket!.onConnect((_) {
      _socket!.emit('HOST_OPEN_ROOM', {'roomCode': _inviteCode});
    });

    _socket!.on('ROOM_REMOTES_SYNC', (data) {
      if (!mounted) return;
      final socketRemotes = List<dynamic>.from(data['remotes'] ?? []);
      setState(() {
        final Map<String, Map<String, dynamic>> oldByMemberId = {
          for (final r in _remotes)
            if (r['memberId'] != null) r['memberId'].toString(): Map<String, dynamic>.from(r)
        };
        _remotes = socketRemotes.map((sr) {
          final id = sr['memberId']?.toString() ?? '';
          final old = oldByMemberId[id] ?? {};
          return {
            ...old,
            ...Map<String, dynamic>.from(sr),
            'isOnline': true,
          };
        }).toList();
      });
    });

    _socket!.on('WEBRTC_SIGNAL', (data) async {
      final fromId = data['fromSocketId'];
      final signal = data['signal'];
      if (fromId == null || signal == null) return;

      if (signal['type'] == 'offer') {
        await _handleOffer(fromId, signal);
      } else if (signal['type'] == 'candidate') {
        final pc = _peerConnections[fromId];
        if (pc != null) {
          await pc.addCandidate(RTCIceCandidate(
            signal['candidate'],
            signal['sdpMid'],
            signal['sdpMLineIndex'],
          ));
        }
      }
    });

    _socket!.connect();
  }

  Future<void> _handleOffer(String remoteSocketId, Map<String, dynamic> signal) async {
    if (!_renderers.containsKey(remoteSocketId)) {
      final renderer = RTCVideoRenderer();
      await renderer.initialize();
      _renderers[remoteSocketId] = renderer;
    }

    await _peerConnections[remoteSocketId]?.close();

    final pc = await createPeerConnection({
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'}
      ]
    });
    _peerConnections[remoteSocketId] = pc;

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate != null) {
        _socket?.emit('WEBRTC_SIGNAL', {
          'targetSocketId': remoteSocketId,
          'signal': {
            'type': 'candidate',
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          }
        });
      }
    };

    pc.onTrack = (event) {
      if (event.streams.isNotEmpty && mounted) {
        setState(() {
          _renderers[remoteSocketId]?.srcObject = event.streams[0];
        });
      }
    };

    await pc.setRemoteDescription(RTCSessionDescription(signal['sdp'], 'offer'));
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);

    _socket?.emit('WEBRTC_SIGNAL', {
      'targetSocketId': remoteSocketId,
      'signal': {'type': 'answer', 'sdp': answer.sdp}
    });
  }

  void _startRoomClock() {
    _roomClockTimer?.cancel();
    setState(() => _roomElapsedSeconds = 0);
    _roomClockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _roomElapsedSeconds++);
    });
  }

  void _stopRoomClock() {
    _roomClockTimer?.cancel();
    if (mounted) setState(() => _roomElapsedSeconds = 0);
  }

  void _toggleAllRemoteCams() {
    final nextState = !_allCamsOn;
    setState(() => _allCamsOn = nextState);
    _socket?.emit('HOST_TOGGLE_ALL_CAMS', {'turnOn': nextState});
  }

  String _formatRoomClock(int totalSec) {
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // Bấm Bắt đầu / Dừng quay đồng bộ
  Future<void> _toggleRecording() async {
    if (_isActionBusy) return;
    setState(() => _isActionBusy = true);

    try {
      if (!_isRoomRecording) {
        final res = await RoomService.startRecording(roomId: _roomId);
        if (res['code'] == '1000') {
          setState(() {
            _isRoomRecording = true;
            _allCamsOn = true;
          });
          _startRoomClock();
          _performSyncRoom();
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(res['message'] ?? 'Không thể bắt đầu quay'), backgroundColor: HustColors.recRed),
          );
        }
      } else {
        final res = await RoomService.stopRecording(roomId: _roomId);
        if (res['code'] == '1000') {
          setState(() => _isRoomRecording = false);
          _stopRoomClock();
          _performSyncRoom();
          if (mounted) _showSummaryDialog(res['data']);
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(res['message'] ?? 'Không thể dừng quay'), backgroundColor: HustColors.recRed),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Lỗi kết nối Server'), backgroundColor: HustColors.recRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  // Hộp thoại Tổng kết phiên quay sau khi bấm Stop
  void _showSummaryDialog(Map<String, dynamic> data) {
    final results = List<dynamic>.from(data['results'] ?? []);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HustColors.surface,
        title: Text('Tổng kết phiên ${data['session_id'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 360,
          child: results.isEmpty
              ? const Text('Không có dữ liệu thiết bị.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: results.map((item) {
                    final durSec = (int.tryParse(item['duration_ms']?.toString() ?? '0') ?? 0) ~/ 1000;
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.check_circle, color: HustColors.readyGreen),
                      title: Text('Member: ${item['member_id']}'),
                      subtitle: Text('Thời lượng: ${durSec}s • Trạng thái: ${item['status']}'),
                    );
                  }).toList(),
                ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(100, 40)),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  // Hỏi xác nhận trước khi Loại máy Remote
  void _confirmKickMember(Map<String, dynamic> remote) {
    final memberId = remote['memberId']?.toString() ?? '';
    final camName = remote['cameraName']?.toString() ?? 'Remote';
    if (memberId.isEmpty) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HustColors.surface,
        title: const Text('Loại khỏi phòng?', style: TextStyle(color: HustColors.recRed, fontWeight: FontWeight.bold)),
        content: Text('Bạn có chắc chắn muốn loại "$camName" khỏi phòng? Nếu máy đang quay, hệ thống sẽ dừng và lưu clip trước khi loại.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy', style: TextStyle(color: HustColors.textSecondary))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: HustColors.recRed, minimumSize: const Size(100, 40)),
            onPressed: () async {
              Navigator.pop(ctx);
              final res = await RoomService.kickMember(roomId: _roomId, memberId: memberId);
              if (res['code'] == '1000') {
                setState(() => _remotes.removeWhere((r) => r['memberId'] == memberId));
                _performSyncRoom();
              }
            },
            child: const Text('Loại máy'),
          ),
        ],
      ),
    );
  }

  // Hỏi xác nhận trước khi Đóng phòng
  void _confirmCloseRoom() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HustColors.surface,
        title: const Text('Đóng phòng quay?', style: TextStyle(color: HustColors.recRed, fontWeight: FontWeight.bold)),
        content: Text(
          _isRoomRecording
              ? 'Phòng đang quay! Hệ thống sẽ tự động gửi lệnh Dừng tới các máy Remote trước khi đóng phòng và hủy mã mời.'
              : 'Mã mời $_inviteCode sẽ bị vô hiệu hóa và toàn bộ máy Remote sẽ được ngắt kết nối.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy', style: TextStyle(color: HustColors.textSecondary))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: HustColors.recRed, minimumSize: const Size(120, 40)),
            onPressed: () async {
              Navigator.pop(ctx);
              _syncTimer?.cancel();
              await RoomService.closeRoom(roomId: _roomId);
              _remotes.clear();
              if (widget.allowBackToDashboard && mounted) {
                Navigator.pop(context, true);
              } else {
                await _loadOrCreateRoom(); // Tạo phòng mới sẵn sàng cho phiên sau
              }
            },
            child: Text(widget.allowBackToDashboard ? 'Đóng phòng' : 'Đóng & Tạo mới'),
          ),
        ],
      ),
    );
  }

  String _formatElapsed(int ms) {
    final totalSec = ms ~/ 1000;
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _copyInviteCode() {
    Clipboard.setData(ClipboardData(text: _inviteCode));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã sao chép mã: $_inviteCode'), backgroundColor: HustColors.readyGreen),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _roomClockTimer?.cancel();
    _searchCtrl.dispose();
    _socket?.dispose();
    for (final pc in _peerConnections.values) {
      pc.close();
    }
    for (final r in _renderers.values) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    // Chiều rộng bảng danh sách bên phải: 320px trên PC/Web, 220px trên màn nhỏ
    final double sidebarWidth = screenWidth > 700 ? 320 : 220;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: HustColors.hustRed,
        leading: widget.allowBackToDashboard
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Quay về Dashboard',
                onPressed: () => Navigator.pop(context, true),
              )
            : null,
        title: Text('PHÒNG: $_inviteCode', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        actions: [
          IconButton(
            icon: Icon(_showQrPanel ? Icons.qr_code_2 : Icons.qr_code),
            tooltip: 'Ẩn/Hiện mã QR',
            onPressed: () => setState(() => _showQrPanel = !_showQrPanel),
          ),
          // Nút Đóng / Mở danh sách Remote bên phải (kèm số lượng máy)
          TextButton.icon(
            onPressed: () => setState(() => _showRemoteSidebar = !_showRemoteSidebar),
            icon: Icon(
              _showRemoteSidebar ? Icons.people : Icons.people_outline,
              color: Colors.white,
            ),
            label: Text(
              '${_remotes.length}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.video_library_outlined),
            tooltip: 'Thư viện video',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const VideoGalleryScreen(isController: true)),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.power_settings_new),
            tooltip: 'Đóng phòng',
            onPressed: _roomId.isEmpty ? null : _confirmCloseRoom,
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AccountSettingsScreen(onSignedOut: widget.onSignedOut)),
              );
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: HustColors.hustRed))
          : _errorMsg != null
              ? Center(child: Text(_errorMsg!, style: const TextStyle(color: HustColors.recRed)))
              : Column(
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. VÙNG KHUNG CAMERA GOOGLE MEET
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.all(16),
                              children: [
                                if (_showQrPanel)
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    margin: const EdgeInsets.only(bottom: 16),
                                    decoration: BoxDecoration(
                                      color: HustColors.surface,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: HustColors.hustRed),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                                          child: QrImageView(data: _inviteCode, version: QrVersions.auto, size: 68),
                                        ),
                                        const SizedBox(width: 16),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              const Text('MÃ MỜI PHÒNG', style: TextStyle(fontSize: 11, color: HustColors.textSecondary)),
                                              Text(
                                                _inviteCode,
                                                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 5, fontFamily: 'monospace'),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(onPressed: _copyInviteCode, icon: const Icon(Icons.copy, color: HustColors.hustRed)),
                                      ],
                                    ),
                                  ),
                                MeetCameraGrid(remotes: _remotes, renderers: _renderers),
                              ],
                            ),
                          ),

                          // 2. SIDEBAR DANH SÁCH REMOTE ĐÓNG / MỞ BÊN PHẢI
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOut,
                            width: _showRemoteSidebar ? sidebarWidth : 0,
                            decoration: const BoxDecoration(
                              color: HustColors.surface,
                              border: Border(left: BorderSide(color: HustColors.border)),
                            ),
                            child: ClipRect(
                              child: OverflowBox(
                                alignment: Alignment.topLeft,
                                minWidth: sidebarWidth,
                                maxWidth: sidebarWidth,
                                child: SizedBox(width: sidebarWidth, child: _buildRemoteSidebar()),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // 3. THANH ĐIỀU KHIỂN PHÒNG THU TỐI GIẢN (STUDIO CONTROL DOCK)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: const BoxDecoration(
                        color: HustColors.canvas,
                        border: Border(top: BorderSide(color: HustColors.border)),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: HustColors.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _isRoomRecording ? HustColors.recRed : HustColors.border,
                                width: _isRoomRecording ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // 1. Đồng hồ đếm thời gian
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: HustColors.canvas,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.circle,
                                        size: 10,
                                        color: _isRoomRecording ? HustColors.recRed : HustColors.textSecondary,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _formatRoomClock(_roomElapsedSeconds),
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                          color: HustColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 14),

                                // 2. Nút Bật/Tắt Cam tất cả (chưa quay)
                                Tooltip(
                                  message: _allCamsOn ? 'Tắt cam tất cả' : 'Bật cam tất cả (Xem trước)',
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: _isRoomRecording ? null : _toggleAllRemoteCams,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: _allCamsOn
                                            ? HustColors.readyGreen.withValues(alpha: 0.18)
                                            : HustColors.canvas,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: _allCamsOn ? HustColors.readyGreen : HustColors.border,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            _allCamsOn ? Icons.videocam : Icons.videocam_off_outlined,
                                            size: 20,
                                            color: _allCamsOn ? HustColors.readyGreen : HustColors.textPrimary,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            _allCamsOn ? 'Cam Bật' : 'Bật Cam',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: _allCamsOn ? HustColors.readyGreen : HustColors.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),

                                // 3. Nút Bắt đầu Quay / Dừng Quay (Nút trung tâm)
                                InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: _isActionBusy ? null : _toggleRecording,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: _isRoomRecording ? HustColors.recRed : HustColors.hustRed,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          _isRoomRecording ? Icons.stop_rounded : Icons.fiber_manual_record,
                                          size: 20,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _isActionBusy
                                              ? '...'
                                              : (_isRoomRecording ? 'Dừng' : 'Quay'),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildRemoteSidebar() {
    final filteredRemotes = _remotes.where((r) {
      final name = (r['cameraName'] ?? '').toString().toLowerCase();
      return name.contains(_searchQuery.toLowerCase());
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tiêu đề Sidebar + Nút đóng X
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'THIẾT BỊ (${_remotes.length})',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.8),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 20, color: HustColors.textSecondary),
                tooltip: 'Đóng danh sách',
                onPressed: () => setState(() => _showRemoteSidebar = false),
              ),
            ],
          ),
        ),

        // Ô Tìm kiếm
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (val) => setState(() => _searchQuery = val),
            decoration: InputDecoration(
              hintText: 'Tìm máy Remote...',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              prefixIcon: const Icon(Icons.search, size: 18, color: HustColors.textSecondary),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Divider(height: 1, color: HustColors.border),

        // Danh sách các máy Remote
        Expanded(
          child: filteredRemotes.isEmpty
              ? const Center(
                  child: Text(
                    'Không có thiết bị nào.',
                    style: TextStyle(color: HustColors.textSecondary, fontSize: 13),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filteredRemotes.length,
                  itemBuilder: (context, index) {
                    final r = filteredRemotes[index];
                    final isOnline = r['isOnline'] != false;
                    final isRecording = r['recordingState'] == 'recording';
                    final elapsedMs = int.tryParse(r['elapsedMs']?.toString() ?? '0') ?? 0;
                    final uploadState = r['uploadState']?.toString() ?? 'none';
                    final uploadPercent = int.tryParse(r['uploadPercent']?.toString() ?? '0') ?? 0;
                    
                    return Opacity(
                      opacity: isOnline ? 1.0 : 0.45,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: HustColors.canvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: isRecording ? HustColors.recRed : HustColors.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isRecording ? Icons.fiber_manual_record : Icons.videocam,
                              size: 18,
                              color: isRecording ? HustColors.recRed : (isOnline ? HustColors.readyGreen : HustColors.textSecondary),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r['cameraName'] ?? 'Camera', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                  Text(
                                    isRecording
                                        ? '● ${_formatElapsed(elapsedMs)} • 🔋 ${r['batteryLevel'] ?? 100}%'
                                        : (isOnline ? '🔋 ${r['batteryLevel'] ?? 100}% • Sẵn sàng' : 'Mất kết nối'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isRecording ? HustColors.recRed : HustColors.textSecondary,
                                    ),
                                  ),
                                  if (uploadState == 'uploading') ...[
                                    const SizedBox(height: 6),
                                    Text('Đang upload: $uploadPercent%', style: const TextStyle(fontSize: 10, color: HustColors.amber)),
                                    const SizedBox(height: 3),
                                    LinearProgressIndicator(
                                      value: uploadPercent / 100,
                                      minHeight: 4,
                                      color: HustColors.amber,
                                      backgroundColor: HustColors.border,
                                    ),
                                  ] else if (uploadState == 'uploaded') ...[
                                    const SizedBox(height: 2),
                                    const Text('✓ Đã upload xong', style: TextStyle(fontSize: 10, color: HustColors.readyGreen)),
                                  ],
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.person_remove_outlined, size: 18, color: HustColors.recRed),
                              tooltip: 'Loại khỏi phòng',
                              onPressed: () => _confirmKickMember(r),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}