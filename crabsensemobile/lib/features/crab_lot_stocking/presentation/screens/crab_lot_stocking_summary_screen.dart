import 'package:flutter/material.dart';

import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_stocking_summary_models.dart';
import '../providers/crab_lot_stocking_provider.dart';

class CrabLotStockingSummaryScreen extends StatefulWidget {
  const CrabLotStockingSummaryScreen({
    super.key,
    required this.provider,
    required this.task,
    required this.generation,
  });
  final CrabLotStockingProvider provider;
  final CrabLotStockingTask task;
  final int generation;
  @override
  State<CrabLotStockingSummaryScreen> createState() => _SummaryState();
}

class _SummaryState extends State<CrabLotStockingSummaryScreen> {
  final _notes = TextEditingController();
  CrabLotStockingSummaryReviewDto? _review;
  CrabLotStockingSummaryHistoryDto? _history;
  bool _busy = false;
  String? _message;
  int _sequence = 0;
  CrabLotStockingProvider get p => widget.provider;
  bool get _current => mounted && p.isScopeCurrent(widget.generation);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    ++_sequence;
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load({String? message}) async {
    if (!_current || _busy) return;
    final seq = ++_sequence;
    setState(() {
      _busy = true;
      _review = null;
      _history = null;
      _message = message;
      _notes.clear();
    });
    try {
      {
        await p.loadTasks();
        if (!_current || seq != _sequence) return;
        await p.loadDetails(widget.task);
      }
      if (!_current || seq != _sequence) return;
      final r = await p.readSummary(widget.task, widget.generation);
      if (!_current || seq != _sequence) return;
      setState(() {
        _review = r;
        _notes.text = r.summary?.notes ?? '';
      });
    } catch (_) {
      if (_current && seq == _sequence)
        setState(() {
          _message = 'Không thể tải tổng kết. Hãy tải lại chi tiết nhiệm vụ.';
        });
    } finally {
      if (mounted && seq == _sequence)
        setState(() {
          _busy = false;
        });
    }
  }

  bool _eligible(CrabLotStockingSummaryReviewDto r) {
    if (_busy ||
        !_current ||
        !p.canOpenSummary(widget.task) ||
        p.summaryUncertain(widget.task))
      return false;
    try {
      GenerateCrabLotStockingSummaryRequest.fromReview(r);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _generate(CrabLotStockingSummaryReviewDto r) async {
    if (!_eligible(r) || !identical(r, _review)) return;
    final notes = _notes.text.trim();
    final GenerateCrabLotStockingSummaryRequest request;
    try {
      request = GenerateCrabLotStockingSummaryRequest.fromReview(
        r,
        notes: notes.isEmpty ? null : notes,
      );
    } catch (_) {
      setState(() {
        _message = 'Dữ liệu chưa đủ điều kiện hoặc ghi chú không hợp lệ.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(
          r.hasSummary ? 'Xác nhận cập nhật tổng kết' : 'Xác nhận tạo tổng kết',
        ),
        content: SingleChildScrollView(
          child: Text(
            'Lô: ${widget.task.lotCode}\nĐã đăng ký: ${r.registeredQuantity}/${r.targetQuantity}\nPhiên bản: ${r.currentSummaryMetadata?.revision ?? "Mới"}\nGhi chú: ${notes.isEmpty ? "Không có" : notes}\nBackend sẽ tính lại dữ liệu tổng kết.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (!_current || accepted != true || !identical(r, _review)) {
      setState(() {
        _busy = false;
      });
      return;
    }
    final result = await p.generateStockingSummary(
      widget.task,
      r,
      request,
      widget.generation,
    );
    if (!_current) {
      if (mounted)
        setState(() {
          _busy = false;
        });
      return;
    }
    setState(() {
      _busy = false;
    });
    await _load(
      message: result != null
          ? 'Đã lưu tổng kết. Dữ liệu bên dưới được tải lại từ Backend.'
          : p.summaryUncertain(widget.task)
          ? 'Chưa xác minh kết quả. Không gửi lại thao tác.'
          : 'Dữ liệu đã thay đổi hoặc chưa đủ điều kiện.',
    );
  }

  Future<void> _submit(CrabLotStockingSummaryReviewDto r) async {
    if (_busy || !_current || !identical(r, _review) || !p.canSubmitSummary(widget.task, r)) return;
    final m = r.currentSummaryMetadata!;
    setState(() { _busy = true; _message = null; });
    final accepted = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận gửi tổng kết'),
        content: SingleChildScrollView(child: Text(
          'Lô: ${r.lotName ?? widget.task.lotCode}\nNhân viên: ${r.assignedStaffName ?? "Chưa có tên"}\nQuản lý: ${r.responsibleManagerName ?? "Chưa có tên"}\nKhu vực: ${r.farmingAreaName ?? "Chưa có tên"}\nĐã đăng ký: ${r.registeredQuantity}/${r.targetQuantity}\nTổng kết: Phiên bản ${m.revision}\nSố hộp: ${r.summary!.boxCount}\nGhi chú: ${r.summary!.notes ?? "-"}\nTính hợp lệ: ${r.validity.status}\n${r.validity.findings.map((f) => f.message).join("; ")}\nNháp -> Đã gửi; Đang phân bổ -> Chờ duyệt; Đang thực hiện -> Đã gửi tổng kết.\nTổng kết đã gửi sẽ không được sửa trực tiếp.')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi'))],));
    if (!mounted) return;
    if (!_current || accepted != true || !identical(r, _review)) {
      setState(() { _busy = false; }); return;
    }
    final result = await p.submitStockingSummary(widget.task, r, widget.generation);
    if (!mounted) return;
    setState(() { _busy = false; });
    if (!_current) return;
    await _load(message: result != null ? 'Đã gửi tổng kết. Đang tải lại trạng thái Backend.' :
      p.summaryUncertain(widget.task) ? 'Chưa xác minh kết quả. Không gửi lại.' : 'Dữ liệu thay đổi hoặc chưa đủ điều kiện.');
  }

  Widget _reviewMetadata(CrabLotStockingSummaryRevisionMetadataDto m) => Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      _field('Phiên bản', m.revision),
      _field('Trạng thái', m.status),
      _field('Đã gửi lúc', _time(m.submittedAt)),
      _field('Reviewed at', _time(m.reviewedAt)),
      _field(m.status == 'Rejected' ? 'Rejection reason' : 'Review notes', m.reviewNotes),
    ]);

  Future<void> _loadHistory() async {
    if (!_current || _busy) return;
    final seq = ++_sequence;
    setState(() {
      _busy = true;
      _history = null;
    });
    try {
      final h = await p.readSummaryHistory(widget.task, widget.generation);
      if (_current && seq == _sequence)
        setState(() {
          _history = h;
        });
    } catch (_) {
      if (_current && seq == _sequence)
        setState(() {
          _message = 'Không thể tải lịch sử phiên bản.';
        });
    } finally {
      if (mounted && seq == _sequence)
        setState(() {
          _busy = false;
        });
    }
  }

  String _time(DateTime? d) => d?.toLocal().toString() ?? '—';
  Widget _field(String label, Object? value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: SelectableText('$label: ${value ?? "—"}'),
  );
  Widget _snapshot(CrabLotStockingSummaryDto s) {
    final source = s.snapshot['source'] as Map<String, dynamic>;
    final m = s.snapshot['measurements'] as Map<String, dynamic>;
    final crabs = source['crabs'] as List<dynamic>;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field('Trạng thái', s.status),
        _field('Phiên bản', s.revision),
        _field('Concurrency version', s.summaryConcurrencyVersion),
        _field('Tạo lúc', _time(s.generatedAt)),
        _field('Cập nhật lúc', _time(s.updatedAt)),
        _field('Mất hiệu lực lúc', _time(s.invalidatedAt)),
        _field('Số hộp', s.boxCount),
        _field('Tổng khối lượng (g)', s.totalInitialWeightGram),
        _field('Ghi chú đã lưu', s.notes),
        _field('Khối lượng trung bình (g)', m['averageInitialWeightGram']),
        _field('Khối lượng nhỏ nhất (g)', m['minimumInitialWeightGram']),
        _field('Khối lượng lớn nhất (g)', m['maximumInitialWeightGram']),
        _field('Chiều rộng mai TB (mm)', m['averageInitialCarapaceWidthMm']),
        _field('Chiều dài mai TB (mm)', m['averageInitialCarapaceLengthMm']),
        for (final key in [
          'genderDistribution',
          'crabTypeDistribution',
          'initialConditionDistribution',
        ])
          ExpansionTile(
            title: Text(switch (key) {
              'genderDistribution' => 'Phân bố giới tính',
              'crabTypeDistribution' => 'Phân bố loại cua',
              _ => 'Phân bố tình trạng',
            }),
            children: [
              for (final item in s.snapshot[key] as List<dynamic>)
                _field('${item['value'] ?? "Không có"}', item['count']),
            ],
          ),
        ExpansionTile(
          title: Text('Cua đã đăng ký (${crabs.length})'),
          children: [
            for (final c in crabs)
              ExpansionTile(
                title: Text('${c['crabCode']}'),
                subtitle: Text('${c['qrCode']}'),
                children: [
                  _field('Khối lượng (g)', c['initialWeightGram']),
                  _field('Rộng mai (mm)', c['initialCarapaceWidthMm']),
                  _field('Dài mai (mm)', c['initialCarapaceLengthMm']),
                  _field('Giới tính', c['initialGender']),
                  _field('Loại cua', c['initialCrabType']),
                  _field('Tình trạng', c['initialCondition']),
                  _field('Ghi chú', c['initialRegistrationNotes']),
                  _field('Đăng ký lúc', c['registeredAt']),
                ],
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: p,
    builder: (context, _) {
      final r = _review;
      final validScope = _current;
      return PopScope(
        canPop: !_busy && !p.summaryBusy(widget.task),
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Tổng kết thả cua'),
            actions: [
              IconButton(
                onPressed: !_busy && validScope ? () => _load() : null,
                icon: const Icon(Icons.refresh),
                tooltip: 'Tải lại',
              ),
            ],
          ),
          body: !validScope
              ? const Center(child: Text('Phiên hoặc nhiệm vụ đã thay đổi.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    if (_message != null) Text(_message!),
                    if (p.summaryUncertain(widget.task))
                      const Text(
                        'Kết quả lưu chưa được xác minh; thao tác lưu bị khóa trong phiên này.',
                      ),
                    if (r != null &&
                        p.canOpenSummary(widget.task) &&
                        !p.summaryBusy(widget.task)) ...[
                      Text(
                        widget.task.lotCode,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      _field(
                        'Lô / phân công',
                        r.lotName ?? widget.task.lotCode,
                      ),
                      _field('Báo cáo kiểm tra', 'Đã xác nhận'),
                      _field('Khu vực', r.farmingAreaName ?? 'Chưa có tên'),
                      _field('Nhân viên', r.assignedStaffName ?? 'Chưa có tên'),
                      _field('Quản lý', r.responsibleManagerName ?? 'Chưa có tên'),
                      _field('Trạng thái lô', r.lotStatus),
                      _field('Trạng thái phân công', r.assignmentStatus),
                      _field('Thả cua lúc', _time(r.stockedAt)),
                      _field('Mục tiêu', r.targetQuantity),
                      _field('Đã đăng ký', r.registeredQuantity),
                      _field('Còn lại', r.remainingQuantity),
                      const Divider(),
                      Text(
                        'Tính hợp lệ: ${r.validity.status}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      _field('Hợp lệ', r.validity.isValid ? 'Có' : 'Không'),
                      _field(
                        'Cần tạo lại',
                        r.validity.requiresRegeneration ? 'Có' : 'Không',
                      ),
                      _field('Kiểm tra lúc', _time(r.validity.evaluatedAt)),
                      for (final f in r.validity.findings)
                        _field(f.code, f.message),
                      _field('Closed at', _time(r.closedAt)),
                      if (r.currentSummaryMetadata != null)
                        _reviewMetadata(r.currentSummaryMetadata!),
                      if (r.latestRejectedSummaryMetadata != null) ...[
                        const Text('Previous rejected revision'),
                        _reviewMetadata(r.latestRejectedSummaryMetadata!),
                      ],
                      if (r.currentSummaryMetadata?.status == 'Draft' &&
                          p.canSubmitSummary(widget.task, r))
                        FilledButton(onPressed: _busy ? null : () => _submit(r),
                            child: const Text('Gửi tổng kết để duyệt')),
                      if (r.currentSummaryMetadata?.status == 'Submitted')
                        const Text('Đang chờ quản lý duyệt. Tổng kết chỉ đọc.'),
                      if (r.summary != null)
                        _snapshot(r.summary!)
                      else if (r.currentSummaryMetadata != null) ...[
                        _field(
                          'Summary ID',
                          r.currentSummaryMetadata!.summaryId,
                        ),
                        _field('Phiên bản', r.currentSummaryMetadata!.revision),
                        _field('Trạng thái', r.currentSummaryMetadata!.status),
                        const Text('Snapshot không khả dụng.'),
                      ] else
                        const Text('Chưa có tổng kết đang làm việc.'),
                      const Divider(),
                      TextField(
                        controller: _notes,
                        maxLength: 2000,
                        maxLines: 3,
                        enabled: _eligible(r),
                        decoration: const InputDecoration(
                          labelText: 'Ghi chú tổng kết',
                        ),
                      ),
                      FilledButton(
                        onPressed: _eligible(r) ? () => _generate(r) : null,
                        child: Text(
                          r.hasSummary ? 'Cập nhật tổng kết' : 'Tạo tổng kết',
                        ),
                      ),
                      const Text(
                        'Sửa dữ liệu đăng ký: chưa khả dụng (F08-02 — cần version chính thức từ Backend).',
                      ),
                      OutlinedButton(
                        onPressed: !_busy ? _loadHistory : null,
                        child: const Text('Xem lịch sử phiên bản'),
                      ),
                      if (_history != null)
                        for (final h in _history!.revisions)
                          ExpansionTile(
                            title: Text('Rev ${h.revision} — ${h.status}'),
                            children: [
                              _field('Summary ID', h.summaryId),
                              _field('Version', h.concurrencyVersion),
                              _field('Người tạo (ID)', h.generatedByUserId),
                              _field('Tạo lúc', _time(h.generatedAt)),
                              _field('Gửi lúc', _time(h.submittedAt)),
                              _field('Duyệt lúc', _time(h.reviewedAt)),
                              _field('Người duyệt (ID)', h.reviewedByUserId),
                              _field('Ghi chú duyệt', h.reviewNotes),
                            ],
                          ),

                    ],
                  ],
                ),
        ),
      );
    },
  );
}

