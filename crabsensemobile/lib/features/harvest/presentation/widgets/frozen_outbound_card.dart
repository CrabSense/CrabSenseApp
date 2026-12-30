import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../utils/frozen_lot_name.dart';
import '../utils/harvest_time.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import 'harvest_feedback.dart';

class FrozenOutboundCard extends StatefulWidget {
  const FrozenOutboundCard({super.key, required this.areaId, this.initialTargetId,
    this.showLegacyCreation = true});

  final String areaId;
  final String? initialTargetId;
  final bool showLegacyCreation;

  @override
  State<FrozenOutboundCard> createState() => _FrozenOutboundCardState();
}

class _FrozenOutboundCardState extends State<FrozenOutboundCard> {
  final _api = sl<ApiClient>();

  List<Map<String, dynamic>> _lots = [];
  List<Map<String, dynamic>> _transactions = [];
  static const _pageSize = 20;
  int _lotPage = 0;
  int _transactionPage = 0;
  bool _hasMoreLots = false;
  bool _hasMoreTransactions = false;
  bool _loading = false;
  bool _busy = false;
  String? _error;
  String? _executionId;
  String? _executionError;
  bool _executionUncertain = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refresh();
    });
  }

  String _text(Map row, String key) {
    final pascal = '${key[0].toUpperCase()}${key.substring(1)}';
    return (row[key] ?? row[pascal] ?? '').toString();
  }

  num _number(Map row, String key) {
    final pascal = '${key[0].toUpperCase()}${key.substring(1)}';
    final value = row[key] ?? row[pascal];
    return value is num ? value : num.tryParse('$value') ?? 0;
  }

  dynamic _data(Object? body) {
    if (body is! Map) {
      throw StateError('Phản hồi API không hợp lệ.');
    }

    final success = body['success'] ?? body['Success'];
    if (success == false) {
      throw StateError(
        (body['message'] ?? body['Message'] ?? 'API trả về lỗi.').toString(),
      );
    }

    return body['data'] ?? body['Data'] ?? body;
  }

  List<Map<String, dynamic>> _rows(Object? value) {
    if (value is! List) {
      throw StateError('API không trả về danh sách hợp lệ.');
    }

    return value.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  String _statusLabel(String status) => switch (status.trim().toLowerCase()) {
    'available' => 'Sẵn sàng xuất',
    'reserved' => 'Đã giữ cho phiếu xuất',
    'shipped' => 'Đã xuất hết',
    'expired' => 'Hết hạn',
    'pendingapproval' => 'Chờ quản lý duyệt',
    'approved' => 'Đã duyệt · Chờ giao',
    'completed' => 'Đã giao',
    'rejected' => 'Bị từ chối',
    'cancelled' => 'Đã hủy',
    _ => status.isEmpty ? 'Không rõ' : status,
  };

  Future<void> _refresh() async {
    if (!mounted || _loading) return;
    final area = widget.areaId;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final pages = await Future.wait([
        _fetchLots(1),
        _fetchTransactions(1),
      ]);
      if (!mounted || area != widget.areaId) return;
      setState(() {
        _lots = pages[0];
        _transactions = pages[1];
        _lotPage = 1;
        _transactionPage = 1;
        _hasMoreLots = pages[0].length == _pageSize;
        _hasMoreTransactions = widget.initialTargetId == null && pages[1].length == _pageSize;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = harvestErrorMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<List<Map<String, dynamic>>> _fetchLots(int page) async {
    final area = widget.areaId;
    final response = await _api.get<dynamic>('/frozen-lots', queryParameters: {
      'farmingAreaId': area, 'page': page, 'pageSize': _pageSize,
    });
    return _rows(_data(response.data))
        .where((row) => _text(row, 'farmingAreaId') == area).toList();
  }

  Future<List<Map<String, dynamic>>> _fetchTransactions(int page) async {
    final area = widget.areaId;
    final id = widget.initialTargetId;
    final response = id == null
        ? await _api.get<dynamic>('/frozen-storage-transactions', queryParameters: {
            'farmingAreaId': area, 'type': 'Outbound', 'page': page, 'pageSize': _pageSize,
          })
        : await _api.get<dynamic>('/frozen-storage-transactions/$id');
    final data = _data(response.data);
    return _rows(id == null ? data : [data])
        .where((row) => _text(row, 'farmingAreaId') == area).toList();
  }

  Future<void> _loadMore({required bool lots}) async {
    if (!mounted || _loading || _busy || (lots ? !_hasMoreLots : !_hasMoreTransactions)) return;
    final area = widget.areaId;
    final page = (lots ? _lotPage : _transactionPage) + 1;
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await (lots ? _fetchLots(page) : _fetchTransactions(page));
      if (!mounted || area != widget.areaId) return;
      final existing = lots ? _lots : _transactions;
      final seen = existing.map((row) => _text(row, 'id')).toSet();
      final appended = [...existing, ...rows.where((row) => seen.add(_text(row, 'id')))];
      setState(() {
        if (lots) {
          _lots = appended;
          _lotPage = page;
          _hasMoreLots = rows.length == _pageSize;
        } else {
          _transactions = appended;
          _transactionPage = page;
          _hasMoreTransactions = rows.length == _pageSize;
        }
      });
    } on Object catch (error) {
      if (mounted && area == widget.areaId) setState(() => _error = harvestErrorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<Map<String, dynamic>> _loadLatestLot(String lotId) async {
    final response = await _api.get<dynamic>('/frozen-lots/$lotId');
    final lot = _data(response.data);
    if (lot is Map && _text(lot, 'farmingAreaId') == widget.areaId) {
      return Map<String, dynamic>.from(lot);
    }
    throw StateError('Không tìm thấy lô trong khu nuôi hiện tại.');
  }

  Future<Map<String, dynamic>> _loadLatestTransaction(String transactionId) async {
    final response = await _api.get<dynamic>('/frozen-storage-transactions/$transactionId');
    final transaction = _data(response.data);
    if (transaction is Map && _text(transaction, 'farmingAreaId') == widget.areaId) {
      return Map<String, dynamic>.from(transaction);
    }
    throw StateError('Không tìm thấy phiếu xuất trong khu nuôi hiện tại.');
  }

  bool _hasOpenOutboundTransaction(
    String lotId, [
    Iterable<Map<String, dynamic>>? transactions,
  ]) => (transactions ?? _transactions).any((row) {
    final type = _text(row, 'type').toLowerCase();
    final status = _text(row, 'status').toLowerCase();

    return _text(row, 'frozenLotId') == lotId &&
        type == 'outbound' &&
        const {'pendingapproval', 'approved'}.contains(status);
  });

  Future<void> _runAction(
    Future<void> Function() action, {
    required String successMessage,
    String? executionId,
  }) async {
    if (_busy) {
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      if (executionId != null) {
        _executionId = executionId;
        _executionError = null;
      }
    });

    try {
      await action();
      if (!mounted) {
        return;
      }

      // Tải lại từ BE; không tự đoán trạng thái mới của phiếu hoặc lô.
      await _refresh();

      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
    } on Object catch (error) {
      if (mounted &&
          error is DioException &&
          error.response?.statusCode == 409) {
        // Xung đột có thể do lô vừa hết hạn hoặc phiếu đã được xử lý.
        await _refresh();
      }
      if (mounted) {
        setState(() {
          if (executionId == null) {
            _error = harvestErrorMessage(error);
          } else if (!_executionUncertain) {
            _executionError = harvestErrorMessage(error);
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<List<Map<String, dynamic>>> _loadLotItems(String lotId) async {
    final response = await _api.get<dynamic>('/frozen-lots/$lotId/crab-items');
    return _rows(_data(response.data));
  }

  Widget _lotCrabPreview(Future<List<Map<String, dynamic>>> items) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: items,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        if (snapshot.hasError) {
          return const Text('Chưa tải được danh sách cua. Hệ thống sẽ kiểm tra lại khi xác nhận.');
        }
        final available = (snapshot.data ?? []).where(
          (item) => _text(item, 'stockState').toLowerCase() == 'available',
        ).toList();
        if (available.isEmpty) return const Text('Chưa có chi tiết từng cua.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cua trong lô (${available.length})'),
            for (final item in available)
              Text('${_text(item, 'crabCode')} · ${_number(item, 'weightGram')} g'),
          ],
        );
      },
    );
  }

  Future<void> _createOutbound(Map<String, dynamic> displayedLot) async {
    final lotId = _text(displayedLot, 'id');
    if (lotId.isEmpty || _busy) {
      return;
    }

    final items = _loadLotItems(lotId);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Lập phiếu xuất toàn bộ lô?'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
          '${frozenLotDisplayName(displayedLot)}: '
          '${_text(displayedLot, 'quantity')} cua · '
          '${_text(displayedLot, 'weightKg')} kg.\n\n'
          'Phiếu gồm toàn bộ tồn hiện tại. Lô sẽ ngừng nhận cua '
          'trong thời gian chờ duyệt.',
          ),
          const SizedBox(height: 8),
          _lotCrabPreview(items),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Lập phiếu'),
          ),
        ],
      ),
    );

    if (!mounted || accepted != true || _busy) {
      return;
    }

    await _runAction(() async {
      final lot = await _loadLatestLot(lotId);
      final quantity = _number(lot, 'quantity').toInt();
      final weightKg = _number(lot, 'weightKg');

      final lotStatus = _text(lot, 'status').toLowerCase();
      if (lotStatus == 'expired') {
        await _refresh();
        throw StateError('Lô cấp đông đã quá hạn.');
      }
      if (lotStatus != 'available' || quantity <= 0 || weightKg <= 0) {
        throw StateError('Lô không còn ở trạng thái sẵn sàng xuất.');
      }

      final transactionResponse = await _api.get<dynamic>(
        '/frozen-storage-transactions',
        queryParameters: {
          'farmingAreaId': widget.areaId, 'frozenLotId': lotId,
          'type': 'Outbound', 'openOnly': true, 'page': 1, 'pageSize': 1,
        },
      );
      final latestTransactions = _rows(
        _data(transactionResponse.data),
      ).where((row) => _text(row, 'farmingAreaId') == widget.areaId).toList();

      if (_hasOpenOutboundTransaction(lotId, latestTransactions)) {
        throw StateError('Lô đã có phiếu xuất đang chờ xử lý.');
      }

      await _api.post<dynamic>(
        '/frozen-storage-transactions',
        data: {
          'frozenLotId': lotId,
          'type': 'Outbound',
          'requestedQuantity': quantity,
          'requestedWeightKg': weightKg,
          'notes': 'Staff lập phiếu xuất toàn bộ lô.',
        },
      );
    }, successMessage: 'Đã lập phiếu xuất, chờ Manager duyệt.');
  }

  num _round3(num value) => (value * 1000).round() / 1000;

  bool _hasHarvestVoucher(Map<String, dynamic> lot) {
    final voucherId = _text(lot, 'harvestVoucherId').trim();
    return voucherId.isNotEmpty && voucherId != '—';
  }

  Future<void> _checkExecution() async {
    await _refresh();
    if (!mounted || _error != null) return;
    if (_executionUncertain &&
        !_transactions.any((row) => _text(row, 'id') == _executionId)) {
      setState(() => _error = 'Chưa tìm thấy phiếu để kiểm tra trạng thái.');
      return;
    }
    setState(() {
      _executionUncertain = false;
      _executionError = null;
      _executionId = null;
    });
  }

  Future<void> _executeOutbound(
    Map<String, dynamic> displayedTransaction,
  ) async {
    final transactionId = _text(displayedTransaction, 'id');
    final lotId = _text(displayedTransaction, 'frozenLotId');
    if (transactionId.isEmpty ||
        lotId.isEmpty ||
        _busy ||
        _executionUncertain) {
      return;
    }

    final items = _loadLotItems(lotId);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xác nhận giao toàn bộ lô?'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
          'Phiếu đã duyệt: ${_text(displayedTransaction, 'approvedQuantity').isEmpty ? _text(displayedTransaction, 'requestedQuantity') : _text(displayedTransaction, 'approvedQuantity')} cua · '
          '${_text(displayedTransaction, 'approvedWeightKg').isEmpty ? _text(displayedTransaction, 'requestedWeightKg') : _text(displayedTransaction, 'approvedWeightKg')} kg\n\n'
              'Chỉ xác nhận khi toàn bộ lô đã rời kho.',
          ),
          const SizedBox(height: 8),
          _lotCrabPreview(items),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xác nhận giao'),
          ),
        ],
      ),
    );

    if (!mounted || accepted != true || _busy) {
      return;
    }

    await _runAction(
      () async {
        final transaction = await _loadLatestTransaction(transactionId);
        final lot = await _loadLatestLot(lotId);

        if (_text(transaction, 'type').toLowerCase() != 'outbound' ||
            _text(transaction, 'status').toLowerCase() != 'approved') {
          throw StateError('Chỉ thực hiện được phiếu xuất đã được duyệt.');
        }

        final lotStatus = _text(lot, 'status').toLowerCase();
        if (lotStatus == 'expired') {
          await _refresh();
          throw StateError(
            'Lô cấp đông đã quá hạn. Liên hệ Manager để hủy phiếu.',
          );
        }
        if (lotStatus != 'reserved') {
          throw StateError(
            'Lô chưa ở trạng thái Reserved. Hãy tải lại sau khi Manager duyệt.',
          );
        }

        final quantity = _number(lot, 'quantity').toInt();
        final weightKg = _number(lot, 'weightKg');

        final approvedQuantity = _number(transaction, 'approvedQuantity') > 0
            ? _number(transaction, 'approvedQuantity').toInt()
            : _number(transaction, 'requestedQuantity').toInt();
        final approvedWeight = _number(transaction, 'approvedWeightKg') > 0
            ? _number(transaction, 'approvedWeightKg')
            : _number(transaction, 'requestedWeightKg');

        if (quantity != approvedQuantity ||
            _round3(weightKg) != _round3(approvedWeight)) {
          throw StateError(
            'Tồn lô không khớp số lượng/trọng lượng đã duyệt. '
            'Liên hệ Manager để kiểm tra trước khi xuất.',
          );
        }

        final items = await _loadLotItems(lotId);
        final availableItems = items
            .where(
              (item) => _text(item, 'stockState').toLowerCase() == 'available',
            )
            .toList();

        final payload = <String, dynamic>{
          'actualQuantity': quantity,
          'actualWeightKg': weightKg,
          'notes': 'Staff xác nhận giao toàn bộ lô.',
        };

        if (items.isNotEmpty) {
          // Lô theo dõi từng con: gửi toàn bộ ID cua còn tồn, không cho chọn lẻ.
          final itemsWeightKg = _round3(
            availableItems.fold<num>(
                  0,
                  (sum, item) => sum + _number(item, 'weightGram'),
                ) /
                1000,
          );

          if (availableItems.length != quantity ||
              itemsWeightKg != _round3(weightKg)) {
            throw StateError(
              'Danh sách cua sẵn sàng xuất không khớp tồn lô. '
              'Cần kiểm tra danh sách cua trước khi giao.',
            );
          }

          final itemIds = availableItems
              .map((item) => _text(item, 'id'))
              .where((id) => id.isNotEmpty)
              .toList();

          if (itemIds.length != quantity) {
            throw StateError('Danh sách cua có ID không hợp lệ.');
          }

          payload['frozenCrabItemIds'] = itemIds;
        } else if (_hasHarvestVoucher(lot)) {
          // Lô có phiếu thu hoạch phải đối chiếu danh sách cua.
          throw StateError(
            'Lô có phiếu thu hoạch nhưng chưa tải được danh sách cua.',
          );
        }

        try {
          final result = await _api.post<dynamic>(
            '/frozen-storage-transactions/$transactionId/execute',
            data: payload,
          );
          _data(result.data);
        } on DioException catch (error) {
          if (mounted && (error.response?.statusCode ?? 500) >= 500) {
            setState(() => _executionUncertain = true);
          }
          rethrow;
        }
      },
      executionId: transactionId,
      successMessage: 'Đã xác nhận giao toàn bộ lô.',
    );
  }

  bool _lotHasOpenOutbound(Map<String, dynamic> lot) =>
      lot['hasOpenOutbound'] == true ||
      _hasOpenOutboundTransaction(_text(lot, 'id'));

  bool _canCreateOutbound(Map<String, dynamic> lot) =>
      _text(lot, 'status').toLowerCase() == 'available' &&
      _number(lot, 'quantity') > 0 &&
      !_lotHasOpenOutbound(lot);

  Widget _lotCard(Map<String, dynamic> lot) {
    final status = _text(lot, 'status');
    final canCreate = _canCreateOutbound(lot);

    return Card(
      child: ListTile(
        title: Text('${frozenLotDisplayName(lot)} · ${_statusLabel(status)}'),
        subtitle: Text(
          'Tồn: ${_text(lot, 'quantity')} cua · '
          '${_text(lot, 'weightKg')} kg',
        ),
        trailing: canCreate
            ? FilledButton(
                style: FilledButton.styleFrom(foregroundColor: Colors.white),
                onPressed: _busy ? null : () => _createOutbound(lot),
                child: const Text('Lập phiếu xuất'),
              )
            : null,
      ),
    );
  }

  Widget _transactionCard(Map<String, dynamic> transaction) {
    final status = _text(transaction, 'status').toLowerCase();
    final type = _text(transaction, 'type').toLowerCase();
    final lotId = _text(transaction, 'frozenLotId');
    final expiredWhileApproved =
        status == 'approved' &&
        _lots.any(
          (lot) =>
              _text(lot, 'id') == lotId &&
              _text(lot, 'status').toLowerCase() == 'expired',
        );
    final canExecute =
        type == 'outbound' && status == 'approved' && !expiredWhileApproved;
    final showExecutionFeedback =
        _executionId == _text(transaction, 'id') &&
        (_executionUncertain || _executionError != null);
    final lot = _lots.where((row) => _text(row, 'id') == lotId).firstOrNull;
    final approvedQuantity =
        transaction['approvedQuantity'] ??
        transaction['ApprovedQuantity'] ??
        _number(transaction, 'requestedQuantity');
    final approvedWeight =
        transaction['approvedWeightKg'] ??
        transaction['ApprovedWeightKg'] ??
        _number(transaction, 'requestedWeightKg');
    final delivered = status == 'completed';
    final shipped = lot != null && _text(lot, 'status').toLowerCase() == 'shipped';
    final stockMismatch =
        canExecute &&
        lot != null &&
        (_number(lot, 'quantity') != num.tryParse('$approvedQuantity') ||
            _round3(_number(lot, 'weightKg')) !=
                num.tryParse('$approvedWeight'));
    final expiryNote = expiredWhileApproved
        ? '\nLô đã quá hạn. Liên hệ Manager để hủy phiếu.'
        : '';
    final (timeField, timeAction) = switch (status) {
      'approved' => ('approvedAt', 'Duyệt'),
      'completed' => ('performedAt', 'Giao'),
      _ => ('createdAt', 'Gửi'),
    };
    final time = harvestTimeLabel(
      _text(transaction, timeField),
      relative: true,
    );

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(
              '${_text(transaction, 'transactionCode')} · '
              '${_statusLabel(_text(transaction, 'status'))}',
            ),
            subtitle: Text(
              '${delivered ? 'Đã giao' : status == 'approved' ? 'Đã duyệt' : 'Yêu cầu'}: ${delivered ? transaction['actualQuantity'] ?? approvedQuantity : approvedQuantity} cua · ${delivered ? transaction['actualWeightKg'] ?? approvedWeight : approvedWeight} kg'
              '${status == 'approved' && lot != null ? "\nTồn hiện tại: ${_text(lot, 'quantity')} cua · ${_text(lot, 'weightKg')} kg" : ""}'
              '${delivered && lot != null ? "\n${frozenLotDisplayName(lot)}\n${shipped ? 'Đã xuất hết · Tồn còn' : 'Tồn hiện tại'}: ${_text(lot, 'quantity')} cua · ${_text(lot, 'weightKg')} kg" : ""}'
              '${time.isEmpty ? "" : "\n$timeAction: $time"}$expiryNote',
            ),
          ),
          if (showExecutionFeedback || stockMismatch || canExecute)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showExecutionFeedback || stockMismatch)
                    HarvestFeedback(
                      warning: showExecutionFeedback && _executionUncertain,
                      title: showExecutionFeedback && _executionUncertain
                          ? 'Chưa xác định trạng thái phiếu'
                          : 'Không thể xuất lô',
                      message: showExecutionFeedback && _executionUncertain
                          ? 'Hãy kiểm tra trạng thái phiếu trước khi gửi lại.'
                          : (_executionId == _text(transaction, 'id')
                                    ? _executionError
                                    : null) ??
                                'Tồn hiện tại không khớp phiếu đã duyệt. Liên hệ Manager để kiểm tra.',
                    ),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      if (showExecutionFeedback || stockMismatch)
                        TextButton(
                          onPressed: _busy || _loading ? null : _checkExecution,
                          child: Text(
                            _executionUncertain
                                ? 'Kiểm tra trạng thái'
                                : 'Tải lại thông tin',
                          ),
                        ),
                      if (canExecute)
                        FilledButton(
                          style: FilledButton.styleFrom(foregroundColor: Colors.white),
                          onPressed:
                              _busy ||
                                  _loading ||
                                  stockMismatch ||
                                  showExecutionFeedback ||
                                  _executionUncertain
                              ? null
                              : () => _executeOutbound(transaction),
                          child: const Text('Xác nhận giao'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outboundTransactions = _transactions
        .where((row) => _text(row, 'type').toLowerCase() == 'outbound')
        .toList();
    // Phiếu mở từ thông báo luôn hiện trực tiếp, kể cả đã xuất hoặc bị từ chối.
    if (widget.initialTargetId != null) {
      if (_loading) return const LinearProgressIndicator();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null)
            HarvestFeedback(title: 'Không tải được phiếu xuất', message: _error!),
          if (_error != null)
            TextButton(onPressed: _busy ? null : _checkExecution,
                child: const Text('Kiểm tra lại')),
          if (outboundTransactions.isNotEmpty)
            _transactionCard(outboundTransactions.single)
          else if (_error == null)
            const Text('Không tìm thấy phiếu xuất.'),
        ],
      );
    }
    // Gom phiếu còn chờ duyệt hoặc chờ giao vào phần cần theo dõi.
    final actionable = outboundTransactions.where((row) =>
        const {'pendingapproval', 'approved'}.contains(_text(row, 'status').toLowerCase())).toList();
    final closed = outboundTransactions.where((row) => !actionable.contains(row));
    final readyLots = _lots.where(_canCreateOutbound).toList();
    final headingColor = Theme.of(context).colorScheme.primary;
    final headingStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
      color: headingColor,
      fontWeight: FontWeight.w800,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Xuất kho đông lạnh',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: _busy || _loading ? null : _refresh,
                  tooltip: 'Tải lại',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) ...[
              const SizedBox(height: 8),
              HarvestFeedback(title: 'Không thể xử lý xuất kho', message: _error!),
            ],
            const SizedBox(height: 12),
            if (widget.showLegacyCreation) ...[
            Row(
              children: [
                Icon(Icons.inventory_2_outlined, size: 20, color: headingColor),
                const SizedBox(width: 8),
                Expanded(child: Text('Lô sẵn sàng xuất', style: headingStyle)),
              ],
            ),
            const SizedBox(height: 4),
            if (!_loading && !_hasMoreLots && readyLots.isEmpty) const Text('Không có lô sẵn sàng xuất.'),
            if (readyLots.isNotEmpty) const Text('Mỗi phiếu xuất gồm toàn bộ tồn của một lô.'),
            for (final lot in readyLots) _lotCard(lot),
            if (_hasMoreLots)
              OutlinedButton(
                onPressed: _loading || _busy ? null : () => _loadMore(lots: true),
                child: const Text('Tải thêm lô đông'),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.pending_actions_outlined, size: 20, color: headingColor),
                const SizedBox(width: 8),
                Expanded(child: Text('Phiếu đang xử lý', style: headingStyle)),
              ],
            ),
            const SizedBox(height: 4),
            if (!_loading && !_hasMoreTransactions && actionable.isEmpty)
              const Text('Không có phiếu xuất đang chờ xử lý.'),
            for (final transaction in actionable) _transactionCard(transaction),
            if (closed.isNotEmpty)
              ExpansionTile(
                initiallyExpanded: true,
                tilePadding: EdgeInsets.zero,
                leading: Icon(Icons.history, size: 20, color: headingColor),
                title: Text(
                  'Lịch sử xuất kho (${closed.length})',
                  style: headingStyle,
                ),
                children: [for (final transaction in closed) _transactionCard(transaction)],
              ),
            if (_hasMoreTransactions)
              OutlinedButton(
                onPressed: _loading || _busy ? null : () => _loadMore(lots: false),
                child: const Text('Tải thêm phiếu xuất'),
              ),
          ],
        ),
      ),
    );
  }
}
