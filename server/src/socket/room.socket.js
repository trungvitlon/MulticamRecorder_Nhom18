const roomStateStore = require('../utils/roomStateStore');

module.exports = (io) => {
  // Lưu danh sách socket trong từng phòng theo inviteCode
  // { "8F2A1C": { hostSocketId: "...", remotes: [ { socketId, memberId, cameraName, isCamOn, batteryLevel, lens } ] } }
  const rooms = {};

  io.on('connection', (socket) => {
    // 1. Controller mở kênh lắng nghe cho phòng đã tạo từ REST API
    socket.on('HOST_OPEN_ROOM', ({ roomCode }) => {
      const code = roomCode?.toUpperCase().trim();
      if (!code) return;

      if (!rooms[code]) {
        rooms[code] = { hostSocketId: socket.id, remotes: [] };
      } else {
        rooms[code].hostSocketId = socket.id;
      }

      socket.join(code);
      socket.roomCode = code;
      socket.isHost = true;

      // Gửi danh sách remote hiện tại cho Controller
      socket.emit('ROOM_REMOTES_SYNC', { remotes: rooms[code].remotes });
    });

    // 2. Remote kết nối vào kênh Socket của phòng
    socket.on('REMOTE_JOIN_SOCKET', ({ roomCode, memberId, cameraName, batteryLevel }) => {
      const code = roomCode?.toUpperCase().trim();
      if (!code || !rooms[code]) return;

      // Tránh trùng lặp nếu reconnect
      rooms[code].remotes = rooms[code].remotes.filter(r => r.memberId !== memberId);

      const remoteInfo = {
        socketId: socket.id,
        memberId,
        cameraName: cameraName || 'Camera',
        batteryLevel: batteryLevel || 100,
        lens: 'BACK',
        isCamOn: false // Mặc định mới vào phòng chưa bật cam -> Controller hiện background chờ
      };

      rooms[code].remotes.push(remoteInfo);
      socket.join(code);
      socket.roomCode = code;
      socket.isHost = false;
      socket.memberId = memberId;
      roomStateStore.setMemberSocketOnline(memberId, true);

      // Báo cho Controller cập nhật Grid & Danh sách
      io.to(rooms[code].hostSocketId).emit('ROOM_REMOTES_SYNC', {
        remotes: rooms[code].remotes,
        hostSocketId: rooms[code].hostSocketId
      });

      // Gửi lại socketId của Controller để Remote biết gửi WebRTC Offer tới ai
      socket.emit('HOST_INFO', { hostSocketId: rooms[code].hostSocketId });
    });

    // 3. Remote báo Bật/Tắt Camera hoặc Lật Camera
    socket.on('REMOTE_CAM_STATE', ({ isCamOn, lens }) => {
      const code = socket.roomCode;
      if (!code || !rooms[code]) return;
      const remote = rooms[code].remotes.find(r => r.socketId === socket.id);
      if (remote) {
        roomStateStore.setMemberSocketOnline(remote.memberId, true);
        if (isCamOn !== undefined) remote.isCamOn = isCamOn;
        if (lens !== undefined) remote.lens = lens;
        io.to(rooms[code].hostSocketId).emit('ROOM_REMOTES_SYNC', {
          remotes: rooms[code].remotes
        });
      }
    });

    // 3b. Remote đổi tên thiết bị khi đang ở trong phòng
    socket.on('REMOTE_RENAME', ({ cameraName }) => {
      const code = socket.roomCode;
      if (!code || !rooms[code] || !cameraName) return;
      const cleanName = String(cameraName).trim();
      if (!cleanName) return;
      const remote = rooms[code].remotes.find(r => r.socketId === socket.id);
      if (remote) {
        remote.cameraName = cleanName;
        io.to(rooms[code].hostSocketId).emit('ROOM_REMOTES_SYNC', {
          remotes: rooms[code].remotes
        });
      }
    });

    // 4. Chuyển tiếp tín hiệu WebRTC (Offer / Answer / ICE Candidate) giữa Remote <-> Controller
    socket.on('WEBRTC_SIGNAL', ({ targetSocketId, signal }) => {
      io.to(targetSocketId).emit('WEBRTC_SIGNAL', {
        fromSocketId: socket.id,
        signal
      });
    });

    // Remote chủ động rời phòng qua API leave_room
    socket.on('REMOTE_LEAVE_SOCKET', () => {
      const code = socket.roomCode;
      if (!code || !rooms[code]) return;

      rooms[code].remotes = rooms[code].remotes.filter(r => r.socketId !== socket.id);
      roomStateStore.setMemberSocketOnline(socket.memberId, false);
      socket.leave(code);
      socket.roomCode = null;

      io.to(rooms[code].hostSocketId).emit('ROOM_REMOTES_SYNC', {
        remotes: rooms[code].remotes
      });
    });

    // Controller bật/tắt camera xem trước cho toàn bộ Remote (khi chưa quay)
    socket.on('HOST_TOGGLE_ALL_CAMS', ({ turnOn }) => {
      const code = socket.roomCode;
      if (!code || !rooms[code] || !socket.isHost) return;
      io.to(code).emit('REMOTE_ALL_CAMS_CMD', { turnOn: Boolean(turnOn) });
    });

    // 5. Ngắt kết nối
    socket.on('disconnect', () => {
      const code = socket.roomCode;
      if (!code || !rooms[code]) return;

      if (!socket.isHost) {
        rooms[code].remotes = rooms[code].remotes.filter(r => r.socketId !== socket.id);
        roomStateStore.setMemberSocketOnline(socket.memberId, false);
        io.to(rooms[code].hostSocketId).emit('ROOM_REMOTES_SYNC', {
          remotes: rooms[code].remotes
        });
      }
    });
  });
};