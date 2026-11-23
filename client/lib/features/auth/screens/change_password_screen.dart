import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import '../widgets/hust_auth_header.dart';

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _oldPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();

  String _userEmail = '';
  String? _demoOtp;
  String? _errorMsg;
  bool _isLoading = false;
  bool _isSendingOtp = false;
  bool _obscurePass = true;

  Timer? _timer;
  int _secondsLeft = 0;

  @override
  void initState() {
    super.initState();
    _loadEmail();
  }

  Future<void> _loadEmail() async {
    final email = await TokenStorage.getUserEmail() ?? '';
    if (mounted) setState(() => _userEmail = email);
  }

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

  Future<void> _sendVerifyCode() async {
    if (_userEmail.isEmpty) {
      setState(() => _errorMsg = 'Không tìm thấy email tài khoản');
      return;
    }

    setState(() {
      _isSendingOtp = true;
      _errorMsg = null;
    });

    try {
      final res = await AuthService.getVerifyCode(
        target: _userEmail,
        purpose: 'change_password',
      );
      if (res['code'] == '1000') {
        _demoOtp = res['data']?['code_verify']?.toString();
        _startCountdown();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Đã gửi mã OTP tới ${res['data']?['masked_target'] ?? _userEmail}'),
              backgroundColor: HustColors.readyGreen,
            ),
          );
        }
      } else {
        setState(() => _errorMsg = res['message']);
      }
    } catch (_) {
      setState(() => _errorMsg = 'Không thể kết nối tới Server');
    } finally {
      if (mounted) setState(() => _isSendingOtp = false);
    }
  }

  Future<void> _handleSubmit() async {
    final oldPass = _oldPassCtrl.text;
    final newPass = _newPassCtrl.text;
    final confirmPass = _confirmPassCtrl.text;
    final otp = _otpCtrl.text.trim();

    if (oldPass.isEmpty || newPass.isEmpty || confirmPass.isEmpty || otp.isEmpty) {
      setState(() => _errorMsg = 'Vui lòng điền đầy đủ các trường và mã OTP');
      return;
    }
    if (newPass != confirmPass) {
      setState(() => _errorMsg = 'Mật khẩu mới xác nhận không khớp');
      return;
    }
    if (otp.length != 6) {
      setState(() => _errorMsg = 'Mã OTP phải gồm đúng 6 chữ số');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final res = await AuthService.changePassword(
        oldPassword: oldPass,
        newPassword: newPass,
        codeVerify: otp,
      );

      if (res['code'] == '1000') {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đổi mật khẩu thành công!'),
            backgroundColor: HustColors.readyGreen,
          ),
        );
        Navigator.pop(context);
      } else {
        setState(() => _errorMsg = res['message'] ?? 'Đổi mật khẩu thất bại');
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
    _oldPassCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Đổi mật khẩu', style: TextStyle(fontSize: 16))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  HustAuthHeader(
                    title: 'Bảo mật tài khoản',
                    subtitle: 'Xác thực OTP trước khi cập nhật mật khẩu mới cho $_userEmail',
                  ),
                  const SizedBox(height: 20),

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

                  if (_demoOtp != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: HustColors.readyGreen.withValues(alpha: 0.12),
                        border: Border.all(color: HustColors.readyGreen),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Mã OTP test (Demo): $_demoOtp',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: HustColors.readyGreen, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],

                  TextField(
                    controller: _oldPassCtrl,
                    obscureText: _obscurePass,
                    decoration: InputDecoration(
                      labelText: 'Mật khẩu hiện tại',
                      prefixIcon: const Icon(Icons.lock_outline, color: HustColors.textSecondary),
                      suffixIcon: IconButton(
                        icon: Icon(_obscurePass ? Icons.visibility_off : Icons.visibility, color: HustColors.textSecondary),
                        onPressed: () => setState(() => _obscurePass = !_obscurePass),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  TextField(
                    controller: _newPassCtrl,
                    obscureText: _obscurePass,
                    decoration: const InputDecoration(
                      labelText: 'Mật khẩu mới (6–20 ký tự, không ký tự đặc biệt)',
                      prefixIcon: Icon(Icons.lock_reset, color: HustColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 14),

                  TextField(
                    controller: _confirmPassCtrl,
                    obscureText: _obscurePass,
                    decoration: const InputDecoration(
                      labelText: 'Nhập lại mật khẩu mới',
                      prefixIcon: Icon(Icons.check_circle_outline, color: HustColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Hàng nhập mã OTP + Nút Gửi mã 120s
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _otpCtrl,
                          maxLength: 6,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Mã OTP (6 số)',
                            counterText: '',
                            prefixIcon: Icon(Icons.pin_outlined, color: HustColors.textSecondary),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 54,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: _secondsLeft > 0 ? HustColors.border : HustColors.hustRed),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: (_secondsLeft > 0 || _isSendingOtp) ? null : _sendVerifyCode,
                            child: _isSendingOtp
                                ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : Text(
                                    _secondsLeft > 0 ? '${_secondsLeft}s' : 'Gửi mã',
                                    style: TextStyle(
                                      color: _secondsLeft > 0 ? HustColors.textSecondary : HustColors.hustRed,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  ElevatedButton(
                    onPressed: _isLoading ? null : _handleSubmit,
                    child: _isLoading
                        ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                        : const Text('XÁC NHẬN ĐỔI MẬT KHẨU'),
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