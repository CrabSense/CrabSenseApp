import 'package:flutter/material.dart';
import '../../services/harvest_sales_service.dart';
import 'frozen_lot_tools.dart';

class FrozenManagerTab extends StatefulWidget {
  const FrozenManagerTab({super.key, required this.service});
  final HarvestSalesService service;
  @override
  State<FrozenManagerTab> createState() => _FrozenManagerTabState();
}

class _FrozenManagerTabState extends State<FrozenManagerTab> {
  late Future<List<List<Map<String, dynamic>>>> _data;
  bool _busy = false;
  final Map<String, Future<List<Map<String, dynamic>>>> _outboundItemFutures =
      {};

  Future<List<List<Map<String, dynamic>>>> _fetch() => Future.wait([
        widget.service.loadFrozenLots(),
        widget.service.loadFrozenTransactions(),
        widget.service.loadFrozenOpeningBalances(),
      ]);
  @override
  void initState() {
    super.initState();
    _data = _fetch();
  }

  void _reload() => setState(() {
        _outboundItemFutures.clear();
        _data = _fetch();
      });
  String _value(Map<String, dynamic> row, String key) =>
      (row[key] ?? row[key[0].toUpperCase() + key.substring(1)] ?? '—')
          .toString();

  Widget _crabDetails(Map<String, dynamic> transaction) {
    final voucherId = _value(transaction, 'harvestVoucherId');
    if (voucherId.isEmpty || voucherId == '—') {
      return const SizedBox.shrink();
    }

    for (final voucher in widget.service.allHarvestSlips) {
      if (voucher.id != voucherId) continue;
      if (voucher.lines.isEmpty) {
        return const Text('Voucher chưa có thông tin từng cua.');
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          const Text(
            'Chi tiết cua',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          for (final line in voucher.lines)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cruelty_free_outlined),
              title: Text(
                  line.crabCode.isEmpty ? 'Chưa có mã cua' : line.crabCode),
              subtitle: Text(
                'Hộp ${line.boxCode.isEmpty ? '—' : line.boxCode} · '
                '${line.weightG} g · Hạng ${line.grade.isEmpty ? '—' : line.grade}'
                '${line.condition.isEmpty ? '' : ' · ${line.condition}'}'
                '${line.isSoftshell ? ' · Cua lột' : ''}',
              ),
            ),
        ],
      );
    }

    return const Text('Không tìm thấy chi tiết Voucher của phiếu nhập.');
  }

  Widget _outboundCrabDetails(
    Map<String, dynamic> transaction,
    List<Map<String, dynamic>> lots,
  ) {
    final lotId = _value(transaction, 'frozenLotId');
    final transactionId = _value(transaction, 'id');
    Map<String, dynamic>? matchingLot;
    for (final candidate in lots) {
      if (_value(candidate, 'id') == lotId) {
        matchingLot = candidate;
        break;
      }
    }

    final lot = matchingLot;
    if (lot == null) {
      return const Text('Không tìm thấy lô của phiếu xuất.');
    }

    final cacheKey = '${widget.service.areaId}:$lotId';
    final itemsFuture = _outboundItemFutures.putIfAbsent(
      cacheKey,
      () => widget.service.loadFrozenItems(lot!),
    );

    return FutureBuilder<List<Map<String, dynamic>>>(
      future: itemsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          );
        }
        if (snapshot.hasError) {
          return Text('Không tải được barcode của lô: ${snapshot.error}');
        }

        final allItems = snapshot.data ?? const [];
        final status = _value(transaction, 'status').toLowerCase();
        final items = switch (status) {
          'completed' => allItems
              .where(
                (item) =>
                    _value(item, 'outboundTransactionId') == transactionId,
              )
              .toList(),
          'pendingapproval' || 'approved' => allItems
              .where(
                (item) => _value(item, 'stockState').toLowerCase() == 'available',
              )
              .toList(),
          _ => <Map<String, dynamic>>[],
        };

        if (status == 'rejected') {
          return const Text(
            'Phiếu đã bị từ chối; hệ thống không lưu danh sách barcode '
            'tại thời điểm lập phiếu.',
          );
        }
        if (items.isEmpty) {
          return const Text('Không có barcode cua phù hợp với phiếu xuất.');
        }

        final weightKg = items.fold<num>(
              0,
              (sum, item) =>
                  sum + (HarvestSalesService.frozenNumber(item, 'weightGram') ?? 0),
            ) /
            1000;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Text(
              'Chi tiết cua trong phiếu (${items.length}) · '
              '${weightKg.toStringAsFixed(3)} kg',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            for (final item in items)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cruelty_free_outlined),
                title: Text(
                  '${_value(item, 'crabCode')} · ${_value(item, 'barcodeValue')}',
                ),
                subtitle: Text(
                  '${_value(item, 'weightGram')} g · '
                  'Hạng ${_value(item, 'grade')} · '
                  '${_value(item, 'stockState')}',
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _transactionCrabDetails(
    Map<String, dynamic> transaction,
    List<Map<String, dynamic>> lots,
  ) {
    if (_value(transaction, 'type').toLowerCase() == 'outbound') {
      return _outboundCrabDetails(transaction, lots);
    }
    return _crabDetails(transaction);
  }

  Future<void> _decide(Map<String, dynamic> row, bool approve) async {
    if (_busy) return;
    final area = widget.service.areaId;
    var reason = '';
    final isVoucherInbound = _value(row, 'type').toLowerCase() == 'inbound' &&
        _value(row, 'harvestVoucherId').isNotEmpty &&
        _value(row, 'harvestVoucherId') != '—';
    final isOutbound = _value(row, 'type').toLowerCase() == 'outbound';
    final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(approve
                  ? 'Duyệt phiếu nhập/xuất kho?'
                  : 'Từ chối phiếu nhập/xuất kho'),
              content: approve
                  ? Text(isVoucherInbound
                      ? '${_value(row, 'transactionCode')} — khi duyệt, barcode sẽ được xác nhận và tồn kho lô cập nhật ngay.'
                      : isOutbound
                          ? '${_value(row, 'transactionCode')} — sau khi duyệt, lô chuyển sang Reserved và không nhận thêm cua. Staff xác nhận giao trên Mobile.'
                          : '${_value(row, 'transactionCode')} — chỉ phê duyệt; Staff cần thực hiện phiếu trên Mobile.')
                  : TextField(
                      onChanged: (v) => reason = v,
                      maxLines: 3,
                      decoration:
                          const InputDecoration(labelText: 'Lý do bắt buộc')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () {
                      if (approve || reason.trim().isNotEmpty)
                        Navigator.pop(ctx, true);
                    },
                    child: Text(approve ? 'Duyệt' : 'Từ chối')),
              ],
            ));
    if (!mounted || accepted != true || area != widget.service.areaId || _busy)
      return;
    setState(() => _busy = true);
    try {
      await widget.service.decideFrozen(row, approve: approve, reason: reason);
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(approve
              ? isVoucherInbound
                  ? 'Đã duyệt và cập nhật tồn kho từ Voucher thu hoạch.'
                  : isOutbound
                      ? 'Đã duyệt phiếu xuất. Lô được giữ ở trạng thái Reserved.'
                      : 'Đã duyệt. Chờ Staff thực hiện trên Mobile.'
              : 'Đã từ chối phiếu.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.service.canManageFrozen)
      return const Center(child: Text('Chưa được phân công khu nuôi.'));
    return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                  child: Text('Kho đông lạnh — ${widget.service.areaName}',
                      style: Theme.of(context).textTheme.titleLarge)),
              FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => editFrozenLotDialog(context, widget.service,
                              onChanged: () {
                            if (mounted) _reload();
                          }),
                  icon: const Icon(Icons.add),
                  label: const Text('Tạo lô')),
              const SizedBox(width: 8),
              IconButton(
                  onPressed: _busy ? null : _reload,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Tải lại'),
            ]),
            const Text(
                'Manager duyệt phiếu nhập/xuất. Phiếu nhập gắn Voucher thu hoạch sẽ cập nhật tồn kho ngay khi duyệt.'),
            const SizedBox(height: 12),
            Expanded(
                child: FutureBuilder<List<List<Map<String, dynamic>>>>(
                    future: _data,
                    builder: (context, snap) {
                      if (snap.connectionState != ConnectionState.done)
                        return const Center(child: CircularProgressIndicator());
                      if (snap.hasError)
                        return Center(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              Text('Không tải được kho: ${snap.error}'),
                              TextButton(
                                  onPressed: _reload,
                                  child: const Text('Thử lại')),
                            ]));
                      final lots = snap.data?[0] ?? [];
                      final transactions = snap.data?[1] ?? [];
                      final balances = snap.data?[2] ?? [];
                      final lotCodes = {
                        for (final lot in lots)
                          _value(lot, 'id'): _value(lot, 'lotCode')
                      };
                      return ListView(children: [
                        Text('Lô cấp đông (${lots.length})',
                            style: Theme.of(context).textTheme.titleMedium),
                        if (lots.isEmpty)
                          const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('Chưa có lô cấp đông.')),
                        for (final lot in lots)
                          FrozenLotCard(
                            key: ValueKey(_value(lot, 'id')),
                            service: widget.service,
                            lot: lot,
                            hasTransactions: transactions.any((r) =>
                                _value(r, 'frozenLotId') == _value(lot, 'id')),
                            onChanged: _reload,
                          ),
                        const SizedBox(height: 20),
                        Text('Số dư đầu kỳ (${balances.length})',
                            style: Theme.of(context).textTheme.titleMedium),
                        if (balances.isEmpty)
                          const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text(
                                  'Chưa có số dư đầu kỳ cần rà soát trong khu.')),
                        for (final row in balances)
                          FrozenOpeningBalanceCard(
                            key: ValueKey(_value(row, 'id')),
                            service: widget.service,
                            row: row,
                            lotCode: lotCodes[_value(row, 'frozenLotId')] ??
                                _value(row, 'frozenLotId'),
                            onChanged: _reload,
                          ),
                        const SizedBox(height: 20),
                        Text('Phiếu nhập/xuất (${transactions.length})',
                            style: Theme.of(context).textTheme.titleMedium),
                        if (transactions.isEmpty)
                          const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('Chưa có phiếu nhập/xuất.')),
                        for (final row in transactions)
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          '${_value(row, 'transactionCode')} · ${_value(row, 'status')}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold)),
                                      Text(
                                          'Yêu cầu: ${_value(row, 'requestedQuantity')} cua · ${_value(row, 'requestedWeightKg')} kg'),
                                      _transactionCrabDetails(row, lots),
                                      if (_value(row, 'rejectionReason') != '—')
                                        Text(
                                            'Lý do từ chối: ${_value(row, 'rejectionReason')}'),
                                      if (_value(row, 'status').toLowerCase() ==
                                          'pendingapproval')
                                        Wrap(spacing: 8, children: [
                                          FilledButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _decide(row, true),
                                              child: const Text('Duyệt')),
                                          OutlinedButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _decide(row, false),
                                              child: const Text('Từ chối')),
                                        ]),
                                    ],
                                  ))),
                      ]);
                    })),
          ],
        ));
  }
}
