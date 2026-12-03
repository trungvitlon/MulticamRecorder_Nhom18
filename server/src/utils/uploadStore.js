const path = require('path');
const fs = require('fs');

// Lưu trữ các phiên upload đang hoạt động trong RAM: { upload_id: { ... } }
const uploadSessions = {};

const UPLOAD_ROOT = path.join(__dirname, '..', '..', 'uploads');
const TMP_DIR = path.join(UPLOAD_ROOT, 'tmp');
const VIDEO_DIR = path.join(UPLOAD_ROOT, 'videos');
const THUMB_DIR = path.join(UPLOAD_ROOT, 'thumbnails');

// Đảm bảo 3 thư mục lưu trữ luôn tồn tại
function ensureUploadDirs() {
  [TMP_DIR, VIDEO_DIR, THUMB_DIR].forEach((dir) => {
    if (!fs.existsSync(dir)) {
      fs.mkdirSync(dir, { recursive: true });
    }
  });
}

ensureUploadDirs();

exports.PATHS = { UPLOAD_ROOT, TMP_DIR, VIDEO_DIR, THUMB_DIR };

// Tạo phiên upload mới
exports.createSession = (sessionData) => {
  ensureUploadDirs();
  const sessionTmpDir = path.join(TMP_DIR, sessionData.upload_id);
  if (!fs.existsSync(sessionTmpDir)) {
    fs.mkdirSync(sessionTmpDir, { recursive: true });
  }

  uploadSessions[sessionData.upload_id] = {
    ...sessionData,
    tmp_dir: sessionTmpDir,
    received_chunks: new Set(),
    status: 'uploading', // 'uploading' | 'completed' | 'failed'
    created_at: new Date().toISOString()
  };

  return uploadSessions[sessionData.upload_id];
};

// Tìm phiên đang upload dở của cùng user & cùng mã SHA-256 (hỗ trợ resume khi gọi lại init_upload)
exports.findSessionBySha256 = (uploaderId, sha256) => {
  return Object.values(uploadSessions).find(
    (s) => s.uploader_id === uploaderId && s.sha256 === sha256 && s.status === 'uploading'
  ) || null;
};

exports.getSession = (uploadId) => {
  return uploadSessions[uploadId] || null;
};

// Đánh dấu đã nhận xong mảnh thứ index
exports.markChunkReceived = (uploadId, index) => {
  const session = uploadSessions[uploadId];
  if (!session) return null;
  session.received_chunks.add(Number(index));
  return session;
};

// Tính danh sách các mảnh còn thiếu (missing_chunks)
exports.getMissingChunks = (uploadId) => {
  const session = uploadSessions[uploadId];
  if (!session) return [];
  const missing = [];
  for (let i = 0; i < session.total_chunks; i++) {
    if (!session.received_chunks.has(i)) {
      missing.push(i);
    }
  }
  return missing;
};

// Tính phần trăm hoàn thành (0 - 100)
exports.getUploadPercent = (uploadId) => {
  const session = uploadSessions[uploadId];
  if (!session || session.total_chunks === 0) return 0;
  return Math.min(100, Math.round((session.received_chunks.size / session.total_chunks) * 100));
};

// Đánh dấu hoàn tất
exports.markCompleted = (uploadId) => {
  if (uploadSessions[uploadId]) {
    uploadSessions[uploadId].status = 'completed';
  }
};