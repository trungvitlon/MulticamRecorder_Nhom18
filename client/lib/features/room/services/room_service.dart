import 'package:uuid/uuid.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';

class RoomService {
  static const _uuid = Uuid();

  // Lấy lịch sử các phòng quay của Controller
  static Future<Map<String, dynamic>> getRoomsHistory() async {
    final res = await ApiClient.dio.get(ApiConstants.rooms);
    return Map<String, dynamic>.from(res.data);
  }

  // 10. Tạo phòng (Controller)
  static Future<Map<String, dynamic>> createRoom({
    String? roomName,
    String maxMembers = '8',
  }) async {
    final res = await ApiClient.dio.post(ApiConstants.rooms, data: {
      if (roomName != null && roomName.isNotEmpty) 'room_name': roomName,
      'max_members': maxMembers,
    });
    return Map<String, dynamic>.from(res.data);
  }

  // 11. Tham gia phòng (Remote)
  static Future<Map<String, dynamic>> joinRoom({
    required String inviteCode,
    required String cameraName,
    required bool grantControl,
  }) async {
    final deviceId = await TokenStorage.getOrCreateDeviceId();
    final res = await ApiClient.dio.post(ApiConstants.joinRoom, data: {
      'invite_code': inviteCode.trim().toUpperCase(),
      'device_id': deviceId,
      'camera_name': cameraName.trim(),
      'grant_control': grantControl,
    });
    return Map<String, dynamic>.from(res.data);
  }

  // 12. Lấy danh sách thành viên ban đầu (Controller gọi 1 lần)
  static Future<Map<String, dynamic>> getRoomMembers({
    required String roomId,
    int index = 0,
    int count = 20,
  }) async {
    final res = await ApiClient.dio.get(
      ApiConstants.roomMembers(roomId),
      queryParameters: {'index': index, 'count': count},
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 13. Loại thành viên khỏi phòng (Controller)
  static Future<Map<String, dynamic>> kickMember({
    required String roomId,
    required String memberId,
    String reason = 'Bị chủ phòng mời ra khỏi phòng',
  }) async {
    final res = await ApiClient.dio.delete(
      ApiConstants.kickMember(roomId, memberId),
      data: {'reason': reason},
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 14. Tự rời phòng (Remote)
  static Future<Map<String, dynamic>> leaveRoom({required String roomId}) async {
    final deviceId = await TokenStorage.getOrCreateDeviceId();
    final res = await ApiClient.dio.post(
      ApiConstants.leaveRoom(roomId),
      data: {'device_id': deviceId},
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 15. Đóng phòng (Controller)
  static Future<Map<String, dynamic>> closeRoom({required String roomId}) async {
    final res = await ApiClient.dio.delete(ApiConstants.closeRoom(roomId));
    return Map<String, dynamic>.from(res.data);
  }

  // 16. Đồng bộ định kỳ của Remote
  static Future<Map<String, dynamic>> syncDevice({
    required int batteryLevel,
    required int storageFree,
    required String recordingState,
    int elapsedMs = 0,
    String? localVideoUid,
    String uploadState = 'none',
    int uploadPercent = 0,
    String? errorCode,
    String? lastCommandId,
  }) async {
    final deviceId = await TokenStorage.getOrCreateDeviceId();
    final res = await ApiClient.dio.post(
      ApiConstants.syncDevice(deviceId),
      data: {
        'battery_level': batteryLevel,
        'storage_free': storageFree,
        'recording_state': recordingState,
        'elapsed_ms': elapsedMs,
        if (localVideoUid != null) 'local_video_uid': localVideoUid,
        'upload_state': uploadState,
        'upload_percent': uploadPercent,
        if (errorCode != null) 'error_code': errorCode,
        if (lastCommandId != null) 'last_command_id': lastCommandId,
      },
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 17. Đồng bộ định kỳ của Controller
  static Future<Map<String, dynamic>> syncRoom({
    required String roomId,
    String? since,
  }) async {
    final res = await ApiClient.dio.get(
      ApiConstants.syncRoom(roomId),
      queryParameters: {
        if (since != null && since.isNotEmpty) 'since': since,
      },
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 18. Bắt đầu quay đồng bộ (Controller)
  static Future<Map<String, dynamic>> startRecording({
    required String roomId,
    dynamic target = 'all',
    String resolution = '1920x1080',
    String fps = '30',
    String maxDuration = '3600',
    String? clientCommandId,
  }) async {
    final res = await ApiClient.dio.post(
      ApiConstants.startRecording(roomId),
      data: {
        'target': target,
        'config': {
          'resolution': resolution,
          'fps': fps,
          'max_duration': maxDuration,
        },
        'client_command_id': clientCommandId ?? _uuid.v4(),
      },
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 19. Dừng quay đồng bộ (Controller)
  static Future<Map<String, dynamic>> stopRecording({
    required String roomId,
    dynamic target = 'all',
    String? clientCommandId,
  }) async {
    final res = await ApiClient.dio.post(
      ApiConstants.stopRecording(roomId),
      data: {
        'target': target,
        'client_command_id': clientCommandId ?? _uuid.v4(),
      },
    );
    return Map<String, dynamic>.from(res.data);
  }
}