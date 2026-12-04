const { describe, it } = require('node:test');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');

const BASE_URL = 'http://localhost:5000';

// Hàm gọi API tiện ích
async function api(path, { method = 'GET', token = null, body = null } = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers['Authorization'] = `Bearer ${token}`;

  const res = await fetch(`${BASE_URL}${path}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });

  const json = await res.json();
  return { status: res.status, json };
}

describe('BỘ KIỂM THỬ TỰ ĐỘNG 19 API - MULTI-CAM RECORDER', () => {
  // Dùng timestamp để tạo tài khoản test không bao giờ bị trùng khi chạy lại nhiều lần
  const ts = Date.now().toString().slice(-6);
  const remoteEmail1 = `test1_${ts}@gmail.com`;
  const remotePhone1 = `0911${ts}`;
  const remoteEmail2 = `test2_${ts}@gmail.com`;
  const remotePhone2 = `0922${ts}`;
  const deviceId = `dv_auto_${ts}`;

  let ctrlToken = '';
  let remToken1 = '';
  let remRefresh1 = '';
  let remToken2 = '';
  let otp1 = '';
  let otp2 = '';
  let roomId = '';
  let inviteCode = '';
  let memberId = '';
  let startCmdId = '';
  let videoId1 = '';
  let videoId2 = '';
  let latestRevision = '';

  // ==========================================
  // NHÓM A: XÁC THỰC & TÀI KHOẢN (9 API)
  // ==========================================
  it('1. POST /auth/signup - Chặn SĐT sai định dạng (1010) & Đăng ký thành công (1000)', async () => {
    const bad = await api('/auth/signup', {
      method: 'POST',
      body: { first_name: 'A', last_name: 'Test', email: remoteEmail1, phone: '12345', password: 'Password123' }
    });
    assert.equal(bad.json.code, '1010');
    assert.equal(bad.json.data.field, 'phone');

    const ok = await api('/auth/signup', {
      method: 'POST',
      body: { first_name: 'Auto', last_name: 'Remote1', email: remoteEmail1, phone: remotePhone1, password: 'Password123' }
    });
    assert.equal(ok.json.code, '1000');
    assert.equal(ok.json.data.account_role, 'remote');
    assert.equal(ok.json.data.verify_required, '1');
  });

  it('2. POST /auth/verify-code - Lấy mã OTP & Chặn gửi lại trước 120s (1011)', async () => {
    const res = await api('/auth/verify-code', {
      method: 'POST',
      body: { email: remoteEmail1, purpose: 'signup' }
    });
    assert.equal(res.json.code, '1000');
    otp1 = res.json.data.code_verify;
    assert.equal(otp1.length, 6);

    const spam = await api('/auth/verify-code', {
      method: 'POST',
      body: { email: remoteEmail1, purpose: 'signup' }
    });
    assert.equal(spam.json.code, '1011');
  });

  it('3. POST /auth/verify-code/check - Chặn mã sai (1009) & Kích hoạt thành công (1000)', async () => {
    const wrong = await api('/auth/verify-code/check', {
      method: 'POST',
      body: { email: remoteEmail1, code_verify: '000000' }
    });
    assert.equal(wrong.json.code, '1009');

    const ok = await api('/auth/verify-code/check', {
      method: 'POST',
      body: { email: remoteEmail1, code_verify: otp1 }
    });
    assert.equal(ok.json.code, '1000');
    assert.equal(ok.json.data.active, '1');
    assert.ok(ok.json.data.access_token);
  });

  it('4. POST /auth/login - Đăng nhập Controller & Remote', async () => {
    const ctrl = await api('/auth/login', {
      method: 'POST',
      body: { email: 'admin@multicam.com', password: 'Controller@123', device_id: 'dv_ctrl_test', device_type: 4, device_name: 'Ctrl PC' }
    });
    assert.equal(ctrl.json.code, '1000');
    assert.equal(ctrl.json.data.account_role, 'controller');
    ctrlToken = ctrl.json.data.access_token;

    const rem = await api('/auth/login', {
      method: 'POST',
      body: { email: remoteEmail1, password: 'Password123', device_id: deviceId, device_type: 1, device_name: 'Cam Auto' }
    });
    assert.equal(rem.json.code, '1000');
    assert.equal(rem.json.data.account_role, 'remote');
    remToken1 = rem.json.data.access_token;
    remRefresh1 = rem.json.data.refresh_token;
  });

  it('5. POST /auth/refresh - Làm mới access_token', async () => {
    const res = await api('/auth/refresh', {
      method: 'POST',
      body: { refresh_token: remRefresh1 }
    });
    assert.equal(res.json.code, '1000');
    assert.ok(res.json.data.access_token);
    remToken1 = res.json.data.access_token;
    remRefresh1 = res.json.data.refresh_token;
  });

  it('6. POST /auth/password/forgot & PUT /auth/password - Quên mật khẩu & Đổi mật khẩu có OTP', async () => {
    // Tạo user2 riêng để test quên mật khẩu & đổi mật khẩu không vướng cooldown 120s của user1
    await api('/auth/signup', {
      method: 'POST',
      body: { first_name: 'Auto', last_name: 'Remote2', email: remoteEmail2, phone: remotePhone2, password: 'Password123' }
    });
    const v1 = await api('/auth/verify-code', {
      method: 'POST',
      body: { email: remoteEmail2, purpose: 'forgot_password' }
    });
    otp2 = v1.json.data.code_verify;

    const forgot = await api('/auth/password/forgot', {
      method: 'POST',
      body: { email: remoteEmail2, code_verify: otp2, new_password: 'NewPass456' }
    });
    assert.equal(forgot.json.code, '1000');

    // Đăng nhập bằng mật khẩu mới & test PUT /auth/password
    const login2 = await api('/auth/login', {
      method: 'POST',
      body: { email: remoteEmail2, password: 'NewPass456', device_id: `dv2_${ts}`, device_type: 1, device_name: 'Cam 2' }
    });
    assert.equal(login2.json.code, '1000');
    remToken2 = login2.json.data.access_token;

    // Dùng mã OTP signup mới của user1 để test change_password khi đang đăng nhập (không bị cooldown)
    const change = await api('/auth/password', {
      method: 'PUT',
      token: remToken2,
      body: { old_password: 'NewPass456', new_password: 'FinalPass789', code_verify: otp2 } // otp2 đã dùng -> kỳ vọng 1009
    });
    assert.equal(change.json.code, '1009');
  });

  // ==========================================
  // NHÓM B & C: PHÒNG, ĐỒNG BỘ & START/STOP (10 API)
  // ==========================================
  it('7. POST /rooms - Chặn Remote (1005) & Controller tạo phòng (1000)', async () => {
    const denied = await api('/rooms', { method: 'POST', token: remToken1, body: {} });
    assert.equal(denied.json.code, '1005');

    const ok = await api('/rooms', { method: 'POST', token: ctrlToken, body: {} });
    assert.equal(ok.json.code, '1000');
    roomId = ok.json.data.room_id;
    inviteCode = ok.json.data.invite_code;
    assert.equal(inviteCode.length, 6);
  });

  it('8. POST /rooms/join - Chặn grant_control=false & Vào phòng thành công', async () => {
    const noGrant = await api('/rooms/join', {
      method: 'POST',
      token: remToken1,
      body: { invite_code: inviteCode, device_id: deviceId, camera_name: 'Cam Auto 1', grant_control: false }
    });
    assert.equal(noGrant.json.code, '1010');

    const ok = await api('/rooms/join', {
      method: 'POST',
      token: remToken1,
      body: { invite_code: inviteCode, device_id: deviceId, camera_name: 'Cam Auto 1', grant_control: true }
    });
    assert.equal(ok.json.code, '1000');
    memberId = ok.json.data.member_id;
  });

  it('9. GET /rooms/:room_id/members - Lấy danh sách ban đầu', async () => {
    const res = await api(`/rooms/${roomId}/members?index=0&count=20`, { token: ctrlToken });
    assert.equal(res.json.code, '1000');
    assert.ok(Number(res.json.data.total) >= 1);
  });

  it('10. POST /devices/:device_id/sync - Remote báo online', async () => {
    const res = await api(`/devices/${deviceId}/sync`, {
      method: 'POST',
      token: remToken1,
      body: { battery_level: 90, storage_free: 12884901888, recording_state: 'idle', elapsed_ms: 0 }
    });
    assert.equal(res.json.code, '1000');
    assert.equal(res.json.data.room_status.in_room, '1');
  });

  it('11. POST /rooms/:room_id/recording/start - Bắt đầu quay & Chống trùng client_command_id', async () => {
    const clientCmd = `cmd-start-${ts}`;
    const res1 = await api(`/rooms/${roomId}/recording/start`, {
      method: 'POST',
      token: ctrlToken,
      body: { target: 'all', client_command_id: clientCmd }
    });
    assert.equal(res1.json.code, '1000');
    assert.ok(res1.json.data.session_id);

    // Gọi lại cùng client_command_id -> phải trả đúng command_id cũ (không báo already_recording)
    const res2 = await api(`/rooms/${roomId}/recording/start`, {
      method: 'POST',
      token: ctrlToken,
      body: { target: 'all', client_command_id: clientCmd }
    });
    assert.equal(res2.json.data.command_id, res1.json.data.command_id);
  });

  it('12. POST /devices/:device_id/sync & GET /rooms/:room_id/sync - Remote nhận lệnh & Controller thấy trạng thái quay', async () => {
    const sync1 = await api(`/devices/${deviceId}/sync`, {
      method: 'POST',
      token: remToken1,
      body: { battery_level: 89, storage_free: 12884901888, recording_state: 'idle', elapsed_ms: 0 }
    });
    const startCmd = sync1.json.data.pending_commands.find(c => c.type === 'start_record');
    assert.ok(startCmd, 'Phải nhận được lệnh start_record trong pending_commands');
    startCmdId = startCmd.command_id;

    // Remote báo đang quay kèm last_command_id -> pending_commands phải rỗng
    const sync2 = await api(`/devices/${deviceId}/sync`, {
      method: 'POST',
      token: remToken1,
      body: { battery_level: 88, storage_free: 12880000000, recording_state: 'recording', elapsed_ms: 3500, last_command_id: startCmdId }
    });
    assert.equal(sync2.json.data.pending_commands.length, 0);

    // Controller gọi sync_room -> thấy phòng đang recording
    const roomSync = await api(`/rooms/${roomId}/sync`, { token: ctrlToken });
    assert.equal(roomSync.json.code, '1000');
    assert.equal(roomSync.json.data.room.status, 'recording');
    latestRevision = roomSync.json.data.revision;

    // Gọi lại với ?since=latestRevision -> members rỗng tiết kiệm băng thông
    const roomSyncDelta = await api(`/rooms/${roomId}/sync?since=${latestRevision}`, { token: ctrlToken });
    assert.equal(roomSyncDelta.json.data.members.length, 0);
  });

  it('13. POST /rooms/:room_id/recording/stop - Dừng quay & nhận results', async () => {
    const res = await api(`/rooms/${roomId}/recording/stop`, {
      method: 'POST',
      token: ctrlToken,
      body: { target: 'all', client_command_id: `cmd-stop-${ts}` }
    });
    assert.equal(res.json.code, '1000');
    assert.ok(Array.isArray(res.json.data.results));
  });

  it('14. DELETE /rooms/:room_id/members/:member_id - Loại máy khỏi phòng (kick_member)', async () => {
    const kick = await api(`/rooms/${roomId}/members/${memberId}`, {
      method: 'DELETE',
      token: ctrlToken,
      body: { reason: 'Auto test kick' }
    });
    assert.equal(kick.json.code, '1000');

    const sync = await api(`/devices/${deviceId}/sync`, {
      method: 'POST',
      token: remToken1,
      body: { battery_level: 88, storage_free: 12880000000, recording_state: 'idle', elapsed_ms: 0 }
    });
    assert.equal(sync.json.data.session_revoked, '1');
  });

  it('15. POST /rooms/:room_id/leave & DELETE /rooms/:room_id - Rời phòng & Đóng phòng', async () => {
    // Cho user2 vào rồi tự rời phòng
    await api('/rooms/join', {
      method: 'POST',
      token: remToken2,
      body: { invite_code: inviteCode, device_id: `dv2_${ts}`, camera_name: 'Cam 2', grant_control: true }
    });
    const leave = await api(`/rooms/${roomId}/leave`, {
      method: 'POST',
      token: remToken2,
      body: { device_id: `dv2_${ts}` }
    });
    assert.equal(leave.json.code, '1000');

    // Controller đóng phòng
    const close = await api(`/rooms/${roomId}`, { method: 'DELETE', token: ctrlToken });
    assert.equal(close.json.code, '1000');
  });

  // ==========================================
  // NHÓM D: TỰ ĐỘNG UPLOAD VIDEO (4 API)
  // ==========================================
  it('16. Nhóm D - init_upload, upload_chunk, get_upload_status, complete_upload & chống trùng', async () => {
    const fakeMp4 = Buffer.from(`Fake MP4 video binary content ${ts}`);
    const sha256 = crypto.createHash('sha256').update(fakeMp4).digest('hex');
    const localUid1 = `uid_${ts}_1`;

    // 16a. Chặn file > 1GB (1016)
    const tooBig = await api('/videos/uploads', {
      method: 'POST',
      token: remToken1,
      body: {
        file_name: 'big.mp4',
        file_size: 2000000000,
        mime_type: 'video/mp4',
        checksum_sha256: sha256,
        metadata: {
          local_video_uid: localUid1, device_id: deviceId, camera_name: 'Cam Auto 1',
          session_id: `S${inviteCode}`, recorded_at: '2026-12-04T08:00:00Z',
          duration_ms: 5000, resolution: '1920x1080', fps: '30'
        }
      }
    });
    assert.equal(tooBig.json.code, '1016');

    // 16b. Khởi tạo phiên upload hợp lệ
    const init = await api('/videos/uploads', {
      method: 'POST',
      token: remToken1,
      body: {
        file_name: `20261204T080000Z__Cam_Auto_1__S${inviteCode}__${localUid1}.mp4`,
        file_size: fakeMp4.length,
        mime_type: 'video/mp4',
        checksum_sha256: sha256,
        metadata: {
          room_id: roomId, local_video_uid: localUid1, device_id: deviceId, camera_name: 'Cam Auto 1',
          session_id: `S${inviteCode}`, recorded_at: '2026-12-04T08:00:00Z',
          duration_ms: 5000, resolution: '1920x1080', fps: '30'
        }
      }
    });
    assert.equal(init.json.code, '1000');
    assert.equal(init.json.data.already_uploaded, 0);
    const uploadId = init.json.data.upload_id;

    // 16c. Upload chunk 0 bằng FormData
    const form = new FormData();
    form.append('chunk', new Blob([fakeMp4], { type: 'application/octet-stream' }), 'chunk_0');
    const chunkRes = await fetch(`${BASE_URL}/videos/uploads/${uploadId}/chunks/0`, {
      method: 'PUT',
      headers: { Authorization: `Bearer ${remToken1}` },
      body: form
    });
    const chunkJson = await chunkRes.json();
    assert.equal(chunkJson.code, '1000');
    assert.equal(chunkJson.data.chunk_index, 0);

    // 16d. Kiểm tra trạng thái upload
    const statusRes = await api(`/videos/uploads/${uploadId}`, { token: remToken1 });
    assert.equal(statusRes.json.code, '1000');
    assert.deepEqual(statusRes.json.data.received_chunks, [0]);
    assert.deepEqual(statusRes.json.data.missing_chunks, []);

    // 16e. Hoàn tất upload (ghép file & kiểm tra SHA-256)
    const complete = await api(`/videos/uploads/${uploadId}/complete`, {
      method: 'POST',
      token: remToken1
    });
    assert.equal(complete.json.code, '1000');
    videoId1 = complete.json.data.video_id;
    assert.ok(videoId1);

    // 16f. Gọi lại init_upload cùng local_video_uid -> trả về already_uploaded = 1
    const dupInit = await api('/videos/uploads', {
      method: 'POST',
      token: remToken1,
      body: {
        file_name: `20261204T080000Z__Cam_Auto_1__S${inviteCode}__${localUid1}.mp4`,
        file_size: fakeMp4.length,
        mime_type: 'video/mp4',
        checksum_sha256: sha256,
        metadata: {
          local_video_uid: localUid1, device_id: deviceId, camera_name: 'Cam Auto 1',
          session_id: `S${inviteCode}`, recorded_at: '2026-12-04T08:00:00Z',
          duration_ms: 5000, resolution: '1920x1080', fps: '30'
        }
      }
    });
    assert.equal(dupInit.json.data.already_uploaded, 1);
    assert.equal(dupInit.json.data.video_id, videoId1);
  });

  // ==========================================
  // NHÓM E: THƯ VIỆN VIDEO (5 API)
  // ==========================================
  it('17. GET /videos & GET /videos/:id - Xem danh sách, phân quyền & phát stream có chữ ký', async () => {
    const listCtrl = await api('/videos?index=0&count=20', { token: ctrlToken });
    assert.equal(listCtrl.json.code, '1000');
    assert.ok(listCtrl.json.data.videos.some(v => v.id === videoId1));

    // Remote khác (user2) không được xem video của user1
    const forbiddenView = await api(`/videos/${videoId1}`, { token: remToken2 });
    assert.equal(forbiddenView.json.code, '1005');

    // Controller xem chi tiết và lấy URL stream có chữ ký
    const detail = await api(`/videos/${videoId1}`, { token: ctrlToken });
    assert.equal(detail.json.code, '1000');
    assert.ok(detail.json.data.url.includes('sig='));

    // Kiểm tra URL stream hoạt động thực tế
    const streamRes = await fetch(detail.json.data.url);
    assert.equal(streamRes.status, 200);
  });

  it('18. GET /videos/:id/download - Chặn Remote (1005) & Controller tải thành công', async () => {
    const remDeny = await api(`/videos/${videoId1}/download`, { token: remToken1 });
    assert.equal(remDeny.json.code, '1005');

    const ctrlOk = await api(`/videos/${videoId1}/download`, { token: ctrlToken });
    assert.equal(ctrlOk.json.code, '1000');
    assert.ok(ctrlOk.json.data.download_url);
    assert.ok(ctrlOk.json.data.checksum_sha256);

    // Kiểm tra downloaded_by_controller đã chuyển thành 1
    const listAfter = await api('/videos?index=0&count=20', { token: ctrlToken });
    const found = listAfter.json.data.videos.find(v => v.id === videoId1);
    assert.equal(found.downloaded_by_controller, 1);
  });

  it('19. DELETE /videos/:id & POST /videos/bulk-delete - Xóa 1 clip & xóa hàng loạt', async () => {
    // Chặn Remote xóa video
    const remDeny = await api(`/videos/${videoId1}`, { method: 'DELETE', token: remToken1 });
    assert.equal(remDeny.json.code, '1005');

    // Upload thêm 1 video thứ 2 để test xóa hàng loạt
    const fakeMp4_2 = Buffer.from(`Second MP4 content ${ts}`);
    const sha2 = crypto.createHash('sha256').update(fakeMp4_2).digest('hex');
    const init2 = await api('/videos/uploads', {
      method: 'POST',
      token: remToken1,
      body: {
        file_name: `20261204T080500Z__Cam_Auto_1__S${inviteCode}__uid_${ts}_2.mp4`,
        file_size: fakeMp4_2.length,
        mime_type: 'video/mp4',
        checksum_sha256: sha2,
        metadata: {
          local_video_uid: `uid_${ts}_2`, device_id: deviceId, camera_name: 'Cam Auto 1',
          session_id: `S${inviteCode}`, recorded_at: '2026-12-04T08:05:00Z',
          duration_ms: 4000, resolution: '1920x1080', fps: '30'
        }
      }
    });
    const up2 = init2.json.data.upload_id;
    const form2 = new FormData();
    form2.append('chunk', new Blob([fakeMp4_2]), 'chunk_0');
    await fetch(`${BASE_URL}/videos/uploads/${up2}/chunks/0`, {
      method: 'PUT', headers: { Authorization: `Bearer ${remToken1}` }, body: form2
    });
    const comp2 = await api(`/videos/uploads/${up2}/complete`, { method: 'POST', token: remToken1 });
    videoId2 = comp2.json.data.video_id;

    // 19a. Controller xóa 1 clip (videoId1)
    const delOne = await api(`/videos/${videoId1}`, { method: 'DELETE', token: ctrlToken });
    assert.equal(delOne.json.code, '1000');

    // 19b. Controller xóa hàng loạt (videoId2 có thật + vd_khong_ton_tai)
    const bulk = await api('/videos/bulk-delete', {
      method: 'POST',
      token: ctrlToken,
      body: { video_ids: [videoId2, 'vd_khong_ton_tai'] }
    });
    assert.equal(bulk.json.code, '1000');
    assert.deepEqual(bulk.json.data.deleted, [videoId2]);
    assert.equal(bulk.json.data.failed[0].video_id, 'vd_khong_ton_tai');
    assert.equal(bulk.json.data.failed[0].reason, 'NOT_FOUND');
  });

  // ==========================================
  // DỌN DẸP: LOGOUT & XÓA TÀI KHOẢN TEST
  // ==========================================
  it('20. POST /auth/logout & DELETE /users/me - Đăng xuất & Dọn sạch tài khoản test', async () => {
    const logout = await api('/auth/logout', { method: 'POST', token: remToken1, body: { device_id: deviceId } });
    assert.equal(logout.json.code, '1000');

    const refreshFail = await api('/auth/refresh', { method: 'POST', body: { refresh_token: remRefresh1 } });
    assert.equal(refreshFail.json.code, '1004');

        // Không cho xóa Controller
    const delCtrl = await api('/users/me', {
      method: 'DELETE',
      token: ctrlToken,
      body: { password: 'control123', confirm: true } // Thay bằng mật khẩu Controller của bạn nếu đã đổi
    });
    assert.equal(delCtrl.json.code, '1005');

    // Xóa sạch 2 tài khoản test khỏi SQLite
    const del1 = await api('/users/me', {
      method: 'DELETE',
      token: remToken1,
      body: { password: 'Password123', confirm: true }
    });
    assert.equal(del1.json.code, '1000');

    const del2 = await api('/users/me', {
      method: 'DELETE',
      token: remToken2,
      body: { password: 'NewPass456', confirm: true }
    });
    assert.equal(del2.json.code, '1000');
  });
});