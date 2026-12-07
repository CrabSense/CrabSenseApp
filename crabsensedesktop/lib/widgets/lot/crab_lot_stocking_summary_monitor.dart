import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_summary_models.dart';
import '../../models/production_models.dart';
import '../../services/crab_lot_stocking_service.dart';

class CrabLotStockingSummaryMonitor extends StatefulWidget {
  const CrabLotStockingSummaryMonitor(
      {super.key,
      required this.service,
      required this.lot,
      required this.scopeCurrent});
  final CrabLotStockingService service;
  final FarmingBatchRecord lot;
  final bool Function() scopeCurrent;
  @override
  State<CrabLotStockingSummaryMonitor> createState() => _MonitorState();
}

class _MonitorState extends State<CrabLotStockingSummaryMonitor> {
  CrabLotStockingSummaryReviewDto? _review;
  CrabLotStockingSummaryHistoryDto? _history;
  int _sequence = 0;
  bool _loading = false;
  bool _failed = false;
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
                  'initialBoxId',
                  'initialAllocationId',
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
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh))
      ]),
      if (_loading) const LinearProgressIndicator(),
      if (_failed) const Text('Không thể xác minh tổng kết. Vui lòng tải lại.'),
      if (r != null && h != null) ...[
        _field('Phân công (ID)', r.stockingAssignmentId),
        _field('Nhân viên (ID)', r.assignedStaffUserId),
        _field('Khu vực (ID)', r.farmingAreaId),
        _field('Quản lý (ID)', r.responsibleManagerId),
        _field('Kiểm tra nhập (ID)', r.inspectionReportId),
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
      const Text('Gửi và duyệt tổng kết thuộc STEP 09.'),
    ]);
  }
}
