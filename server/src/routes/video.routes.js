const express = require('express');
const router = express.Router();
const uploadController = require('../controllers/upload.controller');
const { authenticateToken } = require('../middlewares/auth.middleware');

// 20. init_upload
router.post('/uploads', authenticateToken, uploadController.initUpload);

module.exports = router;