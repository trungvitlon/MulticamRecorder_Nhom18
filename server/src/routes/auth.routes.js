const express = require('express');
const router = express.Router();
const authController = require('../controllers/auth.controller');
const { authenticateToken } = require('../middlewares/auth.middleware');

router.post('/signup', authController.signup);
router.post('/verify-code', authController.getVerifyCode);
router.post('/verify-code/check', authController.checkVerifyCode);
router.post('/login', authController.login);
router.post('/refresh', authController.refreshToken);
router.post('/password/forgot', authController.forgotPassword);
router.put('/password', authenticateToken, authController.changePassword);
router.post('/logout', authenticateToken, authController.logout);

module.exports = router;