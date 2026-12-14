import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';

class VideoService {
  // 20. init_upload
  static Future<Map<String, dynamic>> initUpload({
    required String fileName,
    required int fileSize,
    required String checksumSha256,
    required Map<String, dynamic> metadata,
  }) async {
    final res = await ApiClient.dio.post(ApiConstants.initUpload, data: {
      'file_name': fileName,
      'file_size': fileSize,
      'mime_type': 'video/mp4',
      'checksum_sha256': checksumSha256,
      'metadata': metadata,
    });
    return Map<String, dynamic>.from(res.data);
  }

  // 21. upload_chunk
  static Future<Map<String, dynamic>> uploadChunk({
    required String uploadId,
    required int index,
    required Uint8List chunkBytes,
    required String chunkChecksum,
  }) async {
    final formData = FormData.fromMap({
      'chunk': MultipartFile.fromBytes(chunkBytes, filename: 'chunk_$index'),
    });

    final res = await ApiClient.dio.put(
      ApiConstants.uploadChunk(uploadId, index),
      data: formData,
      options: Options(headers: {'chunk_checksum': chunkChecksum}),
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 22. get_upload_status
  static Future<Map<String, dynamic>> getUploadStatus(String uploadId) async {
    final res = await ApiClient.dio.get(ApiConstants.uploadStatus(uploadId));
    return Map<String, dynamic>.from(res.data);
  }

  // 23. complete_upload
  static Future<Map<String, dynamic>> completeUpload(String uploadId) async {
    final res = await ApiClient.dio.post(ApiConstants.completeUpload(uploadId));
    return Map<String, dynamic>.from(res.data);
  }

  // 24. get_list_videos
  static Future<Map<String, dynamic>> getListVideos({
    int index = 0,
    int count = 20,
    String? sessionId,
    String? roomId,
    String sort = 'created_at_desc',
  }) async {
    final res = await ApiClient.dio.get(
      ApiConstants.videos,
      queryParameters: {
        'index': index,
        'count': count,
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
        if (roomId != null && roomId.isNotEmpty) 'room_id': roomId,
        'sort': sort,
      },
    );
    return Map<String, dynamic>.from(res.data);
  }

  // 25. get_video
  static Future<Map<String, dynamic>> getVideoDetail(String videoId) async {
    final res = await ApiClient.dio.get(ApiConstants.videoDetail(videoId));
    return Map<String, dynamic>.from(res.data);
  }

  // 26. get_download_url (Chỉ Controller)
  static Future<Map<String, dynamic>> getDownloadUrl(String videoId) async {
    final res = await ApiClient.dio.get(ApiConstants.videoDownload(videoId));
    return Map<String, dynamic>.from(res.data);
  }

  // 27. delete_video (Chỉ Controller)
  static Future<Map<String, dynamic>> deleteVideo(String videoId) async {
    final res = await ApiClient.dio.delete(ApiConstants.videoDetail(videoId));
    return Map<String, dynamic>.from(res.data);
  }

  // 28. delete_videos_bulk (Chỉ Controller)
  static Future<Map<String, dynamic>> deleteVideosBulk(List<String> videoIds) async {
    final res = await ApiClient.dio.post(
      ApiConstants.videosBulkDelete,
      data: {'video_ids': videoIds},
    );
    return Map<String, dynamic>.from(res.data);
  }
}