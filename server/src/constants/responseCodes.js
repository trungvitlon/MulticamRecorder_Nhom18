module.exports = {
  OK:                 { http: 200, code: '1000', message: 'OK' },
  DB_ERROR:           { http: 500, code: '1001', message: 'Can not connect to DB' },
  PARAM_NOT_ENOUGH:   { http: 400, code: '1002', message: 'Parameter is not enough' },
  PARAM_TYPE_INVALID: { http: 400, code: '1003', message: 'Parameter type is invalid' },

  UNAUTHORIZED:       { http: 401, code: '1004', message: 'Token is invalid or expired' },
  FORBIDDEN:          { http: 403, code: '1005', message: 'Action is not allowed' },
  USER_EXISTED:       { http: 400, code: '1006', message: 'Email/số điện thoại đã được đăng ký' },
  USER_NOT_FOUND:     { http: 404, code: '1007', message: 'User not found' },
  WRONG_CREDENTIALS:  { http: 401, code: '1008', message: 'Email or password is incorrect' },
  OTP_INVALID:        { http: 400, code: '1009', message: 'Verify code is invalid or expired' },
  PARAM_VALUE_INVALID: { http: 400, code: '1010', message: 'Parameter value is invalid' },
  RATE_LIMIT:          { http: 429, code: '1011', message: 'Vui lòng chờ 120 giây trước khi gửi lại mã' },
  ROOM_NOT_FOUND:      { http: 404, code: '1012', message: 'Mã phòng không tồn tại hoặc đã hết hạn' },
  ROOM_FULL:           { http: 400, code: '1013', message: 'Phòng đã đầy' },
  ALREADY_IN_ROOM:     { http: 400, code: '1014', message: 'Thiết bị đang ở trong một phòng khác' },

  NO_ONLINE_DEVICE:    { http: 400, code: '1015', message: 'Không có máy Remote nào đang online để quay' },
  FILE_TOO_LARGE:      { http: 413, code: '1016', message: 'File vượt quá giới hạn tối đa 1 GB' },
  UPLOAD_NOT_FOUND:    { http: 404, code: '1017', message: 'Phiên upload không tồn tại hoặc đã hết hạn' },
  VIDEO_NOT_FOUND:     { http: 404, code: '1018', message: 'Video không tồn tại hoặc đã bị xóa' }
};