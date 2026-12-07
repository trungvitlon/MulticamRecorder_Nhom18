require('dotenv').config();
const express = require('express');
const http = require('http');
const { Server } = require('socket.io');
const cors = require('cors');
const bcrypt = require('bcryptjs');

const prisma = require('./src/config/prisma');
const { getLocalIpAddress } = require('./src/utils/network');
const { sendSuccess } = require('./src/utils/response');
const authRoutes = require('./src/routes/auth.routes');
const userRoutes = require('./src/routes/user.routes');
const roomRoutes = require('./src/routes/room.routes');
const deviceRoutes = require('./src/routes/device.routes');
const setupRoomSocket = require('./src/socket/room.socket');

const app = express();
const server = http.createServer(app);
const io = new Server(server, { cors: { origin: '*', methods: ['GET', 'POST'] } });
app.set('io', io); // Cho phép các REST API đẩy lệnh tức thì qua Socket.IO
const PORT = process.env.PORT || 5000;
if (!process.env.JWT_SECRET || process.env.JWT_SECRET.length < 32) {
  throw new Error('Configure JWT_SECRET with at least 32 characters before starting the server');
}

app.use(cors());
app.use(express.json());
app.use(express.static('public'));

// Gắn các nhóm Routes chuẩn
app.use('/auth', authRoutes);
app.use('/users', userRoutes);
app.use('/rooms', roomRoutes);
app.use('/devices', deviceRoutes);

app.get('/api/status', (req, res) => {
  sendSuccess(res, 200, 'Server đang hoạt động', {
    serverIp: getLocalIpAddress(),
    port: PORT
  });
});

// Khởi tạo Socket
setupRoomSocket(io);

// Tự động tạo tài khoản Controller duy nhất
async function seedController() {
  const existing = await prisma.user.findUnique({ where: { email: 'admin@multicam.com' } });
  if (!existing) {
    await prisma.user.create({
      data: {
        id: 'ctrl-001',
        fullName: 'System Controller',
        email: 'admin@multicam.com',
        passwordHash: await bcrypt.hash('Controller@123', 10),
        role: 'CONTROLLER'
      }
    });
    console.log('✅ Đã tạo tài khoản CONTROLLER duy nhất: admin@multicam.com');
  }
}

server.listen(PORT, '0.0.0.0', async () => {
  await seedController();
  console.log(`\n🚀 SERVER CHẠY TẠI: http://${getLocalIpAddress()}:${PORT}\n`);
});