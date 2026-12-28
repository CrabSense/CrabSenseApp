import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import '../../models/crab_individual.dart';
import '../../models/crab_status.dart';
import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';
import 'crab_status_badge.dart';

enum CrabManagementAction {
  view,
  edit,
  history,
  viewBox,
  move,
  molt,
  readyHarvest,
  dead,
  releaseTerminal,
  recoverMissing,
}

typedef CrabManagementActionCallback = void Function(
  CrabIndividual crab,
  CrabManagementAction action,
);

class CrabManagementDataTable extends StatefulWidget {
  const CrabManagementDataTable({
    super.key,
    required this.crabs,
    required this.onAction,
    required this.selectedId,
    required this.checkedIds,
    required this.onToggle,
    required this.onToggleAll,
    required this.onSelectRow,
    this.onOpenCode,
    this.sortColumn,
    this.sortAsc = true,
    this.onSort,
    this.canReleaseTerminal,
    this.canRecoverMissing,
  });

  final List<CrabIndividual> crabs;
  final CrabManagementActionCallback onAction;
  final bool Function(CrabIndividual)? canReleaseTerminal;
  final bool Function(CrabIndividual)? canRecoverMissing;
  final String? selectedId;
  final Set<String> checkedIds;
  final ValueChanged<CrabIndividual> onToggle;
  final VoidCallback onToggleAll;
  final ValueChanged<CrabIndividual> onSelectRow;
  final ValueChanged<CrabIndividual>? onOpenCode;
  final int? sortColumn;
  final bool sortAsc;
  final void Function(int column, bool asc)? onSort;

  @override
  State<CrabManagementDataTable> createState() => _CrabManagementDataTableState();
}

class _CrabManagementDataTableState extends State<CrabManagementDataTable> {
  final _horizontalController = ScrollController();

  List<CrabIndividual> get crabs => widget.crabs;
  CrabManagementActionCallback get onAction => widget.onAction;
  bool Function(CrabIndividual)? get canReleaseTerminal => widget.canReleaseTerminal;
  bool Function(CrabIndividual)? get canRecoverMissing => widget.canRecoverMissing;
  String? get selectedId => widget.selectedId;
  Set<String> get checkedIds => widget.checkedIds;
  ValueChanged<CrabIndividual> get onToggle => widget.onToggle;
  VoidCallback get onToggleAll => widget.onToggleAll;
  ValueChanged<CrabIndividual> get onSelectRow => widget.onSelectRow;
  ValueChanged<CrabIndividual>? get onOpenCode => widget.onOpenCode;
  int? get sortColumn => widget.sortColumn;
  bool get sortAsc => widget.sortAsc;
  void Function(int column, bool asc)? get onSort => widget.onSort;

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  bool get _allChecked =>
      crabs.isNotEmpty && crabs.every((c) => checkedIds.contains(c.id));

  bool get _someChecked => crabs.any((c) => checkedIds.contains(c.id));

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: SingleChildScrollView(
            controller: _horizontalController,
            scrollDirection: Axis.horizontal,
            child: Builder(builder: (horizontalContext) => Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  final position = Scrollable.of(horizontalContext).position;
                  final delta = event.scrollDelta.dy + event.scrollDelta.dx;
                  position.jumpTo((position.pixels + delta)
                      .clamp(position.minScrollExtent, position.maxScrollExtent));
                }
              },
              child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                headingRowHeight: 40,
                dataRowMinHeight: 54,
                dataRowMaxHeight: 62,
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
                sortColumnIndex: sortColumn,
                sortAscending: sortAsc,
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
                  DataColumn(
                    label: const Text('MÃ CUA'),
                    onSort: onSort == null ? null : (i, a) => onSort!(i, a),
                  ),
                  const DataColumn(label: Text('LÔ CUA')),
                  const DataColumn(label: Text('DÃY / HỘP')),
                  const DataColumn(label: Text('GIỚI TÍNH')),
                  DataColumn(
                    label: const Text('CÂN NẶNG'),
                    numeric: true,
                    onSort: onSort == null ? null : (i, a) => onSort!(i, a),
                  ),
                  const DataColumn(label: Text('KÍCH THƯỚC')),
                  DataColumn(
                    label: const Text('ĐÁNH DẤU TÌNH TRẠNG'),
                    onSort: onSort == null ? null : (i, a) => onSort!(i, a),
                  ),
                  DataColumn(
                    label: const Text('TÌNH TRẠNG NUÔI'),
                    onSort: onSort == null ? null : (i, a) => onSort!(i, a),
                  ),
                  DataColumn(
                    label: const Text('CẬP NHẬT'),
                    onSort: onSort == null ? null : (i, a) => onSort!(i, a),
                  ),
                  const DataColumn(label: Text('THAO TÁC')),
                ],
                rows: crabs.map(_row).toList(),
              ),
            ))),
          ),
        );
      },
    );
  }

  DataRow _row(CrabIndividual c) {
    final selected = c.id == selectedId;
    final checked = checkedIds.contains(c.id);
    return DataRow(
      selected: selected,
      color: WidgetStateProperty.resolveWith((states) {
        if (selected) return DashboardColors.lightMint;
        if (states.contains(WidgetState.hovered)) {
          return DashboardColors.mint.withValues(alpha: 0.35);
        }
        return Colors.white;
      }),
      onSelectChanged: (_) => onSelectRow(c),
      cells: [
        DataCell(
          Checkbox(
            value: checked,
            onChanged: (_) => onToggle(c),
            activeColor: DashboardColors.brand,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
        DataCell(
          CrabCodeCell(
            code: c.code,
            onTap: () => (onOpenCode ?? onSelectRow)(c),
          ),
        ),
        DataCell(Text(
          c.batchId.trim().isEmpty ? '—' : c.batchId,
          style: bvText(fontSize: 12.5, color: DashboardColors.textPrimary),
        )),
        DataCell(Text(
          '${c.rowLabel} / ${c.boxLabel}',
          style: bvText(fontSize: 12.5, color: DashboardColors.textPrimary),
        )),
        DataCell(CrabGenderBadge(gender: c.gender)),
        DataCell(Text(
          c.weightLabel,
          style: bvText(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: DashboardColors.textPrimary,
          ),
        )),
        DataCell(Text(
          c.sizeLabel,
          style: bvText(fontSize: 12.5, color: DashboardColors.textPrimary),
        )),
        DataCell(c.lifecycleStatus == CrabLifecycleStatus.dead ||
                c.lifecycleStatus == CrabLifecycleStatus.missing ||
                c.lifecycleStatus == CrabLifecycleStatus.harvested
            ? const Text('—')
            : CrabHealthBadge(status: c.displayHealth)),
        DataCell(CrabLifecycleBadge(status: c.lifecycleStatus)),
        DataCell(Text(
          _stamp(c.lastUpdated),
          style: bvText(fontSize: 12, color: DashboardColors.textMuted),
        )),
        DataCell(_actions(c)),
      ],
    );
  }

  Widget _actions(CrabIndividual c) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Xem nhanh',
          onPressed: () => onSelectRow(c),
          icon: Icon(Icons.visibility_outlined, size: 18, color: DashboardColors.textMuted),
          visualDensity: VisualDensity.compact,
          splashRadius: 16,
        ),
        PopupMenuButton<CrabManagementAction>(
          icon: Icon(Icons.more_horiz, color: DashboardColors.textMuted, size: 20),
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          onSelected: (a) => onAction(c, a),
          itemBuilder: (_) => [
            _item(CrabManagementAction.view, Icons.visibility_outlined, 'Xem chi tiết'),
            _item(CrabManagementAction.history, Icons.history_rounded, 'Xem lịch sử'),
            _item(CrabManagementAction.viewBox, Icons.inventory_2_outlined, 'Xem hộp hiện tại'),
            if (canRecoverMissing?.call(c) == true)
              _item(CrabManagementAction.recoverMissing, Icons.assignment_return_outlined, 'Khôi phục cua tìm thấy'),
            if (canReleaseTerminal?.call(c) == true)
              _item(CrabManagementAction.releaseTerminal, Icons.inventory_2_outlined, 'Giải phóng hộp (giữ lịch sử)'),
          ],
        ),
      ],
    );
  }

  PopupMenuItem<CrabManagementAction> _item(
    CrabManagementAction value,
    IconData icon,
    String label, {
    bool danger = false,
  }) {
    final color = danger ? DashboardColors.risk : DashboardColors.textPrimary;
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: danger ? DashboardColors.risk : DashboardColors.textMuted),
          const SizedBox(width: 10),
          Text(label, style: bvText(fontSize: 13, color: color)),
        ],
      ),
    );
  }

  String _stamp(DateTime d) {
    final l = d.isUtc ? d.toLocal() : d;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}\n${two(l.hour)}:${two(l.minute)}';
  }
}
