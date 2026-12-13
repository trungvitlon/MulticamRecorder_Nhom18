# 🎥 Multi-Cam Recorder

Ứng dụng đa nền tảng cho phép một máy **Controller** kết nối, giám sát trực tiếp và điều khiển đồng thời nhiều máy **Remote Camera** cùng bật camera xem trước, bắt đầu/dừng quay video đồng bộ, tự động upload lên server và quản lý trong Thư viện video.

> **Quy tắc phân quyền cốt lõi**: Vai trò gắn theo **Tài khoản**, không gắn theo thiết bị. Hệ thống chỉ có duy nhất một tài khoản **Controller** cấp sẵn; mọi tài khoản đăng ký mới qua ứng dụng đều mặc định là **Remote**.

---

## 🛠️ Công nghệ sử dụng (Tech Stack)

* **Client (Mobile & Web)**: **Flutter (Dart)**
  * `flutter_webrtc`: Truyền phát trực tiếp Camera từ các máy Remote lên khung lưới kiểu Google Meet và ghi hình MP4 trên thiết bị di động.
  * `socket_io_client`: Nhận lệnh điều khiển Start/Stop tức thì (< 1 giây), bật/tắt camera xem trước toàn phòng và đồng bộ trạng thái thiết bị.
  * `dio` + `flutter_secure_storage`: Giao tiếp REST API, lưu trữ Token bảo mật (Keystore/Keychain) và tự động `refresh_token` khi gặp mã lỗi `1004`.
  * `video_player`, `crypto`, `path_provider`, `shared_preferences`: Cắt mảnh upload 5 MB kèm SHA-256, đánh dấu `.uploaded`, phát lại & cache danh sách thư viện video.
  * `qr_flutter`: Tạo mã QR cho mã mời phòng 6 ký tự.
* **Backend Server**: **Node.js + Express + Socket.IO + Multer** (Kiến trúc Modular MVC).
* **Cơ sở dữ liệu**: **SQLite Local** (`file:./multicam.db`) + **Prisma ORM v6** (7 bảng quan hệ có hỗ trợ `Cascade Delete`).
* **Kiểm thử & Triển khai**: `node:test` (Automated API Testing — 20 kịch bản cho 28 API), Backend trên **Render**, Web Controller trên **Vercel**, App quay trên **Android APK**.

---

## 📂 Cấu trúc Thư mục Dự án

```text
MulticamRecorder/
├── server/                         # Backend Node.js + Express + Socket.IO + Prisma
│   ├── prisma/
│   │   ├── schema.prisma           # Định nghĩa 7 bảng SQLite quan hệ
│   │   └── seed.js                 # Tạo tài khoản Controller & Remote mẫu
│   ├── src/
│   │   ├── config/                 # Kết nối PrismaClient
│   │   ├── constants/              # Bảng mã response chuẩn ("1000", "1001"...)
│   │   ├── controllers/            # auth, room, device, upload, video controller
│   │   ├── middlewares/            # Xác thực JWT & Phân quyền Controller
│   │   ├── routes/                 # /auth, /users, /rooms, /devices, /videos
│   │   ├── socket/                 # Xử lý WebSocket phòng, điều khiển cam & WebRTC signaling
│   │   ├── uploads/                # Lưu file chunk tạm (tmp/), video (.mp4) & thumbnail (.jpg)
│   │   └── utils/                  # response.js, network.js, roomStateStore.js, uploadStore.js
│   ├── tests/api.test.js           # Kịch bản kiểm thử tự động 28 API
│   └── server.js
│
├── client/                         # Ứng dụng Flutter (Android / iOS / Web)
│   └── lib/
│       ├── core/                   # Theme HUST Studio, ApiClient, TokenStorage, ApiConstants
│       └── features/
│           ├── auth/               # Đăng nhập, Đăng ký, OTP 120s, Quên/Đổi MK, Xóa tài khoản
│           ├── controller/         # Dashboard lưới Google Meet, Sidebar, Studio Control Dock
│           ├── remote/             # Nhập mã, Banner Đỏ, Camera Preview, Ghi MP4 & Sync
│           ├── room/               # RoomService (10 API Nhóm B & C)
│           └── videos/             # UploadManager, VideoService, Thư viện & Trình phát video
└── README.md
```

---

## ✅ Các tính năng & API đã hoàn thành (28 APIs)

### Nhóm A — Xác thực và Tài khoản (9 APIs)
* `POST /auth/signup`: Đăng ký tài khoản (ép cứng vai trò `remote`, kiểm tra định dạng SĐT/email/mật khẩu).
* `POST /auth/verify-code`: Gửi mã OTP 6 số (giới hạn 120 giây giữa 2 lần gọi, che `masked_target`).
* `POST /auth/verify-code/check`: Xác thực OTP kích hoạt tài khoản và trả Token đăng nhập ngay.
* `POST /auth/login`: Đăng nhập đa thiết bị, gộp đăng ký thông tin thiết bị (`device_id`, `device_type`).
* `POST /auth/refresh`: Cấp lại `access_token` theo từng thiết bị riêng biệt.
* `POST /auth/password/forgot`: Đặt lại mật khẩu mới bằng OTP.
* `PUT /auth/password`: Đổi mật khẩu khi đang đăng nhập (`old_password`, `new_password`) và thu hồi refresh token các thiết bị khác.
* `POST /auth/logout`: Đăng xuất chỉ thiết bị hiện tại, không hủy phiên máy khác.
* `DELETE /users/me`: Xóa tài khoản vĩnh viễn cùng toàn bộ video liên quan (chặn tài khoản Controller).

### Nhóm B — Phòng và Ghép nối bằng mã mời (6 APIs)
* `POST /rooms`: Controller tạo phòng phát mã mời 6 ký tự + mã QR.
* `POST /rooms/join`: Remote nhập mã 6 ký tự, bắt buộc xác nhận `grant_control: true`.
* `GET /rooms/:room_id/members`: Lấy danh sách thiết bị ban đầu có phân trang.
* `DELETE /rooms/:room_id/members/:member_id`: Controller loại máy Remote (tự xếp lệnh dừng nếu đang quay).
* `POST /rooms/:room_id/leave`: Remote chủ động rời phòng và thu hồi quyền điều khiển.
* `DELETE /rooms/:room_id`: Controller đóng phòng và vô hiệu hóa mã mời.

### Nhóm C — Đồng bộ & Điều khiển quay Start/Stop (4 APIs)
* `POST /devices/:device_id/sync`: Đồng bộ định kỳ của Remote (pin, bộ nhớ, trạng thái quay/upload, nhận `pending_commands`, tính `clock_offset`).
* `GET /rooms/:room_id/sync`: Đồng bộ định kỳ của Controller theo `revision` (`?since=`), phát hiện máy mất kết nối qua `last_seen`.
* `POST /rooms/:room_id/recording/start`: Phát lệnh quay đồng bộ (hỗ trợ chống trùng `client_command_id`, nhận diện online qua Socket.IO & `sync_device`).
* `POST /rooms/:room_id/recording/stop`: Dừng quay đồng bộ toàn phòng và trả bảng tổng kết phiên quay.

### Nhóm D — Tự động upload lên server (4 APIs)
* `POST /videos/uploads`: Khởi tạo phiên upload (tối đa 1 GB, kiểm tra trùng theo `local_video_uid` + `checksum_sha256`).
* `PUT /videos/uploads/:upload_id/chunks/:index`: Upload từng mảnh 5 MB kèm `chunk_checksum` và thử lại tối đa 3 lần khi lỗi.
* `GET /videos/uploads/:upload_id`: Kiểm tra `received_chunks` / `missing_chunks` để tiếp tục upload sau khi mất mạng.
* `POST /videos/uploads/:upload_id/complete`: Ghép mảnh, kiểm tra SHA-256 toàn file, tạo bản ghi `Video` và đánh dấu `upload_state = uploaded`.

### Nhóm E — Thư viện video trên server (5 APIs)
* `GET /videos`: Lấy danh sách video phân trang (`index`, `count`), lọc theo `session_id` / `device_id` (Controller xem toàn bộ phòng, Remote chỉ xem clip mình quay).
* `GET /videos/:video_id`: Lấy chi tiết video kèm URL stream có chữ ký & thời hạn (hỗ trợ HTTP `206 Partial Content` để tua).
* `GET /videos/:video_id/download`: Cấp link tải có chữ ký (chỉ Controller, tải tuần tự từng clip, đánh dấu `downloaded_by_controller = 1`).
* `DELETE /videos/:video_id`: Xóa một clip trên server (chỉ Controller).
* `POST /videos/bulk-delete`: Xóa hàng loạt tối đa 50 clip cùng lúc (chỉ Controller).

---

## 🚀 Hướng dẫn Cài đặt & Chạy Local

### 1. Chạy Backend (`server/`)
```bash
cd server
npm install
```
Tạo file `.env` trong `server/` với nội dung:
```env
DATABASE_URL="file:./multicam.db"
JWT_SECRET="multicam_secret_key_2026"
PORT=5000
```
Khởi tạo bảng SQLite, dữ liệu mẫu và chạy Server:
```bash
npx prisma generate
npx prisma db push
node prisma/seed.js
npm run dev
```

### 2. Chạy Kiểm thử Tự động (Automated API Tests)
Đảm bảo server đang chạy ở cổng `5000`, sau đó mở terminal khác và chạy:
```bash
cd server
node --test tests/api.test.js
```

### 3. Chạy Ứng dụng Flutter (`client/`)
Mở `client/lib/core/constants/api_constants.dart` để cấu hình `baseUrl` trỏ về địa chỉ Server (IP LAN máy tính khi test local, hoặc link Render khi chạy online).
```bash
cd client
flutter pub get
flutter run -d edge              # Chạy giao diện Controller trên trình duyệt
flutter build apk --release      # Build APK cài lên điện thoại Android (máy Remote)
```

---

## ☁️ Hướng dẫn Deploy Online

* **Backend (Render)**:
  * Root Directory: `server`
  * Build Command: `npm install && npx prisma generate && npx prisma db push && node prisma/seed.js`
  * Start Command: `npm start`
  * Environment Variables: `DATABASE_URL=file:./multicam.db`, `JWT_SECRET=multicam_secret_key_2026`
* **Frontend Web Controller (Vercel)**:
  * Đổi `baseUrl` trong `client/lib/core/constants/api_constants.dart` sang URL Render.
  * Chạy `flutter build web --release`, sau đó vào `client/build/web` chạy `npx vercel --prod`.
* **Remote trên điện thoại**: Cài file `client/build/app/outputs/flutter-apk/app-release.apk` (trình duyệt web không dùng `MediaRecorder` native để lưu MP4 vào máy).

---

## 🔑 Tài khoản Demo mặc định (sau khi chạy `seed.js`)
* **Tài khoản Controller duy nhất**: `admin@multicam.com` / `Controller@123`
* **Tài khoản Remote mẫu**: `cam1@multicam.com`, `cam2@multicam.com` / `Password123` (hoặc tự tạo mới tại màn hình **Đăng ký**).
