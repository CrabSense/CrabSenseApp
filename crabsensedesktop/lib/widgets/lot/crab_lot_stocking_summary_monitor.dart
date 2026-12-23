import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_summary_models.dart';
import '../../models/production_models.dart';
import '../../services/crab_lot_stocking_service.dart';

class CrabLotStockingSummaryMonitor extends StatefulWidget {
  const CrabLotStockingSummaryMonitor({
    super.key,
    required this.service,
    required this.lot,
    required this.staffName,
    required this.managerName,
    required this.areaName,
    required this.scopeCurrent,
    required this.onWorkflowRefresh,
  });

  final CrabLotStockingService service;
  final FarmingBatchRecord lot;
  final String staffName;
  final String managerName;
  final String areaName;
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
      final result = await widget.service.readSummaryMonitor(
        widget.lot,
        viewCurrent: current,
      );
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
    if (!_current ||
        _loading ||
        _reviewing ||
        !identical(_review, r) ||
        !widget.service.canReviewSummary(widget.lot, r, approve: approve)) {
      return;
    }
    setState(() {
      _reviewing = true;
      _reviewMessage = null;
    });
    try {
      final input = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _StockingReviewDialog(
          review: r,
          approve: approve,
          lotCode: widget.lot.batchCode,
          staffName: widget.staffName,
          managerName: widget.managerName,
          areaName: widget.areaName,
        ),
      );
      if (!_current || input == null || !identical(_review, r)) return;
      final request = StockingReviewRequest(r, approve: approve, notes: input);
      final result = await widget.service.executeSummaryReview(
        widget.lot,
        request,
        expectedScopeGeneration: _generation,
        viewCurrent: () => _current && identical(_review, r),
      );
      if (!_current) return;
      final message = switch (result) {
        CrabLotStockingExecutionStatus.confirmed =>
          'Đã lưu quyết định. Đang đồng bộ trạng thái quy trình.',
        CrabLotStockingExecutionStatus.uncertain =>
          'Chưa xác minh được kết quả. Không gửi lại; hãy tải lại dữ liệu.',
        _ => 'Chưa gửi quyết định. Hãy tải lại và kiểm tra phiên bản hiện tại.',
      };
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(message)),
      );
      if (result != CrabLotStockingExecutionStatus.rejected) {
        await widget.onWorkflowRefresh();
      }
      if (_current) await _load();
    } on Object {
      if (_current) {
        setState(() => _reviewMessage = 'Không xác minh được quyết định. Hãy tải lại trước khi tiếp tục.');
      }
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  String _time(DateTime? value) {
    if (value == null) return 'Chưa có';
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  String _status(String value) => switch (value) {
    'Draft' => 'Bản nháp',
    'Submitted' => 'Đã gửi, chờ duyệt',
    'Approved' => 'Đã duyệt',
    'Rejected' => 'Bị từ chối',
    'Missing' => 'Chưa có tổng kết',
    'Valid' => 'Hợp lệ',
    'Stale' => 'Dữ liệu đã thay đổi',
    'Invalid' => 'Không hợp lệ',
    'Ineligible' => 'Chưa đủ điều kiện',
    'Allocating' => 'Đang phân bổ',
    'PendingApproval' => 'Chờ duyệt',
    'Stocking' => 'Đang thả cua',
    'Stocked' => 'Đã thả cua',
    'Assigned' => 'Chờ bắt đầu',
    'InProgress' => 'Đang thả cua',
    'SummarySubmitted' => 'Đã gửi tổng kết',
    'Completed' => 'Hoàn tất',
    _ => 'Đang xử lý',
  };

  String _finding(String code) => switch (code) {
    'SummaryMissing' => 'Chưa tạo tổng kết cho nhiệm vụ thả cua này.',
    'WorkflowIneligible' => 'Quy trình hiện tại chưa đủ điều kiện tạo tổng kết.',
    'SummaryIdentityMismatch' => 'Thông tin tổng kết không khớp với nhiệm vụ.',
    'InvalidGenerationMetadata' => 'Thông tin tạo tổng kết không hợp lệ.',
    'CanonicalSourceUnavailable' => 'Không thể tải dữ liệu nguồn để đối chiếu.',
    'ExplicitlyInvalidated' => 'Tổng kết đã bị vô hiệu hóa.',
    'InvalidSourceFingerprint' => 'Dữ liệu kiểm tra nguồn không hợp lệ.',
    'SourceFingerprintMismatch' => 'Dữ liệu nguồn đã thay đổi.',
    'InvalidSnapshot' => 'Ảnh chụp dữ liệu tổng kết không hợp lệ.',
    'SnapshotSourceMismatch' => 'Dữ liệu tổng kết không khớp dữ liệu nguồn.',
    'AggregateMismatch' => 'Số liệu tổng hợp không khớp.',
    'UnsupportedSnapshotSchemaVersion' => 'Phiên bản dữ liệu tổng kết không được hỗ trợ.',
    _ => 'Có vấn đề cần kiểm tra lại dữ liệu tổng kết.',
  };

  String _person(String id, CrabLotStockingSummaryReviewDto review) {
    if (id.toLowerCase() == review.assignedStaffUserId.toLowerCase()) {
      return widget.staffName;
    }
    if (id.toLowerCase() == review.responsibleManagerId.toLowerCase()) {
      return widget.managerName;
    }
    return 'Nhân sự phụ trách';
  }

  Widget _info(String label, Object? value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
      const SizedBox(width: 12),
      Flexible(child: Text('$value', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );

  Widget _panel(String title, Widget child, {IconData icon = Icons.info_outline}) =>
      Card(
        margin: const EdgeInsets.only(top: 12),
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(.35)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 8), Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)))]),
            const SizedBox(height: 8),
            child,
          ]),
        ),
      );

  Widget _metrics(List<(String, String)> values) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 720 ? 3 : constraints.maxWidth >= 360 ? 2 : 1;
      final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (label, value) in values)
            Container(
              width: width,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: .45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                )),
                const SizedBox(height: 4),
                Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ]),
            ),
        ],
      );
    },
  );

  Widget _snapshot(CrabLotStockingSummaryDto s, CrabLotStockingSummaryReviewDto r) {
    final source = s.snapshot['source'] is Map
        ? Map<String, dynamic>.from(s.snapshot['source'] as Map)
        : <String, dynamic>{};
    final measurements = s.snapshot['measurements'] is Map
        ? Map<String, dynamic>.from(s.snapshot['measurements'] as Map)
        : <String, dynamic>{};
    final crabs = source['crabs'] is List ? source['crabs'] as List<dynamic> : const <dynamic>[];
    return _panel(s.status == 'Approved' ? 'Số liệu tổng kết đã duyệt' : 'Dữ liệu tổng kết', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _metrics([
        ('Cua đã đăng ký', '${s.registeredCount} con'),
        ('Số hộp', '${s.boxCount} hộp'),
        ('Tổng khối lượng', '${s.totalInitialWeightGram} g'),
      ]),
      const SizedBox(height: 12),
      ExpansionTile(
        key: PageStorageKey('stocking-summary-${s.id}-measurements'),
        tilePadding: EdgeInsets.zero,
        title: const Text('Khối lượng và kích thước'),
        children: [
      _info('Khối lượng trung bình', '${measurements['averageInitialWeightGram'] ?? '—'} g'),
      _info('Khối lượng nhỏ nhất', '${measurements['minimumInitialWeightGram'] ?? '—'} g'),
      _info('Khối lượng lớn nhất', '${measurements['maximumInitialWeightGram'] ?? '—'} g'),
      _info('Chiều rộng mai trung bình', '${measurements['averageInitialCarapaceWidthMm'] ?? '—'} mm'),
      _info('Chiều dài mai trung bình', '${measurements['averageInitialCarapaceLengthMm'] ?? '—'} mm'),
        ],
      ),
      ExpansionTile(
        key: PageStorageKey('stocking-summary-${s.id}-metadata'),
        tilePadding: EdgeInsets.zero,
        title: const Text('Thông tin bản tổng kết'),
        children: [
          _info('Trạng thái', _status(s.status)),
          _info('Phiên bản', s.revision),
          _info('Người tạo', _person(s.generatedByUserId, r)),
          _info('Tạo lúc', _time(s.generatedAt)),
          if (s.updatedAt != null) _info('Cập nhật lúc', _time(s.updatedAt)),
          if (s.invalidatedAt != null) _info('Vô hiệu hóa lúc', _time(s.invalidatedAt)),
          if (s.notes?.isNotEmpty == true) _info('Ghi chú', s.notes),
        ],
      ),
      ExpansionTile(
        key: PageStorageKey('stocking-summary-${s.id}-crabs'),
        tilePadding: EdgeInsets.zero,
        title: Text('Danh sách cua (${crabs.length})'),
        children: [for (final crab in crabs) if (crab is Map)
          ExpansionTile(
            key: PageStorageKey('stocking-summary-${s.id}-crab-${crab['crabId'] ?? crab['crabCode']}'),
            tilePadding: EdgeInsets.zero,
            title: Text('${crab['crabCode'] ?? 'Cua'}'),
            subtitle: Text('Mã QR: ${crab['qrCode'] ?? '—'}'),
            children: [
              _info('Khối lượng', '${crab['initialWeightGram'] ?? '—'} g'),
              _info('Chiều rộng mai', '${crab['initialCarapaceWidthMm'] ?? '—'} mm'),
              _info('Chiều dài mai', '${crab['initialCarapaceLengthMm'] ?? '—'} mm'),
              _info('Giới tính', crab['initialGender'] ?? 'Chưa xác định'),
              _info('Loại cua', crab['initialCrabType'] ?? 'Chưa phân loại'),
              _info('Ghi chú', crab['initialRegistrationNotes'] ?? 'Không có'),
              _info('Đăng ký lúc', DateTime.tryParse('${crab['registeredAt'] ?? ''}') == null ? 'Chưa có' : _time(DateTime.tryParse('${crab['registeredAt']}'))),
            ],
          ),
        ],
      ),
    ]), icon: Icons.summarize_outlined);
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final r = _review;
    if (r?.hasSummary != true && (_history?.historyCount ?? 0) == 0) {
      return const SizedBox.shrink();
    }
    final h = _history;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(height: 24),
      Row(children: [
        Expanded(child: Text('Tổng kết thả cua', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
        IconButton(tooltip: 'Tải lại tổng kết', onPressed: _loading || _reviewing ? null : _load, icon: const Icon(Icons.refresh)),
      ]),
      if (_loading) const LinearProgressIndicator(),
      if (_failed) const Text('Không thể tải tổng kết. Vui lòng thử tải lại.'),
      if (_reviewMessage != null) Text(_reviewMessage!),
      if (r != null && h != null) ...[
        _panel('Thông tin nhiệm vụ', Column(children: [
          _metrics([
            ('Mục tiêu', '${r.targetQuantity} con'),
            ('Đã đăng ký', '${r.registeredQuantity} con'),
            ('Còn lại', '${r.remainingQuantity} con'),
          ]),
          const SizedBox(height: 12),
          _info('Khu vực', widget.areaName),
          _info('Nhân viên phụ trách', widget.staffName),
          _info('Quản lý phụ trách', widget.managerName),
          _info('Trạng thái lô', _status(r.lotStatus)),
          _info('Trạng thái phân công', _status(r.assignmentStatus)),
          _info('Thả cua lúc', _time(r.stockedAt)),
          if (r.closedAt != null) _info('Hoàn tất lúc', _time(r.closedAt)),
        ]), icon: Icons.assignment_outlined),
        if (r.currentSummaryMetadata != null)
          _panel('Duyệt tổng kết', Column(children: [
            _info('Trạng thái', _status(r.currentSummaryMetadata!.status)),
            _info('Phiên bản', r.currentSummaryMetadata!.revision),
            _info('Gửi lúc', _time(r.currentSummaryMetadata!.submittedAt)),
            _info('Duyệt lúc', _time(r.currentSummaryMetadata!.reviewedAt)),
            if (r.currentSummaryMetadata!.reviewedByUserId != null)
              _info('Người duyệt', _person(r.currentSummaryMetadata!.reviewedByUserId!, r)),
            if (r.currentSummaryMetadata!.reviewNotes?.isNotEmpty == true)
              _info('Ghi chú duyệt', r.currentSummaryMetadata!.reviewNotes),
          ]), icon: Icons.fact_check_outlined),
        if (r.latestRejectedSummaryMetadata != null)
          _panel('Tổng kết bị từ chối gần nhất', Text(r.latestRejectedSummaryMetadata!.reviewNotes?.isNotEmpty == true
              ? r.latestRejectedSummaryMetadata!.reviewNotes!
              : 'Không có ghi chú từ chối.'), icon: Icons.history),
        if (r.approvedSummary == null)
        _panel('Kiểm tra dữ liệu', Column(children: [
          _info('Kết quả', _status(r.validity.status)),
          for (final finding in r.validity.findings)
            ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.info_outline), title: Text(_finding(finding.code))),
          ExpansionTile(
            key: PageStorageKey('stocking-summary-${r.stockingAssignmentId}-validity'),
            tilePadding: EdgeInsets.zero,
            title: const Text('Chi tiết kiểm tra'),
            children: [
              _info('Hợp lệ', r.validity.isValid ? 'Có' : 'Không'),
              _info('Cần tạo lại', r.validity.requiresRegeneration ? 'Có' : 'Không'),
              _info('Kiểm tra lúc', _time(r.validity.evaluatedAt)),
            ],
          ),
        ]), icon: Icons.fact_check_outlined),
        if (r.approvedSummary != null)
          _snapshot(r.approvedSummary!, r)
        else if (r.summary != null)
          _snapshot(r.summary!, r)
        else
          _panel('Dữ liệu tổng kết', Text(r.hasSummary ? 'Chưa có bản chụp dữ liệu tổng kết.' : 'Chưa tạo tổng kết cho nhiệm vụ này.', style: Theme.of(context).textTheme.bodyMedium), icon: Icons.summarize_outlined),
        if (widget.service.canReviewSummary(widget.lot, r, approve: true))
          Padding(padding: const EdgeInsets.only(top: 12), child: FilledButton.icon(onPressed: _reviewing ? null : () => _decide(r, true), icon: const Icon(Icons.check_circle_outline), label: const Text('Duyệt tổng kết'))),
        if (widget.service.canReviewSummary(widget.lot, r, approve: false))
          Padding(padding: const EdgeInsets.only(top: 8), child: OutlinedButton.icon(onPressed: _reviewing ? null : () => _decide(r, false), icon: const Icon(Icons.undo), label: const Text('Yêu cầu kiểm tra lại'))),
        ExpansionTile(
          key: PageStorageKey('stocking-summary-${r.stockingAssignmentId}-history'),
          title: Text('Lịch sử phiên bản (${h.historyCount})'),
          children: [for (final revision in h.revisions)
            ExpansionTile(
              key: PageStorageKey('stocking-summary-${r.stockingAssignmentId}-revision-${revision.revision}'),
              title: Text('Phiên bản ${revision.revision} · ${_status(revision.status)}'),
              childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _info('Người tạo', _person(revision.generatedByUserId, r)),
                _info('Tạo lúc', _time(revision.generatedAt)),
                _info('Gửi lúc', _time(revision.submittedAt)),
                _info('Duyệt lúc', _time(revision.reviewedAt)),
                if (revision.reviewedByUserId != null) _info('Người duyệt', _person(revision.reviewedByUserId!, r)),
                if (revision.reviewNotes?.isNotEmpty == true) _info('Ghi chú duyệt', revision.reviewNotes),
              ],
            ),
          ],
        ),
      ],
    ]);
  }
}

class _StockingReviewDialog extends StatefulWidget {
  const _StockingReviewDialog({
    required this.review,
    required this.approve,
    required this.lotCode,
    required this.staffName,
    required this.managerName,
    required this.areaName,
  });

  final CrabLotStockingSummaryReviewDto review;
  final bool approve;
  final String lotCode;
  final String staffName;
  final String managerName;
  final String areaName;

  @override
  State<_StockingReviewDialog> createState() => _StockingReviewDialogState();
}

class _StockingReviewDialogState extends State<_StockingReviewDialog> {
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    final metadata = review.currentSummaryMetadata!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dialogWidth = (MediaQuery.sizeOf(context).width - 96).clamp(280.0, 460.0);
    final validity = switch (review.validity.status) {
      'Valid' => 'Hợp lệ',
      'Missing' => 'Chưa có tổng kết',
      'Stale' => 'Dữ liệu đã thay đổi',
      'Invalid' => 'Không hợp lệ',
      'Ineligible' => 'Chưa đủ điều kiện',
      _ => 'Chưa xác định',
    };

    Widget detail(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
        ],
      ),
    );

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            widget.approve ? Icons.verified_outlined : Icons.assignment_return_outlined,
            color: colors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(widget.approve ? 'Duyệt tổng kết thả cua' : 'Yêu cầu kiểm tra lại')),
        ],
      ),
      content: SizedBox(
        width: dialogWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.62),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.lotCode, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 14),
                      detail('Khu vực', widget.areaName),
                      detail('Nhân viên', widget.staffName),
                      detail('Quản lý', widget.managerName),
                      Row(
                        children: [
                          Expanded(child: Text('Báo cáo lần ${metadata.revision}', style: theme.textTheme.bodySmall)),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: colors.surface.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              metadata.status == 'Submitted' ? 'Chờ duyệt' : 'Đang xử lý',
                              style: theme.textTheme.labelMedium?.copyWith(color: colors.primary, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(Icons.fact_check_outlined, size: 18, color: colors.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Text('Tính hợp lệ', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                          const Spacer(),
                          Text(validity, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.approve
                      ? 'Duyệt sẽ xác nhận tổng kết của nhân viên.'
                      : 'Nhân viên cần kiểm tra và gửi lại tổng kết.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  maxLength: 2000,
                  minLines: 2,
                  maxLines: 3,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: widget.approve ? 'Ghi chú duyệt (không bắt buộc)' : 'Lý do yêu cầu kiểm tra lại *',
                    hintText: widget.approve ? 'Nhập ghi chú nếu cần' : 'Nêu rõ nội dung nhân viên cần kiểm tra lại',
                    alignLabelWithHint: true,
                    filled: true,
                    fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.35),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    counterText: '${_notes.text.length}/2000',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
        FilledButton(
          onPressed: _notes.text.length <= 2000 && (widget.approve || _notes.text.trim().isNotEmpty)
              ? () => Navigator.pop(context, _notes.text)
              : null,
          child: Text(widget.approve ? 'Xác nhận duyệt' : 'Gửi yêu cầu'),
        ),
      ],
    );
  }
}
