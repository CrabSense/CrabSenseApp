import 'package:flutter/material.dart';

import '../../models/crab_lot_status.dart';
import '../../models/production_models.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/app_formatters.dart';
import '../shared/mgmt_ui.dart';
import 'crab_lot_status_badge.dart';

enum CrabLotRowMenu {
  detail,
  view,
  edit,
  printSlip,
  cancel,
}

Color lotProgressColor(FarmingBatchRecord lot) {
  final p = lot.allocationPercent;
  if (p >= 100) return DashboardColors.brand;
  if (p >= 50) return kLotBlue;
  if (p >= 1) return kLotAmber;
  return lot.workflowStatus == CrabLotWorkflowStatus.cancelled
      ? DashboardColors.risk
      : kLotSlate;
}

class CrabLotInboundTable extends StatelessWidget {
  const CrabLotInboundTable({
    super.key,
    required this.lots,
    required this.selectedId,
    required this.checkedIds,
    required this.onToggle,
    required this.onToggleAll,
    required this.onOpenCode,
    required this.onView,
    required this.onMenu,
    this.canManageLot,
    this.canDeleteLot,
    this.prepareMenu,
  });

  final List<FarmingBatchRecord> lots;
  final Future<bool> Function(FarmingBatchRecord)? prepareMenu;
  final bool Function(FarmingBatchRecord)? canManageLot;
  final bool Function(FarmingBatchRecord)? canDeleteLot;
  final String? selectedId;
  final Set<String> checkedIds;
  final ValueChanged<FarmingBatchRecord> onToggle;
  final VoidCallback onToggleAll;
  final ValueChanged<FarmingBatchRecord> onOpenCode;
  final ValueChanged<FarmingBatchRecord> onView;
  final void Function(FarmingBatchRecord lot, CrabLotRowMenu action) onMenu;

  DataCell _quantityCell(int? quantity, {bool highlight = false}) => DataCell(
        Text(
          quantity == null ? '—' : formatInt(quantity),
          style: bvText(
            fontSize: 13,
            color: highlight && (quantity ?? 0) > 0
                ? DashboardColors.risk
                : DashboardColors.textPrimary,
          ),
        ),
      );

  bool get _allChecked =>
      lots.isNotEmpty && lots.every((l) => checkedIds.contains(l.id));

  bool get _someChecked => lots.any((l) => checkedIds.contains(l.id));

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                headingRowHeight: 40,
                dataRowMinHeight: 52,
                dataRowMaxHeight: 58,
                columnSpacing: 14,
                horizontalMargin: 12,
                headingRowColor:
                    const WidgetStatePropertyAll(DashboardColors.lightMint),
                headingTextStyle: bvText(
                  color: DashboardColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
                showCheckboxColumn: false,
                columns: [
                  DataColumn(
                    label: SizedBox(
                      width: 28,
                      child: Checkbox(
                        value: _allChecked
                            ? true
                            : _someChecked
                                ? null
                                : false,
                        tristate: true,
                        onChanged: (_) => onToggleAll(),
                        activeColor: DashboardColors.brand,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                  const DataColumn(label: Text('MÃ LÔ')),
                  const DataColumn(label: Text('TÊN LÔ')),
                  const DataColumn(label: Text('NGÀY NHẬP')),
                  const DataColumn(label: Text('NHÀ CUNG CẤP')),
                  DataColumn(
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 100),
                      child: const Text('Số lượng giao', softWrap: false),
                    ),
                    numeric: true,
                  ),
                  DataColumn(
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 116),
                      child: const Text('Thực nhận', softWrap: false),
                    ),
                    numeric: true,
                  ),
                  DataColumn(
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 100),
                      child: const Text('Chết khi kiểm tra', softWrap: false),
                    ),
                    numeric: true,
                  ),
                  const DataColumn(
                    label: Text('Thiếu khi thả', softWrap: false),
                    numeric: true,
                  ),
                  const DataColumn(label: Text('TRẠNG THÁI')),
                  const DataColumn(label: Text('THAO TÁC')),
                ],
                rows: lots.map(_row).toList(),
              ),
            ),
          ),
        );
      },
    );
  }

  DataRow _row(FarmingBatchRecord lot) {
    final selected = lot.id == selectedId;
    final checked = checkedIds.contains(lot.id);
    return DataRow(
      selected: selected,
      color: WidgetStateProperty.resolveWith((states) {
        if (selected) return DashboardColors.lightMint;
        if (states.contains(WidgetState.hovered)) {
          return DashboardColors.mint.withValues(alpha: 0.35);
        }
        return Colors.white;
      }),
      cells: [
        DataCell(
          Checkbox(
            value: checked,
            onChanged: (_) => onToggle(lot),
            activeColor: DashboardColors.brand,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
        DataCell(
          InkWell(
            onTap: () => onOpenCode(lot),
            child: Text(
              lot.batchCode.isEmpty ? '—' : lot.batchCode,
              style: bvText(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: DashboardColors.brand,
              ),
            ),
          ),
        ),
        DataCell(InkWell(
          onTap: () => onOpenCode(lot),
          child: Text(lot.lotName,
              style: bvText(
                  fontSize: 13,
                  color: DashboardColors.brand,
                  fontWeight: FontWeight.w600)),
        )),
        DataCell(Text(
          formatDate(lot.startDate),
          style: bvText(fontSize: 13, color: DashboardColors.textPrimary),
        )),
        DataCell(Text(
          (lot.supplierName?.trim().isNotEmpty == true)
              ? lot.supplierName!.trim()
              : '—',
          style: bvText(fontSize: 13, color: DashboardColors.textPrimary),
        )),
        DataCell(Text(
          formatInt(lot.initialQuantity),
          style: bvText(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: DashboardColors.textPrimary,
          ),
        )),
        _quantityCell(lot.actualReceivedQuantity),
        _quantityCell(lot.inspectionDeadQuantity, highlight: true),
        _quantityCell(lot.approvedStockingShortfallQuantity, highlight: true),
        DataCell(CrabLotStatusBadge(
            status: lot.inboundDisplayStatus, isClosed: lot.isClosed)),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Xem nhanh lô nhập',
                onPressed: () => onView(lot),
                icon: Icon(Icons.visibility_outlined,
                    size: 18, color: DashboardColors.textMuted),
                visualDensity: VisualDensity.compact,
                splashRadius: 18,
              ),
              Builder(
                builder: (context) => IconButton(
                  tooltip: 'Thao tác',
                  onPressed: () => _openMenu(context, lot),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.more_horiz_rounded,
                      size: 20, color: DashboardColors.textMuted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openMenu(BuildContext context, FarmingBatchRecord lot) async {
    final route = ModalRoute.of(context);
    final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final anchor = context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        anchor.localToGlobal(Offset(0, anchor.size.height), ancestor: overlay),
        anchor.localToGlobal(Offset(anchor.size.width, anchor.size.height), ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );
    final canPrint = lot.canPrintInboundSlip;
    final verified = canPrint && (await prepareMenu?.call(lot) ?? true);
    if (!context.mounted || route?.isCurrent == false) return;
    final action = await showMenu<CrabLotRowMenu>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: Colors.white,
      items: [
        if (verified && !lot.isClosed && canManageLot?.call(lot) == true)
          _item(CrabLotRowMenu.edit, 'Chỉnh sửa thông tin'),
        if (verified &&
            canDeleteLot?.call(lot) == true &&
            lot.workflowStatus == CrabLotWorkflowStatus.pending &&
            !lot.isClosed &&
            lot.stockedAt == null &&
            lot.registeredQuantity == 0)
          _item(CrabLotRowMenu.cancel, 'Xóa lô'),
        if (canPrint)
          _item(CrabLotRowMenu.printSlip, 'In phiếu nhập')
        else
          _item(CrabLotRowMenu.detail, 'Xem chi tiết'),
      ],
    );
    if (context.mounted && action != null) onMenu(lot, action);
  }

  PopupMenuItem<CrabLotRowMenu> _item(CrabLotRowMenu v, String label) {
    return PopupMenuItem(
      value: v,
      height: 38,
      child: Text(
        label,
        style: bvText(fontSize: 13, color: DashboardColors.textPrimary),
      ),
    );
  }
}
