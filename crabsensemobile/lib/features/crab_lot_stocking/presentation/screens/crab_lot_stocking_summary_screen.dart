import 'package:flutter/material.dart';

import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_stocking_summary_models.dart';
import '../providers/crab_lot_stocking_provider.dart';
import '../../../harvest/presentation/utils/harvest_time.dart';
import '../widgets/crab_lot_stocking_progress.dart';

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
            'Lô: ${widget.task.lotCode}\nĐã đăng ký: ${r.registeredQuantity}/${r.targetQuantity}\nPhiên bản: ${r.currentSummaryMetadata?.revision ?? "Mới"}\nGhi chú: ${notes.isEmpty ? "Không có" : notes}',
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
          ? 'Đã lưu tổng kết.'
          : p.summaryUncertain(widget.task)
          ? 'Chưa xác minh kết quả. Không gửi lại thao tác.'
          : 'Dữ liệu đã thay đổi hoặc chưa đủ điều kiện.',
    );
  }

  Future<void> _submit(CrabLotStockingSummaryReviewDto r) async {
    if (_busy ||
        !_current ||
        !identical(r, _review) ||
        !p.canSubmitSummary(widget.task, r))
      return;
    final m = r.currentSummaryMetadata!;
    setState(() {
      _busy = true;
      _message = null;
    });
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận gửi tổng kết'),
        content: SingleChildScrollView(
          child: Text(
            'Lô ${widget.task.lotCode}\n'
            'Đã nhập ${r.registeredQuantity}/${r.targetQuantity} con vào ${r.summary!.boxCount} hộp.\n'
            'Phiên bản ${m.revision}\n'
            'Ghi chú: ${r.summary!.notes ?? "—"}\n\n'
            'Sau khi gửi, tổng kết sẽ chờ quản lý duyệt.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Gửi'),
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
    final result = await p.submitStockingSummary(
      widget.task,
      r,
      widget.generation,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
    });
    if (!_current) return;
    await _load(
      message: result != null
          ? 'Đã gửi tổng kết. Đang tải lại trạng thái.'
          : p.summaryUncertain(widget.task)
          ? 'Chưa xác minh kết quả. Không gửi lại.'
          : 'Dữ liệu thay đổi hoặc chưa đủ điều kiện.',
    );
  }

  Widget _reviewMetadata(CrabLotStockingSummaryRevisionMetadataDto m) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _field('Phiên bản', m.revision),
      _field('Trạng thái', _summaryStatus(m.status)),
      _field('Gửi lúc', _time(m.submittedAt)),
      _field('Duyệt lúc', _time(m.reviewedAt)),
      _field(
        m.status == 'Rejected' ? 'Lý do trả lại' : 'Ghi chú duyệt',
        m.reviewNotes,
      ),
    ],
  );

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

  String _time(Object? value) => harvestTimeLabel(value);
  String _summaryStatus(String status) => switch (status) {
    'Draft' => 'Bản nháp',
    'Submitted' => 'Chờ duyệt',
    'Approved' => 'Đã duyệt',
    'Rejected' => 'Bị trả lại',
    _ => 'Chưa xác định',
  };

  String _validityStatus(String status) => switch (status) {
    'Missing' => 'Chưa lập tổng kết',
    'Valid' => 'Tổng kết hợp lệ',
    'Stale' => 'Tổng kết cần cập nhật',
    'Invalid' => 'Tổng kết không hợp lệ',
    'Ineligible' => 'Chưa đủ điều kiện lập tổng kết',
    _ => 'Chưa xác định',
  };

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
                  _field('Đăng ký lúc', _time(c['registeredAt'])),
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
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    88 + MediaQuery.paddingOf(context).bottom,
                  ),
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
                      CrabLotStockingProgress(
                        lotCode: widget.task.lotCode,
                        areaId: r.farmingAreaId,
                        status: CrabLotStockingAssignmentStatus.fromWire(
                          r.assignmentStatus,
                        ),
                        target: r.targetQuantity,
                        registered: r.registeredQuantity,
                        remaining: r.remainingQuantity,
                      ),
                      const SizedBox(height: 16),
                      Text(switch (r.currentSummaryMetadata?.status) {
                        'Approved' => 'Tổng kết đã được duyệt',
                        'Submitted' => 'Tổng kết đang chờ duyệt',
                        _ => _validityStatus(r.validity.status),
                      }, style: Theme.of(context).textTheme.titleMedium),
                      if (r.validity.status == 'Missing' &&
                          r.remainingQuantity > 0)
                        const Text('Nhập đủ cua của lô để lập tổng kết.'),
                      if (r.stockedAt != null)
                        _field('Bắt đầu thả', _time(r.stockedAt)),
                      if (r.closedAt != null)
                        _field('Đóng lô lúc', _time(r.closedAt)),
                      if (r.currentSummaryMetadata?.status != 'Approved' &&
                          r.currentSummaryMetadata?.status != 'Submitted' &&
                          r.validity.status != 'Missing' &&
                          r.validity.findings.isNotEmpty)
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('Chi tiết kiểm tra tổng kết'),
                          children: [
                            for (final finding in r.validity.findings)
                              _field(finding.code, finding.message),
                          ],
                        ),
                      if (r.currentSummaryMetadata != null)
                        _reviewMetadata(r.currentSummaryMetadata!),
                      if (r.latestRejectedSummaryMetadata != null) ...[
                        const Text('Bản tổng kết đã bị trả lại'),
                        _reviewMetadata(r.latestRejectedSummaryMetadata!),
                      ],
                      if (r.currentSummaryMetadata?.status == 'Draft' &&
                          p.canSubmitSummary(widget.task, r))
                        FilledButton(
                          onPressed: _busy ? null : () => _submit(r),
                          child: const Text('Gửi tổng kết để duyệt'),
                        ),
                      if (r.currentSummaryMetadata?.status == 'Submitted')
                        const Text('Đang chờ quản lý duyệt. Tổng kết chỉ đọc.'),
                      if (r.summary != null)
                        _snapshot(r.summary!)
                      else if (r.currentSummaryMetadata?.status == 'Approved')
                        const Text(
                          'Xem lịch sử phiên bản để tra cứu bản đã duyệt.',
                        )
                      else if (r.currentSummaryMetadata != null)
                        const Text('Chưa tải được nội dung tổng kết.'),
                      const Divider(),
                      if (_eligible(r)) ...[
                        TextField(
                          controller: _notes,
                          maxLength: 2000,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Ghi chú tổng kết',
                          ),
                        ),
                        FilledButton(
                          onPressed: () => _generate(r),
                          child: Text(
                            r.hasSummary ? 'Cập nhật tổng kết' : 'Tạo tổng kết',
                          ),
                        ),
                      ],
                      OutlinedButton(
                        onPressed: !_busy ? _loadHistory : null,
                        child: const Text('Xem lịch sử phiên bản'),
                      ),
                      if (_history != null)
                        for (final h in _history!.revisions)
                          ExpansionTile(
                            title: Text(
                              'Phiên bản ${h.revision} · ${_summaryStatus(h.status)}',
                            ),
                            children: [
                              _field('Tạo lúc', _time(h.generatedAt)),
                              _field('Gửi lúc', _time(h.submittedAt)),
                              _field('Duyệt lúc', _time(h.reviewedAt)),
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
