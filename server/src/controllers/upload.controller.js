const fs = require('fs');
const path = require('path');
const roomStateStore = require('../utils/roomStateStore');
const { getLocalIpAddress } = require('../utils/network');
const crypto = require('crypto');
const prisma = require('../config/prisma');
const CODE = require('../constants/responseCodes');
const { sendCode } = require('../utils/response');
const uploadStore = require('../utils/uploadStore');

const MAX_FILE_SIZE = 1073741824; // 1 GB (bytes)
const CHUNK_SIZE = 5242880;       // 5 MB mỗi mảnh (bytes)

// 20. init_upload — POST /videos/uploads (Remote tự động gọi sau khi ghi xong file)
exports.initUpload = async (req, res) => {
    try {
        const { file_name, file_size, mime_type, checksum_sha256, metadata } = req.body || {};

        // 1. Kiểm tra tham số bắt buộc
        if (
            !file_name ||
            file_size === undefined ||
            !mime_type ||
            !checksum_sha256 ||
            !metadata ||
            !metadata.local_video_uid ||
            !metadata.device_id ||
            !metadata.camera_name ||
            !metadata.session_id ||
            !metadata.recorded_at ||
            metadata.duration_ms === undefined ||
            !metadata.resolution ||
            !metadata.fps
        ) {
            return sendCode(res, CODE.PARAM_NOT_ENOUGH);
        }

        // 2. Kiểm tra kiểu dữ liệu
        const fileSizeNum = Number(file_size);
        if (
            typeof file_name !== 'string' ||
            typeof mime_type !== 'string' ||
            typeof checksum_sha256 !== 'string' ||
            typeof metadata !== 'object' ||
            Number.isNaN(fileSizeNum) ||
            fileSizeNum <= 0
        ) {
            return sendCode(res, CODE.PARAM_TYPE_INVALID);
        }

        // 3. Kiểm tra định dạng video/mp4 & đuôi .mp4
        if (mime_type.toLowerCase() !== 'video/mp4' || !file_name.toLowerCase().endsWith('.mp4')) {
            return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'mime_type' }, 'Chỉ hỗ trợ định dạng video/mp4');
        }

        // 4. Chặn ngay nếu file vượt quá 1 GB
        if (fileSizeNum > MAX_FILE_SIZE) {
            return sendCode(res, CODE.FILE_TOO_LARGE);
        }

        // 5. Kiểm tra chống upload trùng lặp theo local_video_uid hoặc SHA-256
        const existingVideo = await prisma.video.findFirst({
            where: {
                uploaderId: req.user.id,
                fileName: { contains: String(metadata.local_video_uid) },
                fileSize: BigInt(fileSizeNum)
            }
        });

        if (existingVideo) {
            return sendCode(res, CODE.OK, {
                upload_id: null,
                chunk_size: CHUNK_SIZE,
                total_chunks: 0,
                expires_at: null,
                already_uploaded: 1,
                video_id: existingVideo.id
            });
        }

        // 6. Nếu file này đang upload dở -> trả lại phiên cũ để resume (không tạo phiên mới)
        const resumingSession = uploadStore.findSessionBySha256(req.user.id, checksum_sha256);
        if (resumingSession) {
            return sendCode(res, CODE.OK, {
                upload_id: resumingSession.upload_id,
                chunk_size: resumingSession.chunk_size,
                total_chunks: resumingSession.total_chunks,
                expires_at: resumingSession.expires_at,
                already_uploaded: 0,
                video_id: null
            });
        }

        // 7. Tạo phiên upload mới
        const totalChunks = Math.ceil(fileSizeNum / CHUNK_SIZE);
        const uploadId = `up_${crypto.randomUUID().slice(0, 8)}`;
        const expiresAt = new Date(Date.now() + 2 * 60 * 60 * 1000).toISOString(); // Hạn 2 giờ

        uploadStore.createSession({
            upload_id: uploadId,
            uploader_id: req.user.id,
            room_id: metadata.room_id || null,
            session_id: metadata.session_id,
            local_video_uid: metadata.local_video_uid,
            device_id: metadata.device_id,
            camera_name: metadata.camera_name,
            file_name: file_name.trim(),
            file_size: fileSizeNum,
            sha256: checksum_sha256.trim(),
            chunk_size: CHUNK_SIZE,
            total_chunks: totalChunks,
            duration_sec: Math.round(Number(metadata.duration_ms) / 1000),
            expires_at: expiresAt,
            metadata
        });

        return sendCode(res, CODE.OK, {
            upload_id: uploadId,
            chunk_size: CHUNK_SIZE,
            total_chunks: totalChunks,
            expires_at: expiresAt,
            already_uploaded: 0,
            video_id: null
        });
    } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 21. upload_chunk — PUT /videos/uploads/:upload_id/chunks/:index
exports.uploadChunk = async (req, res) => {
  try {
    const { upload_id, index } = req.params;
    const chunkChecksum = req.headers['chunk_checksum'] || req.headers['chunk-checksum'];

    if (!upload_id || index === undefined) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    const session = uploadStore.getSession(upload_id);
    if (!session || session.status !== 'uploading') {
      return sendCode(res, CODE.UPLOAD_NOT_FOUND);
    }

    if (session.uploader_id !== req.user.id) {
      return sendCode(res, CODE.FORBIDDEN, null, 'Bạn không có quyền upload vào phiên này');
    }

    const chunkIndex = Number(index);
    if (!Number.isInteger(chunkIndex) || chunkIndex < 0 || chunkIndex >= session.total_chunks) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'index' }, `index phải nằm trong khoảng 0 đến ${session.total_chunks - 1}`);
    }

    // Lấy buffer nhị phân từ multer (multipart/form-data field "chunk") hoặc raw body
    const chunkBuffer = req.file ? req.file.buffer : (Buffer.isBuffer(req.body) ? req.body : null);
    if (!chunkBuffer || chunkBuffer.length === 0) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH, { field: 'chunk' }, 'Thiếu dữ liệu nhị phân của chunk');
    }

    // Kiểm tra checksum SHA-256 của riêng mảnh này (nếu client gửi kèm header)
    if (chunkChecksum) {
      const actualHash = crypto.createHash('sha256').update(chunkBuffer).digest('hex');
      if (actualHash.toLowerCase() !== String(chunkChecksum).trim().toLowerCase()) {
        return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'chunk_checksum' }, 'Checksum mảnh không khớp, cần gửi lại mảnh này');
      }
    }

    // Lưu mảnh xuống thư mục tạm uploads/tmp/<upload_id>/chunk_<index>
    const chunkPath = path.join(session.tmp_dir, `chunk_${chunkIndex}`);
    fs.writeFileSync(chunkPath, chunkBuffer);

    uploadStore.markChunkReceived(upload_id, chunkIndex);
    const percent = uploadStore.getUploadPercent(upload_id);

    // Cập nhật upload_percent lên roomStateStore để Controller thấy qua sync_room
    if (session.device_id) {
      roomStateStore.updateDeviceTelemetry(session.device_id, {
        user_id: req.user.id,
        upload_state: 'uploading',
        upload_percent: percent
      });
    }
    if (session.room_id) {
      roomStateStore.bumpRoomRevision(session.room_id);
    }

    const missing = uploadStore.getMissingChunks(upload_id);
    const nextExpected = missing.length > 0 ? missing[0] : session.total_chunks;

    return sendCode(res, CODE.OK, {
      chunk_index: chunkIndex,
      received: chunkBuffer.length,
      next_expected_index: nextExpected
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 22. get_upload_status — GET /videos/uploads/:upload_id (Kiểm tra mảnh đã nhận/còn thiếu)
exports.getUploadStatus = async (req, res) => {
  try {
    const { upload_id } = req.params;
    if (!upload_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    const session = uploadStore.getSession(upload_id);
    if (!session) {
      return sendCode(res, CODE.UPLOAD_NOT_FOUND);
    }

    if (session.uploader_id !== req.user.id) {
      return sendCode(res, CODE.FORBIDDEN, null, 'Bạn không có quyền xem phiên upload này');
    }

    // Nếu phiên chưa hoàn tất và đã quá hạn expires_at -> báo hết hạn để client gọi lại init_upload
    if (session.status !== 'completed' && new Date() > new Date(session.expires_at)) {
      return sendCode(res, CODE.UPLOAD_NOT_FOUND, null, 'Phiên upload đã hết hạn, vui lòng gọi lại init_upload');
    }

    const receivedChunks = Array.from(session.received_chunks).sort((a, b) => a - b);
    const missingChunks = uploadStore.getMissingChunks(upload_id);

    return sendCode(res, CODE.OK, {
      upload_id: session.upload_id,
      status: session.status === 'uploading' ? 'in_progress' : session.status,
      received_chunks: receivedChunks,
      missing_chunks: missingChunks,
      expires_at: session.expires_at
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 23. complete_upload — POST /videos/uploads/:upload_id/complete
exports.completeUpload = async (req, res) => {
  try {
    const { upload_id } = req.params;
    if (!upload_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    const session = uploadStore.getSession(upload_id);
    if (!session) {
      return sendCode(res, CODE.UPLOAD_NOT_FOUND);
    }

    if (session.uploader_id !== req.user.id) {
      return sendCode(res, CODE.FORBIDDEN, null, 'Bạn không có quyền hoàn tất phiên upload này');
    }

    // 1. Kiểm tra xem còn thiếu mảnh nào không
    const missingChunks = uploadStore.getMissingChunks(upload_id);
    if (missingChunks.length > 0) {
      return sendCode(
        res,
        CODE.PARAM_VALUE_INVALID,
        { missing_chunks: missingChunks },
        `Vẫn còn thiếu ${missingChunks.length} mảnh chưa upload`
      );
    }

    // 2. Ghép lần lượt chunk_0 -> chunk_{N-1} thành file .mp4 hoàn chỉnh
    const videoId = `vd_${crypto.randomUUID().slice(0, 8)}`;
    const safeFileName = `${videoId}__${path.basename(session.file_name)}`;
    const finalVideoPath = path.join(uploadStore.PATHS.VIDEO_DIR, safeFileName);

    const hash = crypto.createHash('sha256');
    let totalMergedBytes = 0;

    // Tạo file trống rồi nối từng chunk vào để không tốn RAM khi ghép file lớn (tới 1GB)
    fs.writeFileSync(finalVideoPath, Buffer.alloc(0));
    for (let i = 0; i < session.total_chunks; i++) {
      const chunkPath = path.join(session.tmp_dir, `chunk_${i}`);
      if (!fs.existsSync(chunkPath)) {
        fs.unlinkSync(finalVideoPath);
        return sendCode(res, CODE.PARAM_VALUE_INVALID, { missing_chunks: [i] }, `Thiếu file vật lý của mảnh ${i}`);
      }
      const chunkBuf = fs.readFileSync(chunkPath);
      fs.appendFileSync(finalVideoPath, chunkBuf);
      hash.update(chunkBuf);
      totalMergedBytes += chunkBuf.length;
    }

    // 3. Đối chiếu mã băm SHA-256 toàn file
    const mergedSha256 = hash.digest('hex').toLowerCase();
    if (mergedSha256 !== session.sha256.toLowerCase()) {
      fs.unlinkSync(finalVideoPath);
      return sendCode(
        res,
        CODE.PARAM_VALUE_INVALID,
        { expected_sha256: session.sha256, actual_sha256: mergedSha256 },
        'Sai mã băm SHA-256 toàn file, vui lòng kiểm tra và gửi lại mảnh hỏng'
      );
    }

    // 4. Lưu Thumbnail .jpg (nếu client gửi kèm field "thumbnail")
    const thumbFileName = `${videoId}.jpg`;
    const thumbPath = path.join(uploadStore.PATHS.THUMB_DIR, thumbFileName);
    if (req.file && req.file.buffer) {
      fs.writeFileSync(thumbPath, req.file.buffer);
    }

    // 5. Kiểm tra room_id hợp lệ (tránh lỗi khóa ngoại nếu không truyền room_id)
    let validRoomId = null;
    if (session.room_id) {
      const roomExists = await prisma.room.findUnique({ where: { id: session.room_id } });
      if (roomExists) validRoomId = roomExists.id;
    }

    // 6. Lưu bản ghi Video chính thức vào SQLite
    const savedVideo = await prisma.video.create({
      data: {
        id: videoId,
        roomId: validRoomId,
        uploaderId: req.user.id,
        fileName: safeFileName,
        filePath: finalVideoPath,
        fileSize: BigInt(totalMergedBytes),
        durationSec: session.duration_sec || 0
      }
    });

    // 7. Dọn sạch thư mục tạm uploads/tmp/<upload_id> & cập nhật trạng thái
    fs.rmSync(session.tmp_dir, { recursive: true, force: true });
    uploadStore.markCompleted(upload_id);

    if (session.device_id) {
      roomStateStore.updateDeviceTelemetry(session.device_id, {
        user_id: req.user.id,
        local_video_uid: session.local_video_uid,
        upload_state: 'uploaded',
        upload_percent: 100
      });
    }
    if (validRoomId) {
      roomStateStore.bumpRoomRevision(validRoomId);
    }

    const hostUrl = `http://${getLocalIpAddress()}:${process.env.PORT || 5000}`;

    return sendCode(res, CODE.OK, {
      video_id: savedVideo.id,
      local_video_uid: session.local_video_uid,
      url: `${hostUrl}/videos/${savedVideo.id}/stream`,
      thumbnail_url: `${hostUrl}/videos/${savedVideo.id}/thumbnail`,
      duration_ms: (savedVideo.durationSec || 0) * 1000,
      size: Number(savedVideo.fileSize),
      created_at: savedVideo.uploadedAt.toISOString()
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};