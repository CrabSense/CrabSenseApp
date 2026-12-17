part of 'alert_system_widgets.dart';

class CrabAssistantAlertCard extends StatelessWidget {
  const CrabAssistantAlertCard({
    super.key,
    required this.alert,
    this.onNavigate,
  });

  final FarmAlert alert;
  final void Function(AppRoute route)? onNavigate;

  @override
  Widget build(BuildContext context) {
    final causes = _causes(alert);
    final actions = _actions(alert);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DashboardColors.lightMint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Crab Assistant AI',
                style: bvText(
                  fontWeight: FontWeight.w800,
                  color: DashboardColors.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              const MgmtStatusBadge(
                  label: 'BETA', color: DashboardColors.brand),
            ],
          ),
          const SizedBox(height: 8),
          Text('Nhận định',
              style: bvText(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.textMuted)),
          Text(
            alert.aiRecommendation?.isNotEmpty == true
                ? alert.aiRecommendation!
                : '${alert.title} đã mở ${alertOpenLabel(alert.openDuration)}. Đây là gợi ý, không phải kết luận.',
            style: bvText(fontSize: 13, color: DashboardColors.textPrimary),
          ),
          const SizedBox(height: 8),
          Text('Khả năng nguyên nhân',
              style: bvText(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.textMuted)),
          for (var i = 0; i < causes.length; i++)
            Text('${i + 1}. ${causes[i]}',
                style:
                    bvText(fontSize: 12.5, color: DashboardColors.textPrimary)),
          const SizedBox(height: 8),
          Text('Gợi ý hành động',
              style: bvText(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.textMuted)),
          for (var i = 0; i < actions.length; i++)
            Text('${i + 1}. ${actions[i]}',
                style:
                    bvText(fontSize: 12.5, color: DashboardColors.textPrimary)),
          const SizedBox(height: 10),
          if (alert.kind == AlertKind.controller) ...[
            const SizedBox(height: 10),
            MgmtOutlineButton(
              label: 'Kiểm tra kết nối Controller',
              tooltip: 'Mở trang Controller để kiểm tra kết nối',
              onTap: () => onNavigate?.call(AppRoute.controllers),
            ),
          ],
        ],
      ),
    );
  }

  List<String> _causes(FarmAlert a) {
    switch (a.kind) {
      case AlertKind.controller:
      case AlertKind.camera:
        return [
          'Mất kết nối Wi-Fi tại ${a.areaLabel}',
          'Thiết bị mất nguồn',
          'ESP32 / firmware bị treo',
        ];
      case AlertKind.sensor:
        return [
          'Giá trị vượt ngưỡng',
          'Cảm biến lệch hiệu chuẩn',
          'Môi trường thay đổi đột ngột'
        ];
      case AlertKind.waterAnalysis:
        return [
          'Nồng độ vượt ngưỡng theo dõi',
          'Mẫu phản ứng chưa ổn',
          'Cần kiểm tra lại phép thử'
        ];
      case AlertKind.ras:
        return [
          'Bơm/van dừng ngoài kỳ vọng',
          'Lỗi relay / lệnh AUTO',
          'Mất nguồn thiết bị'
        ];
      default:
        return ['Cần đối chiếu nhật ký thiết bị'];
    }
  }

  List<String> _actions(FarmAlert a) {
    switch (a.kind) {
      case AlertKind.controller:
        return [
          'Kiểm tra nguồn điện Controller',
          'Kiểm tra Wi-Fi khu ${a.areaLabel}',
          'Thử kiểm tra kết nối Controller',
        ];
      case AlertKind.waterAnalysis:
        return [
          'Xem lần phân tích',
          'Kiểm tra ảnh mẫu',
          'Chạy lại phép thử nếu cần'
        ];
      case AlertKind.ras:
        return [
          'Mở Điều khiển RAS',
          'Kiểm tra trạng thái bơm/van',
          'Không tự gửi lệnh phá hủy'
        ];
      default:
        return ['Xác nhận cảnh báo', 'Ghi nhận nguyên nhân khi xử lý'];
    }
  }
}
