// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../theme/lot_detail_design.dart';
import '../../models/crab_lot_stocking_models.dart';
import '../../models/production_models.dart';
import '../../models/crab_lot_status.dart';
import '../../services/crab_lot_stocking_service.dart';
import '../../services/cloud_api_client.dart';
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
  bool _assigning = false;
  int _revision = 0;
  final Set<String> _expanded = {};
  bool get _current => mounted && widget.scopeCurrent();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String _errorDetail(Object error) => switch (error) {
    CloudApiException(:final statusCode, :final message)
        when statusCode == null || (statusCode >= 400 && statusCode < 500) =>
      statusCode == null ? message : 'HTTP $statusCode · $message',
    CloudApiException(:final statusCode) => 'HTTP $statusCode',
    StateError(:final message) => message,
    _ => 'Vui lòng thử lại.',
  };

  Future<void> _load() async {
    if (!_current || _busy) return;
    setState(() { _busy = true; _error = null; _decisions = null; });
    var source = 'danh sách phân công theo khu';
    try {
      final tasks = await widget.service.loadAreaTasks(widget.lot);
      source = 'kết quả kiểm tra theo khu';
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
    } catch (error) {
      if (_current) {
        setState(() => _error = 'Không tải được $source. ${_errorDetail(error)}');
      }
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
    setState(() {
      _busy = true;
      _assigning = true;
      _error = null;
    });
    final generation = widget.service.scopeGeneration;
    var refresh = false;
    var saved = false;
    String? assignmentError;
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
      refresh = true;
      if (task == null) {
        await widget.service.assignAreaTask(widget.lot, area, choice);
      } else {
        await widget.service.updateAreaTeam(task, choice);
      }
      saved = true;
      await widget.onWorkflowRefresh();
    } catch (error) {
      final action = saved
          ? 'Đã lưu phân công nhưng chưa cập nhật được chi tiết lô.'
          : refresh
              ? 'Chưa xác nhận được kết quả phân công.'
              : 'Không tải được danh sách nhân viên.';
      assignmentError = '$action ${_errorDetail(error)}';
    } finally {
      if (_current) {
        setState(() => _busy = false);
        try {
          if (refresh) await _load();
        } finally {
          if (_current) {
            setState(() {
              _assigning = false;
              final message = assignmentError;
              final reloadError = _error;
              if (message != null) {
                _error = reloadError == null ? message : '$message\n$reloadError';
              }
            });
          }
        }
      }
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
    return GlassCard(padding: const EdgeInsets.all(LotDetailTokens.cardPadding), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Thả cua theo khu', style: Theme.of(context).textTheme.titleMedium)),
          IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh, size: 20), tooltip: 'Tải lại'),
        ]),
        if (_canAdjustPlan)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: _busy ? null : _adjust, icon: const Icon(Icons.tune),
            label: const Text('Điều chỉnh phân bổ'))),
        if (_busy && !_assigning) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (tasks != null) ...[
          const SizedBox(height: 12),
          _workTable(plan, tasks),
          if (tasks.isNotEmpty)
            CrabLotStockingSummaryMonitor(key: ValueKey(_revision), service: widget.service,
              lot: widget.lot, staffName: 'Theo từng khu', managerName: 'Quản lý phụ trách',
              areaName: 'Các khu của lô', scopeCurrent: () => _current,
              onWorkflowRefresh: () async { await widget.onWorkflowRefresh(); await _load(); }),
        ],
      ]));
  }

  Widget _workTable(Map<String, int> plan, List<CrabLotStockingTask> tasks) {
    final decisions = _decisions;
    CrabLotStockingTask? taskFor(String id) => tasks.where(
      (t) => t.farmingAreaId.toLowerCase() == id.toLowerCase()).firstOrNull;
    bool rejected(String id) {
      final disposition = decisions?.forArea(id)?['disposition'];
      return disposition == 'RejectArea' || disposition == 'RejectLot';
    }
    int priority(String id, int planned) {
      if (rejected(id)) return 3;
      final task = taskFor(id);
      if (task?.assignmentStatus == CrabLotStockingAssignmentStatus.completed) return 2;
      return 0;
    }
    final entries = plan.entries.toList()..sort((a, b) {
      final order = priority(a.key, a.value).compareTo(priority(b.key, b.value));
      if (order != 0) return order;
      return (widget.areaNames[a.key.toLowerCase()] ?? a.key)
          .compareTo(widget.areaNames[b.key.toLowerCase()] ?? b.key);
    });
    const fractions = <int>[10, 12, 19, 11, 10, 12, 13];
    const actionsColumn = 7;
    const headers = ['Khu vực', 'Chỉ tiêu thả', 'Phụ trách', 'Đã phân hộp', 'Còn lại', 'Tiến độ', 'Trạng thái', 'Thao tác'];
    return LayoutBuilder(builder: (context, constraints) {
      final actionWidth = MediaQuery.textScalerOf(context).scale(150) + 40;
      final minimumWidth = 730 + actionWidth;
      final width = constraints.maxWidth < minimumWidth
          ? minimumWidth : constraints.maxWidth;
      Widget cell(int index, Widget child) => SizedBox(
        width: index == actionsColumn
            ? actionWidth
            : (width - actionWidth) * fractions[index] / 87,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), child: child),
      );
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(width: width, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(color: LotDetailTokens.tableHeader, child: Row(children: [
            for (var i = 0; i < headers.length; i++)
              cell(i, Text(headers[i], style: const TextStyle(fontWeight: FontWeight.w700))),
          ])),
          for (final entry in entries)
            _workRow(entry.key.toLowerCase(), entry.value, taskFor(entry.key),
              rejected(entry.key), cell, width),
        ])),
      );
    });
  }

  Widget _workRow(String area, int planned, CrabLotStockingTask? task,
      bool rejected, Widget Function(int, Widget) cell, double width) {
    final decisions = _decisions;
    final ready = decisions != null && decisions.allDecided && decisions.hasInspections;
    final target = ready ? decisions.target(area, planned) : null;
    final registered = task?.registeredQuantity ?? (ready ? 0 : null);
    final remaining = task?.remainingQuantity ?? target;
    final complete = task?.assignmentStatus == CrabLotStockingAssignmentStatus.completed;
    final canAssign = decisions != null && decisions.target(area, planned) > 0 && !rejected;
    final status = rejected ? 'Không tiếp nhận cua' : complete ? 'Đã hoàn thành' :
        !ready && !canAssign ? 'Chờ chốt kiểm tra' : task == null ? 'Chưa phân công' :
        switch (task.assignmentStatus) {
          CrabLotStockingAssignmentStatus.assigned => 'Chờ bắt đầu',
          CrabLotStockingAssignmentStatus.inProgress => remaining == 0
              ? 'Đủ chỉ tiêu · Chờ xác nhận' : 'Đang thả cua',
          CrabLotStockingAssignmentStatus.summarySubmitted => 'Đã gửi tổng kết',
          CrabLotStockingAssignmentStatus.completed => 'Đã hoàn thành',
        };
    final names = task?.activeStaffUserIds.map((id) => _staffNames[id.toLowerCase()] ?? id).join(', ');
    final expanded = _expanded.contains(area);
    final assigning = task == null && canAssign;
    final progressTarget = task?.targetQuantity ?? target;
    final fraction = progressTarget != null && progressTarget > 0 && registered != null
        ? (registered / progressTarget).clamp(0.0, 1.0).toDouble() : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        cell(0, Text(widget.areaNames[area] ?? area,
          style: const TextStyle(fontWeight: FontWeight.w700))),
        cell(1, Text(target == null ? '—' : '$target con')),
        cell(2, Text(names == null || names.isEmpty ? '—' : names)),
        cell(3, Text(registered == null ? '—' : '$registered con')),
        cell(4, Text(remaining == null ? '—' : '$remaining con')),
        cell(5, fraction == null || rejected ? const Text('—') : Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${(fraction * 100).toStringAsFixed(0)}%'),
            const SizedBox(height: 5),
            LinearProgressIndicator(value: fraction, minHeight: 5),
          ])),
        cell(6, Text(status, style: TextStyle(fontWeight: FontWeight.w600,
          color: rejected ? LotDetailTokens.danger : complete ? LotDetailTokens.success : null))),
        cell(7, TextButton.icon(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: assigning
              ? (widget.enabled && !_busy ? () => _assign(area) : null)
              : () => setState(() {
            if (expanded) { _expanded.remove(area); } else { _expanded.add(area); }
          }),
          icon: Icon(
            assigning ? Icons.person_add_alt_1_outlined
                : expanded ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          label: Text(
            assigning ? 'Phân công thả cua' : expanded ? 'Thu gọn' : 'Chi tiết',
            maxLines: 1,
            softWrap: false,
          ),
        )),
      ]),
      if (expanded)
        SizedBox(width: width, child: _areaCard(area, planned, task)),
      const Divider(height: 1),
    ]);
  }

  Future<void> _reviewShortfall(CrabLotStockingTask task) async {
    if (!_current || _busy) return;
    setState(() => _busy = true);
    try {
      final reports = await widget.service.loadShortfalls(task);
      if (!mounted || !_current) return;
      final selected = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          final theme = Theme.of(dialogContext);
          final localizations = MaterialLocalizations.of(dialogContext);
          final area = widget.areaNames[task.farmingAreaId.toLowerCase()] ?? 'Khu nuôi';
          return AlertDialog(
            title: const Text('Duyệt báo thiếu cua'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${task.lotCode} · $area', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        Text('Chỉ tiêu ${task.targetQuantity} con'),
                        Text('Còn phải thả ${task.remainingQuantity} con'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (reports.isEmpty)
                      const Text('Khu này không có báo thiếu chờ duyệt.'),
                    for (final report in reports) ...[
                      const Divider(height: 24),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.person_outline, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              report.reporter?.trim().isNotEmpty == true
                                  ? report.reporter!
                                  : 'Chưa xác định người gửi',
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      if (report.reportedAt?.toLocal() case final sentAt?)
                        Text(
                          '${localizations.formatCompactDate(sentAt)} · '
                          '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(sentAt))}',
                          style: theme.textTheme.bodySmall,
                        ),
                      const SizedBox(height: 12),
                      Text('Báo thiếu ${report.missing} con', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      Text(report.reason),
                      const SizedBox(height: 12),
                      if (report.missing > 0 && report.missing <= task.remainingQuantity)
                        Text(
                          'Chỉ tiêu sau duyệt ${task.targetQuantity - report.missing} con'
                          ' · Còn phải thả ${task.remainingQuantity - report.missing} con',
                        )
                      else
                        const Text('Số báo thiếu vượt số cua còn phải thả.'),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: report.missing > 0 && report.missing <= task.remainingQuantity
                              ? () => Navigator.pop(dialogContext, report.id)
                              : null,
                          child: const Text('Duyệt báo thiếu'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Đóng'),
              ),
            ],
          );
        },
      );
      if (!_current || selected == null) return;
      await widget.service.approveShortfall(task, selected);
      if (!_current) return;
      await widget.onWorkflowRefresh();
    } catch (error) {
      if (mounted && _current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không duyệt được báo thiếu. $error')),
        );
      }
    } finally {
      if (_current) {
        setState(() => _busy = false);
        await _load();
      }
    }
  }

  Future<void> _showShortfallHistory(CrabLotStockingTask task) async {
    final history = widget.service.loadShortfallHistory(task);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Lịch sử duyệt báo thiếu · ${widget.areaNames[task.farmingAreaId.toLowerCase()] ?? 'Khu nuôi'}'),
        content: SizedBox(
          width: 520,
          child: FutureBuilder(
            future: history,
            builder: (context, snapshot) {
              if (!_current) return const Text('Phạm vi quản lý đã thay đổi.');
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) return const Text('Không tải được lịch sử duyệt báo thiếu.');
              final entries = snapshot.data ?? [];
              if (entries.isEmpty) return const Text('Khu này chưa có lần duyệt báo thiếu.');
              final localizations = MaterialLocalizations.of(context);
              return SingleChildScrollView(child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in entries)
                    ListTile(
                      title: Text('${entry.before} con → ${entry.after} con'),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry.reason ?? 'Chưa ghi nhận lý do'),
                          Text(entry.approver?.trim().isNotEmpty == true
                              ? entry.approver! : 'Không rõ người duyệt'),
                          Text(
                            '${localizations.formatCompactDate(entry.approvedAt.toLocal())} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(entry.approvedAt.toLocal()))}',
                          ),
                        ],
                      ),
                    ),
                ],
              ));
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Đóng')),
        ],
      ),
    );
  }

  Widget _areaCard(String area, int target, CrabLotStockingTask? task) {
    final decisions = _decisions;
    final effective = decisions?.target(area, target) ?? 0;
    final theme = Theme.of(context);
    final actions = <Widget>[
      if (task != null) ...[
        if (task.isResponsibleManager)
          TextButton.icon(
            onPressed: () => _showShortfallHistory(task),
            icon: const Icon(Icons.history),
            label: const Text('Lịch sử duyệt báo thiếu'),
          ),
        if (task.isResponsibleManager &&
            task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress &&
            task.remainingQuantity > 0)
          TextButton(
            onPressed: widget.enabled && !_busy ? () => _reviewShortfall(task) : null,
            child: const Text('Duyệt báo thiếu cua'),
          ),
        if (effective > 0 && task.isResponsibleManager &&
            (task.assignmentStatus == CrabLotStockingAssignmentStatus.assigned ||
                task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress))
          TextButton.icon(
            onPressed: widget.enabled && !_busy ? () => _assign(area, task) : null,
            icon: const Icon(Icons.manage_accounts_outlined),
            label: const Text('Thay đổi phân công'),
          ),
      ] else if (effective > 0)
        FilledButton(
          onPressed: widget.enabled && !_busy ? () => _assign(area) : null,
          child: const Text('Phân công thả cua'),
        ),
    ];
    final hasAdjustedTarget = task != null && task.targetQuantity < effective;
    final showPlanned = decisions?.allDecided == true && target != effective;
    final notes = <String>[
      if (showPlanned) 'Dự kiến ban đầu: $target con',
      if (hasAdjustedTarget) 'Chỉ tiêu sau duyệt báo thiếu: ${task.targetQuantity} con',
      if (decisions == null) 'Chưa tải được kết quả kiểm tra.',
    ];
    if (notes.isEmpty && actions.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final note in notes) Text(note, style: theme.textTheme.bodySmall),
          ...actions,
        ],
      ),
    );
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
