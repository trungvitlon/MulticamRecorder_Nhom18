const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const uploadStore = require('../utils/uploadStore');
const prisma = require('../config/prisma');
const CODE = require('../constants/responseCodes');
const { sendCode } = require('../utils/response');
const { getPublicBaseUrl } = require('../utils/network');

const SIGN_SECRET = process.env.JWT_SECRET || 'multicam_secret_key_2026';
const downloadedVideoIds = new Set();

// Tạo chữ ký URL có thời hạn (mặc định 1 giờ = 3600 giây)
function signUrlQuery(videoId, action, ttlSeconds = 3600) {
  const exp = Math.floor(Date.now() / 1000) + ttlSeconds;
  const sig = crypto
    .createHmac('sha256', SIGN_SECRET)
    .update(`${videoId}:${action}:${exp}`)
    .digest('hex')
    .slice(0, 24);
  return `exp=${exp}&sig=${sig}`;
}

function verifySignedQuery(videoId, action, exp, sig) {
  if (!exp || !sig) return false;
  if (Math.floor(Date.now() / 1000) > Number(exp)) return false;
  const expected = crypto
    .createHmac('sha256', SIGN_SECRET)
    .update(`${videoId}:${action}:${exp}`)
    .digest('hex')
    .slice(0, 24);
  return sig === expected;
}

// Hàm phụ trợ: Tách camera_name, session_id, local_video_uid từ chuẩn tên file
function parseVideoMeta(video) {
  // Mẫu tên file: vd_xxxx__20261203T080000Z__Cam_Trai__SHUST26__uid001.mp4
  const cleanName = video.fileName.replace(/\.mp4$/i, '');
  const parts = cleanName.split('__');

  let cameraName = video.uploader?.fullName || 'Camera';
  let sessionId = video.room ? `S${video.room.roomCode}` : 'STANDALONE';
  let localVideoUid = video.id;
  let displayName = cleanName;

  if (parts.length >= 5) {
    // Có tiền tố vd_xxxx ở parts[0]
    const recordedAt = parts[1];
    cameraName = parts[2].replace(/_/g, ' ');
    sessionId = parts[3];
    localVideoUid = parts[4];
    displayName = `${parts[2]}_${recordedAt}`;
  } else if (parts.length === 4) {
    const recordedAt = parts[0];
    cameraName = parts[1].replace(/_/g, ' ');
    sessionId = parts[2];
    localVideoUid = parts[3];
    displayName = `${parts[1]}_${recordedAt}`;
  }

  return { cameraName, sessionId, localVideoUid, displayName };
}

// 24. get_list_videos — GET /videos
exports.getListVideos = async (req, res) => {
  try {
    const indexParam = req.query.index ?? '0';
    const countParam = req.query.count ?? '20';
    const { session_id, device_id, room_id, sort = 'created_at_desc' } = req.query;

    const indexNum = Number(indexParam);
    const countNum = Number(countParam);

    if (
      !Number.isInteger(indexNum) || indexNum < 0 ||
      !Number.isInteger(countNum) || countNum < 1
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID, null, 'index phải >= 0 và count phải >= 1');
    }

    if (!['created_at_desc', 'created_at_asc'].includes(sort)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'sort' }, 'sort phải là created_at_desc hoặc created_at_asc');
    }

    // 1. Phân quyền dữ liệu:
    // - Controller thấy toàn bộ clip thuộc phòng của mình (và clip test độc lập)
    // - Remote CHỈ thấy clip do chính mình upload
    const whereCondition = req.user.role === 'CONTROLLER'
      ? {
          OR: [
            { room: { controllerId: req.user.id } },
            { roomId: null }
          ]
        }
      : { uploaderId: req.user.id };

    // Lọc theo session_id nếu có (tìm theo tên file hoặc mã phòng)
    if (session_id) {
      whereCondition.fileName = { contains: String(session_id).trim() };
    }

    // Lọc theo room_id nếu xem thư viện riêng của 1 phòng trong Dashboard
    if (room_id) {
      whereCondition.roomId = String(room_id).trim();
    }

    // Lọc theo device_id nếu có
    if (device_id) {
      whereCondition.uploader = {
        deviceTokens: {
          some: { id: { endsWith: `_${String(device_id).trim()}` } }
        }
      };
    }

    const orderBy = { uploadedAt: sort === 'created_at_asc' ? 'asc' : 'desc' };

    // 2. Đếm tổng & lấy danh sách phân trang
    const [total, videos] = await Promise.all([
      prisma.video.count({ where: whereCondition }),
      prisma.video.findMany({
        where: whereCondition,
        skip: indexNum,
        take: countNum,
        orderBy,
        include: {
          room: true,
          uploader: {
            include: {
              deviceTokens: {
                where: { isActive: true },
                orderBy: { updatedAt: 'desc' },
                take: 1
              }
            }
          }
        }
      })
    ]);

    const hostUrl = getPublicBaseUrl(req);

    // 3. Format đúng JSON yêu cầu
    const formattedVideos = videos.map((v) => {
      const meta = parseVideoMeta(v);
      const rawDevId = v.uploader?.deviceTokens[0]?.id || '';
      const deviceId = rawDevId.startsWith(`${v.uploaderId}_`)
        ? rawDevId.replace(`${v.uploaderId}_`, '')
        : rawDevId || 'unknown';

      return {
        id: v.id,
        name: meta.displayName,
        thumbnail_url: `${hostUrl}/videos/${v.id}/thumbnail`,
        duration_ms: (v.durationSec || 0) * 1000,
        size: Number(v.fileSize),
        created_at: v.uploadedAt.toISOString(),
        camera_name: meta.cameraName,
        device_id: deviceId,
        session_id: meta.sessionId,
        local_video_uid: meta.localVideoUid,
        downloaded_by_controller: downloadedVideoIds.has(v.id) ? 1 : 0
      };
    });

    return sendCode(res, CODE.OK, {
      total,
      videos: formattedVideos
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 25. get_video — GET /videos/:video_id (Chi tiết video + URL có chữ ký)
exports.getVideo = async (req, res) => {
  try {
    const { video_id } = req.params;
    if (!video_id) return sendCode(res, CODE.PARAM_NOT_ENOUGH);

    const video = await prisma.video.findUnique({
      where: { id: video_id },
      include: {
        room: true,
        uploader: {
          include: {
            deviceTokens: {
              where: { isActive: true },
              orderBy: { updatedAt: 'desc' },
              take: 1
            }
          }
        }
      }
    });

    if (!video || !fs.existsSync(video.filePath)) {
      return sendCode(res, CODE.VIDEO_NOT_FOUND);
    }

    // Remote chỉ được xem video do chính mình upload
    if (req.user.role !== 'CONTROLLER' && video.uploaderId !== req.user.id) {
      return sendCode(res, CODE.FORBIDDEN, null, 'Bạn không có quyền xem video này');
    }

    const meta = parseVideoMeta(video);
    const rawDevId = video.uploader?.deviceTokens[0]?.id || '';
    const deviceId = rawDevId.startsWith(`${video.uploaderId}_`)
      ? rawDevId.replace(`${video.uploaderId}_`, '')
      : rawDevId || 'unknown';

    const hostUrl = getPublicBaseUrl(req);
    const streamQuery = signUrlQuery(video.id, 'stream', 3600);
    const thumbQuery = signUrlQuery(video.id, 'thumbnail', 3600);

    return sendCode(res, CODE.OK, {
      id: video.id,
      name: meta.displayName,
      url: `${hostUrl}/videos/${video.id}/stream?${streamQuery}`,
      thumbnail_url: `${hostUrl}/videos/${video.id}/thumbnail?${thumbQuery}`,
      duration_ms: (video.durationSec || 0) * 1000,
      size: Number(video.fileSize),
      resolution: '1920x1080',
      codec: 'h264/aac',
      created_at: video.uploadedAt.toISOString(),
      camera_name: meta.cameraName,
      device_id: deviceId,
      session_id: meta.sessionId,
      local_video_uid: meta.localVideoUid
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// Phát video trực tiếp trong app (Hỗ trợ tua video với HTTP 206 Partial Content)
exports.streamVideo = async (req, res) => {
  try {
    const { video_id } = req.params;
    const { exp, sig } = req.query;

    if (!verifySignedQuery(video_id, 'stream', exp, sig)) {
      return sendCode(res, CODE.UNAUTHORIZED, null, 'URL phát video không hợp lệ hoặc đã hết hạn');
    }

    const video = await prisma.video.findUnique({ where: { id: video_id } });
    if (!video || !fs.existsSync(video.filePath)) {
      return sendCode(res, CODE.VIDEO_NOT_FOUND);
    }

    const stat = fs.statSync(video.filePath);
    const fileSize = stat.size;
    const range = req.headers.range;

    if (range) {
      const parts = range.replace(/bytes=/, '').split('-');
      const start = parseInt(parts[0], 10);
      const end = parts[1] ? parseInt(parts[1], 10) : fileSize - 1;
      const chunksize = (end - start) + 1;

      res.writeHead(206, {
        'Content-Range': `bytes ${start}-${end}/${fileSize}`,
        'Accept-Ranges': 'bytes',
        'Content-Length': chunksize,
        'Content-Type': 'video/mp4'
      });
      fs.createReadStream(video.filePath, { start, end }).pipe(res);
    } else {
      res.writeHead(200, {
        'Content-Length': fileSize,
        'Content-Type': 'video/mp4'
      });
      fs.createReadStream(video.filePath).pipe(res);
    }
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// Lấy ảnh bìa thumbnail (.jpg)
exports.getThumbnail = async (req, res) => {
  try {
    const { video_id } = req.params;
    const thumbPath = path.join(uploadStore.PATHS.THUMB_DIR, `${video_id}.jpg`);
    if (!fs.existsSync(thumbPath)) {
      return res.status(404).json({ code: '1018', message: 'Chưa có thumbnail', data: null });
    }
    res.setHeader('Content-Type', 'image/jpeg');
    fs.createReadStream(thumbPath).pipe(res);
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 26. get_download_url — GET /videos/:video_id/download (CHỈ Controller gọi được)
exports.getDownloadUrl = async (req, res) => {
  try {
    const { video_id } = req.params;
    if (!video_id) return sendCode(res, CODE.PARAM_NOT_ENOUGH);

    const video = await prisma.video.findUnique({ where: { id: video_id } });
    if (!video || !fs.existsSync(video.filePath)) {
      return sendCode(res, CODE.VIDEO_NOT_FOUND);
    }

    // Đánh dấu video này đã được Controller yêu cầu tải
    downloadedVideoIds.add(video.id);

    // Tính checksum SHA-256 của file
    const fileBuffer = fs.readFileSync(video.filePath);
    const checksumSha256 = crypto.createHash('sha256').update(fileBuffer).digest('hex');

    // Link tải có thời hạn 10 phút (600 giây)
    const ttlSeconds = 600;
    const expiresAt = new Date(Date.now() + ttlSeconds * 1000).toISOString();
    const downloadQuery = signUrlQuery(video.id, 'download', ttlSeconds);
    const hostUrl = getPublicBaseUrl(req);

    return sendCode(res, CODE.OK, {
      download_url: `${hostUrl}/videos/${video.id}/download/file?${downloadQuery}`,
      expires_at: expiresAt,
      size: Number(video.fileSize),
      checksum_sha256: checksumSha256
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// Endpoint tải file MP4 thực tế (kèm header attachment để trình duyệt/app lưu file về máy)
exports.downloadFile = async (req, res) => {
  try {
    const { video_id } = req.params;
    const { exp, sig } = req.query;

    if (!verifySignedQuery(video_id, 'download', exp, sig)) {
      return sendCode(res, CODE.UNAUTHORIZED, null, 'Link tải không hợp lệ hoặc đã hết hạn');
    }

    const video = await prisma.video.findUnique({ where: { id: video_id } });
    if (!video || !fs.existsSync(video.filePath)) {
      return sendCode(res, CODE.VIDEO_NOT_FOUND);
    }

    res.download(video.filePath, video.fileName);
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 27. delete_video — DELETE /videos/:video_id (CHỈ Controller gọi được)
exports.deleteVideo = async (req, res) => {
  try {
    const { video_id } = req.params;
    if (!video_id) return sendCode(res, CODE.PARAM_NOT_ENOUGH);

    const video = await prisma.video.findUnique({ where: { id: video_id } });
    if (!video) {
      return sendCode(res, CODE.VIDEO_NOT_FOUND);
    }

    // 1. Xóa file .mp4 vật lý trên Server (nếu còn tồn tại)
    if (video.filePath && fs.existsSync(video.filePath)) {
      fs.unlinkSync(video.filePath);
    }

    // 2. Xóa file thumbnail .jpg đi kèm (nếu có)
    const thumbPath = path.join(uploadStore.PATHS.THUMB_DIR, `${video.id}.jpg`);
    if (fs.existsSync(thumbPath)) {
      fs.unlinkSync(thumbPath);
    }

    // 3. Xóa bản ghi trong SQLite
    await prisma.video.delete({ where: { id: video.id } });
    downloadedVideoIds.delete(video.id);

    return sendCode(res, CODE.OK, {
      video_id: video.id,
      deleted_at: new Date().toISOString()
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 28. delete_videos_bulk — POST /videos/bulk-delete (CHỈ Controller gọi được, tối đa 50 clip)
exports.deleteVideosBulk = async (req, res) => {
  try {
    const { video_ids } = req.body || {};

    if (!video_ids) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }
    if (!Array.isArray(video_ids) || video_ids.some(id => typeof id !== 'string')) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID, { field: 'video_ids' }, 'video_ids phải là mảng chuỗi');
    }
    if (video_ids.length === 0 || video_ids.length > 50) {
      return sendCode(
        res,
        CODE.PARAM_VALUE_INVALID,
        { field: 'video_ids' },
        'Mỗi lần chỉ được xóa từ 1 đến tối đa 50 clip'
      );
    }

    const uniqueIds = [...new Set(video_ids.map(id => id.trim()).filter(Boolean))];
    const deleted = [];
    const failed = [];

    for (const vid of uniqueIds) {
      try {
        const video = await prisma.video.findUnique({ where: { id: vid } });
        if (!video) {
          failed.push({ video_id: vid, reason: 'NOT_FOUND' });
          continue;
        }

        // Xóa file .mp4 vật lý
        if (video.filePath && fs.existsSync(video.filePath)) {
          fs.unlinkSync(video.filePath);
        }

        // Xóa thumbnail .jpg nếu có
        const thumbPath = path.join(uploadStore.PATHS.THUMB_DIR, `${video.id}.jpg`);
        if (fs.existsSync(thumbPath)) {
          fs.unlinkSync(thumbPath);
        }

        await prisma.video.delete({ where: { id: video.id } });
        downloadedVideoIds.delete(video.id);
        deleted.push(vid);
      } catch (innerErr) {
        failed.push({ video_id: vid, reason: 'DELETE_ERROR' });
      }
    }

    return sendCode(res, CODE.OK, {
      deleted,
      failed
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};