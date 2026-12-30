import 'dart:async' show AsyncError;

import 'package:flutter/material.dart';
import 'package:dio/dio.dart' show DioException;
import '../utils/frozen_lot_name.dart';
import 'inbound_transaction_detail.dart';
import 'harvest_feedback.dart';
import 'harvest_app_bar.dart';
import '../utils/harvest_time.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

class HarvestInboundConfirmationCard extends StatefulWidget {
  const HarvestInboundConfirmationCard({super.key, required this.areaId});

  final String areaId;

  @override
  State<HarvestInboundConfirmationCard> createState() =>
      _HarvestInboundConfirmationCardState();
}

class _HarvestInboundConfirmationCardState
    extends State<HarvestInboundConfirmationCard> {
  final _api = sl<ApiClient>();

  List<Map<String, dynamic>> _vouchers = [];
  List<Map<String, dynamic>> _openLots = [];
  List<Map<String, dynamic>> _lotItems = [];
  static const _pageSize = 20;
  int _lotPage = 0;
  bool _hasMoreLots = false;
  bool _showReceived = false;
  String _voucherSearch = '';
  DateTimeRange? _receivedDates;
  int _visibleVoucherCount = _pageSize;

  String? _voucherId;
  LocalHistoryEntry? _voucherHistory;
  String? _lotId;
  final _transactions = <String, Map<String, dynamic>>{};
  bool _loaded = false;
  bool _itemsLoaded = false;
  String? _error;
  bool _loading = false;
  bool _sending = false;
  bool _hasActiveBins = false;
  List<Map<String, dynamic>> _placement = [];

  String _text(Map row, String key) {
    final pascal = '${key[0].toUpperCase()}${key.substring(1)}';
    return (row[key] ?? row[pascal] ?? '').toString();
  }

  num _number(Map row, String key) {
    final pascal = '${key[0].toUpperCase()}${key.substring(1)}';
    final value = row[key] ?? row[pascal];
    return value is num ? value : num.tryParse('$value') ?? 0;
  }

  dynamic _data(dynamic body) {
    if (body is! Map || (body['success'] ?? body['Success']) == false) {
      throw StateError(
        body is Map
            ? (body['message'] ?? body['Message'] ?? 'API trả về lỗi.')
                  .toString()
            : 'Phản hồi API không hợp lệ.',
      );
    }
    return body['data'] ?? body['Data'] ?? body;
  }

  List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is! List) {
      throw StateError('API không trả về danh sách hợp lệ.');
    }
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _loadVoucherAndLots();
  }

  @override
  void dispose() {
    final history = _voucherHistory;
    _voucherHistory = null;
    history?.remove();
    super.dispose();
  }

  Future<void> _loadVoucherAndLots() async {
    setState(() {
      _loading = true;
      _error = null;
      _itemsLoaded = false;
    });

    try {
      final (vouchers, lots, transactions, cabinets) = await (
        _loadForInbound('danh sách phiếu thu hoạch', _loadAllVouchers),
        _loadForInbound(
          'danh sách lô đang nhận cua',
          () => _loadInputPage(1, vouchers: false),
        ),
        _loadForInbound('trạng thái phiếu nhập kho', () async {
          final response = await _api.get<dynamic>(
            '/frozen-storage-transactions',
          );
          return _rows(_data(response.data));
        }),
        _loadForInbound('cấu hình tủ đông', () async {
          final response = await _api.get<dynamic>(
            '/frozen-cabinets',
            queryParameters: {'farmingAreaId': widget.areaId},
          );
          final data = _data(response.data) as Map;
          return _rows(data['cabinets']);
        }),
      ).wait;
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _hasActiveBins = cabinets.any(
          (cabinet) =>
              cabinet['active'] == true &&
              (cabinet['bins'] as List? ?? []).whereType<Map>().any(
                (bin) => bin['active'] == true,
              ),
        );
        _placement = [];
        _transactions
          ..clear()
          ..addEntries(
            transactions
                .where(
                  (row) =>
                      _text(row, 'farmingAreaId') == widget.areaId &&
                      _text(row, 'type').toLowerCase() == 'inbound' &&
                      _text(row, 'harvestVoucherId').isNotEmpty &&
                      const {
                        'pendingapproval',
                        'approved',
                        'completed',
                        'rejected',
                      }.contains(_text(row, 'status').toLowerCase()),
                )
                .toList()
                .reversed
                .map((row) => MapEntry(_text(row, 'harvestVoucherId'), row)),
          );
        _vouchers = vouchers;
        _openLots = lots.items;
        _lotPage = 1;
        _hasMoreLots = lots.hasMore;
        _voucherId = null;
        _lotId = _openLots.length == 1 && !_hasMoreLots
            ? _text(_openLots.first, 'id')
            : null;
        _lotItems = [];
      });
    } on ParallelWaitError catch (e) {
      final (voucherError, lotError, transactionError, cabinetError) = e.errors;
      final failures = [voucherError, lotError, transactionError, cabinetError]
          .whereType<AsyncError>()
          .map((failure) => harvestErrorMessage(failure.error))
          .join('\n');
      if (mounted) setState(() => _error = failures);
    } catch (e) {
      if (mounted) setState(() => _error = harvestErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _loadAllVouchers() async {
    final result = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (var page = 1; ; page++) {
      final response = await _loadInputPage(page, vouchers: true);
      result.addAll(response.items.where((row) => seen.add(_text(row, 'id'))));
      if (!response.hasMore || !mounted) return result;
    }
  }

  Future<T> _loadForInbound<T>(String label, Future<T> Function() load) async {
    try {
      return await load();
    } catch (error) {
      final status = error is DioException ? error.response?.statusCode : null;
      final code = status == null ? '' : ' (HTTP $status)';
      final message = status != null && status >= 500
          ? 'Máy chủ gặp lỗi. Hãy thử lại.'
          : harvestErrorMessage(error);
      throw StateError('Không tải được $label$code. $message');
    }
  }

  Future<({List<Map<String, dynamic>> items, bool hasMore})> _loadInputPage(
    int page, {
    required bool vouchers,
  }) async {
    final area = widget.areaId;
    final response = await _api.get<dynamic>(
      vouchers ? '/harvest-vouchers' : '/frozen-lots',
      queryParameters: {
        'farmingAreaId': area,
        'page': page,
        if (vouchers) 'limit': _pageSize else 'pageSize': _pageSize,
        if (!vouchers) 'openForInbound': true,
      },
    );
    final rows = _rows(_data(response.data));
    return (
      items: rows
          .where(
            (row) =>
                _text(row, 'farmingAreaId') == area &&
                (vouchers
                    ? _text(row, 'status').toLowerCase() == 'completed'
                    : (row['isOpenForInbound'] ?? row['IsOpenForInbound']) ==
                          true),
          )
          .toList(),
      hasMore: rows.length == _pageSize,
    );
  }

  Future<void> _loadMoreLots() async {
    if (_loading || _sending || !_hasMoreLots) return;
    final next = _lotPage + 1;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _loadInputPage(next, vouchers: false);
      if (!mounted) return;
      final existing = _openLots;
      final seen = existing.map((row) => _text(row, 'id')).toSet();
      final updated = [
        ...existing,
        ...page.items.where((row) => seen.add(_text(row, 'id'))),
      ];
      setState(() {
        _openLots = updated;
        _lotPage = next;
        _hasMoreLots = page.hasMore;
      });
    } catch (error) {
      if (mounted)
        setState(() => _error = 'Không tải được trang tiếp theo: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadLotItems() async {
    final lotId = _lotId;
    if (lotId == null || lotId.isEmpty) {
      setState(() => _lotItems = []);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _itemsLoaded = false;
    });

    try {
      final response = await _api.get<dynamic>(
        '/frozen-lots/$lotId/crab-items',
      );
      if (!mounted || lotId != _lotId) return;
      final items = _rows(_data(response.data));
      setState(() {
        _lotItems = items;
        _placement = [
          for (final item in _pendingVoucherItems)
            if (_text(item, 'frozenBinId').isNotEmpty)
              {
                'location': _text(item, 'storageLocation'),
                'crabCode': _text(item, 'crabCode'),
                'grade': _text(item, 'grade'),
              },
        ];
        _itemsLoaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = harvestErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic>? get _selectedVoucher {
    for (final row in _vouchers) {
      if (_text(row, 'id') == _voucherId) return row;
    }
    return null;
  }

  List<Map<String, dynamic>> get _pendingVoucherItems {
    final voucher = _selectedVoucher;
    if (voucher == null) return [];

    final voucherCode = _text(voucher, 'voucherCode');
    return _lotItems.where((item) {
      return _text(item, 'stockState').toLowerCase() == 'pendinginbound' &&
          _text(item, 'harvestVoucherCode') == voucherCode;
    }).toList();
  }

  Map<String, dynamic>? get _transaction => _transactions[_voucherId];
  bool get _canPrepareInbound =>
      _transaction == null ||
      _text(_transaction!, 'status').toLowerCase() == 'rejected';

  num _pendingWeightGrams(List<Map<String, dynamic>> items) =>
      items.fold<num>(0, (sum, item) => sum + _number(item, 'weightGram'));

  bool _matchesVoucherWeight(List<Map<String, dynamic>> items, Map voucher) {
    final weightKg = num.tryParse(_text(voucher, 'totalWeightKg'));
    return weightKg == null ||
        _pendingWeightGrams(items).round() == (weightKg * 1000).round();
  }

  bool? _crabType(Map<String, dynamic> item) =>
      switch (_text(item, 'isSoftshell').toLowerCase()) {
        'true' => true,
        'false' => false,
        _ => null,
      };

  String _typeLabel(bool softshell) => softshell ? 'Cua lột' : 'Cua thịt';

  bool get _canPreparePlacement {
    final pendingItems = _pendingVoucherItems;
    final voucher = _selectedVoucher;
    return !_loading &&
        !_sending &&
        _canPrepareInbound &&
        _lotId != null &&
        _itemsLoaded &&
        voucher != null &&
        pendingItems.isNotEmpty &&
        pendingItems.length == _number(voucher, 'totalQuantity') &&
        _matchesVoucherWeight(pendingItems, voucher);
  }

  bool get _canSend =>
      _canPreparePlacement &&
      _hasActiveBins &&
      _placement.length == _pendingVoucherItems.length;

  Future<void> _updatePlacement({bool release = false}) async {
    if (release) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Trả chỗ ngăn đông?'),
          content: const Text(
            'Chỉ xác nhận sau khi đã lấy toàn bộ cua của phiếu này ra khỏi các ngăn được cấp.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Đóng'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Đã lấy cua ra'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final response = await _api.post<dynamic>(
        release
            ? '/frozen-storage-transactions/release-placement'
            : '/frozen-storage-transactions/confirm-harvest-voucher',
        data: {
          'harvestVoucherId': _voucherId,
          'frozenLotId': _lotId,
          if (!release) 'preparePlacement': true,
          if (release) 'confirmedRemoved': true,
        },
      );
      if (!mounted) return;
      setState(
        () => _placement = release
            ? []
            : _rows((_data(response.data) as Map)['placement']),
      );
    } catch (e) {
      if (mounted) setState(() => _error = harvestErrorMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _confirmInbound() async {
    if (!_canSend) return;
    final voucherId = _voucherId!;

    setState(() {
      _sending = true;
      _error = null;
    });

    try {
      final response = await _api.post<dynamic>(
        '/frozen-storage-transactions/confirm-harvest-voucher',
        data: {
          'harvestVoucherId': voucherId,
          'frozenLotId': _lotId,
          'notes': 'Staff xác nhận đã đưa cua vào kho cấp đông.',
        },
      );

      if (!mounted) return;
      final transaction = Map<String, dynamic>.from(
        _data(response.data) as Map,
      );
      setState(() => _transactions[voucherId] = transaction);
    } catch (e) {
      if (mounted) setState(() => _error = harvestErrorMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _loadSelectedLot() {
    if (_canPrepareInbound && _voucherId != null && _lotId != null) {
      _loadLotItems();
    }
  }

  String? _deadlineLabel(
    Map<String, dynamic>? voucher, {
    Map<String, dynamic>? transaction,
  }) {
    final deadline = parseHarvestInstant(
      voucher?['inboundDeadlineUtc'] ?? voucher?['InboundDeadlineUtc'],
    );
    if (deadline == null) return null;
    final submittedAt = parseHarvestInstant(
      _text(transaction ?? {}, 'createdAt'),
    );
    final late = (submittedAt ?? DateTime.now()).isAfter(deadline);
    return 'Hạn nhập kho: ${harvestTimeLabel(deadline)}${late ? ' · Quá hạn' : ''}';
  }

  Widget _statusCard(Map<String, dynamic> transaction) {
    final theme = Theme.of(context);
    final status = _text(transaction, 'status').toLowerCase();
    final title = switch (status) {
      'pendingapproval' => 'Chờ quản lý duyệt',
      'approved' => 'Đã duyệt',
      'completed' => 'Đã nhập kho',
      'rejected' => 'Đã từ chối',
      _ => 'Đã gửi yêu cầu nhập kho',
    };
    final id = _text(transaction, 'id');
    final createdAt = parseHarvestInstant(_text(transaction, 'createdAt'));
    final grams = (_number(transaction, 'requestedWeightKg') * 1000).round();
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: Color.alphaBlend(
        theme.colorScheme.primary.withValues(alpha: 0.08),
        theme.colorScheme.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (status == 'pendingapproval')
              const Text(
                'Đã gửi yêu cầu nhập kho. Tồn kho sẽ cập nhật sau khi quản lý duyệt.',
              ),
            if (status == 'rejected' &&
                _text(transaction, 'rejectionReason').isNotEmpty)
              Text('Lý do từ chối: ${_text(transaction, "rejectionReason")}'),
            const SizedBox(height: 8),
            SelectableText(_text(transaction, 'transactionCode')),
            Text('${_text(transaction, 'requestedQuantity')} cua · $grams g'),
            if (_text(transaction, 'softshellStorageLocation').isNotEmpty)
              Text(
                'Cua lột: ${_text(transaction, 'softshellStorageLocation')}',
              ),
            if (_text(transaction, 'hardshellStorageLocation').isNotEmpty)
              Text(
                'Cua thịt: ${_text(transaction, 'hardshellStorageLocation')}',
              ),
            if (_text(transaction, 'softshellStorageLocation').isEmpty &&
                _text(transaction, 'hardshellStorageLocation').isEmpty &&
                _text(transaction, 'storageLocation').isNotEmpty)
              Text('Vị trí lưu kho: ${_text(transaction, 'storageLocation')}'),
            if (createdAt != null)
              Text('Gửi lúc ${harvestTimeLabel(createdAt)}'),
            if (_deadlineLabel(_selectedVoucher, transaction: transaction)
                case final deadline?)
              Text(deadline),
            if (id.isNotEmpty)
              TextButton.icon(
                onPressed: () async {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (detailContext) => Scaffold(
                        appBar: buildHarvestAppBar(
                          detailContext,
                          title: 'Chi tiết phiếu nhập kho',
                        ),
                        body: InboundTransactionDetail(
                          id: id,
                          areaId: widget.areaId,
                        ),
                      ),
                    ),
                  );
                  if (mounted) _selectVoucher(null);
                },
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Xem phiếu nhập kho'),
              ),
          ],
        ),
      ),
    );
  }

  void _selectVoucher(String? id) {
    if (id == null && _voucherHistory != null) {
      _voucherHistory!.remove();
      return;
    }
    if (id != null && _voucherHistory == null) {
      final route = ModalRoute.of(context);
      if (route != null) {
        final entry = LocalHistoryEntry(
          onRemove: () {
            if (_voucherHistory == null) return;
            _voucherHistory = null;
            if (mounted) _selectVoucher(null);
          },
        );
        _voucherHistory = entry;
        route.addLocalHistoryEntry(entry);
      }
    }
    setState(() {
      _voucherId = id;
      _error = null;
      _lotItems = [];
      _placement = [];
      _itemsLoaded = false;
    });
    if (id != null) _loadSelectedLot();
  }

  bool _matchesReceivedDates(Map<String, dynamic> transaction) {
    final range = _receivedDates;
    if (range == null) return true;
    final instant = parseHarvestInstant(_text(transaction, 'performedAt'));
    if (instant == null) return false;
    final local = harvestVietnamClock(instant);
    final day = DateTime.utc(local.year, local.month, local.day);
    final start = DateTime.utc(
      range.start.year,
      range.start.month,
      range.start.day,
    );
    final end = DateTime.utc(range.end.year, range.end.month, range.end.day);
    return !day.isBefore(start) && !day.isAfter(end);
  }

  Future<void> _pickReceivedDates() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: _receivedDates,
      helpText: 'Chọn khoảng ngày nhập kho',
    );
    if (mounted && range != null) {
      setState(() {
        _receivedDates = range;
        _visibleVoucherCount = _pageSize;
      });
    }
  }

  Widget _voucherPicker() {
    final selected = _selectedVoucher;
    if (selected != null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(_text(selected, 'voucherCode')),
      );
    }
    final vouchers = _vouchers.where((voucher) {
      final transaction = _transactions[_text(voucher, 'id')] ?? {};
      final received =
          _text(transaction, 'status').toLowerCase() == 'completed';
      return received == _showReceived &&
          _text(
            voucher,
            'voucherCode',
          ).toLowerCase().contains(_voucherSearch) &&
          (!received || _matchesReceivedDates(transaction));
    }).toList();
    if (!_showReceived) {
      // Giữ thứ tự mới nhất trong từng nhóm, ưu tiên phiếu có thể gửi ngay.
      bool waiting(Map<String, dynamic> row) =>
          const {'pendingapproval', 'approved'}.contains(
            _text(
              _transactions[_text(row, 'id')] ?? {},
              'status',
            ).toLowerCase(),
          );
      final ready = vouchers.where((row) => !waiting(row)).toList();
      final sent = vouchers.where(waiting).toList();
      vouchers
        ..clear()
        ..addAll(ready)
        ..addAll(sent);
    }
    final range = _receivedDates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final received in [false, true])
              ChoiceChip(
                label: Text(received ? 'Đã nhập kho' : 'Chưa nhập kho'),
                selected: received == _showReceived,
                onSelected: (_) => setState(() {
                  _showReceived = received;
                  _visibleVoucherCount = _pageSize;
                }),
              ),
            IconButton(
              tooltip: 'Tải lại phiếu nhập kho',
              onPressed: _loading || _sending ? null : _loadVoucherAndLots,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: _voucherSearch,
          decoration: const InputDecoration(
            labelText: 'Tìm theo mã phiếu thu hoạch',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) => setState(() {
            _voucherSearch = value.trim().toLowerCase();
            _visibleVoucherCount = _pageSize;
          }),
        ),
        if (_showReceived)
          Wrap(
            children: [
              TextButton.icon(
                onPressed: _pickReceivedDates,
                icon: const Icon(Icons.date_range_outlined),
                label: Text(
                  range == null
                      ? 'Lọc ngày nhập kho'
                      : '${harvestCalendarDate(range.start)} – ${harvestCalendarDate(range.end)}',
                ),
              ),
              if (range != null)
                TextButton(
                  onPressed: () => setState(() {
                    _receivedDates = null;
                    _visibleVoucherCount = _pageSize;
                  }),
                  child: const Text('Xóa lọc ngày'),
                ),
            ],
          ),
        if (_loading) const LinearProgressIndicator(),
        if (_loaded && (!_loading && vouchers.isEmpty))
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Không có phiếu phù hợp.'),
          ),
        for (final voucher in vouchers.take(_visibleVoucherCount))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${_text(voucher, 'voucherCode')} · '
              '${_number(voucher, 'totalQuantity')} cua',
            ),
            subtitle: Text(
              [
                harvestTimeLabel(_text(voucher, 'harvestDate')),
                '${_number(voucher, 'totalWeightKg')} kg',
                switch (_text(
                  _transactions[_text(voucher, 'id')] ?? {},
                  'status',
                ).toLowerCase()) {
                  'completed' => 'Đã nhập kho',
                  'pendingapproval' => 'Chờ quản lý duyệt',
                  'approved' => 'Đã duyệt',
                  'rejected' => 'Đã từ chối',
                  _ => 'Chưa gửi yêu cầu',
                },
                if (_deadlineLabel(
                      voucher,
                      transaction: _transactions[_text(voucher, 'id')],
                    )
                    case final deadline?)
                  deadline,
              ].where((text) => text.isNotEmpty).join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _loading ? null : () => _selectVoucher(_text(voucher, 'id')),
          ),
        if (vouchers.length > _visibleVoucherCount)
          TextButton(
            onPressed: () => setState(() => _visibleVoucherCount += _pageSize),
            child: const Text('Hiện thêm phiếu thu hoạch'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingItems = _pendingVoucherItems;
    final transaction = _transaction;
    final theme = Theme.of(context);
    final expectedQuantity = _number(_selectedVoucher ?? {}, 'totalQuantity');
    final grams = _pendingWeightGrams(pendingItems);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _voucherPicker(),
            if (transaction != null) _statusCard(transaction),
            if (_error != null && _voucherId == null) ...[
              HarvestFeedback(
                title: 'Không thể tải danh sách phiếu',
                message: _error!,
              ),
              TextButton(
                onPressed: _loading ? null : _loadVoucherAndLots,
                child: const Text('Thử lại'),
              ),
            ],
            if (_voucherId != null && _canPrepareInbound) ...[
              const SizedBox(height: 12),
              if (_deadlineLabel(_selectedVoucher) case final deadline?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(deadline, style: theme.textTheme.titleSmall),
                ),
              if (transaction != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: theme.colorScheme.onErrorContainer,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Vui lòng nhập lại phiếu.',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.onErrorContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _lotId,
                decoration: const InputDecoration(
                  labelText: 'Lô đang mở nhận cua',
                ),
                items: [
                  for (final lot in _openLots)
                    DropdownMenuItem(
                      value: _text(lot, 'id'),
                      child: Text(
                        frozenLotDisplayName(lot),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _loading || _sending
                    ? null
                    : (value) {
                        setState(() {
                          _lotId = value;
                          _error = null;
                          _lotItems = [];
                          _itemsLoaded = false;
                        });
                        _loadSelectedLot();
                      },
              ),
              if (_hasMoreLots)
                OutlinedButton(
                  onPressed: _loading || _sending ? null : _loadMoreLots,
                  child: const Text('Tải thêm lô đang mở'),
                ),
              if (_loaded && !_loading && !_hasMoreLots && _openLots.isEmpty)
                const Text('Khu này chưa có lô đang mở nhận cua.'),
              if (_loading) const LinearProgressIndicator(),
              if (_itemsLoaded && _voucherId != null && _lotId != null) ...[
                if (pendingItems.isEmpty)
                  const Text('Lô này chưa có cua chờ nhập cho phiếu đã chọn.')
                else
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('Xem ${pendingItems.length} cua chờ nhập'),
                    subtitle: Text('${grams.round()} g'),
                    children: [
                      for (final item in pendingItems)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(_text(item, 'crabCode')),
                          subtitle: Text(
                            [
                              '${_number(item, 'weightGram')} g',
                              if (_crabType(item) case final bool type)
                                _typeLabel(type),
                            ].join(' · '),
                          ),
                        ),
                    ],
                  ),
                if (pendingItems.isNotEmpty &&
                    pendingItems.length != expectedQuantity)
                  const HarvestFeedback(
                    title: 'Số cua chưa khớp',
                    message:
                        'Số cua chờ nhập chưa khớp số cua trên phiếu. Hãy kiểm tra lại lô.',
                    warning: true,
                  )
                else if (pendingItems.isNotEmpty &&
                    !_matchesVoucherWeight(
                      pendingItems,
                      _selectedVoucher ?? {},
                    ))
                  const HarvestFeedback(
                    title: 'Trọng lượng chưa khớp',
                    message:
                        'Tổng trọng lượng cua chờ nhập khác với phiếu thu hoạch. Hãy kiểm tra lại lô.',
                    warning: true,
                  ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                HarvestFeedback(
                  title: 'Không thể xử lý yêu cầu',
                  message: _error!,
                ),
                if (!_loaded || !_itemsLoaded)
                  TextButton(
                    onPressed: _loading
                        ? null
                        : (_loaded ? _loadLotItems : _loadVoucherAndLots),
                    child: const Text('Thử lại'),
                  ),
              ],
              if (_voucherId != null &&
                  _lotId != null &&
                  (_itemsLoaded || _sending)) ...[
                const SizedBox(height: 8),
                if (_hasActiveBins) ...[
                  if (_placement.isEmpty)
                    OutlinedButton(
                      onPressed: _canPreparePlacement
                          ? () => _updatePlacement()
                          : null,
                      child: const Text('Phân ngăn và giữ chỗ'),
                    ),
                  if (_placement.isNotEmpty) ...[
                    for (final location
                        in _placement.map((row) => row['location']).toSet())
                      ListTile(
                        title: Text(location.toString()),
                        subtitle: Text(
                          _placement
                              .where((row) => row['location'] == location)
                              .map((row) => row['crabCode'])
                              .join(', '),
                        ),
                      ),
                    TextButton(
                      onPressed: _sending
                          ? null
                          : () => _updatePlacement(release: true),
                      child: const Text('Trả chỗ ngăn đông'),
                    ),
                  ],
                ],
                if (!_hasActiveBins) ...[
                  const HarvestFeedback(
                    title: 'Chưa có ngăn đông đang hoạt động',
                    message:
                        'Liên hệ Farm Admin để cấu hình ngăn phù hợp trước khi nhập kho.',
                    warning: true,
                  ),
                  TextButton(
                    onPressed: _sending ? null : _loadVoucherAndLots,
                    child: const Text('Kiểm tra lại cấu hình kho'),
                  ),
                ],
                if (pendingItems.any((item) => _crabType(item) == null))
                  const HarvestFeedback(
                    title: 'Chưa xác định loại cua',
                    message:
                        'Hãy kiểm tra lại phiếu thu hoạch trước khi nhập kho.',
                  ),
                const SizedBox(height: 8),
                if (_canSend)
                  const Text(
                    'Chỉ gửi yêu cầu sau khi đã đưa cua vào kho đông lạnh.',
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  style: FilledButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: _canSend ? _confirmInbound : null,
                  child: Text(
                    _sending
                        ? 'Đang gửi…'
                        : transaction == null
                        ? 'Gửi yêu cầu nhập kho'
                        : 'Gửi lại yêu cầu nhập kho',
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
