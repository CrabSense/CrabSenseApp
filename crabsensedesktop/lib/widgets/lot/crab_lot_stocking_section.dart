// WF-01 STEP 06C.6: Manager stocking assignment entry point.
import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_models.dart';
import '../../models/production_models.dart';
import '../../services/crab_lot_inbound_service.dart';
import '../../services/crab_lot_stocking_service.dart';
import '../../services/crab_service.dart';
import '../dashboard/glass_card.dart';
import 'crab_lot_stocking_assignment_dialog.dart';
import 'crab_lot_stocking_summary_monitor.dart';

class CrabLotStockingSection extends StatefulWidget {
  const CrabLotStockingSection({
    super.key,
    required this.inbound,
    required this.crabs,
    required this.lot,
    this.enabled = true,
  });

  final CrabLotInboundService inbound;
  final CrabService crabs;
  final FarmingBatchRecord lot;
  final bool enabled;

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

  bool get _current =>
      mounted &&
      identical(widget.inbound, _inbound) &&
      identical(widget.crabs, _crabs) &&
      widget.lot.id == _lotId &&
      _service.isScopeCurrent(_generation) &&
      _inbound.isInspectionScopeCurrent(_inboundGeneration) &&
      _crabs.scopeGeneration == _crabGeneration &&
      _crabs.canManageCurrentArea &&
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
    _scheduleRead();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _scheduleRead() {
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
          details.assignment.farmingAreaId.toLowerCase() ==
              _crabs.farmId.toLowerCase()) {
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

  String _time(DateTime? value) =>
      value == null ? 'Chưa có' : value.toLocal().toString();

  String _status(CrabLotStockingAssignmentStatus value) => switch (value) {
        CrabLotStockingAssignmentStatus.assigned => 'Chờ nhân viên bắt đầu',
        CrabLotStockingAssignmentStatus.inProgress => 'Đang thả cua',
        CrabLotStockingAssignmentStatus.summarySubmitted =>
          'Đã gửi báo cáo thả cua',
        CrabLotStockingAssignmentStatus.completed => 'Đã hoàn thành',
      };

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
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
            Text('Trạng thái: ${_status(assignment.status)}'),
            Text('Nhân viên phụ trách (ID): ${assignment.assignedStaffUserId}'),
            Text(
              'Khu vực: ${_areaNames[assignment.farmingAreaId.toLowerCase()] ?? assignment.farmingAreaId}',
            ),
            Text('Số cua cần thả: ${assignment.targetQuantity}'),
            Text('Phân công lúc: ${_time(assignment.assignedAt)}'),
            Text('Bắt đầu lúc: ${_time(assignment.startedAt)}'),
            Text('Thả cua lúc: ${_time(details.stockedAt)}'),
            Text(
              'Đã đăng ký: ${details.registeredQuantity} • Còn lại: ${details.remainingQuantity}',
            ),
            LinearProgressIndicator(
              value: details.registeredQuantity / assignment.targetQuantity,
            ),
            if (assignment.notes?.isNotEmpty == true)
              Text('Ghi chú: ${assignment.notes}'),
            const Text('Nhân viên thực hiện thả cua trên Mobile.'),
            if (!_busy && !_syncRequired && !executing && !assignment.isAssigned)
              CrabLotStockingSummaryMonitor(
                key: ValueKey('${_generation}:${_lotId}:${details.lotConcurrencyVersion}:${assignment.concurrencyVersion}'),
                service: _service,
                lot: widget.lot,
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
                      'Cua trong khu vực hiện tại (${_registeredRows.length})'),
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
