import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';

class AuthService {
  static Future<Map<String, dynamic>> signup({
    required String fullName,
    required String username,
    required String phone,
    String email = '',
    String dateOfBirth = '',
    required String password,
  }) async {
    final res = await ApiClient.dio.post(ApiConstants.signup, data: {
      'full_name': fullName.trim(),
      'username': username.trim().toLowerCase(),
      'phone': phone.trim(),
      if (email.trim().isNotEmpty) 'email': email.trim(),
      if (dateOfBirth.trim().isNotEmpty) 'date_of_birth': dateOfBirth.trim(),
      'password': password,
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> getVerifyCode({
    required String target,
    required String purpose, // 'signup' | 'forgot_password'
  }) async {
    final isEmail = target.contains('@');
    final res = await ApiClient.dio.post(ApiConstants.verifyCode, data: {
      if (isEmail) 'email': target.trim() else 'phone': target.trim(),
      'purpose': purpose,
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> checkVerifyCode({
    required String target,
    required String codeVerify,
  }) async {
    final isEmail = target.contains('@');
    final res = await ApiClient.dio.post(ApiConstants.checkVerifyCode, data: {
      if (isEmail) 'email': target.trim() else 'phone': target.trim(),
      'code_verify': codeVerify.trim(),
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> login({
    required String target,
    required String password,
  }) async {
    final isEmail = target.contains('@');
    final deviceId = await TokenStorage.getOrCreateDeviceId();
    final deviceType = TokenStorage.getDeviceType();
    final deviceName = TokenStorage.getDefaultDeviceName();

    final res = await ApiClient.dio.post(ApiConstants.login, data: {
      if (isEmail) 'email': target.trim() else 'phone': target.trim(),
      'password': password,
      'device_id': deviceId,
      'device_type': deviceType,
      'device_name': deviceName,
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> forgotPassword({
    required String target,
    required String codeVerify,
    required String newPassword,
  }) async {
    final isEmail = target.contains('@');
    final res = await ApiClient.dio.post(ApiConstants.forgotPassword, data: {
      if (isEmail) 'email': target.trim() else 'phone': target.trim(),
      'code_verify': codeVerify.trim(),
      'new_password': newPassword,
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> changePassword({
    required String oldPassword,
    required String newPassword,
    required String codeVerify,
  }) async {
    final res = await ApiClient.dio.put(ApiConstants.changePassword, data: {
      'old_password': oldPassword,
      'new_password': newPassword,
      'code_verify': codeVerify.trim(),
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> logout() async {
    final deviceId = await TokenStorage.getOrCreateDeviceId();
    final res = await ApiClient.dio.post(ApiConstants.logout, data: {
      'device_id': deviceId,
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> getProfile() async {
    final deviceId = await TokenStorage.getOrCreateDeviceId();
    final res = await ApiClient.dio.get(
      ApiConstants.deleteAccount,
      queryParameters: {'device_id': deviceId},
    );
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> updateProfile({
    String? fullName,
    String? username,
    String? phone,
    String? email,
    String? deviceName,
  }) async {
    final deviceId = deviceName != null ? await TokenStorage.getOrCreateDeviceId() : null;
    final res = await ApiClient.dio.put(ApiConstants.deleteAccount, data: {
      if (fullName != null) 'full_name': fullName.trim(),
      if (username != null) 'username': username.trim().toLowerCase(),
      if (phone != null) 'phone': phone.trim(),
      if (email != null) 'email': email.trim(),
      if (deviceName != null) 'device_id': deviceId,
      if (deviceName != null) 'device_name': deviceName.trim(),
    });
    return Map<String, dynamic>.from(res.data);
  }

  static Future<Map<String, dynamic>> deleteAccount({required String password}) async {
    final res = await ApiClient.dio.delete(
      ApiConstants.deleteAccount,
      data: {'password': password, 'confirm': true},
    );
    return Map<String, dynamic>.from(res.data);
  }
}