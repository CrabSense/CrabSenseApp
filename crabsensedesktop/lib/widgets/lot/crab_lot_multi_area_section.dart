// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_models.dart';
import '../../models/production_models.dart';
import '../../models/crab_lot_status.dart';
import '../../services/crab_lot_stocking_service.dart';
import '../../utils/stocking_area_decisions.dart';
import '../dashboard/glass_card.dart';
import 'crab_lot_stocking_summary_monitor.dart';
import 'stocking_staff_team_picker.dart';

class CrabLotMultiAreaSection extends StatefulWidget {
  const CrabLotMultiAreaSection({super.key, required this.service, required this.lot,
    required this.areaNames, required this.enabled, required this.scopeCurrent,
    required this.onWorkflowRefresh, required this.loadInspections});
  final CrabLotStockingService service;
  final FarmingBatchRecord lot;
  final Map<String, String> areaNames;
  final bool enabled;
  final bool Function() scopeCurrent;
  final Future<void> Function() onWorkflowRefresh;
  final Future<List<Map<String, dynamic>>> Function(String) loadInspections;
  @override
  State<CrabLotMultiAreaSection> createState() => _MultiAreaState();
}

class _MultiAreaState extends State<CrabLotMultiAreaSection> {
  List<CrabLotStockingTask>? _tasks;
  StockingAreaDecisions? _decisions;
  String? _error;
  Map<String, String> _staffNames = {};
  bool _busy = false;
  int _revision = 0;
  bool get _current => mounted && widget.scopeCurrent();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!_current || _busy) return;
    setState(() { _busy = true; _error = null; _decisions = null; });
    try {
      final tasks = await widget.service.loadAreaTasks(widget.lot);
      final decisions = StockingAreaDecisions.fromRows(await widget.loadInspections(widget.lot.id), expectedAreas: widget.lot.farmingAreaIds);
      final names = <String, String>{};
      for (final task in tasks) {
        try {
          final staff = await widget.service.loadTeamCandidates(widget.lot,
            task.farmingAreaId, widget.service.scopeGeneration);
          for (final person in staff) {
            names[person.id.toLowerCase()] = person.fullName;
          }
        } catch (_) {
          // Keep identifiers visible when the staff directory is unavailable.
        }
        if (!_current) return;
      }
      if (_current) setState(() { _tasks = tasks; _decisions = decisions; _staffNames = names; _revision++; });
    } catch (_) {
      if (_current) setState(() => _error = 'Không tải được phân công theo khu.');
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  bool get _canAdjustPlan => widget.enabled &&
      !widget.lot.isClosed &&
      widget.lot.workflowStatus == CrabLotWorkflowStatus.pending &&
      widget.lot.plannedAreaQuantities.isNotEmpty &&
      _decisions != null &&
      !_decisions!.hasRecordedDecision;

  Future<void> _adjust() async {
    if (!_current || _busy || !_canAdjustPlan) return;
    setState(() { _busy = true; _error = null; });
    try {
      final (capacity, version) = await widget.service.loadAreaPlanCapacity(widget.lot);
      if (!_current) return;
      final plan = await showDialog<Map<String, int>>(context: context,
        builder: (_) => _AreaPlanDialog(lot: widget.lot, capacity: capacity, names: widget.areaNames));
      if (!_current || plan == null) return;
      await widget.service.adjustAreaPlan(widget.lot, version, plan);
      await widget.onWorkflowRefresh();
    } catch (_) {
      if (_current) setState(() => _error = 'Không lưu được kế hoạch. Hãy tải lại và kiểm tra sức chứa.');
    } finally {
      if (_current) { setState(() => _busy = false); await _load(); }
    }
  }

  Future<void> _assign(String area, [CrabLotStockingTask? task]) async {
    if (!_current || _busy || !widget.enabled || _decisions == null) return;
    final planned = widget.lot.plannedAreaQuantities[area.toLowerCase()] ??
        widget.lot.registrationTargetQuantity ?? widget.lot.initialQuantity;
    if (_decisions!.target(area, planned) <= 0) return;
    setState(() { _busy = true; _error = null; });
    final generation = widget.service.scopeGeneration;
    try {
      final staff = await widget.service.loadTeamCandidates(widget.lot, area, generation);
      if (!mounted || !_current) return;
      final choice = await showStockingStaffTeamPicker(context, staff: staff,
        selected: task?.activeStaffUserIds ?? [], areaName: widget.areaNames[area] ?? area,
        editing: task != null);
      if (!mounted || !_current || choice == null) return;
      if (task != null && choice.isEmpty) {
        final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('Thu hồi toàn bộ phân công?'),
          content: const Text('Nhân viên trong khu sẽ mất quyền đăng ký thả cua.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Thu hồi')),
          ]));
        if (!_current || confirmed != true) return;
      }
      setState(() { _busy = true; _error = null; });
      if (task == null) {
        await widget.service.assignAreaTask(widget.lot, area, choice);
      } else {
        await widget.service.updateAreaTeam(task, choice);
      }
      await widget.onWorkflowRefresh();
    } catch (_) {
      if (_current) setState(() => _error = 'Chưa xác định kết quả. Hãy tải lại và kiểm tra phân công.');
    } finally {
      if (_current) { setState(() => _busy = false); await _load(); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    final planned = widget.lot.plannedAreaQuantities;
    final plan = planned.isNotEmpty ? planned : <String, int>{
      for (final id in widget.lot.farmingAreaIds)
        id.toLowerCase(): tasks?.where((t) => t.farmingAreaId.toLowerCase() == id.toLowerCase()).firstOrNull?.targetQuantity ??
          widget.service.stateFor(widget.lot.id).targetQuantity ?? widget.lot.registrationTargetQuantity ?? widget.lot.initialQuantity
    };
    return GlassCard(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Phân công thả cua theo khu', style: Theme.of(context).textTheme.titleMedium)),
          IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'Tải lại'),
        ]),
        if (_canAdjustPlan)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: _busy ? null : _adjust, icon: const Icon(Icons.tune),
            label: const Text('Điều chỉnh phân bổ'))),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (tasks != null) ...[
          for (final entry in plan.entries)
            _areaCard(entry.key.toLowerCase(), entry.value, tasks.where((t) => t.farmingAreaId.toLowerCase() == entry.key.toLowerCase()).firstOrNull),
          const Divider(),
          Text('Tổng đã đăng ký: ${tasks.fold<int>(0, (n, t) => n + t.registeredQuantity)} / ${plan.entries.fold<int>(0, (sum, entry) =>
              sum + (_decisions?.target(entry.key, entry.value) ?? 0))} con'),
          if (tasks.isNotEmpty)
            CrabLotStockingSummaryMonitor(key: ValueKey(_revision), service: widget.service,
              lot: widget.lot, staffName: 'Theo từng khu', managerName: 'Quản lý phụ trách',
              areaName: 'Các khu của lô', scopeCurrent: () => _current,
              onWorkflowRefresh: () async { await widget.onWorkflowRefresh(); await _load(); }),
        ],
      ]));
  }

  Widget _areaCard(String area, int target, CrabLotStockingTask? task) {
    final decisions = _decisions;
    final effective = decisions?.target(area, target) ?? 0;
    final label = decisions?.label(area);
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.areaNames[area] ?? area, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('Kế hoạch ban đầu: $target con'),
        if (label != null) Text('Xử lý: $label'),
        if (decisions?.hasInspections == true && decisions!.allDecided)
          Text('Tiếp nhận: $effective con'),
        if (decisions == null) const Text('Chưa tải được kết quả kiểm tra.'),
        if (task != null) ...[
          Text('Nhân viên được phân công: ${task.activeStaffUserIds.length}'),
          for (final id in task.activeStaffUserIds)
            Text('• ${_staffNames[id.toLowerCase()] ?? id}${id.toLowerCase() == task.assignedStaffUserId.toLowerCase() ? " · Phụ trách tổng kết" : ""}'),
          if (effective > 0 && task.isResponsibleManager && (task.assignmentStatus == CrabLotStockingAssignmentStatus.assigned ||
              task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress))
            TextButton.icon(onPressed: widget.enabled && !_busy ? () => _assign(area, task) : null,
              icon: const Icon(Icons.manage_accounts_outlined), label: const Text('Thay đổi phân công')),
          Text('Đã đăng ký: ${task.registeredQuantity} / ${task.targetQuantity} con'),
          Text('Trạng thái: ${task.assignmentStatus.name}'),
          LinearProgressIndicator(value: task.targetQuantity == 0 ? 0 : task.registeredQuantity / task.targetQuantity),
        ] else if (effective > 0)
          FilledButton(onPressed: widget.enabled && !_busy ? () => _assign(area) : null,
            child: const Text('Phân công khu')),
      ])));
  }
}

class _AreaPlanDialog extends StatefulWidget {
  const _AreaPlanDialog({required this.lot, required this.capacity, required this.names});
  final FarmingBatchRecord lot;
  final Map<String, int> capacity;
  final Map<String, String> names;
  @override
  State<_AreaPlanDialog> createState() => _AreaPlanDialogState();
}

class _AreaPlanDialogState extends State<_AreaPlanDialog> {
  late final Map<String, TextEditingController> controllers = {
    for (final id in widget.capacity.keys)
      id: TextEditingController(text: '${widget.lot.plannedAreaQuantities[id] ?? 0}'),
  };
  int? value(String id) => int.tryParse(controllers[id]!.text.trim());
  int get total => widget.lot.registrationTargetQuantity ?? widget.lot.initialQuantity;
  @override
  void dispose() {
    for (final c in controllers.values) { c.dispose(); }
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final sum = controllers.keys.fold<int>(0, (n, id) => n + (value(id) ?? 0));
    final valid = sum == total && controllers.keys.every((id) =>
      value(id) != null && value(id)! >= 0 && value(id)! <= widget.capacity[id]!);
    return AlertDialog(
      title: const Text('Điều chỉnh phân bổ theo khu'),
      content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final id in controllers.keys) ...[
            Text('${widget.names[id] ?? id} · Sức chứa ${widget.capacity[id]} con'),
            TextField(controller: controllers[id], keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: 'Số cua', errorText:
                value(id) == null || value(id)! < 0 || value(id)! > widget.capacity[id]!
                  ? 'Số lượng không hợp lệ' : null),
              onChanged: (_) => setState(() {})),
            const SizedBox(height: 12),
          ],
          Text('Tổng phân bổ: $sum / $total con'),
        ],
      ))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
        FilledButton(onPressed: !valid ? null : () => Navigator.pop(context, {
          for (final id in controllers.keys) if (value(id)! > 0) id: value(id)!,
        }), child: const Text('Lưu phân bổ')),
      ],
    );
  }
}
