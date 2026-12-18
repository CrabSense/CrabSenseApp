import 'package:flutter/material.dart';

import '../../services/cloud_api_client.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

String managerHarvestError(Object error) {
  if (error is CloudApiException && (error.statusCode ?? 400) < 500) {
    return error.message;
  }
  return 'Không thể hoàn tất thao tác. Hãy kiểm tra trạng thái rồi thử lại.';
}

class ManagerHarvestFeedback extends StatelessWidget {
  const ManagerHarvestFeedback({
    super.key,
    required this.title,
    required this.message,
    this.warning = false,
  });

  final String title;
  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final accent = warning ? DashboardColors.warning : DashboardColors.risk;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            accent.withValues(alpha: 0.09),
            DashboardColors.card,
          ),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(warning ? Icons.warning_amber_rounded : Icons.error_outline,
                size: 20, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: bvText(
                        color: DashboardColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      )),
                  Text(message,
                      style: bvText(color: DashboardColors.textPrimary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
