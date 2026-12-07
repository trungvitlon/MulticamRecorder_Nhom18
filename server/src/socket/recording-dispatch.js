const { verifySocketToken } = require('./socket-auth');

// Deliver only to enrolled target sockets, never broadcast camera commands to the whole room.
async function dispatchRecordingCommand(io, roomCode, command, options = {}) {
  const prisma = options.prisma || require('../config/prisma');
  const secret = options.jwtSecret || process.env.JWT_SECRET;
  const targets = command.target_members;
  if (targets !== undefined && !Array.isArray(targets)) throw new Error('Invalid target_members');
  const sockets = await io.in(roomCode).fetchSockets();
  for (const socket of sockets) {
    if (socket.data.isHost || !socket.data.memberId || (targets && !targets.includes(socket.data.memberId))) continue;
    try {
      const user = await verifySocketToken(socket.handshake.auth?.token, prisma, secret);
      const member = await prisma.roomParticipant.findUnique({ where: { id: socket.data.memberId }, include: { room: true } });
      if (user.role !== 'REMOTE' || !member || member.userId !== user.id || member.room.roomCode !== roomCode) continue;
      if (command.type === 'start_record' && (!['READY','RECORDING'].includes(member.status) || member.room.status === 'CLOSED')) continue;
      socket.emit('COMMAND_PUSH', command);
    } catch { /* An expired or revoked socket must not receive camera commands. */ }
  }
}
module.exports = { dispatchRecordingCommand };