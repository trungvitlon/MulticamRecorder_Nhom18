const express = require('express');
const multer = require('multer');
const router = express.Router();
const uploadController = require('../controllers/upload.controller');
const videoController = require('../controllers/video.controller');
const { authenticateToken, requireController } = require('../middlewares/auth.middleware');

// Dùng memoryStorage (tối đa 10MB/mảnh) để kiểm tra SHA-256 nhanh trước khi ghi đĩa
const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 10 * 1024 * 1024 }
});

// 20. init_upload
router.post('/uploads', authenticateToken, uploadController.initUpload);

// 21. upload_chunk (nhận field "chunk" dạng file binary)
router.put('/uploads/:upload_id/chunks/:index', authenticateToken, upload.single('chunk'), uploadController.uploadChunk);

// 22. get_upload_status
router.get('/uploads/:upload_id', authenticateToken, uploadController.getUploadStatus);

// 23. complete_upload (có thể gửi kèm optional thumbnail .jpg)
router.post('/uploads/:upload_id/complete', authenticateToken, upload.single('thumbnail'), uploadController.completeUpload);

// 25. get_video + stream + thumbnail
router.get('/:video_id/stream', videoController.streamVideo);
router.get('/:video_id/thumbnail', videoController.getThumbnail);
router.get('/:video_id', authenticateToken, videoController.getVideo);

// 26. get_download_url (CHỈ Controller gọi được)
router.get('/:video_id/download/file', videoController.downloadFile);
router.get('/:video_id/download', authenticateToken, requireController, videoController.getDownloadUrl);

// 27. delete_video (CHỈ Controller gọi được)
router.delete('/:video_id', authenticateToken, requireController, videoController.deleteVideo);

// 28. delete_videos_bulk (CHỈ Controller gọi được)
router.post('/bulk-delete', authenticateToken, requireController, videoController.deleteVideosBulk);

// 24. get_list_videos
router.get('/', authenticateToken, videoController.getListVideos);

module.exports = router;