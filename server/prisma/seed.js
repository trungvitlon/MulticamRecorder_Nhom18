require('dotenv').config();
const { PrismaClient } = require('@prisma/client');
const bcrypt = require('bcryptjs');

const prisma = new PrismaClient();

async function main() {
  console.log('🌱 Đang khởi tạo dữ liệu mẫu vào SQLite Local...');

  const controllerPass = await bcrypt.hash('Controller@123', 10);
  const remotePass = await bcrypt.hash('Password123', 10);

  // 1. Tạo tài khoản Controller duy nhất
  const controller = await prisma.user.upsert({
    where: { email: 'admin@multicam.com' },
    update: {},
    create: {
      id: 'ctrl-001',
      fullName: 'System Controller',
      email: 'admin@multicam.com',
      phoneNumber: '0900000000',
      passwordHash: controllerPass,
      role: 'CONTROLLER',
    },
  });

  // 2. Tạo 3 tài khoản Remote mẫu (Mật khẩu chung: Password123)
  const cam1 = await prisma.user.upsert({
    where: { email: 'cam1@multicam.com' },
    update: {},
    create: {
      id: 'rem-cam1',
      fullName: 'An Nguyen',
      email: 'cam1@multicam.com',
      phoneNumber: '0911111111',
      passwordHash: remotePass,
      role: 'REMOTE',
    },
  });

  const cam2 = await prisma.user.upsert({
    where: { email: 'cam2@multicam.com' },
    update: {},
    create: {
      id: 'rem-cam2',
      fullName: 'Binh Tran',
      email: 'cam2@multicam.com',
      phoneNumber: '0922222222',
      passwordHash: remotePass,
      role: 'REMOTE',
    },
  });

  const cam3 = await prisma.user.upsert({
    where: { email: 'cam3@multicam.com' },
    update: {},
    create: {
      id: 'rem-cam3',
      fullName: 'Chi Le',
      email: 'cam3@multicam.com',
      phoneNumber: '0933333333',
      passwordHash: remotePass,
      role: 'REMOTE',
    },
  });

  // 3. Tạo Device Token mẫu (phục vụ Push Notification & định danh thiết bị)
  await prisma.deviceToken.upsert({
    where: { id: `${cam1.id}_dv_android_01` },
    update: {},
    create: {
      id: `${cam1.id}_dv_android_01`,
      userId: cam1.id,
      pushToken: 'fcm_sample_token_cam1',
      platform: 'ANDROID',
      deviceName: 'Cam Trai (Samsung S23)',
      isActive: true,
    },
  });

  await prisma.deviceToken.upsert({
    where: { id: `${cam2.id}_dv_ios_02` },
    update: {},
    create: {
      id: `${cam2.id}_dv_ios_02`,
      userId: cam2.id,
      pushToken: 'apns_sample_token_cam2',
      platform: 'IOS',
      deviceName: 'Cam Phai (iPhone 15)',
      isActive: true,
    },
  });

  // 4. Tạo 1 Phòng quay mẫu đang mở (Mã phòng: HUST26)
  const room = await prisma.room.upsert({
    where: { roomCode: 'HUST26' },
    update: { status: 'OPEN' },
    create: {
      id: 'rm-sample-01',
      roomCode: 'HUST26',
      controllerId: controller.id,
      status: 'OPEN',
      serverIp: '127.0.0.1:5000',
    },
  });

  // 5. Đưa Cam 1 và Cam 2 vào sẵn phòng mẫu
  await prisma.roomParticipant.upsert({
    where: { id: 'mb-sample-01' },
    update: { status: 'READY' },
    create: {
      id: 'mb-sample-01',
      roomId: room.id,
      userId: cam1.id,
      cameraLabel: 'Cam Trai',
      lens: 'BACK',
      batteryLevel: 92,
      status: 'READY',
    },
  });

  await prisma.roomParticipant.upsert({
    where: { id: 'mb-sample-02' },
    update: { status: 'READY' },
    create: {
      id: 'mb-sample-02',
      roomId: room.id,
      userId: cam2.id,
      cameraLabel: 'Cam Phai',
      lens: 'FRONT',
      batteryLevel: 85,
      status: 'READY',
    },
  });

  console.log('✅ Khởi tạo dữ liệu mẫu thành công!');
  console.log('   - Controller : admin@multicam.com / Controller@123');
  console.log('   - Remote 1-3 : cam1@multicam.com, cam2@multicam.com, cam3@multicam.com / Password123');
  console.log('   - Phòng mẫu  : Mã mời HUST26 (đã có sẵn Cam Trai & Cam Phai)');
}

main()
  .catch((e) => {
    console.error('❌ Lỗi seed dữ liệu:', e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });