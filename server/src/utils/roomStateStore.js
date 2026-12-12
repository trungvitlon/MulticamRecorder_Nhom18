const deviceTelemetryByUser = {}; // { user_id: { ...telemetry, updatedAt } }
const roomCommands = {};          // { room_id: [ { command_id, type, payload, issued_at } ] }
const roomMeta = {};              // { room_id: { revision: 1, startedAt: null, events: [] } }
const processedClientCommands = {}; // { client_command_id: responseData }
const onlineSocketMembers = new Set(); // { memberId }

exports.setMemberSocketOnline = (memberId, isOnline) => {
  if (!memberId) return;
  if (isOnline) {
    onlineSocketMembers.add(memberId);
  } else {
    onlineSocketMembers.delete(memberId);
  }
};

exports.isMemberSocketOnline = (memberId) => Boolean(memberId && onlineSocketMembers.has(memberId));

function ensureRoomMeta(roomId) {
  if (!roomMeta[roomId]) {
    roomMeta[roomId] = { revision: 1, startedAt: null, events: [] };
  }
  return roomMeta[roomId];
}

exports.bumpRoomRevision = (roomId) => {
  const meta = ensureRoomMeta(roomId);
  meta.revision += 1;
  return meta.revision;
};

exports.getRoomMeta = (roomId) => ensureRoomMeta(roomId);

exports.setRoomStartedAt = (roomId, isoTime) => {
  const meta = ensureRoomMeta(roomId);
  meta.startedAt = isoTime;
  meta.revision += 1;
};

// Ghi nhận sự kiện vào/ra phòng kèm số revision để phục vụ mảng joined / left
exports.recordMemberEvent = (roomId, type, memberInfo) => {
  const meta = ensureRoomMeta(roomId);
  meta.revision += 1;
  meta.events.push({
    revision: meta.revision,
    type, // 'joined' | 'left'
    member: memberInfo
  });
  // Chỉ giữ lại 50 sự kiện gần nhất để tránh tốn RAM
  if (meta.events.length > 50) meta.events.shift();
};

exports.updateDeviceTelemetry = (deviceId, data) => {
  const record = {
    ...(deviceTelemetryByUser[data.user_id] || {}),
    ...data,
    device_id: deviceId,
    updatedAt: new Date().toISOString()
  };
  deviceTelemetryByUser[data.user_id] = record;
};

exports.getTelemetryByUserId = (userId) => deviceTelemetryByUser[userId] || null;

exports.pushRoomCommand = (roomId, command) => {
  if (!roomCommands[roomId]) roomCommands[roomId] = [];
  roomCommands[roomId].push(command);
  exports.bumpRoomRevision(roomId);
};

exports.getPendingCommands = (roomId, lastCommandId) => {
  const list = roomCommands[roomId] || [];
  const now = Date.now();
  const validCommands = list.filter((cmd) => (now - new Date(cmd.issued_at).getTime()) <= 30 * 1000);
  roomCommands[roomId] = validCommands;

  if (!lastCommandId) return validCommands;
  const lastIdx = validCommands.findIndex(c => c.command_id === lastCommandId);
  if (lastIdx === -1) return validCommands;
  return validCommands.slice(lastIdx + 1);
};

exports.getCachedCommandResult = (clientCommandId) => {
  return processedClientCommands[clientCommandId] || null;
};

exports.cacheCommandResult = (clientCommandId, data) => {
  processedClientCommands[clientCommandId] = data;
};

exports.setRoomRecordingSession = (roomId, sessionId, startedAt) => {
  const meta = ensureRoomMeta(roomId);
  meta.sessionId = sessionId;
  meta.startedAt = startedAt;
  meta.revision += 1;
};