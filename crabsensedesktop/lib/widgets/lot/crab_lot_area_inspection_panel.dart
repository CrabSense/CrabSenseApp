import 'dart:async';

import 'package:flutter/foundation.dart';
import 'area_inspection_recheck_form.dart';
import 'area_inspection_disposition_form.dart';
import 'inline_inspection_host.dart';
import 'area_quality_form.dart';
import 'package:flutter/material.dart';
import '../../theme/lot_detail_design.dart';

import '../../models/production_models.dart';
import '../../models/crab_lot_status.dart';
import '../../services/crab_lot_inbound_service.dart';

class CrabLotAreaInspectionPanel extends StatefulWidget {
  const CrabLotAreaInspectionPanel(
      {super.key,
      required this.service,
      required this.lot,
      this.enabled = true,
      this.hideWhenEmpty = false,
      this.compactTable = false,
      this.emptyFallback,
      this.onReportsChanged});
  final CrabLotInboundService service;
  final FarmingBatchRecord lot;
  final bool enabled;
  final bool hideWhenEmpty;
  final bool compactTable;
  final Widget? emptyFallback;
  final VoidCallback? onReportsChanged;

  @override
  State<CrabLotAreaInspectionPanel> createState() => _AreaPanelState();
}

class _AreaPanelState extends State<CrabLotAreaInspectionPanel> {
  List<Map<String, dynamic>> _tasks = [];
  Map<String, String> _names = {};
  bool _busy = true;
  Timer? _refreshTimer;
  bool _tabVisible = true;
  bool _refreshingReports = false;
  int _loadGeneration = 0;
  String? _error;
  final Set<String> _expandedAreas = {};

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_tabVisible && widget.enabled && !_busy && !_refreshingReports) {
        unawaited(_refreshReports());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabVisible = TickerMode.of(context);
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshReports() async {
    _refreshingReports = true;
    final generation = _loadGeneration;
    try {
      final tasks = await widget.service.fetchAreaInspections(widget.lot.id);
      if (!mounted || _busy || generation != _loadGeneration) return;
      if (tasks.length == _tasks.length &&
          Iterable<int>.generate(tasks.length)
              .every((i) => mapEquals(tasks[i], _tasks[i]))) {
        return;
      }
      setState(() {
        _tasks = tasks;
        _error = null;
      });
      widget.onReportsChanged?.call();
    } catch (error) {
      debugPrint('Không thể tự cập nhật báo cáo kiểm tra: $error');
    } finally {
      _refreshingReports = false;
    }
  }

  Future<void> _load() async {
    ++_loadGeneration;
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
      if (mounted) widget.onReportsChanged?.call();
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
          builder: (_) => AreaInspectionDetailScreen(
              task: formTask, managerConfirmation: true)),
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
        'Accepted' => LotDetailTokens.success,
        'Submitted' => LotDetailTokens.information,
        'ChangesRequested' => LotDetailTokens.danger,
        'Assigned' => LotDetailTokens.primary,
        _ => Theme.of(context).colorScheme.onSurfaceVariant,
      };

  String _dispositionLabel(String value) => switch (value) {
        'Accepted' || 'Accept' => 'Tiếp nhận',
        'Partial' => 'Tiếp nhận một phần',
        'RejectArea' => 'Không tiếp nhận cua ở khu này',
        'RejectLot' => 'Từ chối toàn lô',
        _ => value,
      };

  Widget _inspectionNotes(BuildContext context, Map<String, dynamic> task) {
    final notes = task['notes']?.toString().trim() ?? '';
    final reviewNotes = task['reviewNotes']?.toString().trim() ?? '';
    final reason = task['dispositionNotes']?.toString().trim() ?? '';
    final disposition = task['disposition'];
    final accepted = task['acceptedLiveQuantity'];
    final decision = switch (disposition) {
      'Accepted' || 'Accept' => 'Nhận cua vào nuôi',
      'Partial' => 'Nhận một phần vào nuôi',
      'RejectArea' => 'Không tiếp nhận cua ở khu này',
      'RejectLot' => 'Không nhận cua của cả lô',
      _ => 'Xem kết quả tiếp nhận',
    };
    final theme = Theme.of(context);

    Widget section(String title, List<Widget> children) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            )),
            const SizedBox(height: 6),
            ...children,
          ],
        );

    final sections = [
      if (disposition != null)
        section('Tiếp nhận cua', [
          Text(
            accepted == null ? decision : '$decision · $accepted con',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Lý do: $reason'),
          ],
        ]),
      if (notes.isNotEmpty || reviewNotes.isNotEmpty)
        section('Ghi chú kiểm tra', [
          if (notes.isNotEmpty) Text(notes),
          if (reviewNotes.isNotEmpty) ...[
            if (notes.isNotEmpty) const SizedBox(height: 4),
            Text('Lý do không duyệt: $reviewNotes'),
          ],
        ]),
    ];
    if (sections.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) {
            if (sections.length == 1) return sections.single;
            if (constraints.maxWidth < 560) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [sections.first, const SizedBox(height: 12), sections.last],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: sections.first),
                const SizedBox(width: 24),
                Expanded(child: sections.last),
              ],
            );
          }),
        ],
      ),
    );
  }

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

  Widget _areaCard(BuildContext context, MapEntry<String, int> entry, {bool compactDetail = false}) {
    final task = _task(entry.key);
    final status = task?['status'] as String?;
    final color = _statusColor(context, status);
    final person =
        task == null ? null : _names[task['staffUserId']] ?? 'Chưa xác định';
    final canAct = widget.enabled && !_busy && _error == null;
    return Container(
      margin: EdgeInsets.only(top: compactDetail ? 0 : 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(LotDetailTokens.radius),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (compactDetail)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('Chi tiết kiểm tra ${widget.service.inspectionAreaName(entry.key)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          )
        else ...[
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
                child: Text(_status(status),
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
        ],
        if (status == 'Submitted' ||
            status == 'Accepted' ||
            status == 'ChangesRequested') ...[
          if (!compactDetail) ...[
            const SizedBox(height: 12),
            Divider(color: Theme.of(context).colorScheme.outlineVariant),
            const SizedBox(height: 8),
          ],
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
              label: Text('Chất lượng: ${_qualityLabel(task?['result'])}'),
              backgroundColor:
                  (task?['result'] == 'Good' ? Colors.green : Colors.red)
                      .withValues(alpha: 0.10),
            ),
          ),
        ],
        if (task != null) _inspectionNotes(context, task),
        if (widget.enabled &&
            status == 'Accepted' &&
            task?['result'] == 'Bad' &&
            task?['disposition'] == null) ...[
          const SizedBox(height: 8),
          const Text('Chất lượng không đạt · Chờ quyết định tiếp nhận'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
                onPressed: canAct ? () => _decide(entry.key, task!) : null,
                child: const Text('Quyết định tiếp nhận')),
            OutlinedButton(
                onPressed:
                    canAct ? () => _takeOverAndSubmit(entry.key, task) : null,
                child: const Text('Kiểm tra')),
          ]),
        ],
        if (widget.enabled && status != 'Accepted') ...[
          const SizedBox(height: 12),
          Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (task == null ||
                    status == 'Assigned' ||
                    status == 'ChangesRequested')
                  FilledButton(
                      onPressed: canAct
                          ? () => _takeOverAndSubmit(entry.key, task)
                          : null,
                      child: const Text('Kiểm tra')),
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

  String _qualityLabel(dynamic result) => switch (result) {
        'Good' => 'Đạt',
        'Bad' => 'Không đạt',
        _ => '—',
      };

  String _decisionLabel(Map<String, dynamic>? task) {
    final decision = task?['disposition'];
    if (decision is String && decision.isNotEmpty)
      return _dispositionLabel(decision);
    return task?['status'] == 'Accepted' ? 'Chưa quyết định' : '—';
  }

  Widget _inspectionTable(List<MapEntry<String, int>> areas) {
    final reviewed = areas.where((a) => _task(a.key)?['status'] == 'Accepted').length;
    final pending = areas.where((a) => _task(a.key)?['status'] == 'Submitted').length;
    final good = areas.where((a) => _task(a.key)?['result'] == 'Good').length;
    final bad = areas.where((a) => _task(a.key)?['result'] == 'Bad').length;
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 680 ? 4 : 2;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final (label, value) in [
            ('Đã duyệt', '$reviewed/${areas.length} khu'),
            ('Chờ duyệt', '$pending khu'),
            ('Đạt', '$good khu'),
            ('Không đạt', '$bad khu'),
          ])
            SizedBox(width: width, child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(LotDetailTokens.inputRadius),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 4),
                Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ]),
            )),
        ]);
      }),
      const SizedBox(height: 20),
      LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth < 850 ? 850.0 : constraints.maxWidth;
        Widget row(List<Widget> cells, {bool heading = false}) => Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: heading ? LotDetailTokens.tableHeader : null,
            border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant)),
          ),
          child: Row(children: cells),
        );
        Widget cell(String text, int flex, {bool heading = false}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(text, style: TextStyle(fontSize: 14,
              fontWeight: heading ? FontWeight.w700 : FontWeight.w500)),
          ),
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: width, child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row([
                cell('Khu', 2, heading: true),
                cell('Dự kiến / thực nhận', 3, heading: true),
                cell('Người kiểm tra', 3, heading: true),
                cell('Báo cáo', 3, heading: true),
                cell('Chất lượng', 2, heading: true),
                cell('Tiếp nhận cua', 3, heading: true),
                const SizedBox(width: 48),
              ], heading: true),
              for (final area in areas) ...[
                row([
                  cell(widget.service.inspectionAreaName(area.key), 2),
                  cell('${area.value} / ${_task(area.key)?['actualQuantity'] ?? "—"} con', 3),
                  cell(_names[_task(area.key)?['staffUserId']] ?? '—', 3),
                  cell(_status(_task(area.key)?['status'] as String?), 3),
                  cell(_qualityLabel(_task(area.key)?['result']), 2),
                  cell(_decisionLabel(_task(area.key)), 3),
                  SizedBox(width: 48, child: IconButton(
                    tooltip: _expandedAreas.contains(area.key) ? 'Thu gọn' : 'Xem chi tiết',
                    onPressed: () => setState(() {
                      if (!_expandedAreas.remove(area.key)) _expandedAreas.add(area.key);
                    }),
                    icon: Icon(_expandedAreas.contains(area.key) ? Icons.expand_less : Icons.expand_more),
                  )),
                ]),
                if (_expandedAreas.contains(area.key))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: _areaCard(context, area, compactDetail: true),
                  ),
              ],
            ],
          )),
        );
      }),
    ]);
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
    if (widget.compactTable &&
        _error == null &&
        _tasks.isEmpty &&
        widget.emptyFallback != null) {
      return widget.emptyFallback!;
    }
    final assigned = areas.where((area) => _task(area.key) != null).length;
    final accepted =
        areas.where((area) => _task(area.key)?['status'] == 'Accepted').length;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(widget.compactTable ? LotDetailTokens.cardPadding : 16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(
                    widget.compactTable
                        ? 'Kiểm tra theo khu'
                        : 'Kiểm tra theo khu',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700))),
            IconButton(
                tooltip: 'Tải lại',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh, size: 20)),
          ]),
          if (!widget.compactTable) ...[
            Text(
                'Đã phân công $assigned/${areas.length} khu · Đã duyệt $accepted/${areas.length} khu'),
            const SizedBox(height: 8),
            LinearProgressIndicator(
                value: areas.isEmpty ? 0 : assigned / areas.length),
          ],
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (widget.compactTable)
            _inspectionTable(areas)
          else
            for (final area in areas) _areaCard(context, area),
          if (areas.isNotEmpty && accepted == areas.length &&
              !widget.lot.isClosed &&
              widget.lot.workflowStatus != CrabLotWorkflowStatus.cancelled) ...[
            const SizedBox(height: 16),
            const Divider(),
            _InspectedAreaCapacity(
              key: ValueKey((widget.service, widget.lot.id,
                widget.service.inspectionScopeGeneration,
                areas.map((area) => area.key).join(','))),
              loadCapacity: () => widget.service.loadInspectedAreaCapacity(widget.lot),
              areaNames: {
                for (final area in areas)
                  area.key: widget.service.inspectionAreaName(area.key),
              },
              acceptedQuantities: {
                for (final area in areas)
                  area.key: _task(area.key)?['acceptedLiveQuantity'] as int?,
              },
            ),
          ],
        ]),
      ),
    );
  }
}

class _InspectedAreaCapacity extends StatefulWidget {
  const _InspectedAreaCapacity({
    super.key,
    required this.loadCapacity,
    required this.areaNames,
    required this.acceptedQuantities,
  });

  final Future<Map<String, int>> Function() loadCapacity;
  final Map<String, String> areaNames;
  final Map<String, int?> acceptedQuantities;

  @override
  State<_InspectedAreaCapacity> createState() => _InspectedAreaCapacityState();
}

class _InspectedAreaCapacityState extends State<_InspectedAreaCapacity> {
  late Future<Map<String, int>> _capacity = widget.loadCapacity();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, int>>(
      future: _capacity,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Sức chứa từng khu',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Tải lại sức chứa',
                  icon: const Icon(Icons.refresh, size: 20),
                  onPressed: loading
                      ? null
                      : () => setState(() => _capacity = widget.loadCapacity()),
                ),
              ],
            ),
            if (loading) const LinearProgressIndicator(),
            if (snapshot.hasError && !loading)
              const Text('Không tải được sức chứa. Vui lòng tải lại.'),
            if (!loading && snapshot.hasData)
              for (final area in widget.areaNames.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(area.value),
                  trailing: Text(
                    '${snapshot.data![area.key.toLowerCase()]} hộp khả dụng',
                  ),
                  subtitle: Text(switch (widget.acceptedQuantities[area.key]) {
                    final count? => 'Tiếp nhận $count con',
                    null => 'Chưa chốt tiếp nhận',
                  }),
                ),
          ],
        );
      },
    );
  }
}
