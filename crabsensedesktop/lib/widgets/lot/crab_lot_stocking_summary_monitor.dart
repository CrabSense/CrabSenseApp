import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_summary_models.dart';
import '../../models/production_models.dart';
import '../../services/crab_lot_stocking_service.dart';

class CrabLotStockingSummaryMonitor extends StatefulWidget {
  const CrabLotStockingSummaryMonitor(
      {super.key,
      required this.service,
      required this.lot,
      required this.scopeCurrent, required this.onWorkflowRefresh});
  final CrabLotStockingService service;
  final FarmingBatchRecord lot;
  final bool Function() scopeCurrent;
  final Future<void> Function() onWorkflowRefresh;
  @override
  State<CrabLotStockingSummaryMonitor> createState() => _MonitorState();
}

class _MonitorState extends State<CrabLotStockingSummaryMonitor> {
  CrabLotStockingSummaryReviewDto? _review;
  CrabLotStockingSummaryHistoryDto? _history;
  int _sequence = 0;
  bool _loading = false;
  bool _failed = false;
  bool _reviewing = false;
  String? _reviewMessage;
  late final int _generation = widget.service.scopeGeneration;
  bool get _current =>
      mounted &&
      widget.scopeCurrent() &&
      widget.service.isScopeCurrent(_generation) &&
      widget.service.canManageLot(widget.lot);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current) _load();
    });
  }

  Future<void> _load() async {
    if (!_current || _loading) return;
    final seq = ++_sequence;
    bool current() => _current && seq == _sequence;
    setState(() {
      _loading = true;
      _failed = false;
      _review = null;
      _history = null;
    });
    try {
      final result = await widget.service
          .readSummaryMonitor(widget.lot, viewCurrent: current);
      if (!current()) return;
      setState(() {
        _review = result.review;
        _history = result.history;
      });
    } on Object {
      if (current()) setState(() => _failed = true);
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  Future<void> _decide(CrabLotStockingSummaryReviewDto r, bool approve) async {
    if (!_current || _loading || _reviewing || !identical(_review, r) ||
        !widget.service.canReviewSummary(widget.lot, r, approve: approve)) return;
    setState(() { _reviewing = true; _reviewMessage = null; });
    try {
      final input = await showDialog<String>(
        context: context, barrierDismissible: false,
        builder: (_) => _StockingReviewDialog(review: r, approve: approve),
      );
      if (!_current || input == null || !identical(_review, r)) return;
      final request = StockingReviewRequest(r, approve: approve, notes: input);
      final result = await widget.service.executeSummaryReview(widget.lot, request,
          expectedScopeGeneration: _generation, viewCurrent: () => _current && identical(_review, r));
      if (!_current) return;
      final message = switch (result) {
        CrabLotStockingExecutionStatus.confirmed => 'Review saved. Refreshing canonical workflow.',
        CrabLotStockingExecutionStatus.uncertain => 'Review outcome uncertain. Do not retry; refresh.',
        _ => 'Review not sent. Refresh and review the current revision.',
      };
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
      if (result != CrabLotStockingExecutionStatus.rejected) {
        await widget.onWorkflowRefresh();
      }
      if (_current) await _load();
    } on Object {
      if (_current) setState(() => _reviewMessage = 'Unable to verify review. Refresh before continuing.');
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  Widget _field(String name, Object? value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text('$name: ${value ?? "—"}'),
      );

  Widget _snapshot(CrabLotStockingSummaryDto s) {
    final source = s.snapshot['source'] as Map<String, dynamic>;
    final measurements = s.snapshot['measurements'] as Map<String, dynamic>;
    final crabs = source['crabs'] as List<dynamic>;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _field('Summary ID', s.id),
      _field('Revision', s.revision),
      _field('Trạng thái', s.status),
      _field('Version', s.summaryConcurrencyVersion),
      _field('Người tạo (ID)', s.generatedByUserId),
      _field('Tạo lúc (UTC)', s.generatedAt),
      _field('Cập nhật lúc (UTC)', s.updatedAt),
      _field('Mất hiệu lực lúc', s.invalidatedAt),
      _field('Ghi chú', s.notes),
      _field('Số hộp', s.boxCount),
      _field('Tổng khối lượng (g)', s.totalInitialWeightGram),
      for (final entry in measurements.entries) _field(entry.key, entry.value),
      for (final key in [
        'genderDistribution',
        'crabTypeDistribution',
        'initialConditionDistribution'
      ])
        ExpansionTile(title: Text(key), children: [
          for (final item in s.snapshot[key] as List<dynamic>)
            _field('${item['value'] ?? "—"}', item['count']),
        ]),
      ExpansionTile(title: Text('Snapshot cua (${crabs.length})'), children: [
        for (final c in crabs)
          ExpansionTile(
              title: Text('${c['crabCode']}'),
              subtitle: Text('${c['qrCode']}'),
              children: [
                for (final key in [
                  'initialWeightGram',
                  'initialCarapaceWidthMm',
                  'initialCarapaceLengthMm',
                  'initialGender',
                  'initialCrabType',
                  'initialCondition',
                  'initialRegistrationNotes',
                  'registeredAt'
                ])
                  _field(key, c[key]),
              ]),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final r = _review;
    final h = _history;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(),
      Row(children: [
        const Expanded(child: Text('Tổng kết thả cua (chỉ đọc)')),
        IconButton(
            tooltip: 'Tải lại tổng kết',
            onPressed: _loading || _reviewing ? null : _load,
            icon: const Icon(Icons.refresh))
      ]),
      if (_loading) const LinearProgressIndicator(),
      if (_failed) const Text('Không thể xác minh tổng kết. Vui lòng tải lại.'),
      if (_reviewMessage != null) Text(_reviewMessage!),
      if (r != null && h != null) ...[
        if (r.currentSummaryMetadata != null) ...[
          _field('Summary status', r.currentSummaryMetadata!.status),
          _field('Submitted at', r.currentSummaryMetadata!.submittedAt),
          _field('Reviewed at', r.currentSummaryMetadata!.reviewedAt),
          _field('Reviewed by', r.currentSummaryMetadata!.reviewedByUserId),
          _field('Review notes', r.currentSummaryMetadata!.reviewNotes),
        ],
        if (r.latestRejectedSummaryMetadata != null)
          _field('Latest rejection reason', r.latestRejectedSummaryMetadata!.reviewNotes),
        _field('Closed at', r.closedAt),
        _field('Lô', r.lotName ?? widget.lot.batchCode),
        _field('Nhân viên phụ trách', r.assignedStaffName ?? 'Chưa có tên'),
        _field('Khu vực', r.farmingAreaName ?? 'Chưa có tên'),
        _field('Quản lý phụ trách', r.responsibleManagerName ?? 'Chưa có tên'),
        _field('Kiểm tra nhập', 'Đã xác nhận'),
        _field('Trạng thái lô', r.lotStatus),
        _field('Trạng thái phân công', r.assignmentStatus),
        _field('Mục tiêu', r.targetQuantity),
        _field('Đã đăng ký', r.registeredQuantity),
        _field('Còn lại', r.remainingQuantity),
        _field('Thả cua lúc', r.stockedAt),
        _field('Tính hợp lệ (Backend)', r.validity.status),
        _field('Hợp lệ', r.validity.isValid ? 'Có' : 'Không'),
        _field('Cần tạo lại', r.validity.requiresRegeneration ? 'Có' : 'Không'),
        _field('Kiểm tra lúc', r.validity.evaluatedAt),
        for (final finding in r.validity.findings)
          _field(finding.code, finding.message),
        if (r.summary != null)
          _snapshot(r.summary!)
        else if (r.currentSummaryMetadata != null) ...[
          _field('Summary ID', r.currentSummaryMetadata!.summaryId),
          _field('Revision', r.currentSummaryMetadata!.revision),
          _field('Trạng thái', r.currentSummaryMetadata!.status),
          const Text('Snapshot không khả dụng.'),
        ] else
          Text(r.hasSummary ? 'Snapshot không khả dụng.' : 'Chưa có tổng kết.'),
        if (widget.service.canReviewSummary(widget.lot, r, approve: true))
          FilledButton(onPressed: _reviewing ? null : () => _decide(r, true),
              child: const Text('Approve summary')),
        if (widget.service.canReviewSummary(widget.lot, r, approve: false))
          OutlinedButton(onPressed: _reviewing ? null : () => _decide(r, false),
              child: const Text('Reject summary')),
        ExpansionTile(
            title: Text('Lịch sử phiên bản (${h.historyCount})'),
            children: [
              for (final v in h.revisions)
                ExpansionTile(
                    title: Text('Rev ${v.revision} — ${v.status}'),
                    children: [
                      _field('Summary ID', v.summaryId),
                      _field('Version', v.concurrencyVersion),
                      _field('Người tạo (ID)', v.generatedByUserId),
                      _field('Tạo lúc', v.generatedAt),
                      _field('Gửi lúc', v.submittedAt),
                      _field('Duyệt lúc', v.reviewedAt),
                      _field('Người duyệt (ID)', v.reviewedByUserId),
                      _field('Ghi chú duyệt', v.reviewNotes),
                    ]),
            ]),
      ],

    ]);
  }
}

class _StockingReviewDialog extends StatefulWidget {
  const _StockingReviewDialog({required this.review, required this.approve});
  final CrabLotStockingSummaryReviewDto review;
  final bool approve;
  @override
  State<_StockingReviewDialog> createState() => _StockingReviewDialogState();
}
class _StockingReviewDialogState extends State<_StockingReviewDialog> {
  final _notes = TextEditingController();
  @override
  void dispose() { _notes.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final r = widget.review;
    final m = r.currentSummaryMetadata!;
    return AlertDialog(
      title: Text(widget.approve ? 'Approve summary?' : 'Reject summary?'),
      content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Lô: ${r.lotName ?? r.crabLotId}\nTổng kết: Phiên bản ${m.revision}\nTính hợp lệ: ${r.validity.status}'),
          Text(widget.approve ? 'Complete lot and assignment.' : 'Return lot to stocking; preserve rejected revision.'),
          TextField(controller: _notes, maxLength: 2000, maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: widget.approve ? 'Review notes (optional)' : 'Rejection reason (required)')),
        ],
      ))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: (_notes.text.length <= 2000 && (widget.approve || _notes.text.trim().isNotEmpty))
            ? () => Navigator.pop(context, _notes.text) : null,
            child: const Text('Confirm'))],
    );
  }
}

