import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import '../widgets/hust_auth_header.dart';
import 'verify_code_screen.dart';

class SignupScreen extends StatefulWidget {
  final void Function(String role) onVerifiedSuccess;

  const SignupScreen({super.key, required this.onVerifiedSuccess});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _generalError;

  // Lưu lỗi riêng cho từng ô nhập liệu
  String? _emailError;
  String? _phoneError;
  String? _passwordError;

  void _clearErrors() {
    _generalError = null;
    _emailError = null;
    _phoneError = null;
    _passwordError = null;
  }

  Future<void> _handleSignup() async {
    setState(() => _clearErrors());

    final firstName = _firstNameCtrl.text.trim();
    final lastName = _lastNameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (firstName.isEmpty || lastName.isEmpty || email.isEmpty || phone.isEmpty || password.isEmpty) {
      setState(() => _generalError = 'Vui lòng điền đầy đủ tất cả các trường');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final res = await AuthService.signup(
        firstName: firstName,
        lastName: lastName,
        email: email,
        phone: phone,
        password: password,
      );

      if (res['code'] == '1000') {
        // Tự động gọi API gửi mã OTP ngay sau khi đăng ký thành công
        final otpRes = await AuthService.getVerifyCode(target: email, purpose: 'signup');
        final maskedTarget = otpRes['data']?['masked_target'] ?? email;
        final demoCode = otpRes['data']?['code_verify']?.toString();

        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => VerifyCodeScreen(
              target: email,
              maskedTarget: maskedTarget,
              demoCodeHint: demoCode,
              onVerifiedSuccess: widget.onVerifiedSuccess,
            ),
          ),
        );
      } else {
        final field = res['data'] is Map ? res['data']['field'] : null;
        final msg = res['message'] ?? 'Đăng ký thất bại';
        setState(() {
          if (field == 'email') {
            _emailError = msg;
          } else if (field == 'phone') {
            _phoneError = msg;
          } else if (field == 'password') {
            _passwordError = msg;
          } else {
            _generalError = msg;
          }
        });
      }
    } catch (e) {
      setState(() => _generalError = 'Không thể kết nối tới Server');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tạo tài khoản Remote', style: TextStyle(fontSize: 16))),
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
                    title: 'Đăng ký Remote',
                    subtitle: 'Tài khoản đăng ký mới luôn có vai trò Remote Camera',
                  ),
                  const SizedBox(height: 20),

                  if (_generalError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: HustColors.recRed.withValues(alpha: 0.12),
                        border: Border.all(color: HustColors.recRed),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_generalError!, style: const TextStyle(color: HustColors.recRed, fontSize: 13)),
                    ),
                    const SizedBox(height: 16),
                  ],

                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _firstNameCtrl,
                          decoration: const InputDecoration(labelText: 'Tên (First name)', hintText: 'An'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _lastNameCtrl,
                          decoration: const InputDecoration(labelText: 'Họ (Last name)', hintText: 'Nguyen'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: 'Email',
                      hintText: 'an.nguyen@gmail.com',
                      errorText: _emailError,
                      prefixIcon: const Icon(Icons.email_outlined, color: HustColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 14),

                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Số điện thoại',
                      hintText: '10 số bắt đầu bằng 0 (VD: 0912345678)',
                      errorText: _phoneError,
                      prefixIcon: const Icon(Icons.phone_outlined, color: HustColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 14),

                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Mật khẩu',
                      hintText: '6–20 ký tự, không ký tự đặc biệt',
                      errorText: _passwordError,
                      prefixIcon: const Icon(Icons.lock_outline, color: HustColors.textSecondary),
                      suffixIcon: IconButton(
                        icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, color: HustColors.textSecondary),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  ElevatedButton(
                    onPressed: _isLoading ? null : _handleSignup,
                    child: _isLoading
                        ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                        : const Text('TẠO TÀI KHOẢN'),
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