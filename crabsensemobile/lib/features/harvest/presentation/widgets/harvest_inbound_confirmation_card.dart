import 'package:flutter/material.dart';
import '../utils/harvest_time.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

class HarvestInboundConfirmationCard extends StatefulWidget {
  const HarvestInboundConfirmationCard({
    super.key,
    required this.areaId,
  });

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
  Map<String, dynamic>? _createdTransaction;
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
    if (body is! Map || body['success'] == false) {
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
      _createdTransaction = null;
    });

    try {
      final pages = await Future.wait([
        _loadInputPage(1, vouchers: true),
        _loadInputPage(1, vouchers: false),
      ]);
      if (!mounted) return;
      setState(() {
        _vouchers = pages[0].items;
        _openLots = pages[1].items;
        _voucherPage = 1;
        _lotPage = 1;
        _hasMoreVouchers = pages[0].hasMore;
        _hasMoreLots = pages[1].hasMore;
        _voucherId = null;
        _lotId = _openLots.length == 1 && !_hasMoreLots ? _text(_openLots.first, 'id') : null;
        _lotItems = [];
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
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
      _createdTransaction = null;
    });

    try {
      final response = await _api.get<dynamic>(
        '/frozen-lots/$lotId/crab-items',
      );
      if (!mounted || lotId != _lotId) return;
      setState(() => _lotItems = _rows(_data(response.data)));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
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

  num get _pendingWeightKg =>
      _pendingVoucherItems.fold<num>(
        0,
        (sum, item) => sum + _number(item, 'weightGram'),
      ) /
      1000;

  Future<void> _confirmInbound() async {
    if (_voucherId == null ||
        _lotId == null ||
        _pendingVoucherItems.isEmpty ||
        _sending) {
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });

    try {
      final response = await _api.post<dynamic>(
        '/frozen-storage-transactions/confirm-harvest-voucher',
        data: {
          'harvestVoucherId': _voucherId,
          'frozenLotId': _lotId,
          'notes': 'Staff xác nhận đã đưa cua vào kho cấp đông.',
        },
      );

      if (!mounted) return;
      setState(() {
        _createdTransaction =
            Map<String, dynamic>.from(_data(response.data) as Map);
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingItems = _pendingVoucherItems;
    final transaction = _createdTransaction;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Xác nhận cua đã vào kho cấp đông',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _voucherId,
              decoration: const InputDecoration(
                labelText: 'Phiếu thu hoạch đã hoàn tất',
              ),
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
                        _voucherId = value;
                        _createdTransaction = null;
                      });
                    },
            ),
            if (_hasMoreVouchers)
              OutlinedButton(
                onPressed: _loading || _sending ? null : () => _loadMoreInputs(vouchers: true),
                child: const Text('Tải thêm phiếu thu hoạch'),
              ),
            if (!_loading && !_hasMoreVouchers && _vouchers.isEmpty)
              const Text('Khu này chưa có phiếu thu hoạch đã hoàn tất.'),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _lotId,
              decoration: const InputDecoration(labelText: 'Lô đang mở'),
              items: [
                for (final lot in _openLots)
                  DropdownMenuItem(
                    value: _text(lot, 'id'),
                    child: Text(_text(lot, 'lotCode')),
                  ),
              ],
              onChanged: _loading || _sending
                  ? null
                  : (value) {
                      setState(() {
                        _lotId = value;
                        _lotItems = [];
                        _createdTransaction = null;
                      });
                      _loadLotItems();
                    },
            ),
            // Đặt lý do chưa thể xác nhận ngay cạnh ô chọn lô.
            if (_hasMoreLots)
              OutlinedButton(
                onPressed: _loading || _sending ? null : () => _loadMoreInputs(vouchers: false),
                child: const Text('Tải thêm lô đang mở'),
              ),
            if (!_loading && !_hasMoreLots && _openLots.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Khu này chưa có lô đang mở nhận cua.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed:
                  _loading || _sending || _lotId == null ? null : _loadLotItems,
              icon: const Icon(Icons.refresh),
              label: const Text('Kiểm tra barcode trong lô'),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_voucherId != null && _lotId != null)
              Text(
                'Barcode PendingInbound của Voucher: ${pendingItems.length} cua · '
                '${_pendingWeightKg.toStringAsFixed(3)} kg',
              ),
            const Text(
              'Số liệu trên chỉ để đối chiếu. Backend tự kiểm tra lại trước khi tạo phiếu.',
            ),
            if (transaction != null) ...[
              const SizedBox(height: 8),
              Text(
                'Đã gửi Manager duyệt: '
                '${_text(transaction, 'transactionCode')} · '
                '${_text(transaction, 'requestedQuantity')} cua · '
                '${_text(transaction, 'requestedWeightKg')} kg · '
                '${_text(transaction, 'status').toLowerCase() == 'pendingapproval' ? 'Chờ quản lý duyệt' : _text(transaction, 'status')}'
                '${parseHarvestInstant(_text(transaction, "createdAt")) == null ? "" : "\nGửi: ${harvestTimeLabel(_text(transaction, "createdAt"), relative: true)}"}',
              ),
            ],
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _loading ||
                      _sending ||
                      _voucherId == null ||
                      _lotId == null ||
                      pendingItems.isEmpty ||
                      transaction != null
                  ? null
                  : _confirmInbound,
              child: Text(
                _sending
                    ? 'Đang gửi...'
                    : 'Xác nhận đã đưa cua vào kho',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
