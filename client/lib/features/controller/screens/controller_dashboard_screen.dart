import 'package:flutter/material.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/screens/account_settings_screen.dart';
import '../../auth/services/auth_service.dart';
import '../../room/services/room_service.dart';
import '../../videos/screens/video_gallery_screen.dart';
import 'controller_home_screen.dart';

class ControllerDashboardScreen extends StatefulWidget {
  final VoidCallback onSignedOut;

  const ControllerDashboardScreen({super.key, required this.onSignedOut});

  @override
  State<ControllerDashboardScreen> createState() => _ControllerDashboardScreenState();
}

class _ControllerDashboardScreenState extends State<ControllerDashboardScreen> {
  int _selectedMenuIndex = 0; // 0: Phòng quay, 1: Thư viện tổng, 2: Cài đặt
  bool _isLoadingRooms = true;
  List<Map<String, dynamic>> _rooms = [];
  String _searchQuery = '';
  String _userName = 'Controller';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadHeaderAndRooms();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHeaderAndRooms() async {
    final name = await TokenStorage.getUserName();
    if (name != null && name.isNotEmpty && mounted) {
      setState(() => _userName = name);
    }
    await _fetchRoomsHistory();
  }

  Future<void> _fetchRoomsHistory() async {
    setState(() => _isLoadingRooms = true);
    try {
      final res = await RoomService.getRoomsHistory();
      if (res['code'] == '1000' && res['data'] != null) {
        final raw = List<dynamic>.from(res['data']['rooms'] ?? []);
        if (mounted) {
          setState(() {
            _rooms = raw.map((e) => Map<String, dynamic>.from(e)).toList();
            _isLoadingRooms = false;
          });
        }
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoadingRooms = false);
  }

  Future<void> _openStudioRoom() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ControllerHomeScreen(
          onSignedOut: widget.onSignedOut,
          allowBackToDashboard: true,
        ),
      ),
    );
    if (mounted) _fetchRoomsHistory();
  }

  Future<void> _handleLogout() async {
    try {
      await AuthService.logout();
    } catch (_) {}
    await TokenStorage.clearSession();
    if (mounted) widget.onSignedOut();
  }

  String _formatDateTime(String? rawIso) {
    final dt = DateTime.tryParse(rawIso ?? '')?.toLocal();
    if (dt == null) return '';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year;
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/$y • $h:$min';
  }

  Widget _buildSidebar({required bool isDrawer}) {
    return Container(
      width: 240,
      color: HustColors.surface,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: HustColors.border)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: HustColors.hustRed,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.videocam, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HUST Studio',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Controller Hub',
                          style: TextStyle(fontSize: 11, color: HustColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildNavItem(
              index: 0,
              icon: Icons.meeting_room_outlined,
              activeIcon: Icons.meeting_room,
              label: 'Phòng quay',
              isDrawer: isDrawer,
            ),
            _buildNavItem(
              index: 1,
              icon: Icons.video_library_outlined,
              activeIcon: Icons.video_library,
              label: 'Thư viện video',
              isDrawer: isDrawer,
            ),
            _buildNavItem(
              index: 2,
              icon: Icons.settings_outlined,
              activeIcon: Icons.settings,
              label: 'Cài đặt',
              isDrawer: isDrawer,
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: HustColors.border)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 18,
                    backgroundColor: HustColors.hustRed,
                    child: Icon(Icons.admin_panel_settings, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _userName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.logout, color: HustColors.textSecondary, size: 20),
                    tooltip: 'Đăng xuất',
                    onPressed: _handleLogout,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required bool isDrawer,
  }) {
    final active = _selectedMenuIndex == index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          setState(() => _selectedMenuIndex = index);
          if (isDrawer) Navigator.pop(context);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: active ? HustColors.hustRed.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? HustColors.hustRed.withValues(alpha: 0.5) : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Icon(
                active ? activeIcon : icon,
                color: active ? HustColors.hustRed : HustColors.textSecondary,
                size: 20,
              ),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  color: active ? HustColors.textPrimary : HustColors.textSecondary,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: HustColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: HustColors.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: HustColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    final isOpen = status == 'open';
    final isRecording = status == 'recording';
    final color = isRecording
        ? HustColors.recRed
        : isOpen
            ? HustColors.readyGreen
            : HustColors.textSecondary;
    final text = isRecording
        ? 'Đang quay'
        : isOpen
            ? 'Đang mở'
            : 'Đã đóng';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildRoomsSection(bool isCompact) {
    final filtered = _rooms.where((r) {
      if (_searchQuery.isEmpty) return true;
      final code = (r['invite_code'] ?? '').toString().toLowerCase();
      return code.contains(_searchQuery.toLowerCase());
    }).toList();

    final openCount = _rooms.where((r) => r['status'] == 'open' || r['status'] == 'recording').length;
    final totalVideos = _rooms.fold<int>(0, (sum, r) => sum + ((r['video_count'] as int?) ?? 0));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Thanh tiêu đề + Nút tạo phòng
        Container(
          padding: EdgeInsets.fromLTRB(isCompact ? 16 : 24, 18, isCompact ? 16 : 24, 14),
          decoration: const BoxDecoration(
            color: HustColors.surface,
            border: Border(bottom: BorderSide(color: HustColors.border)),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Quản lý Phòng quay', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  SizedBox(height: 2),
                  Text(
                    'Tạo phòng mới hoặc xem lại video các phiên đã quay',
                    style: TextStyle(color: HustColors.textSecondary, fontSize: 13),
                  ),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: HustColors.hustRed,
                  minimumSize: const Size(170, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _openStudioRoom,
                icon: const Icon(Icons.add_circle_outline, size: 19),
                label: Text(
                  openCount > 0 ? 'Mở / Tạo phòng quay' : 'Tạo phòng quay mới',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: RefreshIndicator(
            color: HustColors.hustRed,
            onRefresh: _fetchRoomsHistory,
            child: ListView(
              padding: EdgeInsets.all(isCompact ? 16 : 24),
              children: [
                // 3 thẻ thống kê
                Row(
                  children: [
                    _buildStatCard('Tổng phòng', '${_rooms.length}', Icons.meeting_room, HustColors.hustRed),
                    const SizedBox(width: 12),
                    _buildStatCard('Đang mở', '$openCount', Icons.sensors, HustColors.readyGreen),
                    const SizedBox(width: 12),
                    _buildStatCard('Video đã quay', '$totalVideos', Icons.video_library, HustColors.amber),
                  ],
                ),
                const SizedBox(height: 18),

                // Ô tìm kiếm theo mã phòng
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Tìm theo mã phòng (VD: S8F2A1)...',
                    prefixIcon: const Icon(Icons.search, color: HustColors.textSecondary),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, color: HustColors.textSecondary),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 18),

                const Text(
                  'LỊCH SỬ PHÒNG QUAY',
                  style: TextStyle(
                    color: HustColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 10),

                if (_isLoadingRooms)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator(color: HustColors.hustRed)),
                  )
                else if (filtered.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(36),
                    decoration: BoxDecoration(
                      color: HustColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: HustColors.border),
                    ),
                    child: const Column(
                      children: [
                        Icon(Icons.meeting_room_outlined, size: 48, color: HustColors.textSecondary),
                        SizedBox(height: 10),
                        Text('Chưa có phòng quay nào', style: TextStyle(color: HustColors.textSecondary)),
                      ],
                    ),
                  )
                else
                  ...filtered.map((room) {
                    final roomId = room['room_id'].toString();
                    final inviteCode = (room['invite_code'] ?? '').toString();
                    final status = (room['status'] ?? 'closed').toString();
                    final isActive = status == 'open' || status == 'recording';
                    final participantCount = room['participant_count'] ?? 0;
                    final videoCount = room['video_count'] ?? 0;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: HustColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isActive ? HustColors.hustRed.withValues(alpha: 0.45) : HustColors.border,
                        ),
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Phòng $inviteCode',
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(width: 10),
                                  _buildStatusBadge(status),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${_formatDateTime(room['created_at']?.toString())}  •  $participantCount máy  •  $videoCount video',
                                style: const TextStyle(color: HustColors.textSecondary, fontSize: 12),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: HustColors.textPrimary,
                                  side: const BorderSide(color: HustColors.border),
                                ),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => VideoGalleryScreen(
                                        isController: true,
                                        roomId: roomId,
                                        roomCode: inviteCode,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.video_library_outlined, size: 17),
                                label: Text('Xem video ($videoCount)'),
                              ),
                              if (isActive) ...[
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: HustColors.hustRed,
                                    minimumSize: const Size(110, 38),
                                  ),
                                  onPressed: _openStudioRoom,
                                  icon: const Icon(Icons.login, size: 17),
                                  label: const Text('Vào phòng'),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMainContent(bool isCompact) {
    if (_selectedMenuIndex == 1) {
      return const VideoGalleryScreen(isController: true);
    }
    if (_selectedMenuIndex == 2) {
      return AccountSettingsScreen(onSignedOut: widget.onSignedOut);
    }
    return _buildRoomsSection(isCompact);
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.of(context).size.width < 760;

    return Scaffold(
      appBar: isCompact
          ? AppBar(
              backgroundColor: HustColors.surface,
              title: Text(
                _selectedMenuIndex == 0
                    ? 'HUST Studio'
                    : _selectedMenuIndex == 1
                        ? 'Thư viện video'
                        : 'Cài đặt',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            )
          : null,
      drawer: isCompact ? Drawer(child: _buildSidebar(isDrawer: true)) : null,
      body: Row(
        children: [
          if (!isCompact) _buildSidebar(isDrawer: false),
          if (!isCompact) const VerticalDivider(width: 1, color: HustColors.border),
          Expanded(child: _buildMainContent(isCompact)),
        ],
      ),
    );
  }
}
