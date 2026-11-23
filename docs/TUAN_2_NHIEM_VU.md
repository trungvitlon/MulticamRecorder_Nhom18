# 📋 KẾ HOẠCH & NHIỆM VỤ TUẦN 2: QUAY VIDEO MP4 & GIÁM SÁT THIẾT BỊ
**Dự án**: Multi-Cam Recorder  
**Mục tiêu tuần**: Hiện thực hóa Camera Engine trên máy Remote để quay video MP4 cục bộ chất lượng cao, đồng thời xây dựng bảng điều khiển Dashboard trên Controller để giám sát toàn diện danh sách máy.

---

## 🎯 1. Mục tiêu Cốt lõi của Tuần 2
1. **Phía Máy Remote**:
   - Tích hợp và cấp quyền Camera & Microphone.
   - Hiển thị màn hình xem trước (Camera Preview) mượt mà.
   - Quay và xuất file video chuẩn định dạng **MP4** (H.264 / AAC) lưu an toàn vào bộ nhớ cục bộ.
   - Tự lật camera trước/sau (Front/Back) trực tiếp trên thiết bị (Chức năng 11).
2. **Phía Máy Controller**:
   - Hiển thị danh sách thiết bị trực quan (Grid View / Card View).
   - Giám sát thông số thời gian thực (Telemetry) của từng camera: % Pin, góc máy (`CAM_1`, `CAM_2`), ống kính đang dùng (Trước/Sau), và trạng thái sẵn sàng.

---

## 📑 2. Danh sách Chức năng Triển khai trong Tuần 2

| STT | Chức năng | Vai trò | Mô tả chi tiết |
| :---: | :--- | :---: | :--- |
| **01** | **Camera Preview** | Remote | Khởi tạo ống kính camera, hiển thị khung hình preview full-screen trên thiết bị. |
| **02** | **Quay Video MP4 Cục bộ** | Remote | Ghi video độ phân giải cao (1080p/720p, 30fps), nén chuẩn MP4, lưu vào bộ nhớ cục bộ (Local Storage). |
| **03** | **Lật Camera Trước/Sau** | Remote | Nút chuyển đổi (Toggle) giữa camera trước và camera sau ngay trên giao diện Remote. |
| **04** | **Báo cáo Telemetry Định kỳ** | Remote | Định kỳ (mỗi 3 - 5 giây) gửi gói tin cập nhật: % Pin, dung lượng bộ nhớ trống, camera đang dùng về Server. |
| **05** | **Dashboard Giám sát Danh sách** | Controller | Màn hình lưới (Grid) hiển thị thẻ (Card) của từng Remote: Tên máy, ID góc quay, % Pin, ống kính đang chọn, trạng thái sẵn sàng. |

---

## ⚡ 3. Đặc tả Giao thức WebSocket Mở rộng (Tuần 2)

| Tên Event | Chiều gửi | Dữ liệu gửi (Payload) | Mô tả |
| :--- | :---: | :--- | :--- |
| `CAMERA_STATUS_UPDATE` | Remote -> Controller | `{"cameraId": "CAM_1", "lens": "BACK", "batteryLevel": 88, "isRecording": false, "storageFreeGB": 14.5}` | Remote báo cáo thông số thiết bị |
| `FLIP_CAMERA_LOCAL` | Remote -> Controller | `{"cameraId": "CAM_1", "newLens": "FRONT"}` | Remote thông báo vừa lật camera |
| `REMOTE_LIST_UPDATE` | Controller Server -> UI | `{"remotes": [...]}` | Cập nhật toàn bộ danh sách camera cho Controller |

---

## 🎥 4. Yêu cầu Kỹ thuật về Định dạng Video (Tuần 2)

* **Container**: `.mp4` (MIME Type: `video/mp4`).
* **Video Codec**: `H.264 / AVC` (đảm bảo tương thích 100% trên cả Android, iOS, Windows, Mac và các phần mềm dựng phim như Premiere / DaVinci).
* **Audio Codec**: `AAC` (44.1 kHz hoặc 48 kHz).
* **Độ phân giải chuẩn**: Full HD (`1920x1080`) hoặc HD (`1280x720`).
* **Frame Rate**: `30 FPS`.
* **Cơ chế lưu trữ**: Lưu tạm thời vào thư mục nội bộ an toàn của ứng dụng (App Sandbox / Cache directory) để chuẩn bị cho giai đoạn tự động upload ở Tuần 4.

---

## 🖥️ 5. Thiết kế Giao diện (Wireframes Tuần 2)

### Màn hình Máy Remote (Khi đã vào phòng)
```
+-------------------------------------------------------+
|  [● REC: 00:00:00]   CAM_1 - Galaxy S23    [🔋 88%]   |
|                                                       |
|                                                       |
|                                                       |
|                  KHUNG HÌNH CAMERA                    |
|                      (PREVIEW)                        |
|                                                       |
|                                                       |
|                                                       |
|   [ 🔄 Lật Camera ]      [ 🔴 Quay Thử ]               |
+-------------------------------------------------------+
```

### Màn hình Máy Controller (Dashboard Danh sách Camera)
```
+-------------------------------------------------------------------+
|  CONTROLLER DASHBOARD           Mã phòng: [ MC789A ]   (2 Online) |
+-------------------------------------------------------------------+
|  [ Thẻ Camera 1 ]                     [ Thẻ Camera 2 ]            |
|  Góc: CAM_1 - Galaxy S23              Góc: CAM_2 - iPhone 14      |
|  Ống kính: 📷 Cam Sau (Back)          Ống kính: 🤳 Cam Trước (Front)|
|  Pin: 🔋 88%                          Pin: 🔋 95%                 |
|  Bộ nhớ: 💾 14.5 GB trống             Bộ nhớ: 💾 32.0 GB trống    |
|  Trạng thái: 🟢 SẴN SÀNG              Trạng thái: 🟢 SẴN SÀNG     |
+-------------------------------------------------------------------+
```

---

## ✅ 6. Checklist Công việc Tuần 2 (Theo ngày)

- [ ] **Ngày 1**: Bổ sung các Socket Event cho Tuần 2 trong `server.js` (`CAMERA_STATUS_UPDATE`, `FLIP_CAMERA_LOCAL`).
- [ ] **Ngày 2**: Tích hợp module truy cập Camera phần cứng trên thiết bị Remote (xin quyền `CAMERA` & `RECORD_AUDIO`).
- [ ] **Ngày 3**: Xây dựng tính năng Lật camera trước/sau (Front/Back camera switch) trên Remote và đồng bộ trạng thái về Server.
- [ ] **Ngày 4**: Xây dựng logic ghi hình: Kích hoạt quay, dừng quay và xuất file chuẩn `.mp4` vào bộ nhớ cục bộ.
- [ ] **Ngày 5**: Xây dựng giao diện Controller Dashboard dạng thẻ (Cards) hiển thị trực quan thông số của từng camera.
- [ ] **Ngày 6**: Kiểm thử tính năng gửi telemetry định kỳ: % Pin thật của điện thoại tự động cập nhật lên màn hình Controller.
- [ ] **Ngày 7**: Kiểm tra file MP4 quay được: phát lại video kiểm tra hình ảnh và âm thanh chuẩn nét.

---

## 🏆 7. Tiêu chí Nghiệm thu Tuần 2 (Acceptance Criteria)

1. Máy Remote mở được Camera thật của điện thoại và hiển thị khung hình preview rõ nét.
2. Bấm nút "Lật Camera" trên Remote -> Ống kính chuyển đổi giữa trước và sau tức thì, đồng thời trên màn hình Controller cập nhật đúng biểu tượng ống kính.
3. Máy Remote thực hiện quay video thử nghiệm 5 - 10 giây -> Xuất ra file `.mp4` hoàn chỉnh, phát lại được đầy đủ hình ảnh và tiếng.
4. Trên màn hình Controller, danh sách các máy Remote kết nối hiển thị đầy đủ: Tên thiết bị, % Pin thật, Dung lượng bộ nhớ còn trống và Trạng thái sẵn sàng.
