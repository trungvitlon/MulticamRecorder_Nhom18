const prisma = require('../config/prisma');
const CODE = require('../constants/responseCodes');
const { sendCode } = require('../utils/response');
const { getLocalIpAddress } = require('../utils/network');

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
    const { session_id, device_id, sort = 'created_at_desc' } = req.query;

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

    const hostUrl = `http://${getLocalIpAddress()}:${process.env.PORT || 5000}`;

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
        downloaded_by_controller: 0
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