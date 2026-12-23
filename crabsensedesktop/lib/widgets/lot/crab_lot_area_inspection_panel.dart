import 'area_inspection_recheck_form.dart';
import 'area_inspection_disposition_form.dart';
import 'inline_inspection_host.dart';
import 'area_quality_form.dart';
import 'package:flutter/material.dart';

import '../../models/production_models.dart';
import '../../services/crab_lot_inbound_service.dart';
import 'area_inspection_staff_picker.dart';

class CrabLotAreaInspectionPanel extends StatefulWidget {
  const CrabLotAreaInspectionPanel(
      {super.key,
      required this.service,
      required this.lot,
      this.enabled = true,
      this.hideWhenEmpty = false});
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
    if (mounted)
      setState(() {
        _busy = true;
        _error = null;
      });
    try {
      final tasks = await widget.service.fetchAreaInspections(widget.lot.id);
      final names = <String, String>{
        widget.service.currentUserId: widget.service.currentUserDisplayName,
      };
      for (final task in tasks) {
        try {
          final staff = await widget.service
              .fetchAreaInspectionStaff(task['farmingAreaId'] as String);
          for (final person in staff) {
            names[person.id] = person.fullName;
          }
        } catch (_) {
          // The report remains readable if the staff directory is unavailable.
        }
      }
      if (mounted)
        setState(() {
          _tasks = tasks;
          _names = names;
        });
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
        'ChangesRequested' => 'Đã từ chối',
        'Accepted' => 'Đã duyệt',
        _ => 'Chưa phân công',
      };

  Future<void> _assign(String area, Map<String, dynamic>? task) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final staff = await widget.service.fetchAreaInspectionStaff(area);
      if (!mounted) return;
      setState(() => _busy = false);
      final selected = await showAreaInspectionStaffPicker(
        context,
        areaName: widget.service.inspectionAreaName(area),
        staff: staff
            .where((person) =>
                person.id.toLowerCase() !=
                widget.service.currentUserId.toLowerCase())
            .toList(),
        currentStaffId: task?['staffUserId'] as String?,
      );
      if (!mounted || selected == null) return;
      setState(() => _busy = true);
      await widget.service.assignAreaInspection(
          widget.lot.id, area, selected.id, task?['version'] as int?);
      await _load();
    } catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = e.toString();
        });
    }
  }

  Future<void> _takeOverAndSubmit(
      String area, Map<String, dynamic>? task) async {
    if (task != null &&
        task['staffUserId'] == widget.service.currentUserId &&
        task['status'] != 'Accepted') {
      await _selfSubmit(area, task);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.assignAreaInspection(widget.lot.id, area,
          widget.service.currentUserId, task?['version'] as int?);
      await _load();
      if (!mounted) return;
      final updated = _task(area);
      if (updated != null &&
          updated['staffUserId'] == widget.service.currentUserId) {
        await _selfSubmit(area, updated);
      }
    } catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = e.toString();
        });
    }
  }

  Future<void> _selfSubmit(String area, Map<String, dynamic> task) async {
    final scope = InlineInspectionHost.maybeOf(context);
    final formTask = <String, dynamic>{
      ...task,
      'lotCode': widget.lot.batchCode,
      'areaName': widget.service.inspectionAreaName(area),
    };
    if (scope != null) {
      scope.show(AreaInspectionDetailScreen(
        task: formTask,
        managerConfirmation: true,
        onCancel: scope.close,
        onSubmit: (payload) async {
          await widget.service
              .submitOwnAreaInspection(widget.lot.id, area, payload);
          if (!mounted) return;
          await _refreshAfterConfirmation();
          scope.close();
        },
      ));
      return;
    }

    final payload = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
          builder: (_) => AreaInspectionDetailScreen(task: formTask, managerConfirmation: true)),
    );
    if (!mounted || payload == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service
          .submitOwnAreaInspection(widget.lot.id, area, payload);
      await _refreshAfterConfirmation();
    } catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = e.toString();
        });
    }
  }

  Future<void> _refreshAfterConfirmation() async {
    await widget.service.refreshOne(widget.lot.id);
    await widget.service.loadInspectionDetails(widget.lot.id, force: true);
    if (mounted) await _load();
  }

  Future<void> _review(
      String area, Map<String, dynamic> task, bool accept) async {
    final text = accept
        ? ''
        : await showAreaInspectionRecheckForm(
            context,
            lotCode: widget.lot.batchCode,
            areaName: widget.service.inspectionAreaName(area),
          );
    if (!mounted || text == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.reviewAreaInspection(
          widget.lot.id, area, task['version'] as int, accept, text);
      await widget.service.refreshOne(widget.lot.id);
      await widget.service.loadInspectionDetails(widget.lot.id, force: true);
      if (mounted) await _load();
    } catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = e.toString();
        });
    }
  }

  Future<void> _decide(String area, Map<String, dynamic> task) async {
    final decision = await showAreaInspectionDispositionForm(context,
        areaName: widget.service.inspectionAreaName(area),
        live: (task['actualQuantity'] as int) - (task['deadQuantity'] as int),
        canRejectLot: widget.lot.plannedAreaQuantities.keys
            .every((id) => _task(id)?['status'] == 'Accepted'));
    if (!mounted || decision == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.decideAreaInspection(
          widget.lot.id,
          area,
          task['version'] as int,
          decision.decision,
          decision.accepted,
          decision.notes);
      await widget.service.refreshOne(widget.lot.id);
      await widget.service.loadInspectionDetails(widget.lot.id, force: true);
      if (mounted) await _load();
    } catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = e.toString();
        });
    }
  }

  int _compareAreaNames(String a, String b) {
    final pattern = RegExp(r'\d+|\D+');
    final left =
        pattern.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final right =
        pattern.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    for (var i = 0; i < left.length && i < right.length; i++) {
      final x = int.tryParse(left[i]), y = int.tryParse(right[i]);
      final comparison =
          x != null && y != null ? x.compareTo(y) : left[i].compareTo(right[i]);
      if (comparison != 0) return comparison;
    }
    return left.length.compareTo(right.length);
  }

  Color _statusColor(BuildContext context, String? status) => switch (status) {
        'Accepted' => Colors.green.shade800,
        'Submitted' => Colors.blue.shade800,
        'ChangesRequested' => Colors.deepOrange.shade800,
        'Assigned' => Colors.teal.shade800,
        _ => Theme.of(context).colorScheme.onSurfaceVariant,
      };

  String _dispositionLabel(String value) => switch (value) {
        'Accepted' || 'Accept' => 'Tiếp nhận',
        'Partial' => 'Tiếp nhận một phần',
        'RejectArea' => 'Từ chối khu',
        'RejectLot' => 'Từ chối toàn lô',
        _ => value,
      };

  Widget _qualitySummary(BuildContext context, Map<String, dynamic> task) {
    final total = task['actualQuantity'];
    final groups = [
      ('Khỏe', task['healthyQuantity'], const Color(0xFF18765C)),
      ('Yếu', task['weakQuantity'], const Color(0xFF986200)),
      ('Bị thương', task['injuredQuantity'], const Color(0xFFAD5428)),
      ('Chết', task['deadQuantity'], const Color(0xFFB43B45)),
    ];
    if (total is! int || total <= 0 || groups.any((g) => g.$2 is! int)) {
      return const Text('Báo cáo cũ chưa có số liệu phân loại sức khỏe.');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Thực nhận: $total con',
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 480 ? 4 : 2;
        const gap = 8.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final group in groups)
            Container(
              width: width,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: group.$3.withValues(alpha: 0.07),
                border: Border.all(color: group.$3.withValues(alpha: 0.25)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.$1,
                      style: TextStyle(
                          color: group.$3, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('${group.$2} con',
                      style: TextStyle(
                          color: group.$3, fontWeight: FontWeight.w700)),
                  Text(
                      '${((group.$2 as int) * 100 / total).toStringAsFixed(1)}%',
                      style: TextStyle(color: group.$3)),
                ],
              ),
            ),
        ]);
      }),
    ]);
  }

  Widget _areaCard(BuildContext context, MapEntry<String, int> entry) {
    final task = _task(entry.key);
    final status = task?['status'] as String?;
    final color = _statusColor(context, status);
    final person =
        task == null ? null : _names[task['staffUserId']] ?? 'Chưa xác định';
    final canAct = widget.enabled && !_busy && _error == null;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(widget.service.inspectionAreaName(entry.key),
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20)),
                child: Text(status == 'Accepted' && task?['result'] == 'Bad' && task?['disposition'] == null ? 'Chờ xử lý' : _status(status),
                    style:
                        TextStyle(color: color, fontWeight: FontWeight.w600)),
              ),
            ]),
        const SizedBox(height: 10),
        Text('Số cua dự kiến: ${entry.value} con',
            style: Theme.of(context).textTheme.bodyMedium),
        if (person != null) ...[
          const SizedBox(height: 4),
          Text('Người kiểm tra: $person'),
        ],
        if (status == 'Submitted' ||
            status == 'Accepted' ||
            status == 'ChangesRequested') ...[
          const SizedBox(height: 12),
          Divider(color: Theme.of(context).colorScheme.outlineVariant),
          const SizedBox(height: 8),
          if (task != null) _qualitySummary(context, task),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              avatar: Icon(
                  task?['result'] == 'Good'
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  size: 18),
              label: Text(
                  'Kết quả: ${task?['result'] == 'Good' ? 'Đạt' : 'Không đạt'}'),
              backgroundColor:
                  (task?['result'] == 'Good' ? Colors.green : Colors.red)
                      .withValues(alpha: 0.10),
            ),
          ),
        ],
        if (task?['notes'] != null && task!['notes'].toString().isNotEmpty)
          Text('Ghi chú kiểm tra: ${task['notes']}'),
        if (task?['reviewNotes'] != null &&
            task!['reviewNotes'].toString().isNotEmpty)
          Text('Lý do từ chối: ${task['reviewNotes']}'),
        if (task?['disposition'] != null) ...[
          const SizedBox(height: 8),
          Text(
              'Xử lý: ${_dispositionLabel(task!['disposition'] as String)} · ${task['acceptedLiveQuantity'] ?? 0} con'),
          if (task['dispositionNotes'] != null)
            Text('Lý do: ${task['dispositionNotes']}'),
        ],
        if (widget.enabled &&
            status == 'Accepted' &&
            task?['result'] == 'Bad' &&
            task?['disposition'] == null) ...[
          const SizedBox(height: 8),
          const Text('Báo cáo không đạt · Chờ quyết định xử lý'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
                onPressed: canAct ? () => _decide(entry.key, task!) : null,
                child: const Text('Xử lý kết quả')),
            OutlinedButton(
                onPressed: canAct ? () => _assign(entry.key, task) : null,
                child: const Text('Đổi nhân viên')),
            OutlinedButton(
                onPressed:
                    canAct ? () => _takeOverAndSubmit(entry.key, task) : null,
                child: const Text('Tự kiểm tra')),
          ]),
        ],
        if (widget.enabled && status != 'Accepted') ...[
          const SizedBox(height: 12),
          Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (task == null)
                  FilledButton.icon(
                      onPressed: canAct ? () => _assign(entry.key, null) : null,
                      icon:
                          const Icon(Icons.person_add_alt_1_outlined, size: 18),
                      label: const Text('Phân công')),
                if (task != null &&
                    (status == 'Assigned' || status == 'ChangesRequested'))
                  OutlinedButton.icon(
                      onPressed: canAct ? () => _assign(entry.key, task) : null,
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: const Text('Đổi nhân viên')),
                if (task == null ||
                    status == 'Assigned' ||
                    status == 'ChangesRequested')
                  FilledButton(
                      onPressed: canAct
                          ? () => _takeOverAndSubmit(entry.key, task)
                          : null,
                      child: const Text('Tự kiểm tra')),
                if (status == 'Submitted') ...[
                  FilledButton(
                      onPressed:
                          canAct ? () => _review(entry.key, task!, true) : null,
                      child: const Text('Duyệt báo cáo')),
                  FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                      ),
                      onPressed: canAct
                          ? () => _review(entry.key, task!, false)
                          : null,
                      child: const Text('Từ chối duyệt')),
                ],
              ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hideWhenEmpty && !_busy && _error == null && _tasks.isEmpty) {
      return const SizedBox.shrink();
    }
    final areas = widget.lot.plannedAreaQuantities.entries.toList()
      ..sort((a, b) => _compareAreaNames(
          widget.service.inspectionAreaName(a.key),
          widget.service.inspectionAreaName(b.key)));
    final assigned = areas.where((area) => _task(area.key) != null).length;
    final accepted =
        areas.where((area) => _task(area.key)?['status'] == 'Accepted').length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text('Phân công kiểm tra theo khu',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700))),
            IconButton(
                tooltip: 'Tải lại',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh)),
          ]),
          Text(
              'Đã phân công $assigned/${areas.length} khu · Đã duyệt $accepted/${areas.length} khu'),
          const SizedBox(height: 8),
          LinearProgressIndicator(
              value: areas.isEmpty ? 0 : assigned / areas.length),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          for (final area in areas) _areaCard(context, area),
        ]),
      ),
    );
  }
}
