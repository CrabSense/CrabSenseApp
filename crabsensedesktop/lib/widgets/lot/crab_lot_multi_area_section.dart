import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../theme/lot_detail_design.dart';
import '../../models/crab_lot_stocking_models.dart';
import '../../models/production_models.dart';
import '../../models/crab_lot_status.dart';
import '../../models/harvest_assignment.dart';
import '../../services/crab_lot_stocking_service.dart';
import '../../services/cloud_api_client.dart';
import '../../utils/stocking_area_decisions.dart';
import '../dashboard/glass_card.dart';
import 'crab_lot_stocking_summary_monitor.dart';
import 'stocking_staff_team_picker.dart';
import 'manager_stocking_dialog.dart';

class CrabLotMultiAreaSection extends StatefulWidget {
  const CrabLotMultiAreaSection({super.key, required this.service, required this.lot,
    required this.areaNames, required this.enabled, required this.scopeCurrent,
    required this.onWorkflowRefresh, required this.loadInspections,
    this.takeHeaderAssignmentRequest});
  final CrabLotStockingService service;
  final FarmingBatchRecord lot;
  final Map<String, String> areaNames;
  final bool enabled;
  final bool Function()? takeHeaderAssignmentRequest;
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
  bool _reloadQueued = false;
  Timer? _takeoverTimer;
  int _revision = 0;
  final Set<String> _expanded = {};
  bool get _current => mounted && widget.scopeCurrent();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _takeoverTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_current && _expanded.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    _takeoverTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CrabLotMultiAreaSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.lot;
    final current = widget.lot;
    if (previous.concurrencyVersion != current.concurrencyVersion ||
        previous.inboundDisplayStatus != current.inboundDisplayStatus ||
        previous.registeredQuantity != current.registeredQuantity ||
        previous.registrationTargetQuantity != current.registrationTargetQuantity ||
        previous.stockingAreasCompleted != current.stockingAreasCompleted) {
      _reloadQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_reloadQueued) unawaited(_load());
      });
    }
    if (widget.takeHeaderAssignmentRequest != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openHeaderAssignment());
    }
  }

  void _openHeaderAssignment() {
    if (!_current || (_decisions == null && _error == null)) return;
    if (widget.takeHeaderAssignmentRequest?.call() != true) return;
    if (!_singleArea || _busy || _decisions == null) return;
    final area = widget.lot.farmingAreaIds.single.toLowerCase();
    final task = _tasks?.where((task) =>
        task.farmingAreaId.toLowerCase() == area).firstOrNull;
    if (_canPlanStocking ||
        (task?.assignmentStatus == CrabLotStockingAssignmentStatus.assigned &&
            task!.activeStaffUserIds.isEmpty)) {
      unawaited(_assign(area, task));
    }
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
    _reloadQueued = false;
    final service = widget.service;
    final lot = widget.lot;
    final generation = service.scopeGeneration;
    bool current() => _current &&
        identical(widget.service, service) &&
        widget.lot.id == lot.id &&
        service.isScopeCurrent(generation);

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final (tasks, rows) = await (
        Future.sync(() => service.loadAreaTasks(lot)),
        Future.sync(() => widget.loadInspections(lot.id)),
      ).wait;
      if (!current()) return;
      final decisions = StockingAreaDecisions.fromRows(
        rows,
        expectedAreas: lot.farmingAreaIds,
      );
      setState(() {
        _tasks = tasks;
        _decisions = decisions;
        _revision++;
      });

      final revision = _revision;
      for (final area in tasks.map((task) => task.farmingAreaId).toSet()) {
        unawaited(_loadStaffNames(
          Future.sync(() => service.loadTeamCandidates(lot, area, generation)),
          () => current() && revision == _revision,
        ));
      }
    } on ParallelWaitError catch (failure) {
      if (!current()) return;
      final (taskError, inspectionError) =
          failure.errors as (AsyncError?, AsyncError?);
      final source = taskError != null
          ? 'danh sách phân công theo khu'
          : 'kết quả kiểm tra theo khu';
      setState(() {
        _error = 'Không tải được $source. '
            '${_errorDetail((taskError ?? inspectionError!).error)}';
      });
    } finally {
      if (current()) {
        setState(() => _busy = false);
        if (_reloadQueued) {
          await _load();
        } else {
          _openHeaderAssignment();
        }
      }
    }
  }

  Future<void> _loadStaffNames(
    Future<List<HarvestAssignmentStaff>> request,
    bool Function() current,
  ) async {
    try {
      final staff = await request;
      if (!current()) return;
      setState(() {
        for (final person in staff) {
          _staffNames[person.id.toLowerCase()] = person.fullName;
        }
      });
    } catch (_) {
      // The table can still display staff IDs.
    }
  }

  bool get _awaitingLotInspection =>
      widget.lot.displayWorkflowStatus == CrabLotWorkflowStatus.pending ||
      widget.lot.displayWorkflowStatus == CrabLotWorkflowStatus.inspecting;

  bool get _canPlanStocking => widget.enabled && !widget.lot.isClosed &&
      widget.lot.displayWorkflowStatus == CrabLotWorkflowStatus.pendingStocking &&
      _tasks?.isEmpty == true && _decisions?.hasInspections == false;

  bool get _singleArea => widget.lot.farmingAreaIds.length == 1;

  Future<void> _planStocking() async {
    if (!_current || _busy || !_canPlanStocking) return;
    setState(() { _busy = true; _error = null; });
    try {
      final (lot, capacity, version) = await widget.service.loadStockingPlan(widget.lot);
      if (!mounted || !_current) return;
      final plan = await showDialog<Map<String, int>>(
        context: context,
        builder: (_) => _StockingPlanDialog(
          lot: lot, capacity: capacity, areaNames: widget.areaNames),
      );
      if (!_current || plan == null) return;
      await widget.service.saveStockingPlan(lot, version, plan);
      if (_current) await widget.onWorkflowRefresh();
    } catch (error) {
      if (_current) setState(() => _error = 'Không lưu được phân bổ. ${_errorDetail(error)}');
    } finally {
      if (_current) {
        setState(() => _busy = false);
        if (_reloadQueued) await _load();
      }
    }
  }

  Future<void> _executeAsManager(String area) async {
    if (!_current) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManagerStockingDialog(
        service: widget.service, lotId: widget.lot.id, areaId: area,
      ),
    );
  }

  Future<void> _assign(String area, [CrabLotStockingTask? task, bool self = false]) async {
    if (!_current || _busy || !widget.enabled || _decisions == null) return;
    final planned = widget.lot.plannedAreaQuantities[area.toLowerCase()] ??
        widget.lot.registrationTargetQuantity ?? widget.lot.initialQuantity;
    final autoPlan = task == null && _singleArea && _canPlanStocking;
    if (!autoPlan && _decisions!.target(area, planned) <= 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final generation = widget.service.scopeGeneration;
    var refresh = false;
    var saved = false;
    var preparingPlan = autoPlan;
    var planWriteAttempted = false;
    var lot = widget.lot;
    String? assignmentError;
    try {
      if (autoPlan) {
        final (fresh, capacity, version) =
            await widget.service.loadStockingPlan(lot);
        if (!_current || !widget.service.isScopeCurrent(generation)) return;
        final areaKey = area.toLowerCase();
        final target = fresh.registrationTargetQuantity ?? 0;
        if (fresh.farmingAreaIds.length != 1 ||
            fresh.farmingAreaIds.single.toLowerCase() != areaKey ||
            target <= 0 ||
            !capacity.containsKey(areaKey)) {
          throw StateError('Thông tin khu hoặc số cua tiếp nhận đã thay đổi.');
        }
        final missing = target - capacity[areaKey]!;
        if (missing > 0) {
          throw StateError('Thiếu $missing hộp để phân bổ $target con.');
        }
        if (fresh.plannedAreaQuantities[areaKey] != target) {
          planWriteAttempted = true;
          await widget.service.saveStockingPlan(fresh, version, {areaKey: target});
          await widget.onWorkflowRefresh();
          if (!_current || !widget.service.isScopeCurrent(generation)) return;
        }
        lot = fresh;
        preparingPlan = false;
      }
      final staff = await widget.service.loadTeamCandidates(lot, area, generation);
      if (!mounted || !_current) return;
      final choice = self ? [widget.service.currentManagerId] : await showStockingStaffTeamPicker(context,
        staff: staff,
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
        final assigned = await widget.service.assignAreaTask(lot, area, choice);
        saved = true;
        if (!_current || !widget.service.isScopeCurrent(generation)) return;
        setState(() {
          _tasks = [
            ...?_tasks?.where((task) => task.farmingAreaId.toLowerCase() != area.toLowerCase()),
            assigned,
          ];
          for (final person in staff) {
            _staffNames[person.id.toLowerCase()] = person.fullName;
          }
        });
      } else {
        await widget.service.updateAreaTeam(task, choice);
      }
      saved = true;
      if (self && _current) await _executeAsManager(area);
      await widget.onWorkflowRefresh();
    } catch (error) {
      final action = saved
          ? 'Đã lưu phân công nhưng chưa cập nhật được chi tiết lô.'
          : refresh
              ? 'Chưa xác nhận được kết quả phân công.'
              : preparingPlan
                  ? 'Không thể tự phân bổ cua.'
                  : 'Không tải được danh sách nhân viên.';
      assignmentError = '$action ${_errorDetail(error)}';
    } finally {
      if (_current) {
        try {
          if (planWriteAttempted && !saved) {
            try {
              await widget.onWorkflowRefresh();
            } catch (error) {
              assignmentError ??=
                  'Không tải lại được thông tin phân bổ. ${_errorDetail(error)}';
            }
          }
          if (_current) {
            setState(() => _busy = false);
            if (refresh || planWriteAttempted || _reloadQueued) await _load();
          }
        } finally {
          if (_current) {
            setState(() {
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
          0
    };
    return GlassCard(padding: const EdgeInsets.all(LotDetailTokens.cardPadding), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Thả cua theo khu', style: Theme.of(context).textTheme.titleMedium)),
          IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh, size: 20), tooltip: 'Tải lại'),
        ]),
        if (_awaitingLotInspection)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(
              'Chờ kiểm tra',
              style: TextStyle(color: LotDetailTokens.textSecondary),
            ),
          ),
        if (!_singleArea && (_canPlanStocking ||
            (tasks == null && _error == null && widget.enabled &&
                !widget.lot.isClosed &&
                widget.lot.displayWorkflowStatus == CrabLotWorkflowStatus.pendingStocking)))
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _busy || !_canPlanStocking ? null : _planStocking,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Phân bổ cua theo sức chứa'),
            ),
          ),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 12),
        _workTable(plan, tasks ?? const []),
        if (tasks?.isNotEmpty == true)
            CrabLotStockingSummaryMonitor(key: ValueKey(_revision), service: widget.service,
              lot: widget.lot, staffName: 'Theo từng khu', managerName: 'Quản lý phụ trách',
              areaName: 'Các khu của lô', scopeCurrent: () => _current,
              onWorkflowRefresh: () async { await widget.onWorkflowRefresh(); await _load(); }),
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
    const headers = ['Khu vực', 'Chỉ tiêu thả', 'Phụ trách', 'Đã phân hộp', 'Còn lại', 'Tiến độ phân hộp', 'Tiến độ khu', 'Thao tác'];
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
    final adjustedTarget = widget.lot.registrationTargetQuantity;
    // The saved plan predates any area-specific shortfall approvals.
    final originalTarget = adjustedTarget == null
        ? null
        : adjustedTarget + (widget.lot.approvedStockingShortfallQuantity ?? 0);
    final savedPlan = widget.lot.plannedAreaQuantities;
    final plannedAfterInspection = decisions?.hasInspections == false &&
        originalTarget != null &&
        originalTarget > 0 &&
        savedPlan.values.fold<int>(0, (sum, quantity) => sum + quantity) ==
            originalTarget;
    final ready = decisions != null && (plannedAfterInspection ||
        (decisions.allDecided && decisions.hasInspections));
    final target = task?.targetQuantity ?? (ready ? decisions.target(area, planned) : null);
    final registered = task?.registeredQuantity ?? (ready ? 0 : null);
    final remaining = task?.remainingQuantity ?? target;
    final complete = task?.assignmentStatus == CrabLotStockingAssignmentStatus.completed;
    final canAssign = ready && target != null && target > 0 && !rejected && (widget.lot.displayWorkflowStatus == CrabLotWorkflowStatus.pendingStocking || widget.lot.displayWorkflowStatus == CrabLotWorkflowStatus.allocating);
    final status = switch (task?.assignmentStatus) {
      CrabLotStockingAssignmentStatus.assigned => 'Đã giao việc',
      CrabLotStockingAssignmentStatus.inProgress => remaining == 0
          ? 'Chờ xác nhận khu'
          : 'Đang thả',
      CrabLotStockingAssignmentStatus.summarySubmitted => 'Đã gửi tổng kết',
      CrabLotStockingAssignmentStatus.completed => 'Hoàn thành khu',
      null when rejected || widget.lot.inboundDisplayStatus == CrabLotWorkflowStatus.rejected => 'Không tiếp nhận',
      null when widget.lot.displayWorkflowStatus == CrabLotWorkflowStatus.cancelled => 'Lô đã hủy',
      null when _awaitingLotInspection || (_tasks == null && _error == null) => '—',
      null when decisions == null => 'Chưa có dữ liệu',
      null when !ready => 'Chưa có chỉ tiêu',
      null when target == 0 => 'Không phân bổ',
      null => 'Chưa giao việc',
    };
    final names = task?.activeStaffUserIds.map((id) {
      final key = id.toLowerCase();
      final name = key == widget.service.currentManagerId.toLowerCase()
          ? widget.service.currentManagerName
          : _staffNames[key];
      return name?.trim().isNotEmpty == true ? name! : '—';
    }).join(', ');
    final details = _areaCard(area, planned, task);
    final expanded = details != null && _expanded.contains(area);
    final assigning = task == null &&
        (canAssign || (_singleArea && _canPlanStocking));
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
        cell(7, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (assigning) TextButton(
            onPressed: widget.enabled && !_busy ? () => _assign(area, null, true) : null,
            child: const Text('Tự thả cua'),
          ),
          if (assigning || details != null) TextButton.icon(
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
        ),
        ])),
      ]),
      if (expanded) SizedBox(width: width, child: details),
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
            title: const Text('Duyệt báo thiếu khi thả'),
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
                        Text('Chỉ tiêu hiện tại: ${task.targetQuantity} con'),
                        Text('Còn phải thả: ${task.remainingQuantity} con'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (reports.isEmpty)
                      const Text('Khu này không có báo thiếu chờ duyệt.'),
                    for (final report in reports) ...[
                      Card.outlined(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Báo thiếu ${report.missing} con',
                                  style: theme.textTheme.titleMedium),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                children: [
                                  Text(report.reporter?.trim().isNotEmpty == true
                                      ? report.reporter!
                                      : 'Chưa xác định người gửi'),
                                  if (report.reportedAt?.toLocal() case final sentAt?)
                                    Text(
                                      '${localizations.formatCompactDate(sentAt)} · '
                                      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(sentAt))}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text('Lý do thiếu', style: theme.textTheme.labelLarge),
                              const SizedBox(height: 4),
                              Text(report.reason),
                              const Divider(height: 24),
                              if (report.missing > 0 && report.missing <= task.remainingQuantity) ...[
                                Text('Sau khi duyệt', style: theme.textTheme.titleSmall),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 20,
                                  runSpacing: 4,
                                  children: [
                                    Text('Chỉ tiêu: ${task.targetQuantity - report.missing} con'),
                                    Text('Còn phải thả: ${task.remainingQuantity - report.missing} con'),
                                  ],
                                ),
                              ] else
                                Text(
                                  'Số báo thiếu vượt số cua còn phải thả.',
                                  style: TextStyle(color: theme.colorScheme.error),
                                ),
                              const SizedBox(height: 14),
                              Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton(
                                  onPressed: report.missing > 0 && report.missing <= task.remainingQuantity
                                      ? () => Navigator.pop(dialogContext, report.id)
                                      : null,
                                  child: const Text('Duyệt báo thiếu khi thả'),
                                ),
                              ),
                            ],
                          ),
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

  Future<void> _showShortfallHistory(CrabLotStockingTask task) {
    final area = widget.areaNames[task.farmingAreaId.toLowerCase()] ?? 'Khu nuôi';
    return showShortfallHistoryDialog(
      context,
      title: 'Lịch sử duyệt báo thiếu · $area',
      history: widget.service.loadShortfallHistory(task).then(
        (entries) => [(area: null, entries: entries)],
      ),
      scopeCurrent: () => mounted && _current,
    );
  }

  Widget? _areaCard(String area, int target, CrabLotStockingTask? task) {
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
            (task.assignmentStatus == CrabLotStockingAssignmentStatus.assigned ||
             task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress))
          TextButton.icon(
            onPressed: widget.enabled && !_busy
                ? task.isAssignedStaff
                    ? () async { await _executeAsManager(area); if (_current) await _load(); }
                    : task.assignmentStatus == CrabLotStockingAssignmentStatus.assigned &&
                      DateTime.now().difference(task.assignedAt) >= const Duration(minutes: 10)
                        ? () => _assign(area, task, true)
                        : null
                : null,
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('Tự thả cua'),
          ),
        if (task.isResponsibleManager && !task.isAssignedStaff &&
            task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress &&
            task.remainingQuantity > 0)
          TextButton(
            onPressed: widget.enabled && !_busy ? () => _reviewShortfall(task) : null,
            child: const Text('Duyệt báo thiếu khi thả'),
          ),
        if (effective > 0 && task.isResponsibleManager &&
            (task.assignmentStatus == CrabLotStockingAssignmentStatus.assigned ||
                task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress))
          TextButton.icon(
            onPressed: widget.enabled && !_busy ? () => _assign(area, task) : null,
            icon: const Icon(Icons.manage_accounts_outlined),
            label: const Text('Đổi nhân viên'),
          ),
      ],
    ];
    final hasAdjustedTarget = task != null && task.targetQuantity < effective;
    final showPlanned = decisions?.allDecided == true && target != effective;
    final notes = <String>[
      if (showPlanned) 'Dự kiến ban đầu: $target con',
      if (hasAdjustedTarget) 'Chỉ tiêu sau duyệt báo thiếu: ${task.targetQuantity} con',
    ];
    if (notes.isEmpty && actions.isEmpty) return null;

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

class _StockingPlanDialog extends StatefulWidget {
  const _StockingPlanDialog({
    required this.lot,
    required this.capacity,
    required this.areaNames,
  });

  final FarmingBatchRecord lot;
  final Map<String, int> capacity;
  final Map<String, String> areaNames;

  @override
  State<_StockingPlanDialog> createState() => _StockingPlanDialogState();
}

Map<String, int>? suggestStockingAllocation(
  Map<String, int> capacity,
  int target,
) {
  final available = capacity.values.fold(0, (sum, count) => sum + count);
  if (target <= 0 || target > available || capacity.values.any((count) => count < 0)) {
    return null;
  }

  final quantities = capacity.map(
    (area, boxes) => MapEntry(area, target * boxes ~/ available),
  );
  final priority = capacity.keys.toList()
    ..sort((a, b) {
      final remainderA = target * capacity[a]! % available;
      final remainderB = target * capacity[b]! % available;
      final order = remainderB.compareTo(remainderA);
      return order == 0 ? a.compareTo(b) : order;
    });
  final assigned = quantities.values.fold(0, (sum, count) => sum + count);
  for (final area in priority.take(target - assigned)) {
    quantities[area] = quantities[area]! + 1;
  }
  return quantities;
}

class _StockingPlanDialogState extends State<_StockingPlanDialog> {
  late final _inputs = {
    for (final area in widget.capacity.keys)
      area: TextEditingController(
        text: widget.capacity.length == 1
            ? (widget.lot.registrationTargetQuantity ?? 0).toString()
            : (widget.lot.plannedAreaQuantities[area] ?? 0).toString(),
      ),
  };

  Widget _allocationRow(Widget area, Widget capacity, Widget quota,
      {bool heading = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: DefaultTextStyle.merge(
          style: heading
              ? const TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                  color: LotDetailTokens.textSecondary)
              : null,
          child: Row(
            children: [
              Expanded(flex: 3, child: area),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: capacity),
              const SizedBox(width: 12),
              Expanded(flex: 3, child: quota),
            ],
          ),
        ),
      );

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final quantities = _inputs.map((area, input) => MapEntry(area, int.tryParse(input.text)));
    final target = widget.lot.registrationTargetQuantity ?? 0;
    final total = quantities.values.fold<int>(0, (sum, value) => sum + (value ?? 0));
    bool isValid(String area, int? quantity) =>
        quantity != null && quantity >= 0 && quantity <= widget.capacity[area]!;
    final available = widget.capacity.values.fold(0, (sum, count) => sum + count);
    final valid = target > 0 && total == target &&
        quantities.entries.every((entry) => isValid(entry.key, entry.value));
    return AlertDialog(
      title: const Text('Phân bổ cua đã tiếp nhận'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: LotDetailTokens.activeTab,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Text('Đã phân bổ $total / $target con',
                          style: Theme.of(context).textTheme.titleSmall),
                        if (_inputs.length > 1)
                          OutlinedButton.icon(
                            onPressed: target > 0 && available >= target
                                ? () {
                                    final suggested = suggestStockingAllocation(
                                        widget.capacity, target);
                                    if (suggested == null) return;
                                    setState(() {
                                      for (final entry in suggested.entries) {
                                        _inputs[entry.key]!.text = entry.value.toString();
                                      }
                                    });
                                  }
                                : null,
                            icon: const Icon(Icons.auto_fix_high_outlined, size: 16),
                            label: const Text('Tự động phân bổ'),
                          ),
                      ],
                    ),
                    if (available < target || total != target) ...[
                      const SizedBox(height: 6),
                      Text(
                        available < target
                            ? 'Thiếu ${target - available} hộp để phân bổ.'
                            : total < target
                                ? 'Còn ${target - total} con chưa phân bổ.'
                                : 'Đã phân bổ vượt ${total - target} con.',
                        style: TextStyle(
                          color: available < target || total > target
                              ? Theme.of(context).colorScheme.error
                              : LotDetailTokens.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _allocationRow(
                const Text('Khu vực'),
                const Text('Hộp khả dụng', textAlign: TextAlign.right),
                const Text('Chỉ tiêu thả', textAlign: TextAlign.right),
                heading: true,
              ),
              for (final entry in _inputs.entries) ...[
                const Divider(height: 1),
                _allocationRow(
                  Text(widget.areaNames[entry.key] ?? entry.key,
                      style: Theme.of(context).textTheme.titleSmall),
                  Text('${widget.capacity[entry.key]} hộp',
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: LotDetailTokens.textSecondary)),
                  Semantics(
                    label: 'Chỉ tiêu thả · ${widget.areaNames[entry.key] ?? entry.key}',
                    child: TextField(
                      controller: entry.value,
                      readOnly: widget.capacity.length == 1,
                      selectAllOnFocus: true,
                      textAlign: TextAlign.right,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        isDense: true,
                        suffixText: 'con',
                        errorMaxLines: 2,
                        errorText: widget.capacity.length == 1 ||
                                isValid(entry.key, quantities[entry.key])
                            ? null
                            : 'Từ 0 đến ${widget.capacity[entry.key]} con.',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, {
            for (final entry in quantities.entries)
              if (entry.value! > 0) entry.key: entry.value!,
          }) : null,
          child: const Text('Xác nhận phân bổ'),
        ),
      ],
    );
  }
}

typedef ShortfallHistoryGroup = ({
  String? area,
  List<({
    String? reason,
    int before,
    int after,
    String? approver,
    DateTime approvedAt,
    String? reporter,
    DateTime? reportedAt,
  })> entries,
});

Future<void> showShortfallHistoryDialog(
  BuildContext context, {
  required String title,
  required Future<List<ShortfallHistoryGroup>> history,
  required bool Function() scopeCurrent,
}) {
  return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 520,
          child: FutureBuilder(
            future: history,
            builder: (context, snapshot) {
              if (!scopeCurrent()) return const Text('Phạm vi quản lý đã thay đổi.');
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) return const Text('Không tải được lịch sử duyệt báo thiếu.');
              final groups = snapshot.data ?? [];
              if (groups.every((group) => group.entries.isEmpty)) return const Text('Khu này chưa có lần duyệt báo thiếu.');
              final theme = Theme.of(context);
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final group in groups)
                    if (group.entries.isNotEmpty) ...[
                      if (group.area != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(group.area!, style: theme.textTheme.titleSmall),
                        ),
                      for (final entry in group.entries)
                      Card.outlined(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Giảm chỉ tiêu ${entry.before - entry.after} con',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 24,
                                runSpacing: 6,
                                children: [
                                  Text('Trước duyệt: ${entry.before} con'),
                                  Text(
                                    'Sau duyệt: ${entry.after} con',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                              const Divider(height: 24),
                              Text('Lý do thiếu', style: theme.textTheme.labelLarge),
                              const SizedBox(height: 4),
                              Text(entry.reason?.trim().isNotEmpty == true
                                  ? entry.reason!
                                  : 'Chưa ghi nhận lý do'),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 16,
                                runSpacing: 4,
                                children: [
                                  Text('Người gửi: ${entry.reporter?.trim().isNotEmpty == true ? entry.reporter! : 'Chưa ghi nhận'}'),
                                  Text('Thời điểm gửi: ${entry.reportedAt == null ? 'Chưa ghi nhận' : _formatShortfallTime(entry.reportedAt!)}'),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 16,
                                runSpacing: 4,
                                children: [
                                  Text('Người duyệt: ${entry.approver?.trim().isNotEmpty == true ? entry.approver! : 'Chưa ghi nhận'}'),
                                  Text('Thời điểm duyệt: ${_formatShortfallTime(entry.approvedAt)}'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Đóng')),
        ],
      ),
    );
  }

  String _formatShortfallTime(DateTime timestamp) {
    final date = timestamp.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(date.day)}/${pad(date.month)}/${date.year} · '
        '${pad(date.hour)}:${pad(date.minute)}';
  }
