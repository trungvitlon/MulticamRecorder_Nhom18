import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../services/video_service.dart';
import 'video_player_screen.dart';

class VideoGalleryScreen extends StatefulWidget {
  final bool isController;
  final String? roomId;
  final String? roomCode;
  final String? activeUploadState; // 'uploading' | 'uploaded' | 'failed'
  final int activeUploadPercent;

  const VideoGalleryScreen({
    super.key,
    required this.isController,
    this.roomId,
    this.roomCode,
    this.activeUploadState,
    this.activeUploadPercent = 0,
  });

  @override
  State<VideoGalleryScreen> createState() => _VideoGalleryScreenState();
}

class _VideoGalleryScreenState extends State<VideoGalleryScreen> {
  static const _cacheKeyPrefix = 'cached_videos_';
  final ScrollController _scrollCtrl = ScrollController();

  List<Map<String, dynamic>> _videos = [];
  int _total = 0;
  int _currentIndex = 0;
  static const int _pageSize = 20;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isOfflineCache = false;

  // Chế độ chọn nhiều (Chỉ Controller)
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};

  // Trạng thái Hàng đợi tải xuống tuần tự (Mỗi lần 1 clip)
  bool _isDownloadingQueue = false;
  String _downloadStatusText = '';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _fetchVideos(refresh: true);
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >= _scrollCtrl.position.maxScrollExtent - 150) {
      if (!_isLoadingMore && _videos.length < _total) {
        _fetchVideos(refresh: false);
      }
    }
  }

  Future<void> _fetchVideos({required bool refresh}) async {
    if (refresh) {
      setState(() {
        _isLoading = true;
        _currentIndex = 0;
        _isOfflineCache = false;
      });
    } else {
      setState(() => _isLoadingMore = true);
    }

    try {
      final res = await VideoService.getListVideos(
        index: _currentIndex,
        count: _pageSize,
        roomId: widget.roomId,
      );
      if (res['code'] == '1000' && res['data'] != null) {
        final data = res['data'];
        final fetched = List<Map<String, dynamic>>.from(
          (data['videos'] as List).map((e) => Map<String, dynamic>.from(e)),
        );

        setState(() {
          _total = data['total'] ?? fetched.length;
          if (refresh) {
            _videos = fetched;
          } else {
            _videos.addAll(fetched);
          }
          _currentIndex = _videos.length;
          _isLoading = false;
          _isLoadingMore = false;
        });

        // Cache lại danh sách để xem khi mất mạng
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_cacheKeyPrefix${widget.isController}_${widget.roomId ?? 'all'}', jsonEncode(_videos));
      } else {
        await _loadFromCache();
      }
    } catch (_) {
      await _loadFromCache();
    }
  }

  Future<void> _loadFromCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_cacheKeyPrefix${widget.isController}_${widget.roomId ?? 'all'}');
    if (raw != null && mounted) {
      final list = List<Map<String, dynamic>>.from(
        (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e)),
      );
      setState(() {
        _videos = list;
        _total = list.length;
        _isOfflineCache = true;
        _isLoading = false;
        _isLoadingMore = false;
      });
    } else if (mounted) {
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  // Hàng đợi tải xuống tuần tự từng clip một (Chỉ Controller)
  Future<void> _downloadSelectedQueue(List<String> ids) async {
    if (_isDownloadingQueue) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đang có lượt tải khác chưa xong!'), backgroundColor: HustColors.amber),
      );
      return;
    }

    setState(() {
      _isDownloadingQueue = true;
      _isSelectionMode = false;
    });

    int successCount = 0;
    for (int i = 0; i < ids.length; i++) {
      final vid = ids[i];
      if (mounted) {
        setState(() => _downloadStatusText = 'Đang tải clip ${i + 1}/${ids.length}...');
      }
      try {
        final res = await VideoService.getDownloadUrl(vid);
        if (res['code'] == '1000') {
          final url = res['data']['download_url'];
          if (!kIsWeb) {
            final dir = await getApplicationDocumentsDirectory();
            await ApiClient.dio.download(url, '${dir.path}/$vid.mp4');
          } else {
            await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          }
          successCount++;
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _isDownloadingQueue = false;
        _downloadStatusText = '';
        _selectedIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã tải hoàn tất $successCount/${ids.length} clip!'),
          backgroundColor: HustColors.readyGreen,
        ),
      );
      _fetchVideos(refresh: true);
    }
  }

  // Xóa 1 hoặc nhiều clip (1 clip -> delete_video, >= 2 -> delete_videos_bulk)
  void _confirmDelete(List<String> ids) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HustColors.surface,
        title: const Text('Xóa video khỏi Server?', style: TextStyle(color: HustColors.recRed, fontWeight: FontWeight.bold)),
        content: Text('Bạn có chắc chắn muốn xóa ${ids.length} clip đã chọn khỏi Server? (Bản lưu trên máy Remote vẫn được giữ nguyên).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy', style: TextStyle(color: HustColors.textSecondary))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: HustColors.recRed, minimumSize: const Size(100, 40)),
            onPressed: () async {
              Navigator.pop(ctx);
              if (ids.length == 1) {
                await VideoService.deleteVideo(ids.first);
              } else {
                await VideoService.deleteVideosBulk(ids);
              }
              setState(() {
                _selectedIds.clear();
                _isSelectionMode = false;
              });
              _fetchVideos(refresh: true);
            },
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
  }

  String _formatSize(dynamic rawBytes) {
    final bytes = int.tryParse(rawBytes?.toString() ?? '0') ?? 0;
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 1) return '${gb.toStringAsFixed(1)} GB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(0)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  String _formatDuration(dynamic rawMs) {
    final totalSec = ((int.tryParse(rawMs?.toString() ?? '0') ?? 0) / 1000).round();
    final hours = totalSec ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  String _formatDate(dynamic rawIso) {
    final dt = DateTime.tryParse(rawIso?.toString() ?? '')?.toLocal();
    if (dt == null) return '';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  Widget _buildVideoCard(Map<String, dynamic> v) {
    final vid = v['id'].toString();
    final isSelected = _selectedIds.contains(vid);
    final isDownloaded = v['downloaded_by_controller'] == 1;
    final thumbUrl = (v['thumbnail_url'] ?? '').toString();
    final durationText = _formatDuration(v['duration_ms']);
    final dateText = _formatDate(v['created_at']);
    final sizeText = _formatSize(v['size']);
    final metaLine = dateText.isNotEmpty ? '$sizeText • $dateText' : sizeText;

    return GestureDetector(
      onLongPress: widget.isController && !_isSelectionMode
          ? () {
              setState(() {
                _isSelectionMode = true;
                _selectedIds.add(vid);
              });
            }
          : null,
      onTap: () {
        if (_isSelectionMode) {
          setState(() {
            isSelected ? _selectedIds.remove(vid) : _selectedIds.add(vid);
          });
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => VideoPlayerScreen(videoId: vid, title: v['name'] ?? 'Phát video'),
            ),
          );
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? HustColors.hustRed : HustColors.border,
                  width: isSelected ? 2 : 1,
                ),
                color: Colors.black,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumbUrl.isNotEmpty)
                      Image.network(
                        thumbUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(Icons.play_circle_fill, color: HustColors.textSecondary, size: 36),
                        ),
                      )
                    else
                      const Center(
                        child: Icon(Icons.play_circle_fill, color: HustColors.textSecondary, size: 36),
                      ),

                    // Phủ tối nhẹ khi đang chọn để nổi bật vòng tròn chọn
                    if (_isSelectionMode && !isSelected)
                      Container(color: Colors.black.withValues(alpha: 0.25)),

                    // Vòng tròn chọn ở góc trên trái
                    if (_isSelectionMode)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isSelected ? HustColors.hustRed : Colors.black.withValues(alpha: 0.55),
                            border: Border.all(
                              color: isSelected ? HustColors.hustRed : Colors.white,
                              width: 1.8,
                            ),
                          ),
                          child: isSelected
                              ? const Icon(Icons.check, color: Colors.white, size: 14)
                              : null,
                        ),
                      ),

                    // Huy hiệu đám mây ở góc trên phải
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDownloaded ? HustColors.readyGreen : HustColors.hustRed,
                        ),
                        child: Icon(
                          isDownloaded ? Icons.cloud_done : Icons.cloud_upload,
                          color: Colors.white,
                          size: 14,
                        ),
                      ),
                    ),

                    // Thời lượng ở góc dưới phải
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          durationText,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            (v['name'] ?? vid).toString(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: HustColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            metaLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: HustColors.textSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: HustColors.surface,
        title: Text(
          _isSelectionMode
              ? 'Đã chọn ${_selectedIds.length}'
              : (widget.roomCode != null && widget.roomCode!.isNotEmpty ? 'Video phòng ${widget.roomCode}' : 'Video đã quay'),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (widget.isController && _videos.isNotEmpty)
            TextButton(
              onPressed: () {
                setState(() {
                  if (_isSelectionMode) {
                    _isSelectionMode = false;
                    _selectedIds.clear();
                  } else {
                    _isSelectionMode = true;
                  }
                });
              },
              child: Text(
                _isSelectionMode ? 'Huỷ' : 'Chọn',
                style: TextStyle(
                  color: _isSelectionMode ? HustColors.textSecondary : HustColors.hustRed,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // Thẻ tiến trình upload thu nhỏ ở đầu màn Thư viện
          if (widget.activeUploadState == 'uploading')
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: HustColors.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Đang tự động upload clip mới (${widget.activeUploadPercent}%)...', style: const TextStyle(fontSize: 12, color: HustColors.amber)),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: widget.activeUploadPercent / 100, color: HustColors.amber, backgroundColor: HustColors.border),
                ],
              ),
            ),

          // Thanh trạng thái hàng đợi tải xuống
          if (_isDownloadingQueue)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              color: HustColors.hustRed,
              child: Text(_downloadStatusText, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            ),

          if (_isOfflineCache)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              color: HustColors.amber.withValues(alpha: 0.2),
              child: const Text('Đang xem danh sách từ bộ nhớ đệm (Mất kết nối)', textAlign: TextAlign.center, style: TextStyle(color: HustColors.amber, fontSize: 12)),
            ),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: HustColors.hustRed))
                : _videos.isEmpty
                    ? RefreshIndicator(
                        onRefresh: () => _fetchVideos(refresh: true),
                        child: ListView(
                          children: const [
                            SizedBox(height: 140),
                            Icon(Icons.video_library_outlined, size: 64, color: HustColors.textSecondary),
                            SizedBox(height: 12),
                            Text('Chưa có video nào', textAlign: TextAlign.center, style: TextStyle(color: HustColors.textSecondary, fontSize: 15)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        color: HustColors.hustRed,
                        onRefresh: () => _fetchVideos(refresh: true),
                        child: GridView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.all(14),
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 260,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 16,
                            childAspectRatio: 1.05,
                          ),
                          itemCount: _videos.length + (_isLoadingMore ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == _videos.length) {
                              return const Center(child: CircularProgressIndicator(color: HustColors.hustRed));
                            }
                            return _buildVideoCard(_videos[index]);
                          },
                        ),
                      ),
          ),
        ],
      ),
      bottomNavigationBar: (widget.isController && _isSelectionMode)
          ? Container(
              decoration: const BoxDecoration(
                color: HustColors.surface,
                border: Border(top: BorderSide(color: HustColors.border)),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      InkWell(
                        onTap: _selectedIds.isEmpty ? null : () => _downloadSelectedQueue(_selectedIds.toList()),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.download_outlined,
                                color: _selectedIds.isEmpty ? HustColors.textSecondary : HustColors.textPrimary,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Lưu về máy',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _selectedIds.isEmpty ? HustColors.textSecondary : HustColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: _selectedIds.isEmpty ? null : () => _confirmDelete(_selectedIds.toList()),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.delete_outline,
                                color: _selectedIds.isEmpty ? HustColors.textSecondary : HustColors.recRed,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Xoá',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _selectedIds.isEmpty ? HustColors.textSecondary : HustColors.recRed,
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
            )
          : null,
    );
  }
}
