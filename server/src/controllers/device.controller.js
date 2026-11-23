const prisma = require('../config/prisma');
const CODE = require('../constants/responseCodes');
const { sendCode } = require('../utils/response');
const roomStateStore = require('../utils/roomStateStore');

const VALID_RECORDING_STATES = ['idle', 'recording', 'saved', 'failed'];
const VALID_UPLOAD_STATES = ['none', 'uploading', 'uploaded', 'failed'];

// 16. sync_device — POST /devices/:device_id/sync
exports.syncDevice = async (req, res) => {
  try {
    const { device_id } = req.params;
    const {
      battery_level,
      storage_free,
      recording_state,
      elapsed_ms = 0,
      local_video_uid = null,
      upload_state = 'none',
      upload_percent = 0,
      error_code = null,
      last_command_id = null
    } = req.body || {};

    // 1. Kiểm tra tham số bắt buộc
    if (
      !device_id ||
      battery_level === undefined ||
      storage_free === undefined ||
      !recording_state
    ) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 2. Kiểm tra kiểu dữ liệu & giá trị hợp lệ
    const batteryNum = Number(battery_level);
    const storageNum = Number(storage_free);
    const elapsedNum = Number(elapsed_ms);
    const uploadPctNum = Number(upload_percent);

    if (
      Number.isNaN(batteryNum) || batteryNum < 0 || batteryNum > 100 ||
      Number.isNaN(storageNum) || storageNum < 0 ||
      Number.isNaN(elapsedNum) || elapsedNum < 0 ||
      Number.isNaN(uploadPctNum) || uploadPctNum < 0 || uploadPctNum > 100 ||
      !VALID_RECORDING_STATES.includes(recording_state) ||
      !VALID_UPLOAD_STATES.includes(upload_state)
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    // 3. Lưu telemetry chi tiết của thiết bị vào Store
    roomStateStore.updateDeviceTelemetry(device_id, {
      user_id: req.user.id,
      battery_level: batteryNum,
      storage_free: storageNum,
      recording_state,
      elapsed_ms: elapsedNum,
      local_video_uid,
      upload_state,
      upload_percent: uploadPctNum,
      error_code,
      last_command_id
    });

    // 4. Kiểm tra thiết bị/user này hiện có đang ở trong phòng nào không
    const activeParticipant = await prisma.roomParticipant.findFirst({
      where: {
        userId: req.user.id,
        status: { in: ['READY', 'RECORDING'] }
      },
      include: { room: true },
      orderBy: { joinedAt: 'desc' }
    });

    // Kiểm tra xem có vừa bị Controller loại/đá khỏi phòng không
    const kickedParticipant = !activeParticipant
      ? await prisma.roomParticipant.findFirst({
          where: { userId: req.user.id, status: 'KICKED' },
          orderBy: { joinedAt: 'desc' }
        })
      : null;

    let roomStatus = { in_room: '0', room_id: null, session_id: null };
    let pendingCommands = [];

    if (activeParticipant && activeParticipant.room && activeParticipant.room.status !== 'CLOSED') {
      const room = activeParticipant.room;
      roomStateStore.bumpRoomRevision(room.id);

      // Cập nhật pin & trạng thái quay vào bảng room_participants
      await prisma.roomParticipant.update({
        where: { id: activeParticipant.id },
        data: {
          batteryLevel: Math.round(batteryNum),
          status: recording_state === 'recording' ? 'RECORDING' : 'READY'
        }
      });

      const meta = roomStateStore.getRoomMeta(room.id);
      roomStatus = {
        in_room: '1',
        room_id: room.id,
        session_id: meta.sessionId || `S${room.roomCode}`
      };
      
      // Chỉ lấy các lệnh dành cho toàn phòng hoặc đích danh member này
      pendingCommands = roomStateStore
        .getPendingCommands(room.id, last_command_id)
        .filter(cmd => !cmd.target_members || cmd.target_members.includes(activeParticipant.id));
    } else if (kickedParticipant) {
      // Nếu vừa bị loại -> vẫn trả về các lệnh stop_record / leave_room dành riêng cho member này
      pendingCommands = roomStateStore
        .getPendingCommands(kickedParticipant.roomId, last_command_id)
        .filter(cmd => cmd.target_members && cmd.target_members.includes(kickedParticipant.id));
    }

    // 5. Trả về đúng format JSON yêu cầu
    return sendCode(res, CODE.OK, {
      server_time: new Date().toISOString(),
      next_sync_in: '3',
      room_status: roomStatus,
      pending_commands: pendingCommands,
      session_revoked: kickedParticipant ? '1' : '0'
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};