import 'package:flutter/material.dart';
import 'core/network/api_client.dart';
import 'core/storage/token_storage.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/controller/screens/controller_dashboard_screen.dart';
import 'features/remote/screens/remote_home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MultiCamApp());
}

class MultiCamApp extends StatefulWidget {
  const MultiCamApp({super.key});

  @override
  State<MultiCamApp> createState() => _MultiCamAppState();
}

class _MultiCamAppState extends State<MultiCamApp> {
  bool _isChecking = true;
  String? _role; // null = chưa đăng nhập, 'controller', hoặc 'remote'

  @override
  void initState() {
    super.initState();
    ApiClient.init(onExpired: _handleSignOut);
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    final token = await TokenStorage.getAccessToken();
    final role = await TokenStorage.getRole();
    if (mounted) {
      setState(() {
        _role = (token != null && token.isNotEmpty) ? role : null;
        _isChecking = false;
      });
    }
  }

  void _handleLoginSuccess(String role) {
    setState(() => _role = role);
  }

  void _handleSignOut() {
    setState(() => _role = null);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HUST Multi-Cam Recorder',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.hustStudioTheme,
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (_isChecking) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: HustColors.hustRed)),
      );
    }
    if (_role == 'controller') {
      return ControllerDashboardScreen(onSignedOut: _handleSignOut);
    }
    if (_role == 'remote') {
      return RemoteHomeScreen(onSignedOut: _handleSignOut);
    }
    return LoginScreen(onLoginSuccess: _handleLoginSuccess);
  }
}