// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_models.dart';
import '../../models/harvest_assignment.dart';
import '../../models/production_models.dart';
import '../../services/crab_lot_stocking_service.dart';
import '../dashboard/glass_card.dart';
import 'crab_lot_stocking_summary_monitor.dart';

class CrabLotMultiAreaSection extends StatefulWidget {
  const CrabLotMultiAreaSection({super.key, required this.service, required this.lot,
    required this.areaNames, required this.enabled, required this.scopeCurrent,
    required this.onWorkflowRefresh});
  final CrabLotStockingService service;
  final FarmingBatchRecord lot;
  final Map<String, String> areaNames;
  final bool enabled;
  final bool Function() scopeCurrent;
  final Future<void> Function() onWorkflowRefresh;
  @override
  State<CrabLotMultiAreaSection> createState() => _MultiAreaState();
}

class _MultiAreaState extends State<CrabLotMultiAreaSection> {
  List<CrabLotStockingTask>? _tasks;
  String? _error;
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
    setState(() { _busy = true; _error = null; });
    try {
      final tasks = await widget.service.loadAreaTasks(widget.lot);
      if (_current) setState(() { _tasks = tasks; _revision++; });
    } catch (_) {
      if (_current) setState(() => _error = 'Không tải được phân công theo khu.');
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _adjust() async {
    if (!_current || _busy || !widget.enabled) return;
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

  Future<void> _assign(String area) async {
    if (!_current || _busy || !widget.enabled) return;
    final generation = widget.service.scopeGeneration;
    List<HarvestAssignmentStaff> staff;
    try {
      staff = await widget.service.loadStaffCandidates(widget.lot,
        farmingAreaId: area, expectedScopeGeneration: generation);
    } catch (_) {
      if (_current) setState(() => _error = 'Không tải được nhân viên của khu.');
      return;
    }
    if (!mounted || !widget.scopeCurrent()) return;
    String? selected;
    final choice = await showDialog<String>(context: context, builder: (context) =>
      StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Phân công thả cua'),
        content: DropdownButtonFormField<String>(
          decoration: const InputDecoration(labelText: 'Nhân viên phụ trách *'),
          items: [for (final person in staff) DropdownMenuItem(value: person.id, child: Text(person.fullName))],
          onChanged: (value) => update(() => selected = value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          FilledButton(onPressed: selected == null ? null : () => Navigator.pop(context, selected),
            child: const Text('Xác nhận')),
        ],
      )));
    if (!_current || choice == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.service.assignAreaTask(widget.lot, area, choice);
      await widget.onWorkflowRefresh();
    } catch (_) {
      if (_current) setState(() => _error = 'Chưa xác định kết quả phân công. Hãy tải lại trước khi thử tiếp.');
    } finally {
      if (_current) { setState(() => _busy = false); await _load(); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    final plan = widget.lot.plannedAreaQuantities;
    return GlassCard(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Phân công thả cua theo khu', style: Theme.of(context).textTheme.titleMedium)),
          IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'Tải lại'),
        ]),
        if (widget.enabled && !widget.lot.isClosed)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: _busy ? null : _adjust, icon: const Icon(Icons.tune),
            label: const Text('Điều chỉnh phân bổ'))),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (tasks != null) ...[
          for (final entry in plan.entries)
            _areaCard(entry.key, entry.value, tasks.where((t) => t.farmingAreaId.toLowerCase() == entry.key).firstOrNull),
          const Divider(),
          Text('Tổng đã đăng ký: ${tasks.fold<int>(0, (n, t) => n + t.registeredQuantity)} / ${plan.values.fold<int>(0, (a, b) => a + b)} con'),
          if (tasks.isNotEmpty)
            CrabLotStockingSummaryMonitor(key: ValueKey(_revision), service: widget.service,
              lot: widget.lot, staffName: 'Theo từng khu', managerName: 'Quản lý phụ trách',
              areaName: 'Các khu của lô', scopeCurrent: () => _current,
              onWorkflowRefresh: () async { await widget.onWorkflowRefresh(); await _load(); }),
        ],
      ]));
  }

  Widget _areaCard(String area, int target, CrabLotStockingTask? task) {
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.areaNames[area] ?? area, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('Kế hoạch: $target con'),
        if (task != null) ...[
          Text('Nhân viên: ${task.assignedStaffUserId}'),
          Text('Đã đăng ký: ${task.registeredQuantity} / ${task.targetQuantity} con'),
          Text('Trạng thái: ${task.assignmentStatus.name}'),
          LinearProgressIndicator(value: task.targetQuantity == 0 ? 0 : task.registeredQuantity / task.targetQuantity),
        ] else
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
