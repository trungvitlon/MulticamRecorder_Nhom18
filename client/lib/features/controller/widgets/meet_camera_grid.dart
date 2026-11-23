import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../../core/theme/app_theme.dart';

class MeetCameraGrid extends StatelessWidget {
  final List<dynamic> remotes;
  final Map<String, RTCVideoRenderer> renderers; // key là socketId của Remote

  const MeetCameraGrid({
    super.key,
    required this.remotes,
    required this.renderers,
  });

  String _formatMs(int ms) {
    final totalSec = ms ~/ 1000;
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (remotes.isEmpty) {
      return Container(
        height: 260,
        decoration: BoxDecoration(
          color: HustColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: HustColors.border),
        ),
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.grid_view_rounded, size: 48, color: HustColors.textSecondary),
              SizedBox(height: 10),
              Text(
                'Đang chờ máy Remote tham gia phòng...',
                style: TextStyle(color: HustColors.textSecondary, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final count = remotes.length;
        final isWide = constraints.maxWidth > 600;

        // Tự động tính số cột giống Google Meet
        int crossAxisCount = 1;
        if (count == 2) {
          crossAxisCount = isWide ? 2 : 1;
        } else if (count >= 3 && count <= 4) {
          crossAxisCount = 2;
        } else if (count >= 5) {
          crossAxisCount = isWide ? 3 : 2;
        }

        final aspectRatio = count == 1 ? (isWide ? 16 / 9 : 4 / 3) : 16 / 10;

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: count,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: aspectRatio,
          ),
          itemBuilder: (context, index) {
            final remote = remotes[index];
            final socketId = remote['socketId'] ?? '';
            final camName = remote['cameraName'] ?? 'Camera';
            final isCamOn = remote['isCamOn'] == true;
            final isOnline = remote['isOnline'] != false;
            final isRecording = remote['recordingState'] == 'recording';
            final elapsedMs = int.tryParse(remote['elapsedMs']?.toString() ?? '0') ?? 0;
            final renderer = renderers[socketId];

            return Opacity(
              // Làm mờ nếu máy mất kết nối dựa vào last_seen
              opacity: isOnline ? 1.0 : 0.45,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xFF0B0D11),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isRecording
                        ? HustColors.recRed
                        : (isCamOn ? HustColors.hustRed : HustColors.border),
                    width: isRecording ? 2.2 : (isCamOn ? 1.6 : 1.0),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (isCamOn && renderer != null && renderer.srcObject != null && isOnline)
                      RTCVideoView(renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                    else
                      Container(
                        color: HustColors.surface,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor: HustColors.hustRed.withValues(alpha: 0.2),
                              child: Icon(
                                isOnline ? Icons.videocam_off_rounded : Icons.signal_wifi_off_rounded,
                                color: HustColors.textSecondary,
                                size: 26,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(camName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            const SizedBox(height: 2),
                            Text(
                              isOnline ? 'Đang chờ bật camera...' : 'Mất kết nối',
                              style: TextStyle(
                                color: isOnline ? HustColors.textSecondary : HustColors.recRed,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Chấm đỏ REC & Bộ đếm giờ ở góc trên trái khi đang quay
                    if (isRecording)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: HustColors.recRed,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.fiber_manual_record, color: Colors.white, size: 12),
                              const SizedBox(width: 4),
                              Text(
                                _formatMs(elapsedMs),
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      
                    // Nhãn tên góc máy ở góc dưới trái
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 9,
                              color: !isOnline
                                  ? HustColors.recRed
                                  : (isCamOn ? HustColors.readyGreen : HustColors.amber),
                            ),
                            const SizedBox(width: 6),
                            Text(camName, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}