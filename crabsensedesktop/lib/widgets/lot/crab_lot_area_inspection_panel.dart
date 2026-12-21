import 'package:flutter/material.dart';

import '../../models/production_models.dart';
import '../../models/harvest_assignment.dart';
import '../../services/crab_lot_inbound_service.dart';

class CrabLotAreaInspectionPanel extends StatefulWidget {
  const CrabLotAreaInspectionPanel({super.key, required this.service, required this.lot,
    this.enabled = true, this.hideWhenEmpty = false});
  final CrabLotInboundService service;
  final FarmingBatchRecord lot;
  final bool enabled;
  final bool hideWhenEmpty;

  @override
  State<CrabLotAreaInspectionPanel> createState() => _AreaPanelState();
}

class _AreaPanelState extends State<CrabLotAreaInspectionPanel> {
  List<Map<String, dynamic>> _tasks = [];
  Map<String, String> _names = {};
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _busy = true; _error = null; });
    try {
      final tasks = await widget.service.fetchAreaInspections(widget.lot.id);
      final names = <String, String>{
        widget.service.currentUserId: widget.service.currentUserDisplayName,
      };
      for (final task in tasks) {
        try {
          final staff = await widget.service.fetchAreaInspectionStaff(task['farmingAreaId'] as String);
          for (final person in staff) {
            names[person.id] = person.fullName;
          }
        } catch (_) {
          // The report remains readable if the staff directory is unavailable.
        }
      }
      if (mounted) setState(() { _tasks = tasks; _names = names; });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic>? _task(String area) {
    for (final task in _tasks) {
      if (task['farmingAreaId'] == area) return task;
    }
    return null;
  }

  String _status(String? status) => switch (status) {
    'Assigned' => 'Chờ kiểm tra',
    'Submitted' => 'Chờ duyệt',
    'ChangesRequested' => 'Cần kiểm tra lại',
    'Accepted' => 'Đã duyệt',
    _ => 'Chưa phân công',
  };

  Future<void> _assign(String area, Map<String, dynamic>? task) async {
    setState(() { _busy = true; _error = null; });
    try {
      final staff = await widget.service.fetchAreaInspectionStaff(area);
      if (!mounted) return;
      setState(() => _busy = false);
      final selected = await showDialog<HarvestAssignmentStaff>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text('Chọn nhân viên · ${widget.service.inspectionAreaName(area)}'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, HarvestAssignmentStaff(
                id: widget.service.currentUserId, fullName: widget.service.currentUserDisplayName)),
              child: const Text('Quản lý tự kiểm tra'),
            ),
            if (staff.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Không có nhân viên phù hợp.')),
            for (final person in staff)
              SimpleDialogOption(onPressed: () => Navigator.pop(context, person),
                child: Text(person.fullName)),
            SimpleDialogOption(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          ],
        ),
      );
      if (!mounted || selected == null) return;
      if (task?['status'] == 'Submitted') {
        final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('Đổi phân công?'),
          content: const Text('Báo cáo hiện tại sẽ được lưu lịch sử và nhiệm vụ trở về chờ kiểm tra.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xác nhận')),
          ],
        ));
        if (!mounted || confirmed != true) return;
      }
      setState(() => _busy = true);
      await widget.service.assignAreaInspection(widget.lot.id, area, selected.id, task?['version'] as int?);
      await _load();
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = e.toString(); });
    }
  }

  Future<void> _selfSubmit(String area, Map<String, dynamic> task) async {
    String quantity = '', dead = '0', notes = '', result = 'Good';
    String? error;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: Text('Kiểm tra · ${widget.service.inspectionAreaName(area)}'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Dự kiến: ${task['plannedQuantity']} con'),
          TextField(key: const ValueKey('quantity'), keyboardType: TextInputType.number,
            onChanged: (v) => quantity = v, decoration: const InputDecoration(labelText: 'Số cua thực nhận *')),
          TextFormField(initialValue: '0', keyboardType: TextInputType.number,
            onChanged: (v) => dead = v, decoration: const InputDecoration(labelText: 'Số cua chết *')),
          DropdownButtonFormField<String>(initialValue: result, items: const [
            DropdownMenuItem(value: 'Good', child: Text('Đạt')),
            DropdownMenuItem(value: 'Bad', child: Text('Không đạt')),
          ], onChanged: (v) => update(() => result = v ?? 'Good')),
          TextField(maxLength: 2000, maxLines: 3, onChanged: (v) => notes = v,
            decoration: const InputDecoration(labelText: 'Ghi chú')),
          if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          FilledButton(onPressed: () {
            final q = int.tryParse(quantity.trim()), d = int.tryParse(dead.trim());
            if (q == null || d == null || q <= 0 || d < 0 || d > q ||
                (result == 'Good' && d == q) || (result == 'Bad' && notes.trim().isEmpty)) {
              update(() => error = 'Kiểm tra số lượng và ghi chú.');
              return;
            }
            Navigator.pop(context, {'expectedVersion': task['version'], 'actualQuantity': q,
              'deadQuantity': d, 'result': result, 'notes': notes.trim()});
          }, child: const Text('Gửi báo cáo')),
        ],
      )),
    );
    if (!mounted || payload == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.service.submitOwnAreaInspection(widget.lot.id, area, payload);
      await _load();
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = e.toString(); });
    }
  }

  Future<void> _review(String area, Map<String, dynamic> task, bool accept) async {
    String notes = '';
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(accept ? 'Duyệt báo cáo khu' : 'Yêu cầu kiểm tra lại'),
        content: TextField(onChanged: (value) => notes = value, maxLength: 2000, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Ghi chú')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
          FilledButton(onPressed: () {
            if (!accept && notes.trim().isEmpty) return;
            Navigator.pop(context, notes.trim());
          }, child: const Text('Xác nhận')),
        ],
      ),
    );
    if (!mounted || text == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.service.reviewAreaInspection(widget.lot.id, area, task['version'] as int, accept, text);
      await widget.service.refreshOne(widget.lot.id);
      await widget.service.loadInspectionDetails(widget.lot.id, force: true);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = e.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hideWhenEmpty && !_busy && _error == null && _tasks.isEmpty) {
      return const SizedBox.shrink();
    }
    return Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('Phân công kiểm tra theo khu',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
          IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh)),
        ]),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        for (final entry in widget.lot.plannedAreaQuantities.entries) ...[
          const Divider(),
          Builder(builder: (context) {
            final task = _task(entry.key);
            final status = task?['status'] as String?;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${widget.service.inspectionAreaName(entry.key)} · ${entry.value} con',
                style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(_status(status)),
              if (task != null) Text('Người kiểm tra: ${_names[task['staffUserId']] ?? 'Chưa xác định'}'),
              if (status == 'Submitted' || status == 'Accepted' || status == 'ChangesRequested')
                Text('Thực nhận: ${task?['actualQuantity']} · Chết: ${task?['deadQuantity']} · ${task?['result'] == 'Good' ? 'Đạt' : 'Không đạt'}'),
              if (task?['notes'] != null) Text('Ghi chú: ${task?['notes']}'),
              Wrap(spacing: 8, children: [
                if ((status == 'Assigned' || status == 'ChangesRequested') &&
                    task?['staffUserId'] == widget.service.currentUserId)
                  TextButton(onPressed: _busy || !widget.enabled ? null : () => _selfSubmit(entry.key, task!),
                    child: const Text('Tự kiểm tra')),
                if (status != 'Accepted')
                  TextButton(onPressed: _busy || !widget.enabled ? null : () => _assign(entry.key, task),
                    child: Text(task == null ? 'Phân công' : 'Đổi nhân viên')),
                if (status == 'Submitted') ...[
                  TextButton(onPressed: _busy || !widget.enabled ? null : () => _review(entry.key, task!, true), child: const Text('Duyệt')),
                  TextButton(onPressed: _busy || !widget.enabled ? null : () => _review(entry.key, task!, false), child: const Text('Yêu cầu kiểm tra lại')),
                ],
              ]),
            ]);
          }),
        ],
      ]),
    ),
    );
  }
}
