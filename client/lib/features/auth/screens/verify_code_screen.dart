import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import '../widgets/hust_auth_header.dart';

class VerifyCodeScreen extends StatefulWidget {
  final String target;
  final String maskedTarget;
  final String? demoCodeHint;
  final void Function(String role) onVerifiedSuccess;

  const VerifyCodeScreen({
    super.key,
    required this.target,
    required this.maskedTarget,
    this.demoCodeHint,
    required this.onVerifiedSuccess,
  });

  @override
  State<VerifyCodeScreen> createState() => _VerifyCodeScreenState();
}

class _VerifyCodeScreenState extends State<VerifyCodeScreen> {
  final _otpCtrl = TextEditingController();
  Timer? _timer;
  int _secondsLeft = 120;
  bool _isLoading = false;
  String? _errorMsg;
  String? _currentDemoHint;

  @override
  void initState() {
    super.initState();
    _currentDemoHint = widget.demoCodeHint;
    _startCountdown();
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

  Future<void> _handleResend() async {
    if (_secondsLeft > 0) return;
    setState(() => _errorMsg = null);

    try {
      final res = await AuthService.getVerifyCode(target: widget.target, purpose: 'signup');
      if (res['code'] == '1000') {
        _currentDemoHint = res['data']?['code_verify']?.toString();
        _startCountdown();
      } else {
        setState(() => _errorMsg = res['message']);
      }
    } catch (_) {
      setState(() => _errorMsg = 'Không thể gửi lại mã');
    }
  }

  Future<void> _handleVerify() async {
    final code = _otpCtrl.text.trim();
    if (code.length != 6) {
      setState(() => _errorMsg = 'Vui lòng nhập đủ 6 chữ số');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final res = await AuthService.checkVerifyCode(target: widget.target, codeVerify: code);
      if (res['code'] == '1000') {
        final data = res['data'];
        await TokenStorage.saveSession(
          accessToken: data['access_token'],
          refreshToken: data['refresh_token'],
          role: data['account_role'], // 'remote'
          userId: data['user_id'],
          userEmail: widget.target,
        );

        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
          widget.onVerifiedSuccess(data['account_role']);
        }
      } else {
        setState(() => _errorMsg = res['message'] ?? 'Mã xác thực không đúng');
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
    _otpCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Xác thực tài khoản', style: TextStyle(fontSize: 16))),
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
                    title: 'Nhập mã xác thực',
                    subtitle: 'Mã 6 số đã được gửi tới ${widget.maskedTarget}',
                  ),
                  const SizedBox(height: 20),

                  if (_currentDemoHint != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: HustColors.readyGreen.withValues(alpha: 0.12),
                        border: Border.all(color: HustColors.readyGreen),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Mã test (Demo): $_currentDemoHint',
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
                    decoration: InputDecoration(
                      hintText: '••••••',
                      counterText: '',
                      errorText: _errorMsg,
                    ),
                  ),
                  const SizedBox(height: 20),

                  ElevatedButton(
                    onPressed: _isLoading ? null : _handleVerify,
                    child: _isLoading
                        ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                        : const Text('XÁC NHẬN'),
                  ),
                  const SizedBox(height: 16),

                  TextButton(
                    onPressed: _secondsLeft > 0 ? null : _handleResend,
                    child: Text(
                      _secondsLeft > 0 ? 'Gửi lại mã sau ${_secondsLeft}s' : 'Gửi lại mã xác thực',
                      style: TextStyle(
                        color: _secondsLeft > 0 ? HustColors.textSecondary : HustColors.hustRed,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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