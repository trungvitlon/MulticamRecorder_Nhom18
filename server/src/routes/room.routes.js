const express = require('express');
const router = express.Router();
const roomController = require('../controllers/room.controller');
const { authenticateToken, requireController } = require('../middlewares/auth.middleware');

// Controller lấy lịch sử các phòng đã tạo
router.get('/', authenticateToken, requireController, roomController.getRoomsHistory);

// Chỉ Controller tạo được phòng
router.post('/', authenticateToken, requireController, roomController.createRoom);

// Remote nhập mã mời vào phòng
router.post('/join', authenticateToken, roomController.joinRoom);

// Lấy danh sách thành viên trong phòng (chỉ Controller gọi)
router.get('/:room_id/members', authenticateToken, requireController, roomController.getRoomMembers);

// Remote tự rời phòng
router.post('/:room_id/leave', authenticateToken, roomController.leaveRoom);

// Controller đồng bộ trạng thái phòng định kỳ
router.get('/:room_id/sync', authenticateToken, requireController, roomController.syncRoom);

// Controller phát lệnh bắt đầu quay đồng bộ
router.post('/:room_id/recording/start', authenticateToken, requireController, roomController.startRecording);

// Controller phát lệnh dừng quay đồng bộ
router.post('/:room_id/recording/stop', authenticateToken, requireController, roomController.stopRecording);

// Controller loại một máy Remote khỏi phòng
router.delete('/:room_id/members/:member_id', authenticateToken, requireController, roomController.kickMember);

// Controller đóng phòng và vô hiệu hóa mã mời
router.delete('/:room_id', authenticateToken, requireController, roomController.closeRoom);

module.exports = router;