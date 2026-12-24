import 'package:flutter/material.dart';
import '../shared/mgmt_ui.dart';
import '../../models/crab_lot_status.dart';
import '../../models/production_models.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/app_formatters.dart';
import 'crab_lot_status_badge.dart';

String dash(String? value) => value == null || value.trim().isEmpty ? '—' : value.trim();

/// Read-only summary displayed over the lot list.
class CrabLotInboundDetailPanel extends StatelessWidget {
  const CrabLotInboundDetailPanel({super.key, required this.lot,
    required this.onClose, required this.onOpenFull});
  final FarmingBatchRecord lot;
  final VoidCallback onClose;
  final VoidCallback? onOpenFull;

  @override
  Widget build(BuildContext context) {
    final target = lot.registrationTargetQuantity;
    final registered = lot.registeredQuantity ?? lot.placedCount;
    final complete = lot.displayWorkflowStatus == CrabLotWorkflowStatus.completed;
    final percent = target == null
        ? null
        : target == 0
            ? (complete ? 100 : 0)
            : (registered * 100 / target).round().clamp(0, 100);
    final remaining = lot.remainingQuantity ??
        (target == null ? null : (target - registered).clamp(0, target));
    return Material(
      color: DashboardColors.card,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
          child: Row(children: [
            Expanded(child: Text('XEM NHANH LÔ CUA',
              style: bvText(fontSize: 12, fontWeight: FontWeight.w800,
                color: DashboardColors.textMuted, letterSpacing: 0.5))),
            IconButton(tooltip: 'Đóng', onPressed: onClose, icon: const Icon(Icons.close)),
          ])),
        const Divider(height: 1),
        Expanded(child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(lot.lotName, style: bvText(fontSize: 21, fontWeight: FontWeight.w800,
              color: DashboardColors.textPrimary)),
            const SizedBox(height: 4),
            Text(lot.batchCode, style: bvText(fontSize: 13, color: DashboardColors.textMuted)),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerLeft, child: CrabLotStatusBadge(
              status: lot.displayWorkflowStatus, isClosed: lot.isClosed)),
            const SizedBox(height: 20),
            _field('Ngày nhập', formatDate(lot.startDate)),
            _field('Nhà cung cấp', lot.supplierName?.trim().isNotEmpty == true ? lot.supplierName! : '—'),
            _field('Số lượng nhập', '${formatInt(lot.initialQuantity)} con'),
            if (lot.totalWeightKg != null) _field('Tổng trọng lượng', '${lot.totalWeightKg} kg'),
            if (lot.transportationMethod?.isNotEmpty == true)
              _field('Phương thức vận chuyển', lot.transportationMethod == 'Khác'
                ? lot.otherTransportationMethod ?? 'Khác' : lot.transportationMethod!),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            Text('Tiến độ phân hộp', style: bvText(fontSize: 15, fontWeight: FontWeight.w800,
              color: DashboardColors.textPrimary)),
            const SizedBox(height: 8),
            Text(
              target == null
                  ? 'Đã phân hộp: ${formatInt(registered)} con'
                  : '${formatInt(registered)} / ${formatInt(target)} con · $percent%',
              style: bvText(fontSize: 14, fontWeight: FontWeight.w700, color: DashboardColors.brand),
            ),
            if (percent != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: percent / 100,
                  minHeight: 8,
                  color: percent == 100 ? DashboardColors.brand : kLotBlue,
                  backgroundColor: DashboardColors.mint,
                ),
              ),
            ],
            if (target != null && remaining != null) ...[
              const SizedBox(height: 8),
              Text('Còn chờ: ${formatInt(remaining)} con',
                style: bvText(fontSize: 13, color: DashboardColors.textMuted)),
            ],
          ]),
        )),
        const Divider(height: 1),
        Padding(padding: const EdgeInsets.all(16), child: SizedBox(width: double.infinity,
          child: FilledButton.icon(onPressed: onOpenFull,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Mở trang chi tiết')))),
      ]),
    );
  }

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: bvText(fontSize: 12, color: DashboardColors.textMuted)),
      const SizedBox(height: 3),
      Text(value, style: bvText(fontSize: 14, fontWeight: FontWeight.w600,
        color: DashboardColors.textPrimary)),
    ]));
}
