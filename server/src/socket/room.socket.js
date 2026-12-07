const { verifySocketToken } = require('./socket-auth');

module.exports = (io, options = {}) => {
  const prisma = options.prisma || require('../config/prisma');
  const secret = options.jwtSecret || process.env.JWT_SECRET;
  const rooms = new Map();
  const object = value => value && typeof value === 'object' && !Array.isArray(value);
  const codeOf = value => typeof value === 'string' && /^[A-Z0-9]{6}$/.test(value.trim().toUpperCase()) ? value.trim().toUpperCase() : null;
  const reject = () => { throw new Error('Operation not permitted'); };

  io.use(async (socket, next) => {
    try {
      socket.data.user = await verifySocketToken(socket.handshake.auth?.token, prisma, secret);
      next();
    } catch { next(new Error('Unauthorized')); }
  });
  io.on('connection', socket => {
    const expiresIn = Math.max(0, socket.data.user.exp * 1000 - Date.now());
    const timer = setTimeout(() => socket.disconnect(true), expiresIn);
    timer.unref();
    // Serialise handlers so a join cannot race a leave or another join.
    let pending = Promise.resolve();
    const notify = room => {
      if (room.hostSocketId) io.to(room.hostSocketId).emit('ROOM_REMOTES_SYNC', { remotes: room.remotes, hostSocketId: room.hostSocketId });
    };
    const detach = async () => {
      const code = socket.data.roomCode;
      const room = rooms.get(code);
      if (room) {
        room.remotes = room.remotes.filter(r => r.socketId !== socket.id);
        if (room.hostSocketId === socket.id) {
          room.hostSocketId = null;
          io.to(code).emit('HOST_INFO', { hostSocketId: null });
        }
        notify(room);
        if (!room.hostSocketId && !room.remotes.length) rooms.delete(code);
        await socket.leave(code);
      }
      socket.data.roomCode = null;
      socket.data.memberId = null;
    };
    async function membership() {
      const user = await verifySocketToken(socket.handshake.auth?.token, prisma, secret);
      const room = await prisma.room.findUnique({ where: { roomCode: socket.data.roomCode || '' } });
      if (!room || room.status === 'CLOSED') reject();
      if (socket.data.isHost) {
        if (user.role !== 'CONTROLLER' || room.controllerId !== user.id) reject();
      } else {
        const member = await prisma.roomParticipant.findUnique({ where: { id: socket.data.memberId || '' } });
        if (user.role !== 'REMOTE' || !member || member.roomId !== room.id || member.userId !== user.id ||
            !['READY', 'RECORDING'].includes(member.status)) reject();
      }
      return room;
    }
    function handle(name, action) {
      socket.on(name, (payload, acknowledge) => {
        pending = pending.then(async () => {
          try {
            socket.data.user = await verifySocketToken(socket.handshake.auth?.token, prisma, secret);
            const result = await action(payload);
            if (typeof acknowledge === 'function') acknowledge({ ok: true, data: result || null });
          } catch {
            socket.emit('SOCKET_ERROR', { event: name, message: 'Thao tác không được phép hoặc dữ liệu không hợp lệ' });
            if (typeof acknowledge === 'function') acknowledge({ ok: false });
          }
        });
      });
    }
    handle('HOST_OPEN_ROOM', async payload => {
      const code = object(payload) && codeOf(payload.roomCode);
      if (!code || socket.data.user.role !== 'CONTROLLER') reject();
      const record = await prisma.room.findUnique({ where: { roomCode: code } });
      if (!record || record.status === 'CLOSED' || record.controllerId !== socket.data.user.id) reject();
      await detach();
      const room = rooms.get(code) || { hostSocketId: null, remotes: [] };
      const oldHost = room.hostSocketId;
      if (oldHost && oldHost !== socket.id) io.sockets.sockets.get(oldHost)?.disconnect(true);
      room.hostSocketId = socket.id;
      rooms.set(code, room);
      socket.data.roomCode = code;
      socket.data.isHost = true;
      await socket.join(code);
      notify(room);
      io.to(code).emit('HOST_INFO', { hostSocketId: socket.id });
    });
    handle('REMOTE_JOIN_SOCKET', async payload => {
      const code = object(payload) && codeOf(payload.roomCode);
      if (!code || socket.data.user.role !== 'REMOTE' || typeof payload.memberId !== 'string') reject();
      const record = await prisma.room.findUnique({ where: { roomCode: code } });
      const member = await prisma.roomParticipant.findUnique({ where: { id: payload.memberId } });
      if (!record || record.status === 'CLOSED' || !member || member.roomId !== record.id ||
          member.userId !== socket.data.user.id || !['READY', 'RECORDING'].includes(member.status)) reject();
      await detach();
      const room = rooms.get(code) || { hostSocketId: null, remotes: [] };
      const previous = room.remotes.find(r => r.memberId === member.id);
      // Until DB membership is device-specific, do not silently replace another device.
      if (previous && previous.deviceId !== socket.data.user.device_id) reject();
      if (previous) {
        room.remotes = room.remotes.filter(r => r.socketId !== previous.socketId);
        io.sockets.sockets.get(previous.socketId)?.disconnect(true);
      }
      room.remotes.push({ socketId: socket.id, memberId: member.id, deviceId: socket.data.user.device_id,
        cameraName: member.cameraLabel, batteryLevel: member.batteryLevel, lens: member.lens, isCamOn: false });
      rooms.set(code, room);
      socket.data.roomCode = code;
      socket.data.memberId = member.id;
      socket.data.isHost = false;
      await socket.join(code);
      notify(room);
      socket.emit('HOST_INFO', { hostSocketId: room.hostSocketId });
    });
    handle('REMOTE_CAM_STATE', async payload => {
      await membership();
      if (socket.data.isHost || !object(payload) ||
          (payload.isCamOn !== undefined && typeof payload.isCamOn !== 'boolean') ||
          (payload.lens !== undefined && !['FRONT','BACK'].includes(payload.lens))) reject();
      const room = rooms.get(socket.data.roomCode);
      const remote = room?.remotes.find(r => r.socketId === socket.id);
      if (!remote) reject();
      if (payload.isCamOn !== undefined) remote.isCamOn = payload.isCamOn;
      if (payload.lens !== undefined) remote.lens = payload.lens;
      notify(room);
    });
    handle('WEBRTC_SIGNAL', async payload => {
      await membership();
      if (!object(payload) || typeof payload.targetSocketId !== 'string' || !object(payload.signal) ||
          !['offer','answer','candidate'].includes(payload.signal.type)) reject();
      const target = io.sockets.sockets.get(payload.targetSocketId);
      if (!target || target.data.roomCode !== socket.data.roomCode || target.data.isHost === socket.data.isHost) reject();
      const targetUser = await verifySocketToken(target.handshake.auth?.token, prisma, secret);
      const room = await prisma.room.findUnique({ where: { roomCode: socket.data.roomCode } });
      if (target.data.isHost) {
        if (targetUser.id !== room.controllerId || targetUser.role !== 'CONTROLLER') reject();
      } else {
        const member = await prisma.roomParticipant.findUnique({ where: { id: target.data.memberId } });
        if (!member || member.userId !== targetUser.id || member.roomId !== room.id || !['READY','RECORDING'].includes(member.status)) reject();
      }
      target.emit('WEBRTC_SIGNAL', { fromSocketId: socket.id, signal: payload.signal });
    });
    handle('REMOTE_LEAVE_SOCKET', async () => { if (socket.data.isHost) reject(); await detach(); });
    socket.on('disconnect', () => { clearTimeout(timer); void pending.then(detach); });
  });
};