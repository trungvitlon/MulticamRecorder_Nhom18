import 'package:flutter/material.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import 'change_password_screen.dart';

class AccountSettingsScreen extends StatefulWidget {
  final VoidCallback onSignedOut;

  const AccountSettingsScreen({super.key, required this.onSignedOut});

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  String _name = 'Người dùng';
  String _username = '';
  String _phone = '';
  String _email = '';
  String _role = 'remote';
  String _deviceName = 'Cam 01';
  String _resolution = '1080p · 30fps';
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadUserInfo();
  }

  Future<void> _loadUserInfo() async {
    final name = await TokenStorage.getUserName() ?? 'Người dùng';
    final username = await TokenStorage.getUsername() ?? '';
    final phone = await TokenStorage.getUserPhone() ?? '';
    final email = await TokenStorage.getUserEmail() ?? '';
    final role = await TokenStorage.getRole() ?? 'remote';
    final deviceName = await TokenStorage.getCustomDeviceName() ?? TokenStorage.getDefaultDeviceName();
    final resolution = await TokenStorage.getResolution() ?? '1080p · 30fps';

    if (mounted) {
      setState(() {
        _name = name;
        _username = username;
        _phone = phone;
        _email = email;
        _role = role;
        _deviceName = deviceName;
        _resolution = resolution;
      });
    }

    // Đồng bộ lại dữ liệu mới nhất từ Database nếu đang có mạng
    try {
      final res = await AuthService.getProfile();
      if (res['code'] == '1000' && res['data'] is Map) {
        final data = Map<String, dynamic>.from(res['data']);
        final dbName = (data['full_name'] ?? _name).toString();
        final dbUsername = (data['username'] ?? '').toString();
        final dbPhone = (data['phone'] ?? '').toString();
        final dbEmail = (data['email'] ?? '').toString();
        final dbRole = (data['role'] ?? _role).toString();
        final dbDeviceName = (data['device_name'] ?? '').toString();

        await TokenStorage.saveUserName(dbName);
        await TokenStorage.saveUsername(dbUsername);
        await TokenStorage.saveUserPhone(dbPhone);
        await TokenStorage.saveUserEmail(dbEmail);
        if (dbDeviceName.isNotEmpty) {
          await TokenStorage.saveCustomDeviceName(dbDeviceName);
        }

        if (mounted) {
          setState(() {
            _name = dbName;
            _username = dbUsername;
            _phone = dbPhone;
            _email = dbEmail;
            _role = dbRole;
            if (dbDeviceName.isNotEmpty) _deviceName = dbDeviceName;
          });
        }
      }
    } catch (_) {}
  }

  String _maskPhone(String phone) {
    final clean = phone.trim();
    if (clean.length < 7) return clean.isEmpty ? 'Chưa cập nhật' : clean;
    return '${clean.substring(0, 3)}****${clean.substring(clean.length - 3)}';
  }

  Future<void> _editAccountField({
    required String title,
    required String initialValue,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
    required Future<Map<String, dynamic>> Function(String value) onSubmit,
    required Future<void> Function(String value) onLocalSave,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HustColors.surface,
        title: Text('Cập nhật $title', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: ctrl,
          keyboardType: keyboardType,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy', style: TextStyle(color: HustColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: HustColors.hustRed,
              minimumSize: const Size(90, 40),
            ),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (saved == null) return;
    setState(() => _isLoading = true);
    try {
      final res = await onSubmit(saved);
      if (res['code'] == '1000') {
        await onLocalSave(saved);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Đã cập nhật $title'), backgroundColor: HustColors.readyGreen),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res['message'] ?? 'Không thể cập nhật'), backgroundColor: HustColors.recRed),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể kết nối tới Server'), backgroundColor: HustColors.recRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _editDeviceName() async {
    await _editAccountField(
      title: 'Tên thiết bị',
      initialValue: _deviceName,
      hint: 'VD: Cam 01',
      onSubmit: (v) => AuthService.updateProfile(deviceName: v),
      onLocalSave: (v) async {
        await TokenStorage.saveCustomDeviceName(v);
        if (mounted) setState(() => _deviceName = v);
      },
    );
  }

  Future<void> _pickResolution() async {
    const options = ['720p · 30fps', '1080p · 30fps', '1080p · 60fps', '4K · 30fps'];
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: HustColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text('Chọn độ phân giải', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            ),
            const Divider(height: 1, color: HustColors.border),
            for (final opt in options)
              ListTile(
                title: Text(opt),
                trailing: opt == _resolution ? const Icon(Icons.check, color: HustColors.hustRed) : null,
                onTap: () => Navigator.pop(ctx, opt),
              ),
          ],
        ),
      ),
    );

    if (selected != null) {
      await TokenStorage.saveResolution(selected);
      if (mounted) setState(() => _resolution = selected);
    }
  }

  // Đăng xuất thiết bị hiện tại
  Future<void> _handleLogout() async {
    setState(() => _isLoading = true);
    try {
      await AuthService.logout();
    } catch (_) {}
    await TokenStorage.clearSession();
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onSignedOut();
    }
  }

  // Xóa tài khoản vĩnh viễn (Xác nhận 2 bước + nhập lại mật khẩu)
  void _confirmDeleteAccount() {
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HustColors.surface,
        title: const Text('Xóa tài khoản vĩnh viễn?', style: TextStyle(color: HustColors.recRed, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Hành động này KHÔNG THỂ HOÀN TÁC. Toàn bộ thông tin tài khoản và tất cả video bạn đã quay/upload sẽ bị xóa vĩnh viễn khỏi hệ thống.',
              style: TextStyle(color: HustColors.textSecondary, height: 1.4, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Nhập mật khẩu để xác nhận'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Giữ lại tài khoản', style: TextStyle(color: HustColors.textPrimary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: HustColors.recRed,
              minimumSize: const Size(120, 42),
            ),
            onPressed: () async {
              if (passCtrl.text.isEmpty) return;
              Navigator.pop(ctx);
              setState(() => _isLoading = true);
              try {
                final res = await AuthService.deleteAccount(password: passCtrl.text);
                if (res['code'] == '1000') {
                  await TokenStorage.clearSession();
                  if (mounted) {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    widget.onSignedOut();
                  }
                } else if (mounted) {
                  setState(() => _isLoading = false);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(res['message'] ?? 'Không thể xóa tài khoản'), backgroundColor: HustColors.recRed),
                  );
                }
              } catch (_) {
                if (mounted) setState(() => _isLoading = false);
              }
            },
            child: const Text('Xác nhận Xóa'),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 20),
      child: Text(
        title,
        style: const TextStyle(
          color: HustColors.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildGroupCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: HustColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: HustColors.border),
      ),
      child: Column(children: children),
    );
  }

  Widget _buildSettingRow({
    required String label,
    String? subtitle,
    required String value,
    bool showArrow = true,
    Color? labelColor,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: labelColor ?? HustColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: HustColors.textSecondary, fontSize: 14),
                  ),
                ),
                if (showArrow) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right, color: HustColors.textSecondary, size: 18),
                ],
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle, style: const TextStyle(color: HustColors.textSecondary, fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isController = _role == 'controller';

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const Text('Cài đặt', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: HustColors.hustRed))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                // Thẻ thông tin cá nhân
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: HustColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: HustColors.border),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: isController ? HustColors.hustRed : const Color(0xFF262A34),
                        child: Icon(
                          isController ? Icons.admin_panel_settings : Icons.person,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _name,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isController ? HustColors.hustRed : const Color(0xFF262A34),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                isController ? 'Controller' : 'Remote Camera',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: HustColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                _buildSectionHeader('THIẾT BỊ'),
                _buildGroupCard([
                  _buildSettingRow(
                    label: 'Tên thiết bị',
                    subtitle: 'Tên hiển thị trên máy Controller',
                    value: _deviceName,
                    onTap: _editDeviceName,
                  ),
                  const Divider(height: 1, color: HustColors.border),
                  _buildSettingRow(
                    label: 'Độ phân giải',
                    value: _resolution,
                    onTap: _pickResolution,
                  ),
                  const Divider(height: 1, color: HustColors.border),
                  _buildSettingRow(
                    label: 'Dung lượng còn trống',
                    value: '12 GB khả dụng',
                    showArrow: false,
                  ),
                ]),

                _buildSectionHeader('TÀI KHOẢN'),
                _buildGroupCard([
                  _buildSettingRow(
                    label: 'Tên đăng nhập',
                    value: _username.isEmpty ? 'Chưa thiết lập' : _username,
                    showArrow: _username.isEmpty,
                    onTap: _username.isEmpty
                        ? () => _editAccountField(
                              title: 'Tên đăng nhập',
                              initialValue: '',
                              hint: 'VD: nguyenvana (chỉ đặt 1 lần)',
                              onSubmit: (v) => AuthService.updateProfile(username: v),
                              onLocalSave: (v) async {
                                final clean = v.trim().toLowerCase();
                                await TokenStorage.saveUsername(clean);
                                if (mounted) setState(() => _username = clean);
                              },
                            )
                        : null,
                  ),
                  const Divider(height: 1, color: HustColors.border),
                  _buildSettingRow(
                    label: 'Họ và tên',
                    value: _name,
                    onTap: () => _editAccountField(
                      title: 'Họ và tên',
                      initialValue: _name,
                      hint: 'Nguyễn Văn A',
                      onSubmit: (v) => AuthService.updateProfile(fullName: v),
                      onLocalSave: (v) async {
                        await TokenStorage.saveUserName(v);
                        if (mounted) setState(() => _name = v);
                      },
                    ),
                  ),
                  const Divider(height: 1, color: HustColors.border),
                  _buildSettingRow(
                    label: 'Số điện thoại',
                    value: _maskPhone(_phone),
                    onTap: () => _editAccountField(
                      title: 'Số điện thoại',
                      initialValue: _phone,
                      hint: '0912345678',
                      keyboardType: TextInputType.phone,
                      onSubmit: (v) => AuthService.updateProfile(phone: v),
                      onLocalSave: (v) async {
                        await TokenStorage.saveUserPhone(v);
                        if (mounted) setState(() => _phone = v);
                      },
                    ),
                  ),
                  const Divider(height: 1, color: HustColors.border),
                  _buildSettingRow(
                    label: 'Email',
                    value: _email.isEmpty ? 'Chưa liên kết' : _email,
                    onTap: () => _editAccountField(
                      title: 'Email',
                      initialValue: _email,
                      hint: 'email@example.com',
                      keyboardType: TextInputType.emailAddress,
                      onSubmit: (v) => AuthService.updateProfile(email: v),
                      onLocalSave: (v) async {
                        await TokenStorage.saveUserEmail(v);
                        if (mounted) setState(() => _email = v);
                      },
                    ),
                  ),
                ]),

                _buildSectionHeader('BẢO MẬT'),
                _buildGroupCard([
                  _buildSettingRow(
                    label: 'Đổi mật khẩu',
                    value: '',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
                      );
                    },
                  ),
                  const Divider(height: 1, color: HustColors.border),
                  _buildSettingRow(
                    label: 'Đăng xuất',
                    value: '',
                    onTap: _handleLogout,
                  ),
                  if (!isController) ...[
                    const Divider(height: 1, color: HustColors.border),
                    _buildSettingRow(
                      label: 'Xóa tài khoản vĩnh viễn',
                      labelColor: HustColors.recRed,
                      value: '',
                      onTap: _confirmDeleteAccount,
                    ),
                  ],
                ]),
              ],
            ),
    );
  }
}
