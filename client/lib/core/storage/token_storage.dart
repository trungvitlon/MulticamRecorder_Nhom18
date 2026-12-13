import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class TokenStorage {
  static const _storage = FlutterSecureStorage();

  static const _kAccessToken = 'access_token';
  static const _kRefreshToken = 'refresh_token';
  static const _kRole = 'account_role';
  static const _kUserId = 'user_id';
  static const _kUserName = 'user_name';
  static const _kUserEmail = 'user_email';
  static const _kUsername = 'user_username';
  static const _kUserPhone = 'user_phone';
  static const _kCustomDeviceName = 'custom_device_name';
  static const _kResolution = 'video_resolution';
  static const _kDeviceId = 'device_id';

  // Lấy hoặc tự sinh device_id cố định cho máy ở lần mở đầu tiên
  static Future<String> getOrCreateDeviceId() async {
    String? id = await _storage.read(key: _kDeviceId);
    if (id == null || id.isEmpty) {
      id = 'dv_${const Uuid().v4().substring(0, 8)}';
      await _storage.write(key: _kDeviceId, value: id);
    }
    return id;
  }

  // 1 = Android, 2 = iOS, 4 = Web/Desktop
  static int getDeviceType() {
    if (kIsWeb) return 4;
    if (defaultTargetPlatform == TargetPlatform.android) return 1;
    if (defaultTargetPlatform == TargetPlatform.iOS) return 2;
    return 4;
  }

  static String getDefaultDeviceName() {
    if (kIsWeb) return 'Web Browser';
    if (defaultTargetPlatform == TargetPlatform.android) return 'Android Camera';
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'iPhone Camera';
    return 'Desktop Client';
  }

  static Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    required String role,
    required String userId,
    String? userName,
    String? userEmail,
    String? username,
    String? userPhone,
  }) async {
    await _storage.write(key: _kAccessToken, value: accessToken);
    await _storage.write(key: _kRefreshToken, value: refreshToken);
    await _storage.write(key: _kRole, value: role);
    await _storage.write(key: _kUserId, value: userId);
    if (userName != null) await _storage.write(key: _kUserName, value: userName);
    if (userEmail != null) await _storage.write(key: _kUserEmail, value: userEmail);
    if (username != null) await _storage.write(key: _kUsername, value: username);
    if (userPhone != null) await _storage.write(key: _kUserPhone, value: userPhone);
  }

  static Future<String?> getAccessToken() => _storage.read(key: _kAccessToken);
  static Future<String?> getRefreshToken() => _storage.read(key: _kRefreshToken);
  static Future<String?> getRole() => _storage.read(key: _kRole);
  static Future<String?> getUserId() => _storage.read(key: _kUserId);
  static Future<String?> getUserName() => _storage.read(key: _kUserName);
  static Future<String?> getUserEmail() => _storage.read(key: _kUserEmail);
  static Future<String?> getUsername() => _storage.read(key: _kUsername);
  static Future<String?> getUserPhone() => _storage.read(key: _kUserPhone);
  static Future<String?> getCustomDeviceName() => _storage.read(key: _kCustomDeviceName);
  static Future<String?> getResolution() => _storage.read(key: _kResolution);

  static Future<void> saveUserName(String value) => _storage.write(key: _kUserName, value: value);
  static Future<void> saveUserEmail(String value) => _storage.write(key: _kUserEmail, value: value);
  static Future<void> saveUsername(String value) => _storage.write(key: _kUsername, value: value);
  static Future<void> saveUserPhone(String value) => _storage.write(key: _kUserPhone, value: value);
  static Future<void> saveCustomDeviceName(String value) => _storage.write(key: _kCustomDeviceName, value: value);
  static Future<void> saveResolution(String value) => _storage.write(key: _kResolution, value: value);

  // Xóa phiên đăng nhập (vẫn giữ lại device_id và cài đặt máy)
  static Future<void> clearSession() async {
    await _storage.delete(key: _kAccessToken);
    await _storage.delete(key: _kRefreshToken);
    await _storage.delete(key: _kRole);
    await _storage.delete(key: _kUserId);
    await _storage.delete(key: _kUserName);
    await _storage.delete(key: _kUserEmail);
    await _storage.delete(key: _kUsername);
    await _storage.delete(key: _kUserPhone);
  }
}