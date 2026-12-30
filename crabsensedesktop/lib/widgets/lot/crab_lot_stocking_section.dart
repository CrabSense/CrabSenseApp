// WF-01 STEP 06C.6: Manager stocking assignment entry point.
import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_models.dart';
import '../../models/production_models.dart';
import '../../services/crab_lot_inbound_service.dart';
import '../../services/crab_lot_stocking_service.dart';
import '../../services/crab_service.dart';
import '../dashboard/glass_card.dart';
import 'crab_lot_stocking_assignment_dialog.dart';
import 'crab_lot_multi_area_section.dart';
import 'crab_lot_stocking_summary_monitor.dart';

class CrabLotStockingSection extends StatefulWidget {
  const CrabLotStockingSection({
    super.key,
    required this.inbound,
    required this.crabs,
    required this.lot,
    this.enabled = true,
    this.takeHeaderAssignmentRequest,
  });

  final CrabLotInboundService inbound;
  final CrabService crabs;
  final FarmingBatchRecord lot;
  final bool enabled;
  final bool Function()? takeHeaderAssignmentRequest;

  @override
  State<CrabLotStockingSection> createState() => _CrabLotStockingSectionState();
}

class _CrabLotStockingSectionState extends State<CrabLotStockingSection> {
  late final CrabLotInboundService _inbound;
  late final CrabService _crabs;
  late final CrabLotStockingService _service;
  late final int _generation;
  late final int _inboundGeneration;
  late final int _crabGeneration;
  late final String _lotId;
  bool _busy = false;
  bool _syncRequired = false;
  int? _registeredListVersion;
  List<({String code, String box})> _registeredRows = const [];
  String? _staffNameLookupId;
  String? _assignedStaffName;
  bool _staffNameLoading = false;

  bool get _current =>
      mounted &&
      identical(widget.inbound, _inbound) &&
      identical(widget.crabs, _crabs) &&
      widget.lot.id == _lotId &&
      _service.isScopeCurrent(_generation) &&
      _inbound.isInspectionScopeCurrent(_inboundGeneration) &&
      _crabs.scopeGeneration == _crabGeneration &&
      (_crabs.allAreasSelected || _crabs.canManageCurrentArea) &&
      _inbound.areaId == _crabs.farmId &&
      _inbound.token == _crabs.token &&
      _service.canManageLot(widget.lot) &&
      _inbound.canManageLot(widget.lot);

  @override
  void initState() {
    super.initState();
    _inbound = widget.inbound;
    _crabs = widget.crabs;
    _service = _inbound.stockingService;
    _generation = _service.scopeGeneration;
    _inboundGeneration = _inbound.inspectionScopeGeneration;
    _crabGeneration = _crabs.scopeGeneration;
    _lotId = widget.lot.id;
    _service.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAssignedStaffName();
    });
    _scheduleRead();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _loadAssignedStaffName();
  }

  Future<void> _loadAssignedStaffName() async {
    if (!_current || _staffNameLoading) return;
    final assignment = _service.stateFor(_lotId).details?.assignment;
    final staffId = assignment?.assignedStaffUserId.trim();
    if (staffId == null ||
        staffId.isEmpty ||
        _staffNameLookupId == staffId.toLowerCase()) {
      return;
    }

    final lookupId = staffId.toLowerCase();
    final scopeGeneration = _inbound.inspectionScopeGeneration;
    _staffNameLookupId = lookupId;
    _staffNameLoading = true;
    try {
      final staff = await _inbound.loadInspectionStaffCandidates(
        _lotId,
        expectedScopeGeneration: scopeGeneration,
      );
      if (!_current ||
          _service.stateFor(_lotId).details?.assignment.assignedStaffUserId
                  .toLowerCase() !=
              lookupId) {
        return;
      }
      final person = staff.where((item) => item.id.toLowerCase() == lookupId);
      final name = person.isEmpty ? '' : person.first.fullName.trim();
      setState(() {
        _assignedStaffName = name.isEmpty ? 'Không xác định' : name;
      });
    } catch (_) {
      if (_current) {
        setState(() => _assignedStaffName = 'Không xác định');
      }
    } finally {
      _staffNameLoading = false;
    }
  }

  void _scheduleRead() {
    if (widget.lot.plannedAreaQuantities.length > 1) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_current || _busy) return;
      final state = _service.stateFor(_lotId);
      if (state.status == CrabLotStockingReadStatus.idle &&
          state.executionStatus != CrabLotStockingExecutionStatus.executing) {
        _service.loadDetails(_lotId);
      }
    });
  }

  @override
  void didUpdateWidget(covariant CrabLotStockingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lot.rawWorkflowStatus != widget.lot.rawWorkflowStatus &&
        _current &&
        !_busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_current &&
            !_busy &&
            _service.stateFor(_lotId).executionStatus !=
                CrabLotStockingExecutionStatus.executing) {
          _service.loadDetails(_lotId);
        }
      });
    } else {
      _scheduleRead();
    }
  }

  Map<String, String> get _areaNames => {
        for (final farm in _crabs.assignedFarms)
          farm.id.toLowerCase(): farm.name,
      };

  Future<void> _refresh() async {
    if (!_current ||
        _busy ||
        _service.stateFor(_lotId).executionStatus ==
            CrabLotStockingExecutionStatus.executing) return;
    setState(() {
      _busy = true;
      _registeredListVersion = null;
      _registeredRows = const [];
    });
    try {
      await _service.loadDetails(_lotId);
      if (!_current) return;
      final lot = await _inbound.refreshOne(_lotId);
      if (!_current) return;
      await _crabs.load();
      if (!_current) return;
      final crabReadOk = _crabs.error == null;
      final ok = await _crabs.refreshLotsWithResult();
      if (!_current) return;
      final details = _service.stateFor(_lotId).details;
      final cached = _crabs.lots.where((item) => item.id == _lotId);
      bool matches(FarmingBatchRecord item) =>
          details != null &&
          item.batchCode == details.lotCode &&
          (item.rawWorkflowStatus ?? item.status) == details.lotStatus &&
          item.stockedAt == details.stockedAt &&
          item.closedAt == details.closedAt &&
          item.registeredQuantity == details.registeredQuantity;
      _syncRequired = !ok ||
          !crabReadOk ||
          lot == null ||
          (details != null &&
              (!matches(lot) ||
                  cached.length != 1 ||
                  !matches(cached.single))) ||
          _service.stateFor(_lotId).status == CrabLotStockingReadStatus.failed;
      if (!_syncRequired &&
          details != null &&
          (_crabs.allAreasSelected || details.assignment.farmingAreaId.toLowerCase() ==
              _crabs.farmId.toLowerCase())) {
        final rows = _crabs
            .crabsInLot(lotId: _lotId, lotCode: details.lotCode)
            .where((c) =>
                c.areaId.toLowerCase() ==
                details.assignment.farmingAreaId.toLowerCase())
            .map((c) => (code: c.code, box: c.boxName ?? c.boxId))
            .toList();
        _registeredRows = List.unmodifiable(rows);
        _registeredListVersion = details.lotConcurrencyVersion;
      }
    } catch (_) {
      if (_current) _syncRequired = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assign() async {
    if (!_current ||
        _busy ||
        !widget.enabled ||
        _syncRequired ||
        !_service.canAssignStocking(widget.lot)) return;
    setState(() => _busy = true);
    CrabLotStockingExecutionResult? result;
    try {
      result = await showDialog<CrabLotStockingExecutionResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CrabLotStockingAssignmentDialog(
          service: _service,
          lot: widget.lot,
          areaNames: _areaNames,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!_current || result == null) return;
    if (result.status == CrabLotStockingExecutionStatus.confirmed ||
        result.status == CrabLotStockingExecutionStatus.uncertain) {
      _syncRequired = true;
      await _refresh();
    }
    if (!mounted || !_current) return;
    final message = switch (result.status) {
      CrabLotStockingExecutionStatus.confirmed => _syncRequired
          ? 'Đã phân công. Cần tải lại để đồng bộ dữ liệu.'
          : 'Đã phân công thả cua.',
      CrabLotStockingExecutionStatus.uncertain =>
        'Chưa xác định kết quả phân công. Không gửi lại thao tác.',
      _ => result.message ?? 'Không thể phân công. Vui lòng tải lại.',
    };
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  String _time(DateTime? value) {
    if (value == null) return 'Chưa có';
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  String _status(CrabLotStockingAssignmentStatus value, bool targetReached) =>
      switch (value) {
        CrabLotStockingAssignmentStatus.assigned => 'Đã giao việc',
        CrabLotStockingAssignmentStatus.inProgress => targetReached
            ? 'Chờ xác nhận khu'
            : 'Đang thả',
        CrabLotStockingAssignmentStatus.summarySubmitted =>
          'Đã gửi tổng kết',
        CrabLotStockingAssignmentStatus.completed => 'Hoàn thành khu',
      };

  Color _statusColor(CrabLotStockingAssignmentStatus value) => switch (value) {
        CrabLotStockingAssignmentStatus.assigned => Colors.orange.shade800,
        CrabLotStockingAssignmentStatus.inProgress => Colors.blue.shade700,
        CrabLotStockingAssignmentStatus.summarySubmitted => Colors.deepPurple,
        CrabLotStockingAssignmentStatus.completed => Colors.green.shade700,
      };

  Widget _infoTile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    double width = 190,
  }) {
    final theme = Theme.of(context);
    return Container(
      width: width,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F8F5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor.withOpacity(0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodySmall),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const GlassCard(
        padding: EdgeInsets.all(16),
        child: Text('Không thể hiển thị phân công trong phạm vi khu hiện tại. '
            'Vui lòng chọn khu của lô hoặc tải lại trang.'),
      );
    }
    if (widget.lot.plannedAreaQuantities.isNotEmpty || widget.lot.farmingAreaIds.isNotEmpty) {
      return CrabLotMultiAreaSection(
        key: ValueKey(_lotId),
        service: _service, lot: widget.lot, areaNames: _areaNames,
        loadInspections: _inbound.fetchAreaInspections,
        enabled: widget.enabled, scopeCurrent: () => _current,
        takeHeaderAssignmentRequest: widget.takeHeaderAssignmentRequest,
        onWorkflowRefresh: () async {
          await _inbound.refreshOne(_lotId);
          if (_current) await _crabs.refreshLotsWithResult();
        },
      );
    }
    final state = _service.stateFor(_lotId);
    final details = state.status == CrabLotStockingReadStatus.available
        ? state.details
        : null;
    final assignment = details?.assignment;
    final executing =
        state.executionStatus == CrabLotStockingExecutionStatus.executing;
    final uncertain =
        state.executionStatus == CrabLotStockingExecutionStatus.uncertain;
    final loading = state.status == CrabLotStockingReadStatus.loading;
    final eligible = !_syncRequired && _service.canAssignStocking(widget.lot);
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Phân công thả cua',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Tải lại thông tin thả cua',
                onPressed: _busy || executing || loading ? null : _refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (loading || executing || _busy) const LinearProgressIndicator(),
          if (uncertain)
            const Text(
              'Chưa xác định kết quả phân công. Không gửi lại thao tác.',
            ),
          if (_syncRequired)
            const Text('Cần tải lại để đồng bộ thông tin lô cua.'),
          if (assignment != null && details != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _statusColor(assignment.status).withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 10, color: _statusColor(assignment.status)),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      _status(assignment.status,
                          details.registeredQuantity >= assignment.targetQuantity),
                      style: TextStyle(
                        color: _statusColor(assignment.status),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text('Mã lô: ${details.lotCode}', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 600
                    ? 3
                    : constraints.maxWidth >= 340 ? 2 : 1;
                final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: _infoTile(
                        context,
                        icon: Icons.person_outline,
                        label: 'Nhân viên phụ trách',
                        value: _assignedStaffName ??
                            (_staffNameLoading ? 'Đang tải tên nhân viên…' : 'Không xác định'),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _infoTile(
                        context,
                        icon: Icons.location_on_outlined,
                        label: 'Khu vực',
                        value: _areaNames[assignment.farmingAreaId.toLowerCase()] ??
                            'Khu vực hiện tại',
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _infoTile(
                        context,
                        icon: Icons.sailing_outlined,
                        label: 'Số cua cần thả',
                        value: '${assignment.targetQuantity} con',
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Tiến độ phân hộp',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    Text(
                      '${details.registeredQuantity} / ${assignment.targetQuantity} con',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (details.registeredQuantity / assignment.targetQuantity)
                        .clamp(0.0, 1.0),
                    minHeight: 8,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Còn lại ${details.remainingQuantity} con',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 600
                    ? 3
                    : constraints.maxWidth >= 340 ? 2 : 1;
                final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _infoTile(context, width: width,
                      icon: Icons.event_available_outlined,
                      label: 'Thời điểm phân công',
                      value: _time(assignment.assignedAt)),
                    _infoTile(context, width: width,
                      icon: Icons.play_circle_outline,
                      label: 'Bắt đầu lúc',
                      value: _time(assignment.startedAt)),
                    _infoTile(context, width: width,
                      icon: Icons.check_circle_outline,
                      label: 'Thả cua lúc',
                      value: _time(details.stockedAt)),
                  ],
                );
              },
            ),
            if (assignment.notes?.isNotEmpty == true) ...[
              const SizedBox(height: 12),
              Text('Ghi chú', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(assignment.notes!),
            ],            if (!_busy && !_syncRequired && !executing && !assignment.isAssigned)
              CrabLotStockingSummaryMonitor(
                key: ValueKey('${_generation}:${_lotId}:${details.lotConcurrencyVersion}:${assignment.concurrencyVersion}'),
                service: _service,
                lot: widget.lot,
                staffName: _assignedStaffName ?? 'Nhân viên được phân công',
                managerName: _inbound.currentUserDisplayName,
                areaName: _areaNames[assignment.farmingAreaId.toLowerCase()] ??
                    'Khu vực hiện tại',
                scopeCurrent: () => _current && !_busy && !_syncRequired,
                onWorkflowRefresh: _refresh,
              ),
            if (assignment.isInProgress) ...[
              Text(details.remainingQuantity == 0
                  ? 'Đã đăng ký đủ cua. Chờ lập tổng kết.'
                  : 'Nhân viên đang đăng ký cua và phân bổ hộp.'),
              if (_registeredListVersion == details.lotConcurrencyVersion &&
                  !_syncRequired &&
                  !_busy)
                ExpansionTile(
                  title: Text(
                      'Cua trong khu thực hiện (${_registeredRows.length})'),
                  subtitle:
                      const Text('Danh sách theo phạm vi dữ liệu hiện tại'),
                  children: [
                    for (final row in _registeredRows)
                      ListTile(
                          title: Text(row.code),
                          subtitle: Text('Hộp: ${row.box}')),
                  ],
                )
              else
                const Text(
                    'Tải lại để xem danh sách cua và hộp trong khu vực thực hiện.'),
            ],
          ] else if (eligible) ...[
            Text('Số cua cần thả: ${state.targetQuantity}'),
            const Text('Chưa phân công'),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed:
                  widget.enabled && !_busy && !executing ? _assign : null,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Phân công thả cua'),
            ),
          ] else if (!loading && !executing && !uncertain) ...[
            Text(
              state.status == CrabLotStockingReadStatus.failed
                  ? 'Không thể xác minh thông tin phân công thả cua.'
                  : 'Chưa đủ điều kiện phân công thả cua.',
            ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    _service.removeListener(_changed);
    super.dispose();
  }
}
