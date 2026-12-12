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
                      Container(
                        color: HustColors.surface,
                        padding: const EdgeInsets.all(16),
                        child: Column(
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
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${_detail?['camera_name'] ?? ''} • ${_detail?['resolution'] ?? '1080p'}',
                                  style: const TextStyle(color: HustColors.textSecondary, fontSize: 12),
                                ),
                                IconButton(
                                  icon: Icon(
                                    _controller!.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                                    color: HustColors.hustRed,
                                    size: 40,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _controller!.value.isPlaying ? _controller!.pause() : _controller!.play();
                                    });
                                  },
                                ),
                                Text(
                                  _detail?['codec'] ?? 'h264/aac',
                                  style: const TextStyle(color: HustColors.textSecondary, fontSize: 12),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }
}