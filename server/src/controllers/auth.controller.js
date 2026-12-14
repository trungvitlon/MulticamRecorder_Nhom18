const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const fs = require('fs');
const prisma = require('../config/prisma');
const CODE = require('../constants/responseCodes');
const { sendCode } = require('../utils/response');

const JWT_SECRET = process.env.JWT_SECRET || 'multicam_secret_key_2026';
const REFRESH_SECRET = process.env.REFRESH_SECRET || 'multicam_refresh_secret_2026';

// 1. signup — POST /auth/signup
exports.signup = async (req, res) => {
  try {
    const {
      full_name,
      first_name,
      last_name,
      username,
      email,
      phone,
      date_of_birth,
      password
    } = req.body;

    const resolvedFullName =
      typeof full_name === 'string' && full_name.trim()
        ? full_name.trim()
        : (typeof first_name === 'string' && typeof last_name === 'string' && first_name.trim() && last_name.trim())
            ? `${first_name.trim()} ${last_name.trim()}`
            : '';

    // 1. Kiểm tra thiếu tham số (1002)
    if (!resolvedFullName || !phone || !password) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 2. Kiểm tra kiểu dữ liệu (1003)
    if (
      (username !== undefined && username !== null && typeof username !== 'string') ||
      (email !== undefined && email !== null && typeof email !== 'string') ||
      (date_of_birth !== undefined && date_of_birth !== null && typeof date_of_birth !== 'string') ||
      typeof phone !== 'string' ||
      typeof password !== 'string'
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    const cleanUsername = username ? username.trim().toLowerCase() : null;
    const cleanEmail = email && email.trim() ? email.toLowerCase().trim() : null;
    const cleanDob = date_of_birth && date_of_birth.trim() ? date_of_birth.trim() : null;

    // Chuẩn hóa SĐT: hỗ trợ nhập 9 số sau +84 (912 345 678 -> 0912345678) hoặc dạng 0912345678
    let cleanPhone = phone.replace(/\s+/g, '').trim();
    if (cleanPhone.startsWith('+84')) {
      cleanPhone = '0' + cleanPhone.slice(3);
    } else if (/^[1-9]\d{8}$/.test(cleanPhone)) {
      cleanPhone = '0' + cleanPhone;
    }

    // 3. Kiểm tra định dạng từng ô để báo lỗi chính xác tại ô sai
    if (cleanUsername && !/^[a-zA-Z0-9_]{3,30}$/.test(cleanUsername)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'username' }, 'Tên đăng nhập gồm 3–30 ký tự chữ, số hoặc dấu _');
    }

    const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
    if (cleanEmail && !emailRegex.test(cleanEmail)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'email' }, 'Email không đúng định dạng');
    }

    const phoneRegex = /^0\d{9}$/;
    if (!phoneRegex.test(cleanPhone)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'phone' }, 'Số điện thoại phải gồm 10 số và bắt đầu bằng 0');
    }

    const passwordRegex = /^[a-zA-Z0-9]{6,20}$/;
    if (!passwordRegex.test(password)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'password' }, 'Mật khẩu phải từ 6–20 ký tự và không chứa ký tự đặc biệt');
    }

    if (password === cleanPhone) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'password' }, 'Mật khẩu không được trùng với số điện thoại');
    }

    // 4. Kiểm tra trùng Username, Email hoặc Số điện thoại
    const orConditions = [{ phoneNumber: cleanPhone }];
    if (cleanEmail) orConditions.push({ email: cleanEmail });
    if (cleanUsername) orConditions.push({ username: cleanUsername });

    const existing = await prisma.user.findFirst({
      where: { OR: orConditions }
    });
    if (existing) {
      if (cleanUsername && existing.username === cleanUsername) {
        return sendCode(res, CODE.USER_EXISTED, { field: 'username' }, 'Tên đăng nhập đã tồn tại');
      }
      return sendCode(res, CODE.USER_EXISTED);
    }

    // 5. Tạo tài khoản mới (Luôn là REMOTE)
    const newUser = await prisma.user.create({
      data: {
        fullName: resolvedFullName,
        username: cleanUsername,
        email: cleanEmail,
        phoneNumber: cleanPhone,
        dateOfBirth: cleanDob,
        passwordHash: await bcrypt.hash(password, 10),
        role: 'REMOTE'
      }
    });

    // // 6. Tự động sinh mã OTP xác thực để sẵn sàng chuyển sang màn hình nhập mã
    // const otp = Math.floor(100000 + Math.random() * 900000).toString();
    // await prisma.otpVerification.create({
    //   data: {
    //     userId: newUser.id,
    //     target: cleanEmail,
    //     otpCode: otp,
    //     channel: 'EMAIL',
    //     expiresAt: new Date(Date.now() + 5 * 60 * 1000)
    //   }
    // });
    // console.log(`\n[SIGNUP OTP] Email: ${cleanEmail} -> Mã xác thực: ${otp}\n`);

    // 7. Trả về đúng format JSON yêu cầu
    return sendCode(res, CODE.OK, {
      user_id: newUser.id,
      email: newUser.email,
      phone: newUser.phoneNumber,
      account_role: newUser.role.toLowerCase(), // "remote"
      verify_required: '1'
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// Hàm phụ trợ: Che một phần email hoặc số điện thoại
function maskTarget(target, isEmail) {
  if (isEmail) {
    const [name, domain] = target.split('@');
    return `${name.charAt(0)}***@${domain}`;
  }
  // Số điện thoại: giữ 3 số đầu và 4 số cuối (VD: 091***5678)
  return `${target.slice(0, 3)}***${target.slice(-4)}`;
}

// 2. get_verify_code — POST /auth/verify-code
exports.getVerifyCode = async (req, res) => {
  try {
    const { email, phone, purpose } = req.body;

    // 1. Kiểm tra thiếu tham số (phải có ít nhất email hoặc phone, và bắt buộc có purpose)
    if ((!email && !phone) || !purpose) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 2. Kiểm tra kiểu dữ liệu
    if (
      (email && typeof email !== 'string') ||
      (phone && typeof phone !== 'string') ||
      typeof purpose !== 'string'
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    // 3. Kiểm tra giá trị purpose hợp lệ
    if (!['signup', 'forgot_password', 'change_password'].includes(purpose)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'purpose' }, 'purpose phải là signup hoặc forgot_password');
    }

    // 4. Tìm User theo email hoặc phone
    const isEmail = Boolean(email);
    const cleanTarget = isEmail ? email.toLowerCase().trim() : phone.trim();
    const channel = isEmail ? 'EMAIL' : 'SMS';

    const user = await prisma.user.findFirst({
      where: isEmail ? { email: cleanTarget } : { phoneNumber: cleanTarget }
    });

    if (!user) {
      return sendCode(res, CODE.USER_NOT_FOUND);
    }

    // 5. Kiểm tra giới hạn 120 giây giữa 2 lần gọi
    const latestOtp = await prisma.otpVerification.findFirst({
      where: { userId: user.id, target: cleanTarget },
      orderBy: { expiresAt: 'desc' }
    });

    if (latestOtp) {
      // Thời điểm tạo = expiresAt - 300 giây
      const createdAtMs = latestOtp.expiresAt.getTime() - 300 * 1000;
      const elapsedSec = (Date.now() - createdAtMs) / 1000;
      if (elapsedSec < 120) {
        const waitSec = Math.ceil(120 - elapsedSec);
        return sendCode(
          res,
          CODE.RATE_LIMIT,
          { retry_after: waitSec },
          `Vui lòng chờ ${waitSec} giây trước khi yêu cầu gửi lại mã`
        );
      }
    }

    // 6. Sinh mã OTP 6 số (hiệu lực 300 giây = 5 phút)
    const otp = Math.floor(100000 + Math.random() * 900000).toString();
    await prisma.otpVerification.create({
      data: {
        userId: user.id,
        target: cleanTarget,
        otpCode: otp,
        channel,
        expiresAt: new Date(Date.now() + 300 * 1000)
      }
    });

    console.log(`\n[OTP - ${purpose.toUpperCase()}] ${channel}: ${cleanTarget} -> Mã: ${otp}\n`);

    // 7. Trả về đúng format JSON yêu cầu
    return sendCode(res, CODE.OK, {
      expires_in: 300,
      masked_target: maskTarget(cleanTarget, isEmail),
      code_verify: otp
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 3. check_verify_code — POST /auth/verify-code/check (Dùng kích hoạt tài khoản sau đăng ký)
exports.checkVerifyCode = async (req, res) => {
  try {
    const { email, phone, code_verify } = req.body;

    // 1. Kiểm tra thiếu tham số (chỉ nhận email/phone và code_verify)
    if ((!email && !phone) || !code_verify) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 2. Kiểm tra kiểu dữ liệu
    if (
      (email && typeof email !== 'string') ||
      (phone && typeof phone !== 'string') ||
      typeof code_verify !== 'string'
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    // 3. Kiểm tra định dạng 6 số
    const cleanCode = code_verify.trim();
    if (!/^\d{6}$/.test(cleanCode)) {
      return sendCode(res, CODE.OTP_INVALID, null, 'Mã xác thực không đúng');
    }

    const cleanTarget = email ? email.toLowerCase().trim() : phone.trim();

    // 4. Tìm mã OTP hợp lệ gần nhất
    const record = await prisma.otpVerification.findFirst({
      where: { target: cleanTarget, otpCode: cleanCode, isUsed: false },
      orderBy: { expiresAt: 'desc' },
      include: { user: true }
    });

    if (!record || new Date() > record.expiresAt) {
      return sendCode(res, CODE.OTP_INVALID, null, 'Mã xác thực không đúng');
    }

    // 5. Đánh dấu OTP đã dùng để kích hoạt tài khoản
    await prisma.otpVerification.update({
      where: { id: record.id },
      data: { isUsed: true }
    });

    // 6. Cấp luôn Access Token & Refresh Token để vào thẳng Trang chính Remote
    const user = record.user;
    const payload = { id: user.id, email: user.email, role: user.role, fullName: user.fullName };
    const accessToken = jwt.sign(payload, JWT_SECRET, { expiresIn: '1h' });
    const refreshToken = jwt.sign({ id: user.id }, REFRESH_SECRET, { expiresIn: '30d' });

    await prisma.user.update({
      where: { id: user.id },
      data: { authToken: refreshToken }
    });

    // 7. Trả về đúng format JSON yêu cầu
    return sendCode(res, CODE.OK, {
      user_id: user.id,
      access_token: accessToken,
      refresh_token: refreshToken,
      account_role: user.role.toLowerCase(),
      active: '1'
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 4. login — POST /auth/login (Gộp đăng ký thiết bị & hỗ trợ đa thiết bị)
exports.login = async (req, res) => {
  try {
    const { email, phone, username, password, device_id, device_type, device_name, push_token } = req.body;

    // 1. Kiểm tra thiếu tham số bắt buộc
    if ((!email && !phone && !username) || !password || !device_id || device_type === undefined || !device_name) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }

    // 2. Kiểm tra kiểu dữ liệu
    const deviceTypeNum = Number(device_type);
    if (
      (email && typeof email !== 'string') ||
      (phone && typeof phone !== 'string') ||
      (username && typeof username !== 'string') ||
      typeof password !== 'string' ||
      typeof device_id !== 'string' ||
      typeof device_name !== 'string' ||
      ![1, 2, 4].includes(deviceTypeNum)
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    const platformMap = { 1: 'ANDROID', 2: 'IOS', 4: 'WEB' };
    const platform = platformMap[deviceTypeNum];

    // 3. Tìm tài khoản theo email, số điện thoại hoặc tên đăng nhập
    const isEmail = Boolean(email);
    const cleanTarget = isEmail
      ? email.toLowerCase().trim()
      : (username || phone).trim();
    const user = await prisma.user.findFirst({
      where: isEmail
        ? { email: cleanTarget }
        : {
            OR: [
              { phoneNumber: cleanTarget },
              { username: cleanTarget.toLowerCase() }
            ]
          }
    });

    if (!user) {
      return sendCode(res, CODE.USER_NOT_FOUND, null, 'Tài khoản không tồn tại');
    }

    if (user.role === 'LOCKED') {
      return sendCode(res, CODE.FORBIDDEN, null, 'Tài khoản đã bị khóa');
    }

    // 4. Kiểm tra mật khẩu
    const isMatch = await bcrypt.compare(password, user.passwordHash);
    if (!isMatch) {
      return sendCode(res, CODE.WRONG_CREDENTIALS, null, 'Sai mật khẩu');
    }

    // 5. Tạo Access Token (3600s = 1h) và Refresh Token (gắn kèm device_id)
    const payload = { id: user.id, email: user.email, role: user.role, device_id };
    const accessToken = jwt.sign(payload, JWT_SECRET, { expiresIn: '1h' });
    const refreshToken = jwt.sign({ id: user.id, device_id }, REFRESH_SECRET, { expiresIn: '30d' });

    // 6. Đăng ký / Cập nhật thiết bị vào bảng device_tokens (không xóa phiên máy khác)
    const deviceRecordId = `${user.id}_${device_id.trim()}`;
    const savedDevice = await prisma.deviceToken.upsert({
      where: { id: deviceRecordId },
      update: {
        platform,
        deviceName: device_name.trim(),
        isActive: true,
        ...(push_token ? { pushToken: push_token } : {})
      },
      create: {
        id: deviceRecordId,
        userId: user.id,
        pushToken: push_token || 'pending_push_token',
        platform,
        deviceName: device_name.trim(),
        isActive: true
      }
    });

    // Tách họ và tên từ fullName
    const nameParts = user.fullName.trim().split(' ');
    const first_name = nameParts[0] || '';
    const last_name = nameParts.slice(1).join(' ') || '';

    // 7. Trả về đúng format JSON yêu cầu
    return sendCode(res, CODE.OK, {
      user: {
        id: user.id,
        full_name: user.fullName,
        username: user.username,
        first_name,
        last_name,
        email: user.email,
        phone: user.phoneNumber
      },
      account_role: user.role.toLowerCase(), // "controller" hoặc "remote"
      access_token: accessToken,
      refresh_token: refreshToken,
      expires_in: 3600,
      device: {
        device_id: device_id.trim(),
        camera_name: savedDevice.deviceName
      }
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 5. refresh_token — POST /auth/refresh
exports.refreshToken = async (req, res) => {
  try {
    const { refresh_token } = req.body;

    // 1. Kiểm tra thiếu tham số & kiểu dữ liệu
    if (!refresh_token) return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    if (typeof refresh_token !== 'string') return sendCode(res, CODE.PARAM_TYPE_INVALID);

    // 2. Giải mã refresh_token
    let decoded;
    try {
      decoded = jwt.verify(refresh_token, REFRESH_SECRET);
    } catch {
      return sendCode(res, CODE.UNAUTHORIZED, null, 'Refresh token không hợp lệ hoặc đã hết hạn');
    }

    // 3. Kiểm tra tài khoản còn tồn tại và không bị khóa
    const user = await prisma.user.findUnique({ where: { id: decoded.id } });
    if (!user || user.role === 'LOCKED') {
      return sendCode(res, CODE.UNAUTHORIZED, null, 'Tài khoản không hợp lệ');
    }

    // 4. Nếu token gắn với device_id cụ thể -> kiểm tra thiết bị đó còn đang đăng nhập không
    if (decoded.device_id) {
      const deviceRecord = await prisma.deviceToken.findUnique({
        where: { id: `${user.id}_${decoded.device_id}` }
      });
      if (!deviceRecord || !deviceRecord.isActive) {
        return sendCode(res, CODE.UNAUTHORIZED, null, 'Phiên đăng nhập trên thiết bị này đã kết thúc');
      }
    }

    // 5. Cấp lại cặp access_token (1h) và refresh_token (30d) mới
    const payload = {
      id: user.id,
      email: user.email,
      role: user.role,
      ...(decoded.device_id ? { device_id: decoded.device_id } : {})
    };

    const newAccessToken = jwt.sign(payload, JWT_SECRET, { expiresIn: '1h' });
    const newRefreshToken = jwt.sign(
      { id: user.id, ...(decoded.device_id ? { device_id: decoded.device_id } : {}) },
      REFRESH_SECRET,
      { expiresIn: '30d' }
    );

    // 6. Trả về đúng format JSON yêu cầu
    return sendCode(res, CODE.OK, {
      access_token: newAccessToken,
      refresh_token: newRefreshToken,
      expires_in: '3600'
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 6. forgot_password — POST /auth/password/forgot
exports.forgotPassword = async (req, res) => {
  try {
    const { email, phone, code_verify, new_password } = req.body;

    // 1. Kiểm tra thiếu tham số & kiểu dữ liệu
    if ((!email && !phone) || !code_verify || !new_password) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }
    if (
      (email && typeof email !== 'string') ||
      (phone && typeof phone !== 'string') ||
      typeof code_verify !== 'string' ||
      typeof new_password !== 'string'
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    // 2. Kiểm tra định dạng mật khẩu mới (6–20 ký tự, không ký tự đặc biệt)
    if (!/^[a-zA-Z0-9]{6,20}$/.test(new_password)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'new_password' }, 'Mật khẩu mới phải từ 6–20 ký tự và không chứa ký tự đặc biệt');
    }

    const cleanTarget = email ? email.toLowerCase().trim() : phone.trim();

    // 3. Kiểm tra mã OTP
    const record = await prisma.otpVerification.findFirst({
      where: { target: cleanTarget, otpCode: code_verify.trim(), isUsed: false },
      orderBy: { expiresAt: 'desc' },
      include: { user: true }
    });

    if (!record || new Date() > record.expiresAt) {
      return sendCode(res, CODE.OTP_INVALID, null, 'Mã xác thực không đúng hoặc đã hết hạn');
    }

    if (record.user.phoneNumber && new_password === record.user.phoneNumber) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'new_password' }, 'Mật khẩu không được trùng với số điện thoại');
    }

    // 4. Cập nhật mật khẩu mới & đánh dấu OTP đã dùng
    await prisma.user.update({
      where: { id: record.userId },
      data: { passwordHash: await bcrypt.hash(new_password, 10) }
    });

    await prisma.otpVerification.update({
      where: { id: record.id },
      data: { isUsed: true }
    });

    return sendCode(res, CODE.OK, {});
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 7. change_password — PUT /auth/password (Có xác thực OTP)
exports.changePassword = async (req, res) => {
  try {
    const { old_password, new_password, code_verify } = req.body;

    if (!old_password || !new_password || !code_verify) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }
    if (
      typeof old_password !== 'string' ||
      typeof new_password !== 'string' ||
      typeof code_verify !== 'string'
    ) {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }

    if (!/^[a-zA-Z0-9]{6,20}$/.test(new_password)) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'new_password' }, 'Mật khẩu mới phải từ 6–20 ký tự và không chứa ký tự đặc biệt');
    }

    if (old_password === new_password) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'new_password' }, 'Mật khẩu mới không được trùng mật khẩu cũ');
    }

    const user = await prisma.user.findUnique({ where: { id: req.user.id } });
    if (!user) return sendCode(res, CODE.USER_NOT_FOUND);

    if (!(await bcrypt.compare(old_password, user.passwordHash))) {
      return sendCode(res, CODE.WRONG_CREDENTIALS, { field: 'old_password' }, 'Mật khẩu cũ không chính xác');
    }

    if (user.phoneNumber && new_password === user.phoneNumber) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'new_password' }, 'Mật khẩu không được trùng số điện thoại');
    }

    // Kiểm tra mã OTP của tài khoản đang đăng nhập
    const otpRecord = await prisma.otpVerification.findFirst({
      where: { userId: user.id, otpCode: code_verify.trim(), isUsed: false },
      orderBy: { expiresAt: 'desc' }
    });

    if (!otpRecord || new Date() > otpRecord.expiresAt) {
      return sendCode(res, CODE.OTP_INVALID, { field: 'code_verify' }, 'Mã xác thực không đúng hoặc đã hết hạn');
    }

    // Cập nhật mật khẩu mới & khóa mã OTP đã dùng
    await prisma.user.update({
      where: { id: user.id },
      data: { passwordHash: await bcrypt.hash(new_password, 10) }
    });

    await prisma.otpVerification.update({
      where: { id: otpRecord.id },
      data: { isUsed: true }
    });

    // Thu hồi toàn bộ refresh token của các thiết bị KHÁC, giữ nguyên thiết bị hiện tại
    if (req.user.device_id) {
      await prisma.deviceToken.updateMany({
        where: {
          userId: user.id,
          id: { not: `${user.id}_${req.user.device_id}` }
        },
        data: { isActive: false }
      });
    } else {
      await prisma.deviceToken.updateMany({
        where: { userId: user.id },
        data: { isActive: false }
      });
    }

    return sendCode(res, CODE.OK, {});
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 8. logout — POST /auth/logout (Chỉ đăng xuất đúng thiết bị hiện tại)
exports.logout = async (req, res) => {
  try {
    const targetDeviceId = (req.body && req.body.device_id) || req.user.device_id || null;

    // Nếu đang ở trong phòng -> tự động rời phòng trước
    await prisma.roomParticipant.updateMany({
      where: { userId: req.user.id, status: { in: ['READY', 'RECORDING'] } },
      data: { status: 'LEFT' }
    });

    if (targetDeviceId) {
      await prisma.deviceToken.updateMany({
        where: { id: `${req.user.id}_${targetDeviceId}` },
        data: { isActive: false }
      });
    } else {
      await prisma.user.update({
        where: { id: req.user.id },
        data: { authToken: null }
      });
    }

    return sendCode(res, CODE.OK, {});
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// Lấy thông tin hồ sơ hiện tại — GET /users/me
exports.getProfile = async (req, res) => {
  try {
    const user = await prisma.user.findUnique({
      where: { id: req.user.id },
      select: {
        id: true,
        fullName: true,
        username: true,
        email: true,
        phoneNumber: true,
        dateOfBirth: true,
        role: true
      }
    });
    if (!user) return sendCode(res, CODE.USER_NOT_FOUND);

    let deviceName = '';
    const deviceId = typeof req.query?.device_id === 'string' ? req.query.device_id.trim() : '';
    if (deviceId) {
      const deviceRecord = await prisma.deviceToken.findUnique({
        where: { id: `${req.user.id}_${deviceId}` },
        select: { deviceName: true }
      });
      deviceName = deviceRecord?.deviceName || '';
    }

    return sendCode(res, CODE.OK, {
      id: user.id,
      full_name: user.fullName,
      username: user.username || '',
      email: user.email || '',
      phone: user.phoneNumber || '',
      date_of_birth: user.dateOfBirth || '',
      role: user.role.toLowerCase(),
      device_name: deviceName
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// Cập nhật thông tin tài khoản & tên thiết bị — PUT /users/me
exports.updateProfile = async (req, res) => {
  try {
    const { full_name, username, phone, email, device_id, device_name } = req.body || {};
    const updateData = {};

    const currentUser = await prisma.user.findUnique({ where: { id: req.user.id } });
    if (!currentUser) return sendCode(res, CODE.USER_NOT_FOUND);

    if (full_name !== undefined) {
      if (typeof full_name !== 'string' || !full_name.trim()) {
        return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'full_name' }, 'Họ và tên không được để trống');
      }
      updateData.fullName = full_name.trim();
    }

    if (username !== undefined) {
      if (typeof username !== 'string') return sendCode(res, CODE.PARAM_TYPE_INVALID);
      if (currentUser.username) {
        return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'username' }, 'Tên đăng nhập đã được thiết lập và không thể thay đổi');
      }
      const cleanUsername = username.trim().toLowerCase();
      if (!/^[a-zA-Z0-9_]{3,30}$/.test(cleanUsername)) {
        return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'username' }, 'Tên đăng nhập gồm 3–30 ký tự chữ, số hoặc dấu _');
      }
      const dupUsername = await prisma.user.findFirst({
        where: { username: cleanUsername, NOT: { id: req.user.id } }
      });
      if (dupUsername) {
        return sendCode(res, CODE.USER_EXISTED, { field: 'username' }, 'Tên đăng nhập đã tồn tại');
      }
      updateData.username = cleanUsername;
    }

    if (phone !== undefined) {
      if (typeof phone !== 'string') return sendCode(res, CODE.PARAM_TYPE_INVALID);
      let cleanPhone = phone.replace(/\s+/g, '').trim();
      if (cleanPhone.startsWith('+84')) {
        cleanPhone = '0' + cleanPhone.slice(3);
      } else if (/^[1-9]\d{8}$/.test(cleanPhone)) {
        cleanPhone = '0' + cleanPhone;
      }
      if (!/^0\d{9}$/.test(cleanPhone)) {
        return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'phone' }, 'Số điện thoại phải gồm 10 số và bắt đầu bằng 0');
      }
      const dupPhone = await prisma.user.findFirst({
        where: { phoneNumber: cleanPhone, NOT: { id: req.user.id } }
      });
      if (dupPhone) {
        return sendCode(res, CODE.USER_EXISTED, { field: 'phone' }, 'Số điện thoại đã được sử dụng');
      }
      updateData.phoneNumber = cleanPhone;
    }

    if (email !== undefined) {
      if (email !== null && typeof email !== 'string') return sendCode(res, CODE.PARAM_TYPE_INVALID);
      const cleanEmail = email && email.trim() ? email.toLowerCase().trim() : null;
      if (cleanEmail) {
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail)) {
          return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'email' }, 'Email không đúng định dạng');
        }
        const dupEmail = await prisma.user.findFirst({
          where: { email: cleanEmail, NOT: { id: req.user.id } }
        });
        if (dupEmail) {
          return sendCode(res, CODE.USER_EXISTED, { field: 'email' }, 'Email đã được sử dụng');
        }
      }
      updateData.email = cleanEmail;
    }

    let savedDeviceName = '';
    if (device_name !== undefined) {
      if (typeof device_name !== 'string' || !device_name.trim()) {
        return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'device_name' }, 'Tên thiết bị không được để trống');
      }
      const cleanDeviceName = device_name.trim();
      const cleanDeviceId = typeof device_id === 'string' && device_id.trim() ? device_id.trim() : '';
      if (cleanDeviceId) {
        const devRecord = await prisma.deviceToken.upsert({
          where: { id: `${req.user.id}_${cleanDeviceId}` },
          update: { deviceName: cleanDeviceName, isActive: true },
          create: {
            id: `${req.user.id}_${cleanDeviceId}`,
            userId: req.user.id,
            pushToken: 'pending_push_token',
            platform: 'ANDROID',
            deviceName: cleanDeviceName,
            isActive: true
          }
        });
        savedDeviceName = devRecord.deviceName;
      }

      // Cập nhật luôn tên hiển thị trong phòng quay nếu thiết bị đang tham gia phòng
      await prisma.roomParticipant.updateMany({
        where: { userId: req.user.id, status: { in: ['READY', 'RECORDING'] } },
        data: { cameraLabel: cleanDeviceName }
      });
    }

    const updated = Object.keys(updateData).length > 0
      ? await prisma.user.update({ where: { id: req.user.id }, data: updateData })
      : currentUser;

    return sendCode(res, CODE.OK, {
      id: updated.id,
      full_name: updated.fullName,
      username: updated.username || '',
      email: updated.email || '',
      phone: updated.phoneNumber || '',
      date_of_birth: updated.dateOfBirth || '',
      role: updated.role.toLowerCase(),
      device_name: savedDeviceName
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};

// 9. delete_account — DELETE /users/me (Chuẩn App Store & Google Play)
exports.deleteAccount = async (req, res) => {
  try {
    const { password, confirm } = req.body || {};

    if (!password || confirm === undefined) {
      return sendCode(res, CODE.PARAM_NOT_ENOUGH);
    }
    if (typeof password !== 'string' || typeof confirm !== 'boolean') {
      return sendCode(res, CODE.PARAM_TYPE_INVALID);
    }
    if (confirm !== true) {
      return sendCode(res, CODE.PARAM_VALUE_INVALID, { field: 'confirm' }, 'Bạn phải xác nhận đồng ý xóa tài khoản');
    }

    const user = await prisma.user.findUnique({
      where: { id: req.user.id },
      include: { videos: true }
    });

    if (!user) return sendCode(res, CODE.USER_NOT_FOUND);
    if (user.role === 'CONTROLLER') {
      return sendCode(res, CODE.FORBIDDEN, null, 'Tài khoản Controller không thể xóa');
    }

    // Xóa toàn bộ file video vật lý trên ổ đĩa của user này
    for (const video of user.videos) {
      if (video.filePath && fs.existsSync(video.filePath)) {
        fs.unlinkSync(video.filePath);
      }
    }

    // Xóa vĩnh viễn user (Prisma tự động Cascade xóa mọi bảng liên quan)
    await prisma.user.delete({ where: { id: user.id } });

    return sendCode(res, CODE.OK, {
      deleted_at: new Date().toISOString()
    });
  } catch (err) {
    return sendCode(res, CODE.DB_ERROR, null, err.message);
  }
};