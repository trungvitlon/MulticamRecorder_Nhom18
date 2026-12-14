const prisma = require('../config/prisma');
const CODE = require('../constants/responseCodes');
const { sendCode } = require('../utils/response');
const { generateRoomCode, getLocalIpAddress } = require('../utils/network');
const roomStateStore = require('../utils/roomStateStore');
const crypto = require('crypto');

// Lấy lịch sử tất cả phòng quay của Controller — GET /rooms
exports.getRoomsHistory = async (req, res) => {
  try {
    const rooms = await prisma.room.findMany({
      where: { controllerId: req.user.id },
      orderBy: { createdAt: 'desc' },
      include: {
        _count: {
          select: {
            participants: true,
            videos: true
          }
        }
      }
    });

    const formatted = rooms.map((r) => ({
      room_id: r.id,
      invite_code: r.roomCode,
      status: r.status.toLowerCase(),
      created_at: r.createdAt.toISOString(),
      participant_count: r._count.participants,
      video_count: r._count.videos
    }));

    return sendCode(res, CODE.OK, { rooms: formatted });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 10. create_room — POST /rooms (Chỉ Controller gọi được)
exports.createRoom = async (req, res) => {
  try {
    const { room_name, max_members = '8' } = req.body || {};

    // Kiểm tra kiểu dữ liệu nếu có truyền lên
    if (room_name !== undefined && typeof room_name !== 'string') {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    const maxMembersNum = Number(max_members);
    if (Number.isNaN(maxMembersNum) || maxMembersNum < 1) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID, { field: 'max_members' }, 'max_members phải là số nguyên dương');
    }

    // 1. Kiểm tra nếu Controller đã có phòng đang mở -> trả lại đúng phòng cũ
    const existingRoom = await prisma.room.findFirst({
      where: {
        controllerId: req.user.id,
        status: { in: ['OPEN', 'RECORDING'] }
      },
      include: {
        participants: {
          where: { status: { in: ['READY', 'RECORDING'] } },
          include: { user: true }
        }
      },
      orderBy: { createdAt: 'desc' }
    });

    if (existingRoom) {
      const expiresAt = new Date(existingRoom.createdAt.getTime() + 10 * 60 * 1000);
      return sendCode(res, CODE.OK, {
        room_id: existingRoom.id,
        invite_code: existingRoom.roomCode,
        expires_at: expiresAt.toISOString(),
        created_at: existingRoom.createdAt.toISOString(),
        members: existingRoom.participants.map(p => ({
          user_id: p.userId,
          camera_label: p.cameraLabel,
          device_name: p.user.fullName,
          battery_level: p.batteryLevel,
          lens: p.lens,
          status: p.status
        }))
      });
    }

    // 2. Nếu chưa có phòng mở -> sinh mã mời 6 ký tự không trùng lặp
    let inviteCode = generateRoomCode();
    while (await prisma.room.findUnique({ where: { roomCode: inviteCode } })) {
      inviteCode = generateRoomCode();
    }

    const port = process.env.PORT || 5000;
    const serverIp = `${getLocalIpAddress()}:${port}`;

    // 3. Lưu phòng mới vào PostgreSQL
    const newRoom = await prisma.room.create({
      data: {
        roomCode: inviteCode,
        controllerId: req.user.id,
        status: 'OPEN',
        serverIp
      }
    });

    const expiresAt = new Date(newRoom.createdAt.getTime() + 10 * 60 * 1000);

    return sendCode(res, CODE.OK, {
      room_id: newRoom.id,
      invite_code: newRoom.roomCode,
      expires_at: expiresAt.toISOString(),
      created_at: newRoom.createdAt.toISOString(),
      members: []
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 11. join_room — POST /rooms/join (Dành cho Remote Camera)
exports.joinRoom = async (req, res) => {
  try {
    const { invite_code, device_id, camera_name, grant_control } = req.body || {};

    // 1. Kiểm tra thiếu tham số
    if (!invite_code || !device_id || !camera_name || grant_control === undefined) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 2. Kiểm tra kiểu dữ liệu
    if (
      typeof invite_code !== 'string' ||
      typeof device_id !== 'string' ||
      typeof camera_name !== 'string' ||
      typeof grant_control !== 'boolean'
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    // 3. Bắt buộc Remote phải đồng ý cấp quyền điều khiển quay
    if (grant_control !== true) {
      return sendCode(
        res,
        CODE.PARAM_VALUE_INVALID,
        { field: 'grant_control' },
        'Bạn bắt buộc phải cấp quyền điều khiển quay cho Controller'
      );
    }

    // Chỉ tài khoản Remote mới tham gia làm máy quay
    if (req.user.role === 'CONTROLLER') {
      return sendCode(res, CODE.FORBIDDEN, null, 'Tài khoản Controller không thể tham gia với tư cách Remote');
    }

    const cleanCode = invite_code.trim().toUpperCase();
    if (cleanCode.length !== 6) {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }

    // 4. Tìm phòng theo mã mời 6 ký tự
    const room = await prisma.room.findUnique({
      where: { roomCode: cleanCode },
      include: {
        participants: {
          where: { status: { in: ['READY', 'RECORDING'] } }
        }
      }
    });

    if (!room || room.status === 'CLOSED') {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }

    // 5. Kiểm tra xem tài khoản này có đang kẹt ở phòng KHÁC không
    const otherActive = await prisma.roomParticipant.findFirst({
      where: {
        userId: req.user.id,
        status: { in: ['READY', 'RECORDING'] },
        roomId: { not: room.id }
      }
    });

    if (otherActive) {
      return sendCode(res, CODE.ALREADY_IN_ROOM);
    }

    // 6. Kiểm tra nếu chưa ở trong phòng này -> kiểm tra phòng đã đầy chưa (mặc định 8)
    let currentMember = room.participants.find(p => p.userId === req.user.id);
    if (!currentMember) {
      if (room.participants.length >= 8) {
        return sendCode(res, CODE.ROOM_FULL);
      }

      currentMember = await prisma.roomParticipant.create({
        data: {
          roomId: room.id,
          userId: req.user.id,
          cameraLabel: camera_name.trim(),
          status: 'READY'
        }
      });
    } else {
      // Nếu đã ở trong phòng này rồi -> cập nhật lại tên camera mới
      currentMember = await prisma.roomParticipant.update({
        where: { id: currentMember.id },
        data: { cameraLabel: camera_name.trim(), status: 'READY' }
      });
    }

    // 7. Lấy danh sách thành viên mới nhất trong phòng
    const allMembers = await prisma.roomParticipant.findMany({
      where: {
        roomId: room.id,
        status: { in: ['READY', 'RECORDING'] }
      },
      orderBy: { joinedAt: 'asc' }
    });

    return sendCode(res, CODE.OK, {
      room_id: room.id,
      room_name: `Phòng quay ${room.roomCode}`,
      member_id: currentMember.id,
      members: allMembers.map(m => ({
        member_id: m.id,
        camera_name: m.cameraLabel,
        is_online: '1'
      }))
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 12. get_room_members — GET /rooms/:room_id/members (Controller gọi 1 lần khi mở màn hình)
exports.getRoomMembers = async (req, res) => {
  try {
    const { room_id } = req.params;
    const indexParam = req.query.index ?? '0';
    const countParam = req.query.count ?? '20';

    if (!room_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    const indexNum = Number(indexParam);
    const countNum = Number(countParam);

    if (
      !Number.isInteger(indexNum) || indexNum < 0 ||
      !Number.isInteger(countNum) || countNum < 1
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID, null, 'index phải >= 0 và count phải >= 1');
    }

    // 1. Kiểm tra phòng tồn tại
    const room = await prisma.room.findUnique({ where: { id: room_id } });
    if (!room || room.status === 'CLOSED') {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }

    const whereCondition = {
      roomId: room_id,
      status: { in: ['READY', 'RECORDING'] }
    };

    // 2. Đếm tổng số máy trong phòng & lấy danh sách theo phân trang (index, count)
    const [total, participants] = await Promise.all([
      prisma.roomParticipant.count({ where: whereCondition }),
      prisma.roomParticipant.findMany({
        where: whereCondition,
        skip: indexNum,
        take: countNum,
        orderBy: { joinedAt: 'asc' },
        include: {
          user: {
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

    // 3. Format đúng cấu trúc JSON yêu cầu
    const members = participants.map((p) => {
      const rawDeviceTokenId = p.user.deviceTokens[0]?.id || '';
      const deviceId = rawDeviceTokenId.startsWith(`${p.userId}_`)
        ? rawDeviceTokenId.replace(`${p.userId}_`, '')
        : rawDeviceTokenId || p.id;

      return {
        member_id: p.id,
        device_id: deviceId,
        camera_name: p.cameraLabel,
        is_online: '1',
        battery_level: String(p.batteryLevel),
        storage_free: '12884901888', // Giá trị mặc định 12GB (sẽ cập nhật động từ thiết bị)
        recording_state: p.status === 'RECORDING' ? 'recording' : 'idle'
      };
    });

    return sendCode(res, CODE.OK, {
      total: String(total),
      members
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 13. kick_member — DELETE /rooms/:room_id/members/:member_id (Chỉ chủ phòng Controller gọi)
exports.kickMember = async (req, res) => {
  try {
    const { room_id, member_id } = req.params;
    const { reason = 'Bị chủ phòng mời ra khỏi phòng' } = req.body || {};

    if (!room_id || !member_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 1. Kiểm tra phòng tồn tại và đúng chủ phòng
    const room = await prisma.room.findUnique({ where: { id: room_id } });
    if (!room || room.status === 'CLOSED') {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }
    if (room.controllerId !== req.user.id) {
      return sendCode(res, CODE.FORBIDDEN, null, 'Bạn không phải chủ phòng');
    }

    // 2. Kiểm tra member_id còn trong phòng không
    const participant = await prisma.roomParticipant.findFirst({
      where: {
        id: member_id,
        roomId: room_id,
        status: { in: ['READY', 'RECORDING'] }
      }
    });

    if (!participant) {
      return sendCode(res, CODE.USER_NOT_FOUND, null, 'member_id không còn trong phòng');
    }

    const nowIso = new Date().toISOString();
    const telemetry = roomStateStore.getTelemetryByUserId(participant.userId);
    const wasRecording =
      participant.status === 'RECORDING' || telemetry?.recording_state === 'recording';

    // 3. Nếu máy đang quay -> xếp lệnh stop_record riêng cho máy này để không mất clip
    if (wasRecording) {
      roomStateStore.pushRoomCommand(room_id, {
        command_id: `cmd_${crypto.randomUUID().slice(0, 8)}`,
        type: 'stop_record',
        payload: { reason: 'kicked_while_recording' },
        issued_at: nowIso,
        target_members: [participant.id]
      });
    }

    // 4. Xếp lệnh leave_room riêng cho máy bị loại để nhận ở lần sync_device kế tiếp
    roomStateStore.pushRoomCommand(room_id, {
      command_id: `cmd_${crypto.randomUUID().slice(0, 8)}`,
      type: 'leave_room',
      payload: { room_id, reason },
      issued_at: nowIso,
      target_members: [participant.id]
    });

    // 5. Đánh dấu trạng thái 'KICKED' trong DB & ghi sự kiện 'left' cho sync_room
    await prisma.roomParticipant.update({
      where: { id: participant.id },
      data: { status: 'KICKED' }
    });

    roomStateStore.recordMemberEvent(room_id, 'left', {
      member_id: participant.id,
      camera_name: participant.cameraLabel,
      reason
    });

    // Nếu không còn máy nào khác đang trong phòng -> đưa phòng về 'OPEN'
    const remainingCount = await prisma.roomParticipant.count({
      where: { roomId: room_id, status: { in: ['READY', 'RECORDING'] } }
    });
    if (remainingCount === 0 && room.status === 'RECORDING') {
      await prisma.room.update({
        where: { id: room_id },
        data: { status: 'OPEN' }
      });
    }

    // Đẩy thông báo tức thì qua Socket (nếu máy đang mở Socket)
    const io = req.app.get('io');
    if (io) {
      io.to(room.roomCode).emit('MEMBER_KICKED', {
        member_id: participant.id,
        was_recording: wasRecording,
        reason
      });
    }

    return sendCode(res, CODE.OK, {
      member_id: participant.id,
      removed_at: nowIso,
      session_stopped: wasRecording ? 1 : 0
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 14. leave_room — POST /rooms/:room_id/leave (Remote tự rời phòng)
exports.leaveRoom = async (req, res) => {
  try {
    const { room_id } = req.params;
    const { device_id } = req.body || {};

    if (!room_id || !device_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }
    if (typeof device_id !== 'string') {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    const room = await prisma.room.findUnique({ where: { id: room_id } });
    if (!room) {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }

    // Cập nhật trạng thái thành viên trong phòng thành 'LEFT' (thu hồi quyền điều khiển)
    const result = await prisma.roomParticipant.updateMany({
    where: {
      roomId: room_id,
      userId: req.user.id,
      status: { in: ['READY', 'RECORDING'] }
    },
    data: { status: 'LEFT' }
    });

    if (result.count === 0) {
      return sendCode(res, CODE.USER_NOT_FOUND, null, 'Tài khoản theo Token này hiện không ở trong phòng');
    }

    return sendCode(res, CODE.OK, {
      room_id,
      device_id: device_id.trim()
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 15. close_room — DELETE /rooms/:room_id (Chỉ chủ phòng Controller gọi)
exports.closeRoom = async (req, res) => {
  try {
    const { room_id } = req.params;
    if (!room_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 1. Kiểm tra phòng tồn tại và đúng chủ phòng
    const room = await prisma.room.findUnique({ where: { id: room_id } });
    if (!room || room.status === 'CLOSED') {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }
    if (room.controllerId !== req.user.id) {
      return sendCode(res, CODE.FORBIDDEN, null, 'Bạn không phải chủ phòng');
    }

    const closedAt = new Date().toISOString();
    const wasRecording = room.status === 'RECORDING';
    const io = req.app.get('io');

    // 2. Nếu phòng đang quay -> xếp lệnh stop_record cho toàn bộ máy Remote trước khi đóng
    if (wasRecording) {
      const meta = roomStateStore.getRoomMeta(room_id);
      const stopCmd = {
        command_id: `cmd_${crypto.randomUUID().slice(0, 8)}`,
        type: 'stop_record',
        payload: { session_id: meta.sessionId || `S${room.roomCode}`, reason: 'room_closed' },
        issued_at: closedAt
      };

      roomStateStore.pushRoomCommand(room_id, stopCmd);
      roomStateStore.setRoomRecordingSession(room_id, meta.sessionId, null);

      if (io) {
        io.to(room.roomCode).emit('COMMAND_PUSH', stopCmd);
      }
    }

    // 3. Đóng phòng & thu hồi quyền điều khiển của các máy Remote trong phòng
    await prisma.room.update({
      where: { id: room_id },
      data: { status: 'CLOSED' }
    });

    await prisma.roomParticipant.updateMany({
      where: { roomId: room_id, status: { in: ['READY', 'RECORDING'] } },
      data: { status: 'LEFT' }
    });

    if (io) {
      io.to(room.roomCode).emit('ROOM_CLOSED', {
        room_id,
        closed_at: closedAt,
        session_stopped: wasRecording ? 1 : 0
      });
    }

    return sendCode(res, CODE.OK, {
      closed_at: closedAt,
      session_stopped: wasRecording ? 1 : 0
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 17. sync_room — GET /rooms/:room_id/sync (Controller đồng bộ định kỳ 3-5s)
exports.syncRoom = async (req, res) => {
  try {
    const { room_id } = req.params;
    const sinceParam = req.query.since;

    if (!room_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    const room = await prisma.room.findUnique({ where: { id: room_id } });
    if (!room || room.status === 'CLOSED') {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }

    const meta = roomStateStore.getRoomMeta(room_id);
    const currentRevision = meta.revision;
    const sinceNum = sinceParam !== undefined ? Number(sinceParam) : null;

    if (sinceParam !== undefined && Number.isNaN(sinceNum)) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID, null, 'since phải là số revision hợp lệ');
    }

    // Nếu không có thay đổi nào kể từ lần sync trước -> trả về mảng rỗng để tiết kiệm băng thông
    if (sinceNum !== null && sinceNum >= currentRevision) {
      return sendCode(res, CODE.OK, {
        server_time: new Date().toISOString(),
        revision: String(currentRevision),
        next_sync_in: '3',
        room: {
          status: room.status.toLowerCase() === 'recording' ? 'recording' : 'idle',
          session_id: `S${room.roomCode}`,
          started_at: meta.startedAt
        },
        members: [],
        joined: [],
        left: []
      });
    }

    // Lấy danh sách thành viên hiện tại trong phòng
    const participants = await prisma.roomParticipant.findMany({
      where: {
        roomId: room_id,
        status: { in: ['READY', 'RECORDING'] }
      },
      orderBy: { joinedAt: 'asc' }
    });

    const nowMs = Date.now();
    const members = participants.map((p) => {
      const telemetry = roomStateStore.getTelemetryByUserId(p.userId);
      const lastSeenIso = telemetry?.updatedAt || p.joinedAt.toISOString();
      const diffSeconds = (nowMs - new Date(lastSeenIso).getTime()) / 1000;
      const isOnline = (roomStateStore.isMemberSocketOnline(p.id) || diffSeconds <= 15) ? '1' : '0';

      return {
        member_id: p.id,
        camera_name: p.cameraLabel,
        is_online: isOnline,
        battery_level: String(telemetry?.battery_level ?? p.batteryLevel),
        is_charging: '0',
        storage_free: String(telemetry?.storage_free ?? 12884901888),
        recording_state: telemetry?.recording_state ?? (p.status === 'RECORDING' ? 'recording' : 'idle'),
        elapsed_ms: String(telemetry?.elapsed_ms ?? 0),
        upload_state: telemetry?.upload_state ?? 'none',
        upload_percent: String(telemetry?.upload_percent ?? 0),
        error_code: String(telemetry?.error_code ?? 'null'),
        last_seen: lastSeenIso
      };
    });

    // Lọc danh sách vừa vào (joined) và vừa rời (left) kể từ mốc since
    const deltaEvents = sinceNum !== null
      ? meta.events.filter(e => e.revision > sinceNum)
      : [];

    const joined = deltaEvents.filter(e => e.type === 'joined').map(e => e.member);
    const left = deltaEvents.filter(e => e.type === 'left').map(e => e.member);

    return sendCode(res, CODE.OK, {
      server_time: new Date().toISOString(),
      revision: String(currentRevision),
      next_sync_in: '3',
      room: {
        status: room.status.toLowerCase() === 'recording' ? 'recording' : 'idle',
        session_id: `S${room.roomCode}`,
        started_at: meta.startedAt
      },
      members,
      joined,
      left
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 18. start_recording — POST /rooms/:room_id/recording/start (Chỉ Controller gọi)
exports.startRecording = async (req, res) => {
  try {
    const { room_id } = req.params;
    const { target = 'all', config = {}, client_command_id } = req.body || {};

    // 1. Kiểm tra tham số bắt buộc
    if (!room_id || !client_command_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }
    if (typeof client_command_id !== 'string' || (target !== 'all' && !Array.isArray(target))) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    // 2. Chống trùng lệnh (Idempotency): nếu client_command_id đã xử lý -> trả lại đúng kết quả cũ
    const cachedResult = roomStateStore.getCachedCommandResult(client_command_id);
    if (cachedResult) {
      return sendCode(res, CODE.OK, cachedResult);
    }

    // 3. Kiểm tra phòng tồn tại
    const room = await prisma.room.findUnique({ where: { id: room_id } });
    if (!room || room.status === 'CLOSED') {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }

    // Nếu phòng đang quay rồi thì bỏ qua, trả về thông tin phiên hiện tại
    const meta = roomStateStore.getRoomMeta(room_id);
    if (room.status === 'RECORDING') {
      return sendCode(res, CODE.OK, {
        session_id: meta.sessionId || `S${room.roomCode}`,
        started_at: meta.startedAt || new Date().toISOString(),
        command_id: 'already_recording',
        targets: [],
        rejected: []
      });
    }

    // 4. Lọc danh sách máy mục tiêu và kiểm tra máy nào đang online
    const participants = await prisma.roomParticipant.findMany({
      where: { roomId: room_id, status: { in: ['READY', 'RECORDING'] } },
      orderBy: { joinedAt: 'asc' }
    });

    const selected = target === 'all'
      ? participants
      : participants.filter(p => target.includes(p.id));

    const nowMs = Date.now();
    const targets = [];
    const rejected = [];

    for (const p of selected) {
      const telemetry = roomStateStore.getTelemetryByUserId(p.userId);
      const lastSeenIso = telemetry?.updatedAt || p.joinedAt.toISOString();
      const diffSeconds = (nowMs - new Date(lastSeenIso).getTime()) / 1000;

      // Coi như online nếu đang giữ kết nối Socket.IO hoặc vừa gửi sync_device / join trong vòng 60 giây
      if (roomStateStore.isMemberSocketOnline(p.id) || diffSeconds <= 60) {
        targets.push(p.id);
      } else {
        rejected.push({ member_id: p.id, reason: 'offline' });
      }
    }

    if (targets.length === 0) {
      return sendCode(res, CODE.NO_ONLINE_DEVICE);
    }

    // 5. Tạo recording_session chung và lệnh START
    const startedAt = new Date().toISOString();
    const sessionId = `S${room.roomCode}_${Date.now().toString().slice(-4)}`;
    const commandId = `cmd_${crypto.randomUUID().slice(0, 8)}`;

    await prisma.room.update({
      where: { id: room_id },
      data: { status: 'RECORDING' }
    });

    roomStateStore.setRoomRecordingSession(room_id, sessionId, startedAt);

    const commandObj = {
      command_id: commandId,
      type: 'start_record',
      payload: {
        resolution: config.resolution || '1920x1080',
        fps: String(config.fps || '30'),
        max_duration: String(config.max_duration || '3600')
      },
      issued_at: startedAt,
      target_members: targets
    };

    // Đẩy vào hàng đợi cho sync_device
    roomStateStore.pushRoomCommand(room_id, commandObj);

    // Đẩy tức thì qua Socket.IO (< 1 giây) cho các máy đang mở Socket
    const io = req.app.get('io');
    if (io) {
      io.to(room.roomCode).emit('COMMAND_PUSH', commandObj);
    }

    const responseData = {
      session_id: sessionId,
      started_at: startedAt,
      command_id: commandId,
      targets,
      rejected
    };

    roomStateStore.cacheCommandResult(client_command_id, responseData);
    return sendCode(res, CODE.OK, responseData);
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 19. stop_recording — POST /rooms/:room_id/recording/stop (Chỉ Controller gọi)
exports.stopRecording = async (req, res) => {
  try {
    const { room_id } = req.params;
    const { target = 'all', client_command_id } = req.body || {};

    if (!room_id || !client_command_id) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }
    if (typeof client_command_id !== 'string' || (target !== 'all' && !Array.isArray(target))) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    // 1. Chống trùng lệnh theo client_command_id
    const cachedResult = roomStateStore.getCachedCommandResult(client_command_id);
    if (cachedResult) {
      return sendCode(res, CODE.OK, cachedResult);
    }

    // 2. Kiểm tra phòng tồn tại
    const room = await prisma.room.findUnique({ where: { id: room_id } });
    if (!room || room.status === 'CLOSED') {
      return sendCode(res, CODE.ROOM_NOT_FOUND);
    }

    const meta = roomStateStore.getRoomMeta(room_id);
    const sessionId = meta.sessionId || `S${room.roomCode}`;
    const stoppedAt = new Date().toISOString();
    const commandId = `cmd_${crypto.randomUUID().slice(0, 8)}`;

    // Tính thời lượng quay từ lúc startedAt (nếu Remote chưa kịp báo elapsed_ms)
    const fallbackDurationMs = meta.startedAt
      ? Math.max(0, Date.now() - new Date(meta.startedAt).getTime())
      : 0;

    // 3. Lấy danh sách máy mục tiêu và tổng hợp mảng results
    const participants = await prisma.roomParticipant.findMany({
      where: { roomId: room_id, status: { in: ['READY', 'RECORDING'] } },
      orderBy: { joinedAt: 'asc' }
    });

    const selected = target === 'all'
      ? participants
      : participants.filter(p => target.includes(p.id));

    const results = selected.map((p) => {
      const telemetry = roomStateStore.getTelemetryByUserId(p.userId);
      const durationMs = telemetry?.elapsed_ms ? Number(telemetry.elapsed_ms) : fallbackDurationMs;
      return {
        member_id: p.id,
        local_video_uid: telemetry?.local_video_uid || `pending_${p.id.slice(0, 8)}`,
        duration_ms: String(durationMs),
        size: String(telemetry?.file_size ?? 0),
        status: telemetry?.recording_state === 'failed' ? 'failed' : 'saved'
      };
    });

    // 4. Đưa trạng thái phòng về lại 'OPEN' và các thành viên về 'READY'
    await prisma.room.update({
      where: { id: room_id },
      data: { status: 'OPEN' }
    });

    await prisma.roomParticipant.updateMany({
      where: { roomId: room_id, status: 'RECORDING' },
      data: { status: 'READY' }
    });

    roomStateStore.setRoomRecordingSession(room_id, sessionId, null);

    // 5. Đẩy lệnh STOP vào hàng đợi sync_device & Socket.IO để Remote tự động dừng & upload
    const commandObj = {
      command_id: commandId,
      type: 'stop_record',
      payload: { session_id: sessionId },
      issued_at: stoppedAt,
      target_members: selected.map(p => p.id)
    };

    roomStateStore.pushRoomCommand(room_id, commandObj);

    const io = req.app.get('io');
    if (io) {
      io.to(room.roomCode).emit('COMMAND_PUSH', commandObj);
    }

    // 6. Trả về đúng format JSON yêu cầu
    const responseData = {
      session_id: sessionId,
      stopped_at: stoppedAt,
      results
    };

    roomStateStore.cacheCommandResult(client_command_id, responseData);
    return sendCode(res, CODE.OK, responseData);
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};