class ApiConstants {
  // Đổi thành IP LAN máy tính của bạn khi chạy cùng điện thoại thật
  static const String baseUrl = 'http://192.168.2.107:5000';
  //static const String baseUrl = 'https://multicam-recorder-nhom18.onrender.com';

  // Nhóm A — Xác thực & Tài khoản
  static const String signup = '/auth/signup';
  static const String verifyCode = '/auth/verify-code';
  static const String checkVerifyCode = '/auth/verify-code/check';
  static const String login = '/auth/login';
  static const String refresh = '/auth/refresh';
  static const String forgotPassword = '/auth/password/forgot';
  static const String changePassword = '/auth/password';
  static const String logout = '/auth/logout';
  static const String deleteAccount = '/users/me';

  // Nhóm B — Phòng & Ghép nối
  static const String rooms = '/rooms';
  static const String joinRoom = '/rooms/join';
  static String roomMembers(String roomId) => '/rooms/$roomId/members';
  static String kickMember(String roomId, String memberId) => '/rooms/$roomId/members/$memberId';
  static String leaveRoom(String roomId) => '/rooms/$roomId/leave';
  static String closeRoom(String roomId) => '/rooms/$roomId';

  // Nhóm C — Đồng bộ & Điều khiển Start/Stop
  static String syncRoom(String roomId) => '/rooms/$roomId/sync';
  static String startRecording(String roomId) => '/rooms/$roomId/recording/start';
  static String stopRecording(String roomId) => '/rooms/$roomId/recording/stop';
  static String syncDevice(String deviceId) => '/devices/$deviceId/sync';

  // Nhóm D — Tự động upload lên server
  static const String initUpload = '/videos/uploads';
  static String uploadChunk(String uploadId, int index) => '/videos/uploads/$uploadId/chunks/$index';
  static String uploadStatus(String uploadId) => '/videos/uploads/$uploadId';
  static String completeUpload(String uploadId) => '/videos/uploads/$uploadId/complete';

  // Nhóm E — Thư viện video trên server
  static const String videos = '/videos';
  static String videoDetail(String videoId) => '/videos/$videoId';
  static String videoDownload(String videoId) => '/videos/$videoId/download';
  static const String videosBulkDelete = '/videos/bulk-delete';
}