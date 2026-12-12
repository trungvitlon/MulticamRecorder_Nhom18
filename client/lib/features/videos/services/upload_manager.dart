import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'file_helper.dart';
import 'video_service.dart';

class UploadManager {
  static const int maxFileSize = 1073741824; // 1 GB

  static Future<bool> uploadRecordedVideo({
    required String filePath,
    required String fileName,
    required Map<String, dynamic> metadata,
    required void Function(String state, int percent, String? message) onProgress,
  }) async {
    try {
      // 1. Kiểm tra file tồn tại, đuôi .mp4 và không vượt 1 GB
      if (!fileName.toLowerCase().endsWith('.mp4')) {
        onProgress('failed', 0, 'Chỉ hỗ trợ upload file .mp4');
        return false;
      }

      final markerPath = '$filePath.uploaded';
      if (await checkFileExists(markerPath)) {
        onProgress('uploaded', 100, 'Clip đã được upload trước đó');
        return true;
      }

      final fileSize = await getFileSize(filePath);
      if (fileSize <= 0) {
        onProgress('failed', 0, 'Không tìm thấy file video cục bộ');
        return false;
      }
      if (fileSize > maxFileSize) {
        onProgress('failed', 0, 'File vượt quá giới hạn tối đa 1 GB');
        return false;
      }

      onProgress('uploading', 0, 'Đang tính mã băm SHA-256...');
      final bytes = await readFileBytes(filePath);
      final sha256Hash = sha256.convert(bytes).toString();

      // 2. Gọi init_upload
      final initRes = await VideoService.initUpload(
        fileName: fileName,
        fileSize: fileSize,
        checksumSha256: sha256Hash,
        metadata: metadata,
      );

      if (initRes['code'] != '1000') {
        onProgress('failed', 0, initRes['message'] ?? 'Không thể khởi tạo upload');
        return false;
      }

      final initData = initRes['data'];
      if (initData['already_uploaded'] == 1) {
        await writeEmptyFile(markerPath);
        onProgress('uploaded', 100, 'File đã tồn tại trên server');
        return true;
      }

      final String uploadId = initData['upload_id'];
      final int chunkSize = initData['chunk_size'] ?? 5242880;
      final int totalChunks = initData['total_chunks'] ?? 1;

      // 3. Lấy danh sách mảnh còn thiếu (hỗ trợ resume)
      List<int> chunksToUpload = List.generate(totalChunks, (i) => i);
      final statusRes = await VideoService.getUploadStatus(uploadId);
      if (statusRes['code'] == '1000' && statusRes['data']['missing_chunks'] != null) {
        chunksToUpload = List<int>.from(statusRes['data']['missing_chunks']);
      }

      // 4. Gửi từng mảnh (retry tối đa 3 lần nếu lỗi)
      int uploadedCount = totalChunks - chunksToUpload.length;
      for (final index in chunksToUpload) {
        final start = index * chunkSize;
        final end = min(start + chunkSize, bytes.length);
        final chunkBytes = Uint8List.sublistView(bytes, start, end);
        final chunkHash = sha256.convert(chunkBytes).toString();

        bool chunkSuccess = false;
        for (int attempt = 1; attempt <= 3; attempt++) {
          try {
            final chunkRes = await VideoService.uploadChunk(
              uploadId: uploadId,
              index: index,
              chunkBytes: chunkBytes,
              chunkChecksum: chunkHash,
            );
            if (chunkRes['code'] == '1000') {
              chunkSuccess = true;
              break;
            }
          } catch (_) {}
          if (attempt < 3) await Future.delayed(const Duration(seconds: 1));
        }

        if (!chunkSuccess) {
          onProgress('failed', ((uploadedCount / totalChunks) * 100).round(), 'Lỗi gửi mảnh $index sau 3 lần thử');
          return false;
        }

        uploadedCount++;
        final percent = ((uploadedCount / totalChunks) * 100).round();
        onProgress('uploading', percent, 'Đang upload ($percent%)...');
      }

      // 5. Gọi complete_upload & ghi file rỗng .uploaded cạnh clip
      final compRes = await VideoService.completeUpload(uploadId);
      if (compRes['code'] == '1000') {
        await writeEmptyFile(markerPath);
        onProgress('uploaded', 100, 'Upload hoàn tất!');
        return true;
      } else {
        onProgress('failed', 99, compRes['message'] ?? 'Lỗi ghép file trên server');
        return false;
      }
    } catch (e) {
      onProgress('failed', 0, 'Lỗi upload: $e');
      return false;
    }
  }
}