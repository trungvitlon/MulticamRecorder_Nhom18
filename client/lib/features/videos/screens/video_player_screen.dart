import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../../core/theme/app_theme.dart';
import '../services/video_service.dart';

class VideoPlayerScreen extends StatefulWidget {
  final String videoId;
  final String title;

  const VideoPlayerScreen({super.key, required this.videoId, required this.title});

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  VideoPlayerController? _controller;
  bool _isLoading = true;
  String? _errorMsg;
  Map<String, dynamic>? _detail;

  @override
  void initState() {
    super.initState();
    _loadAndPlay();
  }

  Future<void> _loadAndPlay() async {
    try {
      final res = await VideoService.getVideoDetail(widget.videoId);
      if (res['code'] == '1000' && res['data'] != null) {
        _detail = Map<String, dynamic>.from(res['data']);
        final url = _detail!['url'] as String;
        final ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
        await ctrl.initialize();
        await ctrl.play();
        if (mounted) {
          setState(() {
            _controller = ctrl;
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _errorMsg = res['message'] ?? 'Video không tồn tại hoặc đã bị xóa';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMsg = 'Không thể phát video: $e';
          _isLoading = false;
        });
      }
    }
  }

  String _formatDuration(Duration d) {
    final totalSec = d.inSeconds;
    final hours = totalSec ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  String _formatSize(dynamic rawBytes) {
    final bytes = int.tryParse(rawBytes?.toString() ?? '0') ?? 0;
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 1) return '${gb.toStringAsFixed(1)} GB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  String _formatDate(dynamic rawIso) {
    final dt = DateTime.tryParse(rawIso?.toString() ?? '')?.toLocal();
    if (dt == null) return '';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, style: const TextStyle(fontSize: 15))),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: HustColors.hustRed))
          : _errorMsg != null
              ? Center(child: Text(_errorMsg!, style: const TextStyle(color: HustColors.recRed)))
              : Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: _controller != null && _controller!.value.isInitialized
                            ? AspectRatio(
                                aspectRatio: _controller!.value.aspectRatio,
                                child: VideoPlayer(_controller!),
                              )
                            : const SizedBox(),
                      ),
                    ),
                    if (_controller != null)
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: _controller!,
                        builder: (context, value, _) {
                          final camName = (_detail?['camera_name'] ?? '').toString();
                          final resolution = (_detail?['resolution'] ?? '1080p').toString();
                          final sessionId = (_detail?['session_id'] ?? '').toString();
                          final sizeText = _formatSize(_detail?['size']);
                          final dateText = _formatDate(_detail?['created_at']);
                          final subParts = <String>[
                            if (sessionId.isNotEmpty) 'Phiên $sessionId',
                            sizeText,
                            if (dateText.isNotEmpty) dateText,
                          ];

                          return Container(
                            color: HustColors.surface,
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                VideoProgressIndicator(
                                  _controller!,
                                  allowScrubbing: true,
                                  colors: const VideoProgressColors(
                                    playedColor: HustColors.hustRed,
                                    bufferedColor: HustColors.border,
                                    backgroundColor: HustColors.canvas,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    // Thông tin chi tiết video ở góc trái (tự xuống dòng gọn, không cắt chữ)
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            camName.isNotEmpty ? '$camName • $resolution' : resolution,
                                            softWrap: true,
                                            style: const TextStyle(
                                              color: HustColors.textPrimary,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            subParts.join(' • '),
                                            softWrap: true,
                                            style: const TextStyle(
                                              color: HustColors.textSecondary,
                                              fontSize: 10,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    // Nút Play/Pause căn giữa tuyệt đối nhờ 2 bên Expanded đều nhau
                                    IconButton(
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      icon: Icon(
                                        value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                                        color: HustColors.hustRed,
                                        size: 42,
                                      ),
                                      onPressed: () {
                                        value.isPlaying ? _controller!.pause() : _controller!.play();
                                      },
                                    ),

                                    // Thời lượng chạy ở góc phải
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          '${_formatDuration(value.position)} / ${_formatDuration(value.duration)}',
                                          style: const TextStyle(
                                            color: HustColors.textSecondary,
                                            fontSize: 12,
                                            fontFeatures: [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
    );
  }
}