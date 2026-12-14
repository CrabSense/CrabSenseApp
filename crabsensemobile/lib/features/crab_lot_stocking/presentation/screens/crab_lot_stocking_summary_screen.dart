import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../authentication/data/datasources/auth_local_data_source.dart';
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
  final Map<String, String> _names = {};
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
      _names.clear();
    });
    try {
      await p.loadTasks();
      if (!_current || seq != _sequence) return;
      await p.loadDetails(widget.task);
      if (!_current || seq != _sequence) return;
      final r = await p.readSummary(widget.task, widget.generation);
      if (!_current || seq != _sequence) return;
      setState(() {
        _review = r;
        _notes.text = r.summary?.notes ?? '';
      });
      _resolveNames(r, seq);
    } catch (_) {
      if (_current && seq == _sequence) {
        setState(() {
          _message = 'Không thể tải tổng kết. Hãy tải lại chi tiết nhiệm vụ.';
        });
      }
    } finally {
      if (mounted && seq == _sequence) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _resolveNames(CrabLotStockingSummaryReviewDto r, int seq) async {
    final resolved = <String, String>{};
    try {
      final currentUser = await sl<AuthLocalDataSource>().getCachedUser();
      if (currentUser.name.trim().isNotEmpty) {
        resolved[currentUser.id.toLowerCase()] = currentUser.name.trim();
      }
    } catch (_) {}

    try {
      final result = await sl<ApiClient>().safeGet<dynamic>('/farming-areas');
      if (result.failure == null) {
        for (final item in _asList(_unwrap(result.data.data))) {
          if (item is Map) {
            final id = (item['id'] ?? item['Id'])?.toString();
            final name = (item['name'] ?? item['Name'])?.toString().trim();
            if (id != null && name != null && name.isNotEmpty) {
              resolved['area:${id.toLowerCase()}'] = name;
            }
          }
        }
      }
    } catch (_) {}

    // User lookup is scoped and authorized by the backend. Farm Staff may not
    // have permission to look up other employees, so unavailable names fall
    // back to a role label instead of exposing a raw UUID.
    for (final id in [r.assignedStaffUserId, r.responsibleManagerId]) {
      if (resolved.containsKey(id.toLowerCase())) continue;
      try {
        final result = await sl<ApiClient>().safeGet<dynamic>('/users/$id');
        if (result.failure != null) continue;
        final data = _unwrap(result.data.data);
        if (data is Map) {
          final name = (data['fullName'] ?? data['FullName'] ?? data['name'])
              ?.toString()
              .trim();
          if (name != null && name.isNotEmpty) {
            resolved[id.toLowerCase()] = name;
          }
        }
      } catch (_) {}
    }

    if (!mounted || !_current || seq != _sequence) return;
    setState(() => _names.addAll(resolved));
  }

  dynamic _unwrap(dynamic value) {
    var current = value;
    for (var i = 0; i < 3; i++) {
      if (current is Map && current.containsKey('data')) {
        current = current['data'];
      } else {
        break;
      }
    }
    return current;
  }

  List<dynamic> _asList(dynamic value) {
    if (value is List) return value;
    if (value is Map && value['items'] is List) return value['items'] as List;
    if (value is Map && value['Items'] is List) return value['Items'] as List;
    return const [];
  }

  String _personName(String id, String role) =>
      _names[id.toLowerCase()] ?? role;

  String _areaName(String id) =>
      _names['area:${id.toLowerCase()}'] ?? 'Khu vực được phân công';

  bool _eligible(CrabLotStockingSummaryReviewDto r) {
    if (_busy ||
        !_current ||
        !p.canOpenSummary(widget.task) ||
        p.summaryUncertain(widget.task)) {
      return false;
    }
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
      setState(() => _message = 'Dữ liệu chưa đủ điều kiện hoặc ghi chú không hợp lệ.');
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 10),
        contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: CrabSenseColors.primaryLight,
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.summarize_outlined,
                color: CrabSenseColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                r.hasSummary ? 'Xác nhận cập nhật tổng kết' : 'Xác nhận tạo tổng kết',
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.58,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CrabSenseColors.primaryLight,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.task.lotCode,
                          style: const TextStyle(
                            color: CrabSenseColors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on_outlined,
                              size: 17,
                              color: CrabSenseColors.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _areaName(r.farmingAreaId),
                                style: const TextStyle(
                                  color: CrabSenseColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _confirmMetric(
                          label: 'Cua đã đăng ký',
                          value: '${r.registeredQuantity}/${r.targetQuantity} con',
                          icon: Icons.sailing_outlined,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _confirmMetric(
                          label: 'Phiên bản',
                          value: '${r.currentSummaryMetadata?.revision ?? "Mới"}',
                          icon: Icons.history_rounded,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _confirmInfoRow(
                    Icons.notes_rounded,
                    'Ghi chú',
                    notes.isEmpty ? 'Không có ghi chú' : notes,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(r.hasSummary ? 'Cập nhật tổng kết' : 'Tạo tổng kết'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (!_current || accepted != true || !identical(r, _review)) {
      setState(() => _busy = false);
      return;
    }
    final result = await p.generateStockingSummary(widget.task, r, request, widget.generation);
    if (!_current) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    setState(() => _busy = false);
    await _load(
      message: result == null
          ? p.summaryUncertain(widget.task)
                ? 'Chưa xác minh được kết quả. Vui lòng không gửi lại thao tác.'
                : 'Dữ liệu đã thay đổi hoặc chưa đủ điều kiện.'
          : null,
    );
  }

  Future<void> _submit(CrabLotStockingSummaryReviewDto r) async {
    if (_busy || !_current || !identical(r, _review) || !p.canSubmitSummary(widget.task, r)) return;
    final m = r.currentSummaryMetadata!;
    setState(() { _busy = true; _message = null; });
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 10),
        contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: CrabSenseColors.primaryLight,
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.summarize_outlined,
                color: CrabSenseColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Xác nhận gửi tổng kết',
                style: TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: CrabSenseColors.primaryLight,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.task.lotCode,
                        style: const TextStyle(
                          color: CrabSenseColors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 17,
                            color: CrabSenseColors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _areaName(r.farmingAreaId),
                              style: const TextStyle(
                                color: CrabSenseColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _confirmMetric(
                        label: 'Cua đã đăng ký',
                        value: '${r.registeredQuantity}/${r.targetQuantity}',
                        icon: Icons.sailing_outlined,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _confirmMetric(
                        label: 'Số hộp',
                        value: '${r.summary!.boxCount}',
                        icon: Icons.inventory_2_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _confirmMetric(
                        label: 'Phiên bản',
                        value: '${m.revision}',
                        icon: Icons.history_rounded,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _confirmMetric(
                        label: 'Nhân viên',
                        value: _personName(
                          r.assignedStaffUserId,
                          'Nhân viên được phân công',
                        ),
                        icon: Icons.person_outline_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _confirmInfoRow(
                  Icons.manage_accounts_outlined,
                  'Quản lý phụ trách',
                  _personName(r.responsibleManagerId, 'Quản lý phụ trách'),
                ),
                const SizedBox(height: 10),
                _confirmInfoRow(
                  Icons.notes_rounded,
                  'Ghi chú',
                  r.summary!.notes?.trim().isNotEmpty == true
                      ? r.summary!.notes!.trim()
                      : 'Không có ghi chú',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi tổng kết')),
        ],
      ),
    );
    if (!mounted) return;
    if (!_current || accepted != true || !identical(r, _review)) {
      setState(() => _busy = false);
      return;
    }
    final result = await p.submitStockingSummary(widget.task, r, widget.generation);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!_current) return;
    await _load(
      message: result == null
          ? p.summaryUncertain(widget.task)
                ? 'Chưa xác minh được kết quả. Vui lòng không gửi lại.'
                : 'Dữ liệu đã thay đổi hoặc chưa đủ điều kiện.'
          : null,
    );
  }

  Future<void> _loadHistory() async {
    if (!_current || _busy) return;
    final seq = ++_sequence;
    setState(() { _busy = true; _history = null; });
    try {
      final h = await p.readSummaryHistory(widget.task, widget.generation);
      if (_current && seq == _sequence) setState(() => _history = h);
    } catch (_) {
      if (_current && seq == _sequence) setState(() => _message = 'Không thể tải lịch sử phiên bản.');
    } finally {
      if (mounted && seq == _sequence) setState(() => _busy = false);
    }
  }

  String _time(DateTime? value) {
    if (value == null) return 'Chưa có';
    final d = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  String _lotStatus(String value) => switch (value) {
    'Allocating' => 'Đang phân bổ',
    'PendingApproval' => 'Chờ duyệt',
    'Stocking' => 'Đang thả cua',
    'Stocked' => 'Đã thả cua',
    'Cancelled' || 'Canceled' => 'Đã hủy',
    'Rejected' => 'Không đạt',
    _ => 'Đang xử lý',
  };

  String _assignmentStatus(String value) => switch (value) {
    'Assigned' => 'Chờ bắt đầu',
    'InProgress' => 'Đang thả cua',
    'SummarySubmitted' => 'Đã gửi tổng kết',
    'Completed' => 'Hoàn tất',
    _ => 'Đang xử lý',
  };

  Widget _confirmMetric({
    required String label,
    required String value,
    required IconData icon,
  }) =>
      Container(
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: CrabSenseColors.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: CrabSenseColors.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 17, color: CrabSenseColors.primary),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: CrabSenseColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CrabSenseColors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _confirmInfoRow(IconData icon, String label, String value) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: CrabSenseColors.surfaceAlt,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: CrabSenseColors.primary),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: CrabSenseColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    style: const TextStyle(
                      color: CrabSenseColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  String _summaryStatus(String value) => switch (value) {
    'Draft' => 'Bản nháp',
    'Submitted' => 'Đã gửi',
    'Approved' => 'Đã duyệt',
    'Rejected' => 'Bị từ chối',
    _ => 'Không xác định',
  };

  String _validityStatus(String value) => switch (value) {
    'Missing' => 'Chưa có tổng kết',
    'Valid' => 'Hợp lệ',
    'Stale' => 'Dữ liệu đã thay đổi',
    'Invalid' => 'Không hợp lệ',
    'Ineligible' => 'Chưa đủ điều kiện',
    _ => 'Chưa xác định',
  };

  String _finding(String code) => switch (code) {
    'SummaryMissing' => 'Chưa tạo tổng kết cho nhiệm vụ thả cua này.',
    'WorkflowIneligible' => 'Quy trình hiện tại chưa đủ điều kiện tạo tổng kết.',
    'SummaryIdentityMismatch' => 'Thông tin tổng kết không khớp với nhiệm vụ.',
    'InvalidGenerationMetadata' => 'Thông tin tạo tổng kết không hợp lệ.',
    'CanonicalSourceUnavailable' => 'Không thể tải dữ liệu nguồn để đối chiếu.',
    'ExplicitlyInvalidated' => 'Tổng kết đã bị vô hiệu hóa.',
    'InvalidSourceFingerprint' => 'Dấu kiểm tra dữ liệu nguồn không hợp lệ.',
    'SourceFingerprintMismatch' => 'Dữ liệu nguồn đã thay đổi.',
    'InvalidSnapshot' => 'Ảnh chụp dữ liệu tổng kết không hợp lệ.',
    'SnapshotSourceMismatch' => 'Dữ liệu tổng kết không khớp với dữ liệu nguồn.',
    'AggregateMismatch' => 'Số liệu tổng hợp không khớp.',
    'UnsupportedSnapshotSchemaVersion' => 'Phiên bản dữ liệu tổng kết không được hỗ trợ.',
    _ => 'Có vấn đề cần kiểm tra lại dữ liệu tổng kết.',
  };

  Widget _section(String title, {required Widget child, IconData? icon}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 12),
        child,
      ]),
    ),
  );

  Widget _info(String label, Object? value, {IconData? icon}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (icon != null) ...[Icon(icon, size: 17, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 8)],
      Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
      const SizedBox(width: 12),
      Flexible(child: Text('${value ?? '—'}', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );

  Widget _reviewMetadata(CrabLotStockingSummaryRevisionMetadataDto m) => Column(
    children: [
      _info('Trạng thái tổng kết', _summaryStatus(m.status)),
      _info('Phiên bản', m.revision),
      _info('Người tạo', _personName(m.generatedByUserId, 'Nhân viên phụ trách')),
      _info('Tạo lúc', _time(m.generatedAt)),
      _info('Người gửi', m.submittedByUserId == null ? 'Chưa gửi' : _personName(m.submittedByUserId!, 'Nhân viên phụ trách')),
      if (m.submittedAt != null) _info('Gửi lúc', _time(m.submittedAt)),
      _info('Người duyệt', m.reviewedByUserId == null ? 'Chưa duyệt' : _personName(m.reviewedByUserId!, 'Quản lý phụ trách')),
      if (m.reviewedAt != null) _info('Duyệt lúc', _time(m.reviewedAt)),
      if (m.reviewNotes?.isNotEmpty == true)
        _info(m.status == 'Rejected' ? 'Lý do từ chối' : 'Ghi chú duyệt', m.reviewNotes),
    ],
  );

  Widget _snapshot(CrabLotStockingSummaryDto s) {
    final source = s.snapshot['source'] is Map ? Map<String, dynamic>.from(s.snapshot['source'] as Map) : <String, dynamic>{};
    final measurements = s.snapshot['measurements'] is Map ? Map<String, dynamic>.from(s.snapshot['measurements'] as Map) : <String, dynamic>{};
    final crabs = source['crabs'] is List ? source['crabs'] as List<dynamic> : const <dynamic>[];
    return _section('Thông tin tổng kết', icon: Icons.summarize_outlined, child: Column(children: [
      _info('Trạng thái', _summaryStatus(s.status)),
      _info('Phiên bản', s.revision),
      _info('Người tạo', _personName(s.generatedByUserId, 'Nhân viên phụ trách')),
      _info('Tạo lúc', _time(s.generatedAt)),
      if (s.updatedAt != null) _info('Cập nhật lúc', _time(s.updatedAt)),
      if (s.invalidatedAt != null) _info('Vô hiệu hóa lúc', _time(s.invalidatedAt)),
      _info('Số hộp', s.boxCount),
      _info('Tổng khối lượng', '${s.totalInitialWeightGram} g'),
      _info('Ghi chú', s.notes?.isNotEmpty == true ? s.notes : 'Không có'),
      _info('Khối lượng trung bình', '${measurements['averageInitialWeightGram'] ?? '—'} g'),
      _info('Khối lượng nhỏ nhất', '${measurements['minimumInitialWeightGram'] ?? '—'} g'),
      _info('Khối lượng lớn nhất', '${measurements['maximumInitialWeightGram'] ?? '—'} g'),
      _info('Chiều rộng mai trung bình', '${measurements['averageInitialCarapaceWidthMm'] ?? '—'} mm'),
      _info('Chiều dài mai trung bình', '${measurements['averageInitialCarapaceLengthMm'] ?? '—'} mm'),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('Danh sách cua (${crabs.length})'),
        children: [
          for (final crab in crabs)
            if (crab is Map)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('${crab['crabCode'] ?? 'Cua'}'),
                subtitle: Text('Mã QR: ${crab['qrCode'] ?? '—'}'),
                children: [
                  _info('Khối lượng', '${crab['initialWeightGram'] ?? '—'} g'),
                  _info('Chiều rộng mai', '${crab['initialCarapaceWidthMm'] ?? '—'} mm'),
                  _info('Chiều dài mai', '${crab['initialCarapaceLengthMm'] ?? '—'} mm'),
                  _info('Giới tính', crab['initialGender'] ?? 'Chưa xác định'),
                  _info('Loại cua', crab['initialCrabType'] ?? 'Chưa phân loại'),
                  _info('Tình trạng', crab['initialCondition'] ?? 'Chưa xác định'),
                  _info('Ghi chú', crab['initialRegistrationNotes'] ?? 'Không có'),
                  _info('Đăng ký lúc', _time(DateTime.tryParse('${crab['registeredAt'] ?? ''}'))),
                ],
              ),
        ],
      ),
    ]));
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
              IconButton(onPressed: !_busy && validScope ? () => _load() : null, icon: const Icon(Icons.refresh), tooltip: 'Tải lại dữ liệu'),
            ],
          ),
          body: !validScope
              ? const Center(child: Text('Phiên làm việc hoặc nhiệm vụ đã thay đổi.'))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    if (_message != null) _section('Thông báo', icon: Icons.info_outline, child: Text(_message!)),
                    if (p.summaryUncertain(widget.task))
                      _section('Cần xác minh', icon: Icons.warning_amber, child: const Text('Chưa xác minh được kết quả lưu. Các thao tác tiếp theo đang tạm khóa để tránh gửi trùng.')),
                    if (r != null && p.canOpenSummary(widget.task) && !p.summaryBusy(widget.task)) ...[
                      _section(widget.task.lotCode, icon: Icons.cruelty_free_outlined, child: Column(children: [
                        _info('Khu vực', _areaName(r.farmingAreaId)),
                        _info('Nhân viên phụ trách', _personName(r.assignedStaffUserId, 'Nhân viên được phân công')),
                        _info('Quản lý phụ trách', _personName(r.responsibleManagerId, 'Quản lý phụ trách')),
                        _info('Trạng thái lô', _lotStatus(r.lotStatus)),
                        _info('Trạng thái phân công', _assignmentStatus(r.assignmentStatus)),
                        _info('Thời điểm thả cua', _time(r.stockedAt)),
                        _info('Số lượng mục tiêu', '${r.targetQuantity} con'),
                        _info('Đã đăng ký', '${r.registeredQuantity} con'),
                        _info('Còn lại', '${r.remainingQuantity} con'),
                        if (r.closedAt != null) _info('Hoàn tất lúc', _time(r.closedAt)),
                      ])),
                      _section('Tình trạng tổng kết', icon: r.validity.isValid ? Icons.verified_outlined : Icons.pending_actions, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(_validityStatus(r.validity.status), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                          Chip(label: Text(r.validity.isValid ? 'Hợp lệ' : 'Cần xử lý'), avatar: Icon(r.validity.isValid ? Icons.check_circle : Icons.info_outline, size: 18)),
                        ]),
                        _info('Cần tạo lại tổng kết', r.validity.requiresRegeneration ? 'Có' : 'Không'),
                        _info('Kiểm tra lần cuối', _time(r.validity.evaluatedAt)),
                        for (final finding in r.validity.findings)
                          ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.info_outline), title: Text(_finding(finding.code))),
                      ])),
                      if (r.summary != null)
                        _snapshot(r.summary!)
                      else if (r.currentSummaryMetadata != null)
                        _section('Dữ liệu tổng kết', icon: Icons.summarize_outlined, child: const Text('Chưa có bản chụp dữ liệu tổng kết.'))
                      else
                        _section('Dữ liệu tổng kết', icon: Icons.summarize_outlined, child: const Text('Chưa tạo tổng kết cho nhiệm vụ này.')),
                      _section('Ghi chú và thao tác', icon: Icons.edit_note, child: Column(children: [
                        TextField(controller: _notes, maxLength: 2000, maxLines: 3, enabled: _eligible(r), decoration: const InputDecoration(labelText: 'Ghi chú', hintText: 'Nhập ghi chú nếu cần')),
                        const SizedBox(height: 8),
                        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _eligible(r) ? () => _generate(r) : null, icon: Icon(r.hasSummary ? Icons.refresh : Icons.add), label: Text(r.hasSummary ? 'Cập nhật tổng kết' : 'Tạo tổng kết'))),
                        if (r.currentSummaryMetadata?.status == 'Draft' && p.canSubmitSummary(widget.task, r)) ...[
                          const SizedBox(height: 8),
                          SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _busy ? null : () => _submit(r), icon: const Icon(Icons.send_outlined), label: const Text('Gửi tổng kết để quản lý duyệt'))),
                        ],
                      ])),
                      if (r.currentSummaryMetadata?.status == 'Submitted')
                        _section('Đang chờ duyệt', icon: Icons.hourglass_top, child: const Text('Tổng kết đã gửi và đang chờ quản lý duyệt.')),
                      if (r.currentSummaryMetadata != null)
                        _section('Trạng thái duyệt', icon: Icons.fact_check_outlined, child: _reviewMetadata(r.currentSummaryMetadata!)),
                      if (r.latestRejectedSummaryMetadata != null)
                        _section('Tổng kết bị từ chối gần nhất', icon: Icons.history, child: _reviewMetadata(r.latestRejectedSummaryMetadata!)),
                      OutlinedButton.icon(onPressed: !_busy ? _loadHistory : null, icon: const Icon(Icons.history), label: const Text('Xem lịch sử phiên bản')),
                      if (_history != null)
                        for (final h in _history!.revisions)
                          Card(child: ExpansionTile(
                            title: Text('Phiên bản ${h.revision} · ${_summaryStatus(h.status)}'),
                            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            children: [
                              _info('Người tạo', _personName(h.generatedByUserId, 'Nhân viên phụ trách')),
                              _info('Tạo lúc', _time(h.generatedAt)),
                              _info('Gửi lúc', _time(h.submittedAt)),
                              _info('Duyệt lúc', _time(h.reviewedAt)),
                              _info('Người duyệt', h.reviewedByUserId == null ? 'Chưa duyệt' : _personName(h.reviewedByUserId!, 'Quản lý phụ trách')),
                              if (h.reviewNotes?.isNotEmpty == true) _info('Ghi chú duyệt', h.reviewNotes),
                            ],
                          )),
                    ],
                  ],
                ),
        ),
      );
    },
  );
}
