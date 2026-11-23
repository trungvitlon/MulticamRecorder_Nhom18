# 🎥 Multi-Cam Recorder

Ứng dụng đa nền tảng cho phép một máy **Controller** kết nối, giám sát trực tiếp và điều khiển đồng thời nhiều máy **Remote Camera** cùng bắt đầu và dừng quay video đồng bộ.

> **Quy tắc phân quyền cốt lõi**: Vai trò gắn theo **Tài khoản**, không gắn theo thiết bị. Hệ thống chỉ có duy nhất một tài khoản **Controller** cấp sẵn; mọi tài khoản đăng ký mới qua ứng dụng đều mặc định là **Remote**.

---

## 🛠️ Công nghệ sử dụng (Tech Stack)

* **Client (Mobile & Web)**: **Flutter (Dart)**.
  * `flutter_webrtc`: Truyền phát trực tiếp Camera từ các máy Remote lên khung lưới kiểu Google Meet và ghi hình MP4.
  * `socket_io_client`: Nhận lệnh điều khiển Start/Stop tức thì (< 1 giây) và đồng bộ trạng thái thiết bị.
  * `dio` + `flutter_secure_storage`: Giao tiếp REST API, lưu trữ Token bảo mật (Keystore/Keychain) và tự động `refresh_token` khi gặp mã lỗi `1004`.
  * `qr_flutter`: Tạo mã QR cho mã mời phòng 6 ký tự.
* **Backend Server**: **Node.js + Express + Socket.IO** (Kiến trúc Modular MVC).
* **Cơ sở dữ liệu**: **PostgreSQL Cloud (Neon.tech)** + **Prisma ORM v6** (7 bảng quan hệ có hỗ trợ `Cascade Delete`).
* **Kiểm thử & Triển khai**: `node:test` (Automated API Testing), Backend trên **Render**, Web Controller trên **Vercel**.

---

## 📂 Cấu trúc Thư mục Dự án

```text
MulticamRecorder/
├── server/                         # Backend Node.js + Express + Socket.IO + Prisma
│   ├── prisma/schema.prisma        # Định nghĩa 7 bảng PostgreSQL
│   ├── src/
│   │   ├── config/                 # Kết nối PrismaClient
│   │   ├── constants/              # Bảng mã response chuẩn ("1000", "1001"...)
│   │   ├── controllers/            # auth.controller.js, room.controller.js, device.controller.js
│   │   ├── middlewares/            # Xác thực JWT & Phân quyền Controller
│   │   ├── routes/                 # /auth, /users, /rooms, /devices
│   │   ├── socket/                 # Xử lý WebSocket phòng & WebRTC signaling
│   │   └── utils/                  # response.js, network.js, roomStateStore.js
│   ├── tests/api.test.js           # Kịch bản kiểm thử tự động toàn bộ API
│   └── server.js
│
├── client/                         # Ứng dụng Flutter (Android / iOS / Web)
│   └── lib/
│       ├── core/                   # Theme HUST Studio, ApiClient, TokenStorage, ApiConstants
│       └── features/
│           ├── auth/               # Đăng nhập, Đăng ký, OTP 120s, Quên/Đổi MK, Xóa tài khoản
│           ├── controller/         # Dashboard lưới Google Meet, Sidebar tìm kiếm, Start/Stop
│           ├── remote/             # Nhập mã, Banner Đỏ, Camera Preview, Lật cam cục bộ, Sync
│           └── room/               # RoomService (10 API Nhóm B & C)
└── .gitignore
```

---

## ✅ Các tính năng & API đã hoàn thành (19 APIs)

### Nhóm A — Xác thực và Tài khoản (9 APIs)
* `POST /auth/signup`: Đăng ký tài khoản (ép cứng vai trò `remote`, kiểm tra định dạng SĐT/mật khẩu).
* `POST /auth/verify-code`: Gửi mã OTP 6 số (giới hạn 120 giây giữa 2 lần gọi, che `masked_target`).
* `POST /auth/verify-code/check`: Xác thực OTP kích hoạt tài khoản và trả Token đăng nhập ngay.
* `POST /auth/login`: Đăng nhập đa thiết bị, gộp đăng ký thông tin thiết bị (`device_id`, `device_type`).
* `POST /auth/refresh`: Cấp lại `access_token` theo từng thiết bị riêng biệt.
* `POST /auth/password/forgot`: Đặt lại mật khẩu mới bằng OTP.
* `PUT /auth/password`: Đổi mật khẩu khi đang đăng nhập (kèm xác thực OTP).
* `POST /auth/logout`: Đăng xuất chỉ thiết bị hiện tại, không hủy phiên máy khác.
* `DELETE /users/me`: Xóa tài khoản vĩnh viễn cùng toàn bộ dữ liệu/video liên quan (chuẩn App Store & Google Play).

### Nhóm B — Phòng và Ghép nối bằng mã mời (6 APIs)
* `POST /rooms`: Controller tạo phòng phát mã mời 6 ký tự + mã QR.
* `POST /rooms/join`: Remote nhập mã 6 ký tự, bắt buộc xác nhận `grant_control: true`.
* `GET /rooms/:room_id/members`: Lấy danh sách thiết bị ban đầu có phân trang.
* `DELETE /rooms/:room_id/members/:member_id`: Controller loại máy Remote (tự xếp lệnh dừng nếu đang quay).
* `POST /rooms/:room_id/leave`: Remote chủ động rời phòng và thu hồi quyền điều khiển.
* `DELETE /rooms/:room_id`: Controller đóng phòng và vô hiệu hóa mã mời.

### Nhóm C — Đồng bộ & Điều khiển quay Start/Stop (4 APIs)
* `POST /devices/:device_id/sync`: Đồng bộ định kỳ của Remote (pin, bộ nhớ, trạng thái quay, nhận `pending_commands`, tính `clock_offset`).
* `GET /rooms/:room_id/sync`: Đồng bộ định kỳ của Controller theo `revision` (`?since=`), phát hiện máy mất kết nối qua `last_seen`.
* `POST /rooms/:room_id/recording/start`: Phát lệnh quay đồng bộ (hỗ trợ chống trùng `client_command_id`).
* `POST /rooms/:room_id/recording/stop`: Dừng quay đồng bộ toàn phòng và trả bảng tổng kết phiên quay.

---

## 🚀 Hướng dẫn Cài đặt & Chạy Local

### 1. Chạy Backend (`server/`)
```bash
cd server
npm install
```
Tạo file `.env` trong `server/` với nội dung:
```env
DATABASE_URL="postgresql://<user>:<password>@<host>/<db>?sslmode=require"
JWT_SECRET="multicam_secret_key_2026"
REFRESH_SECRET="multicam_refresh_secret_2026"
PORT=5000
```
Đẩy cấu trúc bảng lên PostgreSQL và khởi chạy Server:
```bash
npx prisma db push
node --watch server.js
```

### 2. Chạy Kiểm thử Tự động (Automated API Tests)
```bash
cd server
node --test tests/api.test.js
```

### 3. Chạy Ứng dụng Flutter (`client/`)
Mở `client/lib/core/constants/api_constants.dart` để cấu hình `baseUrl` trỏ về địa chỉ Server (Localhost, IP LAN, hoặc link Render).
```bash
cd client
flutter pub get
flutter run -d edge   # Hoặc flutter run để chạy trên điện thoại Android
```

---

## 🔑 Tài khoản Demo mặc định
* **Tài khoản Controller duy nhất**: `admin@multicam.com` / `control123`
* **Tài khoản Remote**: Tự tạo mới trực tiếp tại màn hình **Đăng ký**.