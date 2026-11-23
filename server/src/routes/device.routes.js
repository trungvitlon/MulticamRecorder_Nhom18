const express = require('express');
const router = express.Router();
const deviceController = require('../controllers/device.controller');
const { authenticateToken } = require('../middlewares/auth.middleware');

router.post('/:device_id/sync', authenticateToken, deviceController.syncDevice);

module.exports = router;