import 'package:flutter/material.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import '../widgets/hust_auth_header.dart';
import 'signup_screen.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  final void Function(String role) onLoginSuccess;

  const LoginScreen({super.key, required this.onLoginSuccess});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _targetCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMsg;

  Future<void> _handleLogin() async {
    final target = _targetCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (target.isEmpty || password.isEmpty) {
      setState(() => _errorMsg = 'Vui lòng nhập đầy đủ Tên đăng nhập và mật khẩu');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final res = await AuthService.login(target: target, password: password);
      if (res['code'] == '1000') {
        final data = res['data'];
        final user = data['user'];
        final role = data['account_role']; // 'controller' hoặc 'remote'

        await TokenStorage.saveSession(
          accessToken: data['access_token'],
          refreshToken: data['refresh_token'],
          role: role,
          userId: user['id'],
          userName: (user['full_name'] ?? '${user['first_name'] ?? ''} ${user['last_name'] ?? ''}').toString().trim(),
          userEmail: (user['email'] ?? '').toString(),
          username: (user['username'] ?? '').toString(),
          userPhone: (user['phone'] ?? '').toString(),
        );

        if (mounted) widget.onLoginSuccess(role);
      } else {
        setState(() => _errorMsg = res['message'] ?? 'Đăng nhập thất bại');
      }
    } catch (e) {
      setState(() => _errorMsg = 'Không thể kết nối tới Server');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const HustAuthHeader(
                    title: 'Đăng nhập hệ thống',
                    subtitle: 'Sử dụng tài khoản Controller hoặc Remote Camera',
                  ),
                  const SizedBox(height: 28),

                  if (_errorMsg != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: HustColors.recRed.withValues(alpha: 0.12),
                        border: Border.all(color: HustColors.recRed),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _errorMsg!,
                        style: const TextStyle(color: HustColors.recRed, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  const Text('Tên đăng nhập / SĐT / Email', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _targetCtrl,
                    keyboardType: TextInputType.text,
                    decoration: const InputDecoration(
                      hintText: 'VD: nguyenvana, 0912345678 hoặc email',
                      prefixIcon: Icon(Icons.person_outline, color: HustColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 16),

                  const Text('Mật khẩu', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      hintText: 'Nhập mật khẩu',
                      prefixIcon: const Icon(Icons.lock_outline, color: HustColors.textSecondary),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword ? Icons.visibility_off : Icons.visibility,
                          color: HustColors.textSecondary,
                        ),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                  ),

                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ForgotPasswordScreen()),
                        );
                      },
                      child: const Text(
                        'Quên mật khẩu?',
                        style: TextStyle(color: HustColors.hustRed, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  ElevatedButton(
                    onPressed: _isLoading ? null : _handleLogin,
                    child: _isLoading
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                          )
                        : const Text('ĐĂNG NHẬP'),
                  ),
                  const SizedBox(height: 20),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('Chưa có tài khoản? ', style: TextStyle(color: HustColors.textSecondary)),
                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => SignupScreen(onVerifiedSuccess: widget.onLoginSuccess),
                            ),
                          );
                        },
                        child: const Text(
                          'Đăng ký Remote',
                          style: TextStyle(color: HustColors.hustRed, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}