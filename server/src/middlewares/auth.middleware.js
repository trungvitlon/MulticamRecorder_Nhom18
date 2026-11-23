const jwt = require('jsonwebtoken');
const CODE = require('../constants/responseCodes');
const { sendCode } = require('../utils/response');

const JWT_SECRET = process.env.JWT_SECRET || 'multicam_secret_key_2026';

exports.authenticateToken = (req, res, next) => {
  const authHeader = req.headers['authorization'];
  const token = authHeader && authHeader.split(' ')[1];

  if (!token) {
    return sendCode(res, CODE.UNAUTHORIZED);
  }

  jwt.verify(token, JWT_SECRET, (err, user) => {
    if (err) {
      return sendCode(res, CODE.UNAUTHORIZED);
    }
    req.user = user;
    next();
  });
};

exports.requireController = (req, res, next) => {
  if (!req.user || req.user.role !== 'CONTROLLER') {
    return sendCode(res, CODE.FORBIDDEN, null, 'Chỉ tài khoản Controller mới được phép thực hiện thao tác này');
  }
  next();
};