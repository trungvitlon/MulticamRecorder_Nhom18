const express = require('express');
const router = express.Router();
const authController = require('../controllers/auth.controller');
const { authenticateToken } = require('../middlewares/auth.middleware');

router.delete('/me', authenticateToken, authController.deleteAccount);

module.exports = router;