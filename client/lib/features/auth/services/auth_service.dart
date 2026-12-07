import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';

class AuthService {
  static Future<Map<String, dynamic>> signup({
    required String firstName,
    required String lastName,
    required String email,
    required String phone,
    required String password,
  }) async {
    final res = await ApiClient.dio.post(ApiConstants.signup, data: {
      'first_name': firstName.trim(),
      'last_name': lastName.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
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
      'device_id': await TokenStorage.getOrCreateDeviceId(),
      'device_type': TokenStorage.getDeviceType(),
      'device_name': TokenStorage.getDefaultDeviceName(),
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

  static Future<Map<String, dynamic>> deleteAccount() async {
    final res = await ApiClient.dio.delete(ApiConstants.deleteAccount);
    return Map<String, dynamic>.from(res.data);
  }
}