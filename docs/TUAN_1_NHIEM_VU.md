# 📋 KẾ HOẠCH & NHIỆM VỤ TUẦN 1: ĐĂNG NHẬP, TẠO MÃ PHÒNG & JOIN PHÒNG
**Dự án**: Multi-Cam Recorder  
**Mục tiêu tuần**: Hoàn thiện toàn bộ hệ thống xác thực (Auth) và cơ chế kết nối phòng thời gian thực giữa Controller và Remote.

---

## 🎯 1. Mục tiêu Cốt lõi của Tuần 1
1. **Hệ thống Tài khoản & Phân quyền (RBAC)**:
   - Cấp sẵn duy nhất 1 tài khoản **Controller** (`admin@multicam.com`).
   - Mọi tài khoản đăng ký mới bắt buộc gán quyền **Remote**.
   - Hỗ trợ đổi mật khẩu và quên mật khẩu qua mã OTP xác thực.
2. **Cơ chế Phòng quay (Room Session & Signaling)**:
   - Controller tạo phiên quay, sinh mã phòng ngẫu nhiên **6 ký tự** (VD: `MC8K2F`).
   - Máy Controller khởi chạy WebSocket Server nội bộ lắng nghe kết nối.
   - Remote nhập đúng mã 6 ký tự để kết nối vào phòng; Controller nhận diện và hiển thị thông tin thiết bị.

---

## 📑 2. Danh sách Chức năng Triển khai trong Tuần 1

| STT | Chức năng | Vai trò | Mô tả chi tiết |
| :---: | :--- | :---: | :--- |
| **01** | **Đăng nhập** | Chung | Nhập Email & Mật khẩu -> Server cấp JWT Token + trả về `role` (`CONTROLLER` hoặc `REMOTE`). Điều hướng màn hình tương ứng. |
| **02** | **Đăng ký** | Remote | Form đăng ký người dùng mới. Backend tự động gán `role = 'REMOTE'` (chặn không cho tạo thêm Controller). |
| **03** | **Quên mật khẩu** | Chung | Nhập email -> Nhận mã OTP 6 số qua email -> Xác thực mã OTP và đặt lại mật khẩu mới. |
| **04** | **Đổi mật khẩu** | Chung | Đổi mật khẩu ngay trong ứng dụng khi đã đăng nhập (kiểm tra mật khẩu cũ). |
| **05** | **Tạo phòng & Mã 6 ký tự** | Controller | Controller bấm "Tạo phòng": Sinh mã 6 ký tự, mở WebSocket Server tại port `8080`, hiển thị mã và mã QR. |
| **06** | **Nhập mã & Join phòng** | Remote | Remote nhập mã phòng 6 ký tự -> Kết nối WebSocket đến Controller -> Cấp quyền máy quay và vào trạng thái sẵn sàng. |

---

## 🔌 3. Đặc tả Kỹ thuật API (Backend REST Endpoints)

Base URL: `http://localhost:5000/api` (hoặc IP Server)

### 3.1. Đăng ký tài khoản (Remote Only)
* **Endpoint**: `POST /auth/register`
* **Request Body**:
  ```json
  {
    "fullName": "Nguyen Van A",
    "email": "camera1@gmail.com",
    "password": "Password@123"
  }
  ```
* **Response (201 Created)**:
  ```json
  {
    "success": true,
    "message": "Đăng ký thành công",
    "user": {
      "id": "u-12345",
      "email": "camera1@gmail.com",
      "fullName": "Nguyen Van A",
      "role": "REMOTE"
    }
  }
  ```

### 3.2. Đăng nhập
* **Endpoint**: `POST /auth/login`
* **Request Body**:
  ```json
  {
    "email": "admin@multicam.com",
    "password": "Controller@123"
  }
  ```
* **Response (200 OK)**:
  ```json
  {
    "success": true,
    "token": "eyJhbGciOi...",
    "user": {
      "id": "ctrl-001",
      "email": "admin@multicam.com",
      "role": "CONTROLLER"
    }
  }
  ```

### 3.3. Quên mật khẩu & Đặt lại
* **Bước 1 - Gửi OTP**: `POST /auth/forgot-password`  
  * Body: `{"email": "camera1@gmail.com"}`
* **Bước 2 - Đặt lại mật khẩu**: `POST /auth/reset-password`  
  * Body: `{"email": "camera1@gmail.com", "otp": "492810", "newPassword": "NewPassword@123"}`

### 3.4. Đổi mật khẩu (Khi đang đăng nhập)
* **Endpoint**: `POST /auth/change-password` (Headers: `Authorization: Bearer <token>`)
* **Request Body**: `{"oldPassword": "Password@123", "newPassword": "NewPassword@456"}`

---

## ⚡ 4. Đặc tả Giao thức Kết nối Thời gian thực (WebSocket Events)

Giao tiếp giữa **Controller** (Host/Server) và các máy **Remote** qua Socket.IO:

| Tên Event | Chiều gửi | Dữ liệu gửi (Payload) | Mô tả |
| :--- | :---: | :--- | :--- |
| `JOIN_ROOM` | Remote -> Controller | `{"roomCode": "MC789A", "deviceId": "dev-01", "deviceName": "Pixel 7", "battery": 90}` | Remote xin gia nhập phòng |
| `JOIN_SUCCESS` | Controller -> Remote | `{"roomCode": "MC789A", "assignedCameraId": "CAM_01"}` | Chấp nhận Remote vào phòng |
| `JOIN_FAILED` | Controller -> Remote | `{"reason": "Mã phòng không tồn tại hoặc phòng đã đóng"}` | Từ chối kết nối |
| `ROOM_UPDATE` | Controller -> Controller UI | `{"activeRemotes": [{"id": "dev-01", "name": "Pixel 7", "battery": 90, "status": "READY"}]}` | Cập nhật danh sách camera |
| `DISCONNECT` | Remote -> Controller | `{"deviceId": "dev-01"}` | Remote rời phòng hoặc mất mạng |

---

## 📂 5. Cấu trúc Dự án Khuyến nghị (Tại D:\MulticamRecorder)

```text
D:\MulticamRecorder\
├── server\                      # Backend Auth & Local Controller Server (Node.js)
│   ├── src\
│   │   ├── config\             # Cấu hình Port, JWT Secret
│   │   ├── controllers\        # Logic xử lý Auth & Room
│   │   ├── middlewares\        # Auth Token Verification Middleware
│   │   ├── models\             # Mô hình User & Room Data
│   │   ├── routes\             # Các router REST API
│   │   ├── socket\             # Socket.IO Event Handlers
│   │   └── server.js           # Điểm khởi chạy chính
│   ├── .env                    # Biến môi trường
│   └── package.json
│
├── client\                      # Ứng dụng Giao diện (Flutter hoặc React Native)
│   ├── lib\ (hoặc src\)
│   │   ├── screens\
│   │   │   ├── auth\           # Login, Register, Forgot Password
│   │   │   ├── controller\     # Dashboard tạo phòng & quản lý
│   │   │   └── remote\         # Nhập mã 6 số & chờ lệnh
│   │   ├── services\           # Gọi API & kết nối Socket.IO
│   │   └── main.dart
│   └── ...
└── TUAN_1_NHIEM_VU.md           # File này
```

---

## ✅ 6. Checklist Công việc Tuần 1 (Theo ngày)

- [ ] **Ngày 1**: Thiết lập thư mục dự án tại `D:\MulticamRecorder\server`, cài đặt `package.json` và dependencies.
- [ ] **Ngày 2**: Viết module Auth (Register, Login, Password Reset với mã OTP). Tạo sẵn tài khoản Controller duy nhất.
- [ ] **Ngày 3**: Viết WebSocket Server với logic sinh mã phòng 6 ký tự và xử lý `JOIN_ROOM`.
- [ ] **Ngày 4**: Xây dựng màn hình Đăng nhập, Đăng ký và Quên mật khẩu trên Client.
- [ ] **Ngày 5**: Xây dựng màn hình Controller (Hiện mã phòng, mã QR) và màn hình Remote (Form nhập mã 6 số).
- [ ] **Ngày 6**: Kiểm thử kết nối chéo giữa 2 thiết bị trong cùng mạng Wi-Fi (Controller nhận diện được Remote).
- [ ] **Ngày 7**: Rà soát, quay video demo hoặc chụp màn hình chuẩn bị báo cáo tuần 1.

---

## 🏆 7. Tiêu chí Đạt (Acceptance Criteria) để Nghiệm thu Tuần 1

1. Đăng nhập đúng tài khoản Controller -> Mở ra màn hình Controller (có nút **Tạo phòng**).
2. Đăng ký tài khoản mới thành công -> Đăng nhập vào -> Tự động nhận diện là **Remote** (chỉ có màn hình **Nhập mã phòng**).
3. Controller bấm tạo phòng -> Màn hình sinh mã 6 ký tự (VD: `AB12CD`).
4. Remote gõ đúng mã `AB12CD` -> Màn hình Remote báo "Đã kết nối", đồng thời trên Controller xuất hiện tên thiết bị Remote trong danh sách.
