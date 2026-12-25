import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'inbound_transaction_detail.dart';
import 'harvest_feedback.dart';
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
  int _voucherPage = 0;
  int _lotPage = 0;
  bool _hasMoreVouchers = false;
  bool _hasMoreLots = false;

  String? _voucherId;
  String? _lotId;
  final _transactions = <String, Map<String, dynamic>>{};
  bool _loaded = false;
  bool _itemsLoaded = false;
  String? _error;
  bool _loading = false;
  bool _sending = false;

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

  Future<void> _loadVoucherAndLots() async {
    setState(() {
      _loading = true;
      _error = null;
      _itemsLoaded = false;
    });

    try {
      final (vouchers, lots, transactions) = await (
        _loadInputPage(1, vouchers: true),
        _loadInputPage(1, vouchers: false),
        _api.get<dynamic>('/frozen-storage-transactions'),
      ).wait;
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _transactions
          ..clear()
          ..addEntries(
            _rows(_data(transactions.data))
                .where(
                  (row) =>
                      _text(row, 'farmingAreaId') == widget.areaId &&
                      _text(row, 'type').toLowerCase() == 'inbound' &&
                      _text(row, 'harvestVoucherId').isNotEmpty &&
                      const {
                        'pendingapproval',
                        'approved',
                        'completed',
                      }.contains(_text(row, 'status').toLowerCase()),
                )
                .map((row) => MapEntry(_text(row, 'harvestVoucherId'), row)),
          );
        _vouchers = vouchers.items;
        _openLots = lots.items;
        _voucherPage = 1;
        _lotPage = 1;
        _hasMoreVouchers = vouchers.hasMore;
        _hasMoreLots = lots.hasMore;
        _locations.clear();
        _voucherId = null;
        _lotId = _openLots.length == 1 && !_hasMoreLots ? _text(_openLots.first, 'id') : null;
        _lotItems = [];
      });
    } catch (e) {
      if (mounted) setState(() => _error = harvestErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<({List<Map<String, dynamic>> items, bool hasMore})> _loadInputPage(
    int page, {required bool vouchers}
  ) async {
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
      items: rows.where((row) =>
        _text(row, 'farmingAreaId') == area &&
        (vouchers
            ? _text(row, 'status').toLowerCase() == 'completed'
            : (row['isOpenForInbound'] ?? row['IsOpenForInbound']) == true),
      ).toList(),
      hasMore: rows.length == _pageSize,
    );
  }

  Future<void> _loadMoreInputs({required bool vouchers}) async {
    if (_loading || _sending || (vouchers ? !_hasMoreVouchers : !_hasMoreLots)) return;
    final next = (vouchers ? _voucherPage : _lotPage) + 1;
    setState(() { _loading = true; _error = null; });
    try {
      final page = await _loadInputPage(next, vouchers: vouchers);
      if (!mounted) return;
      final existing = vouchers ? _vouchers : _openLots;
      final seen = existing.map((row) => _text(row, 'id')).toSet();
      final updated = [...existing, ...page.items.where((row) => seen.add(_text(row, 'id')))];
      setState(() {
        if (vouchers) {
          _vouchers = updated;
          _voucherPage = next;
          _hasMoreVouchers = page.hasMore;
        } else {
          _openLots = updated;
          _lotPage = next;
          _hasMoreLots = page.hasMore;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Không tải được trang tiếp theo: $error');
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

  num _pendingWeightGrams(List<Map<String, dynamic>> items) =>
      items.fold<num>(0, (sum, item) => sum + _number(item, 'weightGram'));

  bool _matchesVoucherWeight(List<Map<String, dynamic>> items, Map voucher) {
    final weightKg = num.tryParse(_text(voucher, 'totalWeightKg'));
    return weightKg == null ||
        _pendingWeightGrams(items).round() == (weightKg * 1000).round();
  }

  final _locations = <bool, String>{};

  bool? _crabType(Map<String, dynamic> item) =>
      switch (_text(item, 'isSoftshell').toLowerCase()) {
        'true' => true,
        'false' => false,
        _ => null,
      };

  String _typeLabel(bool softshell) => softshell ? 'Cua lột' : 'Cua thịt';

  String _locationKey(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  bool _validLocations(List<Map<String, dynamic>> items) {
    final types = items.map(_crabType).toSet();
    if (types.isEmpty || types.contains(null)) return false;
    final positions = <String>{};
    for (final type in types) {
      final location = _locations[type]?.trim() ?? '';
      if (location.isEmpty || location.length > 200 ||
          !positions.add(_locationKey(location))) return false;
    }
    return true;
  }

  bool get _canSend {
    final pendingItems = _pendingVoucherItems;
    final voucher = _selectedVoucher;
    return !_loading &&
        !_sending &&
        _validLocations(pendingItems) &&
        _transaction == null &&
        _lotId != null &&
        _itemsLoaded &&
        voucher != null &&
        pendingItems.isNotEmpty &&
        pendingItems.length == _number(voucher, 'totalQuantity') &&
        _matchesVoucherWeight(pendingItems, voucher);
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
          if (_pendingVoucherItems.any((item) => _crabType(item) == true))
            'softshellStorageLocation': _locations[true]!.trim(),
          if (_pendingVoucherItems.any((item) => _crabType(item) == false))
            'hardshellStorageLocation': _locations[false]!.trim(),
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
    if (_transaction == null && _voucherId != null && _lotId != null) {
      _loadLotItems();
    }
  }

  Future<void> _copyLotCode(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Đã sao chép mã lô.')));
    } catch (_) {
      if (mounted) setState(() => _error = 'Không thể sao chép mã lô.');
    }
  }

  Widget _statusCard(Map<String, dynamic> transaction) {
    final theme = Theme.of(context);
    final status = _text(transaction, 'status').toLowerCase();
    final title = switch (status) {
      'pendingapproval' => 'Chờ quản lý duyệt',
      'approved' => 'Đã duyệt',
      'completed' => 'Đã nhập kho',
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
            const SizedBox(height: 8),
            SelectableText(_text(transaction, 'transactionCode')),
            Text('${_text(transaction, 'requestedQuantity')} cua · $grams g'),
            if (_text(transaction, 'softshellStorageLocation').isNotEmpty)
              Text('Cua lột: ${_text(transaction, 'softshellStorageLocation')}'),
            if (_text(transaction, 'hardshellStorageLocation').isNotEmpty)
              Text('Cua thịt: ${_text(transaction, 'hardshellStorageLocation')}'),
            if (_text(transaction, 'softshellStorageLocation').isEmpty &&
                _text(transaction, 'hardshellStorageLocation').isEmpty &&
                _text(transaction, 'storageLocation').isNotEmpty)
              Text('Vị trí lưu kho: ${_text(transaction, 'storageLocation')}'),
            if (createdAt != null)
              Text('Gửi lúc ${harvestTimeLabel(createdAt)}'),
            if (id.isNotEmpty)
              TextButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(
                        title: const Text('Chi tiết phiếu nhập kho'),
                      ),
                      body: InboundTransactionDetail(
                        id: id,
                        areaId: widget.areaId,
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Xem phiếu nhập kho'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingItems = _pendingVoucherItems;
    final transaction = _transaction;
    final theme = Theme.of(context);
    final lotCode = _openLots
        .where((lot) => _text(lot, 'id') == _lotId)
        .map((lot) => _text(lot, 'lotCode'))
        .firstOrNull;
    final expectedQuantity = _number(_selectedVoucher ?? {}, 'totalQuantity');
    final grams = _pendingWeightGrams(pendingItems);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _voucherId,
              decoration: const InputDecoration(labelText: 'Phiếu thu hoạch'),
              items: [
                for (final voucher in _vouchers)
                  DropdownMenuItem(
                    value: _text(voucher, 'id'),
                    child: Text(
                      '${_text(voucher, 'voucherCode')} · '
                      '${_text(voucher, 'totalQuantity')} cua',
                    ),
                  ),
              ],
              onChanged: _loading || _sending
                  ? null
                  : (value) {
                      setState(() {
                        _locations.clear();
                        _voucherId = value;
                        _error = null;
                        _lotItems = [];
                        _itemsLoaded = false;
                      });
                      _loadSelectedLot();
                    },
            ),
            if (_hasMoreVouchers)
              OutlinedButton(
                onPressed: _loading || _sending ? null : () => _loadMoreInputs(vouchers: true),
                child: const Text('Tải thêm phiếu thu hoạch'),
              ),
            if (_loaded && !_loading && !_hasMoreVouchers && _vouchers.isEmpty)
              const Text('Khu này chưa có phiếu thu hoạch đã hoàn tất.'),
            if (transaction != null)
              _statusCard(transaction)
            else ...[
              const SizedBox(height: 12),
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
                        _text(lot, 'lotCode'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _loading || _sending
                    ? null
                    : (value) {
                        setState(() {
                          _locations.clear();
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
                  onPressed: _loading || _sending
                      ? null
                      : () => _loadMoreInputs(vouchers: false),
                  child: const Text('Tải thêm lô đang mở'),
                ),
              if (_loaded && !_loading && !_hasMoreLots && _openLots.isEmpty)
                const Text('Khu này chưa có lô đang mở nhận cua.'),
              if (lotCode != null)
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        lotCode,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sao chép mã lô',
                      onPressed: () => _copyLotCode(lotCode),
                      icon: const Icon(Icons.copy_outlined),
                    ),
                  ],
                ),
              if (_loading) const LinearProgressIndicator(),
              if (_itemsLoaded && _voucherId != null && _lotId != null) ...[
                if (pendingItems.isEmpty)
                  const Text(
                    'Lô này chưa có cua chờ nhập cho phiếu đã chọn.',
                  )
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
                          subtitle: Text([
                            '${_number(item, 'weightGram')} g',
                            if (_crabType(item) case final bool type) _typeLabel(type),
                          ].join(' · ')),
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
                    !_matchesVoucherWeight(pendingItems, _selectedVoucher ?? {}))
                  const HarvestFeedback(
                    title: 'Trọng lượng chưa khớp',
                    message: 'Tổng trọng lượng cua chờ nhập khác với phiếu thu hoạch. Hãy kiểm tra lại lô.',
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
                for (final type in [true, false])
                  if (pendingItems.any((item) => _crabType(item) == type)) ...[
                    Text(
                      '${_typeLabel(type)} · '
                      '${pendingItems.where((item) => _crabType(item) == type).length} con',
                      style: theme.textTheme.titleSmall,
                    ),
                    TextFormField(
                      key: ValueKey((widget.areaId, _voucherId, _lotId, type)),
                      initialValue: _locations[type],
                      enabled: !_sending,
                      maxLength: 200,
                      decoration: InputDecoration(
                        labelText: 'Vị trí lưu ${_typeLabel(type).toLowerCase()}',
                        hintText: 'Ví dụ: Tủ A, ngăn 1',
                      ),
                      onChanged: (value) => setState(() => _locations[type] = value),
                    ),
                  ],
                if (pendingItems.any((item) => _crabType(item) == null))
                  const HarvestFeedback(title: 'Chưa xác định loại cua',
                    message: 'Hãy kiểm tra lại phiếu thu hoạch trước khi nhập kho.'),
                if (_locationKey(_locations[true] ?? '').isNotEmpty &&
                    _locationKey(_locations[true] ?? '') == _locationKey(_locations[false] ?? ''))
                  const HarvestFeedback(title: 'Cần vị trí riêng',
                    message: 'Cua lột và cua thịt phải để tại hai vị trí khác nhau.'),
                const SizedBox(height: 8),
                if (_canSend)
                  const Text(
                    'Chỉ gửi yêu cầu sau khi đã đưa cua vào kho đông lạnh.',
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    foregroundColor: theme.colorScheme.onPrimary,
                  ),
                  onPressed: _canSend ? _confirmInbound : null,
                  child: Text(_sending ? 'Đang gửi…' : 'Gửi yêu cầu nhập kho'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
