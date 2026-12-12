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
  final String? activeUploadState; // 'uploading' | 'uploaded' | 'failed'
  final int activeUploadPercent;

  const VideoGalleryScreen({
    super.key,
    required this.isController,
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
      final res = await VideoService.getListVideos(index: _currentIndex, count: _pageSize);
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
        await prefs.setString('$_cacheKeyPrefix${widget.isController}', jsonEncode(_videos));
      } else {
        await _loadFromCache();
      }
    } catch (_) {
      await _loadFromCache();
    }
  }

  Future<void> _loadFromCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_cacheKeyPrefix${widget.isController}');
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
            // Trên Web Edge: Mở link có chữ ký -> Edge tự động tải file .mp4 vào thư mục Downloads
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

  String _formatSize(int bytes) {
    final mb = bytes / (1024 * 1024);
    return mb >= 1 ? '${mb.toStringAsFixed(1)} MB' : '${(bytes / 1024).toStringAsFixed(0)} KB';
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
        backgroundColor: widget.isController ? HustColors.hustRed : HustColors.surface,
        title: Text(
          _isSelectionMode ? 'Đã chọn ${_selectedIds.length}' : 'THƯ VIỆN VIDEO ($_total)',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        actions: [
          // Chỉ Controller mới có nút chọn nhiều, tải xuống và xóa
          if (widget.isController && _videos.isNotEmpty) ...[
            if (_isSelectionMode) ...[
              IconButton(
                icon: const Icon(Icons.download),
                tooltip: 'Tải các clip đã chọn',
                onPressed: _selectedIds.isEmpty ? null : () => _downloadSelectedQueue(_selectedIds.toList()),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Xóa các clip đã chọn',
                onPressed: _selectedIds.isEmpty ? null : () => _confirmDelete(_selectedIds.toList()),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _isSelectionMode = false;
                  _selectedIds.clear();
                }),
              ),
            ] else
              IconButton(
                icon: const Icon(Icons.checklist),
                tooltip: 'Chọn nhiều clip',
                onPressed: () => setState(() => _isSelectionMode = true),
              ),
          ],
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
                        child: ListView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.all(14),
                          itemCount: _videos.length + (_isLoadingMore ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == _videos.length) {
                              return const Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(child: CircularProgressIndicator(color: HustColors.hustRed)),
                              );
                            }

                            final v = _videos[index];
                            final vid = v['id'].toString();
                            final isSelected = _selectedIds.contains(vid);

                            return Card(
                              color: HustColors.surface,
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(color: isSelected ? HustColors.hustRed : HustColors.border),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.all(10),
                                leading: _isSelectionMode
                                    ? Checkbox(
                                        value: isSelected,
                                        activeColor: HustColors.hustRed,
                                        onChanged: (val) => setState(() {
                                          val == true ? _selectedIds.add(vid) : _selectedIds.remove(vid);
                                        }),
                                      )
                                    : Container(
                                        width: 64,
                                        height: 48,
                                        decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8)),
                                        child: const Icon(Icons.play_circle_fill, color: HustColors.hustRed),
                                      ),
                                title: Text(v['name'] ?? vid, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  'Phiên: ${v['session_id']} • ${v['camera_name']} • ${_formatSize(v['size'] ?? 0)}',
                                  style: const TextStyle(color: HustColors.textSecondary, fontSize: 12),
                                ),
                                // Chỉ Controller mới hiện nút Tải và Xóa từng clip
                                trailing: (widget.isController && !_isSelectionMode)
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: Icon(
                                              Icons.download_rounded,
                                              color: v['downloaded_by_controller'] == 1 ? HustColors.readyGreen : HustColors.textPrimary,
                                            ),
                                            onPressed: () => _downloadSelectedQueue([vid]),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.delete_outline, color: HustColors.recRed),
                                            onPressed: () => _confirmDelete([vid]),
                                          ),
                                        ],
                                      )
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
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}