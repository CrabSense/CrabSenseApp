import 'package:flutter/material.dart';

import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';

/// Nút xác nhận / từ chối báo cáo chết trên hộp (và chi tiết cua).
class PendingDeathConfirmBar extends StatelessWidget {
  const PendingDeathConfirmBar({super.key, required this.onConfirm});

  final Future<void> Function(bool confirmed) onConfirm;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFD8A20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Nhân viên đã báo cua chết. Hộp chưa giải phóng.',
            style: bvText(fontWeight: FontWeight.w700, color: const Color(0xFF9A3412)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => onConfirm(true),
                style: FilledButton.styleFrom(backgroundColor: DashboardColors.risk),
                child: const Text('Xác nhận chết'),
              ),
              OutlinedButton(
                onPressed: () => onConfirm(false),
                child: const Text('Không phải cua chết'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
