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
  String _name = '';
  String _email = '';
  String _role = 'remote';
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadUserInfo();
  }

  Future<void> _loadUserInfo() async {
    final name = await TokenStorage.getUserName() ?? 'Người dùng';
    final email = await TokenStorage.getUserEmail() ?? '';
    final role = await TokenStorage.getRole() ?? 'remote';
    if (mounted) {
      setState(() {
        _name = name;
        _email = email;
        _role = role;
      });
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

  @override
  Widget build(BuildContext context) {
    final isController = _role == 'controller';

    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt Tài khoản', style: TextStyle(fontSize: 16))),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: HustColors.hustRed))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Thẻ thông tin cá nhân
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: HustColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: HustColors.border),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: isController ? HustColors.hustRed : HustColors.border,
                        child: Icon(
                          isController ? Icons.admin_panel_settings : Icons.videocam,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(_email, style: const TextStyle(color: HustColors.textSecondary, fontSize: 13)),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isController ? HustColors.hustRed : const Color(0xFF334155),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isController ? 'CONTROLLER' : 'REMOTE CAMERA',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Đổi mật khẩu
                ListTile(
                  tileColor: HustColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: HustColors.border),
                  ),
                  leading: const Icon(Icons.lock_reset, color: HustColors.textPrimary),
                  title: const Text('Đổi mật khẩu'),
                  trailing: const Icon(Icons.chevron_right, color: HustColors.textSecondary),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
                    );
                  },
                ),
                const SizedBox(height: 12),

                // Đăng xuất
                ListTile(
                  tileColor: HustColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: HustColors.border),
                  ),
                  leading: const Icon(Icons.logout, color: HustColors.amber),
                  title: const Text('Đăng xuất', style: TextStyle(color: HustColors.amber, fontWeight: FontWeight.w600)),
                  onTap: _handleLogout,
                ),

                // Xóa tài khoản (chỉ cho tài khoản Remote)
                if (!isController) ...[
                  const SizedBox(height: 32),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: HustColors.recRed,
                      side: const BorderSide(color: HustColors.recRed),
                      minimumSize: const Size(double.infinity, 50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.delete_forever),
                    label: const Text('XÓA TÀI KHOẢN VĨNH VIỄN', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: _confirmDeleteAccount,
                  ),
                ],
              ],
            ),
    );
  }
}