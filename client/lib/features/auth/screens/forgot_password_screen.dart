import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import '../widgets/hust_auth_header.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  int _step = 1; // 1: Nhập Email/SĐT, 2: Nhập mã OTP, 3: Tạo mật khẩu mới

  final _targetCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();

  String _maskedTarget = '';
  String? _demoOtp;
  String? _errorMsg;
  bool _isLoading = false;
  bool _obscurePass = true;

  Timer? _timer;
  int _secondsLeft = 0;

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _secondsLeft = 120);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_secondsLeft <= 1) {
        t.cancel();
        if (mounted) setState(() => _secondsLeft = 0);
      } else {
        if (mounted) setState(() => _secondsLeft--);
      }
    });
  }

  // Bước 1: Gửi mã xác minh
  Future<void> _sendCode() async {
    final target = _targetCtrl.text.trim();
    if (target.isEmpty) {
      setState(() => _errorMsg = 'Vui lòng nhập Email hoặc Số điện thoại');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final res = await AuthService.getVerifyCode(target: target, purpose: 'forgot_password');
      if (res['code'] == '1000') {
        _maskedTarget = res['data']['masked_target'] ?? target;
        _demoOtp = res['data']['code_verify']?.toString();
        _startCountdown();
        setState(() => _step = 2);
      } else {
        setState(() => _errorMsg = res['message']);
      }
    } catch (_) {
      setState(() => _errorMsg = 'Không thể kết nối tới Server');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // Bước 2: Kiểm tra đủ 6 số và chuyển sang Bước 3
  void _goToStep3() {
    if (_otpCtrl.text.trim().length != 6) {
      setState(() => _errorMsg = 'Vui lòng nhập đủ 6 chữ số xác minh');
      return;
    }
    setState(() {
      _errorMsg = null;
      _step = 3;
    });
  }

  // Bước 3: Gọi API đặt lại mật khẩu mới
  Future<void> _submitNewPassword() async {
    final newPass = _newPassCtrl.text;
    final confirmPass = _confirmPassCtrl.text;

    if (newPass.isEmpty || confirmPass.isEmpty) {
      setState(() => _errorMsg = 'Vui lòng nhập đầy đủ mật khẩu mới');
      return;
    }
    if (newPass != confirmPass) {
      setState(() => _errorMsg = 'Mật khẩu xác nhận không khớp');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final res = await AuthService.forgotPassword(
        target: _targetCtrl.text.trim(),
        codeVerify: _otpCtrl.text.trim(),
        newPassword: newPass,
      );

      if (res['code'] == '1000') {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đặt lại mật khẩu thành công! Hãy đăng nhập lại.'),
            backgroundColor: HustColors.readyGreen,
          ),
        );
        Navigator.pop(context);
      } else if (res['code'] == '1009') {
        // Nếu mã OTP sai -> lùi lại bước 2 cho nhập lại
        setState(() {
          _step = 2;
          _errorMsg = res['message'];
        });
      } else {
        setState(() => _errorMsg = res['message']);
      }
    } catch (_) {
      setState(() => _errorMsg = 'Không thể kết nối tới Server');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _targetCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['Khôi phục mật khẩu', 'Nhập mã xác minh', 'Tạo mật khẩu mới'];
    final subtitles = [
      'Bước 1/3: Nhập Email hoặc Số điện thoại đã đăng ký',
      'Bước 2/3: Nhập mã 6 số đã gửi tới $_maskedTarget',
      'Bước 3/3: Thiết lập mật khẩu mới (6–20 ký tự, không ký tự đặc biệt)',
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Quên mật khẩu', style: TextStyle(fontSize: 16))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Thanh tiến trình 3 bước phong cách HUST
                  Row(
                    children: List.generate(3, (i) {
                      final active = (i + 1) <= _step;
                      return Expanded(
                        child: Container(
                          height: 4,
                          margin: EdgeInsets.only(right: i < 2 ? 8 : 0),
                          decoration: BoxDecoration(
                            color: active ? HustColors.hustRed : HustColors.border,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 24),

                  HustAuthHeader(title: titles[_step - 1], subtitle: subtitles[_step - 1]),
                  const SizedBox(height: 24),

                  if (_errorMsg != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: HustColors.recRed.withValues(alpha: 0.12),
                        border: Border.all(color: HustColors.recRed),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_errorMsg!, style: const TextStyle(color: HustColors.recRed, fontSize: 13)),
                    ),
                  ],

                  if (_step == 1) ...[
                    TextField(
                      controller: _targetCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Email hoặc Số điện thoại',
                        prefixIcon: Icon(Icons.mark_email_read_outlined, color: HustColors.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: _isLoading ? null : _sendCode,
                      child: _isLoading
                          ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                          : const Text('GỬI MÃ XÁC MINH'),
                    ),
                  ] else if (_step == 2) ...[
                    if (_demoOtp != null)
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: HustColors.readyGreen.withValues(alpha: 0.12),
                          border: Border.all(color: HustColors.readyGreen),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Mã test (Demo): $_demoOtp',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: HustColors.readyGreen, fontWeight: FontWeight.bold),
                        ),
                      ),
                    TextField(
                      controller: _otpCtrl,
                      maxLength: 6,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 12),
                      decoration: const InputDecoration(hintText: '••••••', counterText: ''),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _goToStep3,
                      child: const Text('TIẾP TỤC'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _secondsLeft > 0 ? null : _sendCode,
                      child: Text(
                        _secondsLeft > 0 ? 'Gửi lại mã sau ${_secondsLeft}s' : 'Gửi lại mã',
                        style: TextStyle(color: _secondsLeft > 0 ? HustColors.textSecondary : HustColors.hustRed),
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: _newPassCtrl,
                      obscureText: _obscurePass,
                      decoration: InputDecoration(
                        labelText: 'Mật khẩu mới',
                        prefixIcon: const Icon(Icons.lock_outline, color: HustColors.textSecondary),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePass ? Icons.visibility_off : Icons.visibility, color: HustColors.textSecondary),
                          onPressed: () => setState(() => _obscurePass = !_obscurePass),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _confirmPassCtrl,
                      obscureText: _obscurePass,
                      decoration: const InputDecoration(
                        labelText: 'Nhập lại mật khẩu mới',
                        prefixIcon: Icon(Icons.lock_reset, color: HustColors.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: _isLoading ? null : _submitNewPassword,
                      child: _isLoading
                          ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                          : const Text('ĐẶT LẠI MẬT KHẨU'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}