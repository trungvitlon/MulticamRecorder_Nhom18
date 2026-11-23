import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../constants/api_constants.dart';
import '../storage/token_storage.dart';

class ApiClient {
  static final Dio dio = Dio(
    BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {'Content-Type': 'application/json'},
      // Cho phép nhận cả status 4xx để tự đọc mã "code" trong JSON body
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  static VoidCallback? onSessionExpired;
  static bool _isInitialized = false;

  static void init({VoidCallback? onExpired}) {
    onSessionExpired = onExpired;
    if (_isInitialized) return;
    _isInitialized = true;

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await TokenStorage.getAccessToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onResponse: (response, handler) async {
          final data = response.data;
          final isTokenExpired = data is Map && data['code'] == '1004';
          final alreadyRetried = response.requestOptions.extra['retried'] == true;
          final isRefreshCall = response.requestOptions.path == ApiConstants.refresh;

          // Khi gặp lỗi 1004: chỉ thử refresh ĐÚNG 1 LẦN
          if (isTokenExpired && !alreadyRetried && !isRefreshCall) {
            final refreshed = await _tryRefreshToken();
            if (refreshed) {
              final newToken = await TokenStorage.getAccessToken();
              final retryOptions = response.requestOptions;
              retryOptions.extra['retried'] = true;
              retryOptions.headers['Authorization'] = 'Bearer $newToken';

              final retryResponse = await dio.fetch(retryOptions);
              return handler.resolve(retryResponse);
            } else {
              // Refresh thất bại -> xóa phiên & đẩy về Login
              await TokenStorage.clearSession();
              onSessionExpired?.call();
            }
          }
          return handler.next(response);
        },
      ),
    );
  }

  static Future<bool> _tryRefreshToken() async {
    try {
      final refreshToken = await TokenStorage.getRefreshToken();
      if (refreshToken == null) return false;

      final res = await Dio(BaseOptions(baseUrl: ApiConstants.baseUrl)).post(
        ApiConstants.refresh,
        data: {'refresh_token': refreshToken},
      );

      if (res.data is Map && res.data['code'] == '1000') {
        final newAccess = res.data['data']['access_token'];
        final newRefresh = res.data['data']['refresh_token'];
        final role = await TokenStorage.getRole() ?? 'remote';
        final userId = await TokenStorage.getUserId() ?? '';

        await TokenStorage.saveSession(
          accessToken: newAccess,
          refreshToken: newRefresh,
          role: role,
          userId: userId,
        );
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}