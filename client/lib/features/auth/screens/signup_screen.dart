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
  final _fullNameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  String? _generalError;

  String? _usernameError;
  String? _emailError;
  String? _phoneError;
  String? _passwordError;
  String? _confirmPasswordError;

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _usernameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _dobCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  void _clearErrors() {
    _generalError = null;
    _usernameError = null;
    _emailError = null;
    _phoneError = null;
    _passwordError = null;
    _confirmPasswordError = null;
  }

  String _normalizePhone(String raw) {
    var clean = raw.replaceAll(RegExp(r'\s+'), '').trim();
    if (clean.startsWith('+84')) {
      clean = '0${clean.substring(3)}';
    } else if (RegExp(r'^[1-9]\d{8}$').hasMatch(clean)) {
      clean = '0$clean';
    }
    return clean;
  }

  Future<void> _pickDateOfBirth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year - 20, 1, 1),
      firstDate: DateTime(1920),
      lastDate: now,
    );
    if (picked != null && mounted) {
      final d = picked.day.toString().padLeft(2, '0');
      final m = picked.month.toString().padLeft(2, '0');
      final y = picked.year.toString();
      setState(() {
        _dobCtrl.text = '$d / $m / $y';
      });
    }
  }

  Future<void> _handleSignup() async {
    setState(() => _clearErrors());

    final fullName = _fullNameCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final rawPhone = _phoneCtrl.text.trim();
    final normalizedPhone = _normalizePhone(rawPhone);
    final email = _emailCtrl.text.trim();
    final dob = _dobCtrl.text.trim();
    final password = _passwordCtrl.text;
    final confirmPassword = _confirmPasswordCtrl.text;

    if (fullName.isEmpty || username.isEmpty || rawPhone.isEmpty || password.isEmpty || confirmPassword.isEmpty) {
      setState(() => _generalError = 'Vui lòng điền đầy đủ các trường bắt buộc');
      return;
    }

    if (password != confirmPassword) {
      setState(() => _confirmPasswordError = 'Mật khẩu xác nhận không khớp');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final res = await AuthService.signup(
        fullName: fullName,
        username: username,
        phone: normalizedPhone,
        email: email,
        dateOfBirth: dob,
        password: password,
      );

      if (res['code'] == '1000') {
        final otpTarget = email.isNotEmpty ? email : normalizedPhone;
        final otpRes = await AuthService.getVerifyCode(target: otpTarget, purpose: 'signup');
        final maskedTarget = otpRes['data']?['masked_target'] ?? otpTarget;
        final demoCode = otpRes['data']?['code_verify']?.toString();

        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => VerifyCodeScreen(
              target: otpTarget,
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
          if (field == 'username') {
            _usernameError = msg;
          } else if (field == 'email') {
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

  Widget _buildLabel(String title, {String? optionalText}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: HustColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          if (optionalText != null)
            Text(
              optionalText,
              style: const TextStyle(color: HustColors.textSecondary, fontSize: 12),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tạo tài khoản', style: TextStyle(fontSize: 16))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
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

                  _buildLabel('HỌ VÀ TÊN'),
                  TextField(
                    controller: _fullNameCtrl,
                    decoration: const InputDecoration(hintText: 'Nguyễn Văn A'),
                  ),
                  const SizedBox(height: 16),

                  _buildLabel('TÊN ĐĂNG NHẬP'),
                  TextField(
                    controller: _usernameCtrl,
                    decoration: InputDecoration(
                      hintText: 'nguyenvana',
                      errorText: _usernameError,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Dùng để đăng nhập, không đổi được sau này',
                      style: TextStyle(color: HustColors.textSecondary, fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 16),

                  _buildLabel('SỐ ĐIỆN THOẠI'),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      hintText: '912 345 678',
                      errorText: _phoneError,
                      prefixIcon: const Padding(
                        padding: EdgeInsets.only(left: 14, right: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('🇻🇳', style: TextStyle(fontSize: 18)),
                            SizedBox(width: 6),
                            Text(
                              '+84',
                              style: TextStyle(
                                color: HustColors.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            SizedBox(width: 10),
                            Text('|', style: TextStyle(color: HustColors.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  _buildLabel('EMAIL', optionalText: '(không bắt buộc)'),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      hintText: 'email@example.com',
                      errorText: _emailError,
                    ),
                  ),
                  const SizedBox(height: 16),

                  _buildLabel('NGÀY SINH'),
                  TextField(
                    controller: _dobCtrl,
                    readOnly: true,
                    onTap: _pickDateOfBirth,
                    decoration: InputDecoration(
                      hintText: 'DD / MM / YYYY',
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.calendar_today_outlined, color: HustColors.textSecondary, size: 20),
                        onPressed: _pickDateOfBirth,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  _buildLabel('MẬT KHẨU'),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      hintText: '••••••••',
                      errorText: _passwordError,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          color: HustColors.textSecondary,
                        ),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  _buildLabel('XÁC NHẬN MẬT KHẨU'),
                  TextField(
                    controller: _confirmPasswordCtrl,
                    obscureText: _obscureConfirmPassword,
                    decoration: InputDecoration(
                      hintText: '••••••••',
                      errorText: _confirmPasswordError,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureConfirmPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          color: HustColors.textSecondary,
                        ),
                        onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: HustColors.hustRed,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _isLoading ? null : _handleSignup,
                    child: _isLoading
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                          )
                        : const Text(
                            'Tạo tài khoản',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                  ),
                  const SizedBox(height: 18),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        'Đã có tài khoản? ',
                        style: TextStyle(color: HustColors.textSecondary, fontSize: 14),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: const Text(
                          'Đăng nhập',
                          style: TextStyle(
                            color: HustColors.hustRed,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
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
