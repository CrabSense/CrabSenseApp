import 'outbound_snapshot.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../services/harvest_sales_service.dart';
import '../../utils/harvest_time.dart';
import 'frozen_lot_tools.dart';

class FrozenManagerTab extends StatefulWidget {
  const FrozenManagerTab({super.key, required this.service, this.initialTargetId});
  final String? initialTargetId;
  final HarvestSalesService service;
  @override
  State<FrozenManagerTab> createState() => _FrozenManagerTabState();
}

class _FrozenManagerTabState extends State<FrozenManagerTab> {
  late Future<List<List<Map<String, dynamic>>>> _data;
  bool _busy = false;
  // Mở danh sách phiếu chờ duyệt trước để Manager thấy ngay việc cần xử lý.
  bool _showLots = false;
  bool _pendingOnly = true;
  String? _focusedId;

  bool _isPending(Map<String, dynamic> row) =>
      _value(row, 'status').trim().toLowerCase() == 'pendingapproval';

  final Map<String, Future<List<Map<String, dynamic>>>> _frozenItemFutures = {};
  final Map<String, Future<Uint8List>> _barcodeImageFutures = {};

  Future<List<List<Map<String, dynamic>>>> _fetch() => Future.wait([
        widget.service.loadFrozenLots(),
        _focusedId == null
            ? widget.service.loadFrozenTransactions()
            : widget.service.loadFrozenTransaction(_focusedId!).then((row) => [row]),
        widget.service.loadFrozenOpeningBalances(),
      ]);
  @override
  void initState() {
    super.initState();
    _focusedId = widget.initialTargetId;
    _pendingOnly = _focusedId == null;
    _data = _fetch();
  }

  void _reload() => setState(() {
        _frozenItemFutures.clear();
        _barcodeImageFutures.clear();
        _data = _fetch();
      });
  Future<void> _createLot() async {
    if (_busy) return;
    final service = widget.service;
    final area = service.areaId;
    final generation = service.scopeGeneration;
    setState(() => _busy = true);
    try {
      // Đọc lại danh sách lô để kiểm tra lô mở trước khi hiện form.
      final lots = await service.loadFrozenLots();
      if (!mounted || area != service.areaId ||
          generation != service.scopeGeneration) return;
      final openLot = lots.where((lot) =>
          (lot['isOpenForInbound'] ?? lot['IsOpenForInbound']) == true).firstOrNull;
      await createFrozenLotDialog(
        context, service, openLot: openLot, onChanged: _reload,
      );
    } catch (e) {
      if (mounted && generation == service.scopeGeneration) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _value(Map<String, dynamic> row, String key) =>
      (row[key] ?? row[key[0].toUpperCase() + key.substring(1)] ?? '—')
          .toString();

  String _frozenItemStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'pendinginbound' => 'Chờ nhập kho',
        'available' => 'Trong kho',
        'reserved' => 'Đã giữ cho phiếu xuất',
        'dispatched' => 'Đã giao',
        'unverified' => 'Chưa xác minh',
        _ => status.isEmpty ? 'Không rõ trạng thái' : status,
      };

  Widget _barcodeImage(String barcodeValue, {String? downloadName}) {
    final cacheKey = '${widget.service.areaId}:$barcodeValue';
    final imageFuture = _barcodeImageFutures.putIfAbsent(
      cacheKey,
      () => widget.service.loadFrozenBarcodePng(barcodeValue),
    );
    return FutureBuilder<Uint8List>(
      future: imageFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Tooltip(
            message: 'Không tải được ảnh barcode',
            child: SizedBox(
              width: 150,
              height: 56,
              child: Center(child: Icon(Icons.broken_image_outlined)),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const SizedBox(
            width: 150,
            height: 56,
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final bytes = snapshot.data!;
        final image = SizedBox(
          width: 150,
          height: 56,
          child: Image.memory(bytes, fit: BoxFit.contain),
        );
        if (downloadName == null) return image;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            image,
            IconButton(
              tooltip: 'Tải ảnh barcode cua',
              icon: const Icon(Icons.download_outlined),
              onPressed: () => saveFrozenBarcodeImage(
                context,
                bytes,
                barcodeName: downloadName,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _barcodeItemTile(Map<String, dynamic> item, {bool allowDownload = false}) {
    final barcode = _value(item, 'barcodeValue').trim();
    final crabCode = _value(item, 'crabCode').trim();
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(_value(item, 'crabCode')),
      subtitle: Text(
        'Barcode: $barcode · ${_value(item, 'weightGram')} g · '
        'Hạng ${_value(item, 'grade')} · '
        '${_frozenItemStatusLabel(_value(item, 'stockState'))}',
      ),
      trailing: barcode == '—' || barcode.isEmpty
          ? null
          : _barcodeImage(
              barcode,
              downloadName: allowDownload
                  ? (crabCode.isEmpty || crabCode == '—' ? barcode : crabCode)
                  : null,
            ),
    );
  }

  Widget _inboundCrabDetails(
    Map<String, dynamic> transaction,
    List<Map<String, dynamic>> lots,
  ) {
    final lotId = _value(transaction, 'frozenLotId');
    final voucherId = _value(transaction, 'harvestVoucherId');
    Map<String, dynamic>? lot;
    for (final candidate in lots) {
      if (_value(candidate, 'id') == lotId) {
        lot = candidate;
        break;
      }
    }
    if (lot == null) {
      return const Text('Không tìm thấy lô của phiếu nhập.');
    }
    final lotVoucherId = _value(lot, 'harvestVoucherId');
    if (voucherId != '—' && lotVoucherId != '—' && voucherId != lotVoucherId) {
      return const Text('Voucher của phiếu nhập không khớp với lô.');
    }
    if (voucherId == '—' || voucherId.trim().isEmpty) {
      return const Text('Phiếu nhập chưa liên kết voucher thu hoạch.');
    }

    final cacheKey = '${widget.service.areaId}:$lotId:$voucherId';
    final itemsFuture = _frozenItemFutures.putIfAbsent(
      cacheKey,
      () => widget.service.loadInboundVoucherItems(lot!, voucherId),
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
          return Row(
            children: [
              const Expanded(
                child: Text('Không tải được barcode của phiếu nhập.'),
              ),
              TextButton(onPressed: _reload, child: const Text('Thử lại')),
            ],
          );
        }
        final items = (snapshot.data ?? const [])
            .where(
              (item) => const {
                'pendinginbound',
                'available',
                'dispatched',
              }.contains(
                _value(item, 'stockState').toLowerCase(),
              ),
            )
            .toList();
        if (items.isEmpty) {
          return const Text('Phiếu nhập chưa có barcode cua.');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Text(
              'Barcode cua thuộc voucher (${items.length})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            for (final item in items) _barcodeItemTile(item, allowDownload: true),
          ],
        );
      },
    );
  }

  Widget _outboundCrabDetails(
    Map<String, dynamic> transaction,
    List<Map<String, dynamic>> lots,
  ) {
    final codes = outboundSnapshot(_value(transaction, 'notes'));
    if (_value(transaction, 'status').toLowerCase() == 'rejected') {
      return SelectableText(codes.isEmpty
          ? 'Phiếu bị từ chối, không có dữ liệu barcode tại thời điểm lập phiếu.'
          : 'Barcode khi lập phiếu (đã từ chối):\n${codes.join("\n")}');
    }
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
    final itemsFuture = _frozenItemFutures.putIfAbsent(
      cacheKey,
      () => widget.service.loadFrozenItems(lot),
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
                (item) =>
                    _value(item, 'stockState').toLowerCase() == 'available',
              )
              .toList(),
          _ => <Map<String, dynamic>>[],
        };

        if (items.isEmpty) {
          return const Text('Không có barcode cua phù hợp với phiếu xuất.');
        }

        final weightKg = items.fold<num>(
              0,
              (sum, item) =>
                  sum +
                  (HarvestSalesService.frozenNumber(item, 'weightGram') ?? 0),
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
            for (final item in items) _barcodeItemTile(item),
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
    return _inboundCrabDetails(transaction, lots);
  }

  Future<void> _cancelOutbound(Map<String, dynamic> row) async {
    if (_busy) return;
    final service = widget.service;
    final generation = service.scopeGeneration;
    var reason = '';
    var confirmed = false;
    final cancellationReason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Hủy phiếu xuất'),
          scrollable: true,
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Phiếu ${_value(row, 'transactionCode')}'),
                TextField(
                  onChanged: (value) =>
                      setDialogState(() => reason = value.trim()),
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Lý do hủy'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Tôi xác nhận hàng chưa rời kho'),
                  value: confirmed,
                  onChanged: (value) =>
                      setDialogState(() => confirmed = value == true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: confirmed && reason.isNotEmpty
                  ? () => Navigator.pop(dialogContext, reason)
                  : null,
              child: const Text('Xác nhận hủy'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        cancellationReason == null ||
        _busy ||
        widget.service != service ||
        generation != service.scopeGeneration) {
      return;
    }

    setState(() => _busy = true);
    try {
      await service.cancelFrozenOutbound(row, reason: cancellationReason);
      if (!mounted ||
          widget.service != service ||
          generation != service.scopeGeneration) {
        return;
      }
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã hủy phiếu xuất.')),
      );
    } catch (error) {
      if (mounted &&
          widget.service == service &&
          generation == service.scopeGeneration) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                  onPressed: _busy ? null : _createLot,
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
                      final expiredLotIds = {
                        for (final lot in lots)
                          if (_value(lot, 'status').toLowerCase() == 'expired')
                            _value(lot, 'id'),
                      };
                      final pending = transactions.where(_isPending).toList();
                      // Đưa đúng phiếu lên đầu, kể cả khi phiếu đã xử lý.
                      final selectedId = _focusedId;
                      final shownTransactions = selectedId == null
                          ? (_pendingOnly ? pending : transactions)
                          : transactions.where((row) => _value(row, 'id') == selectedId).toList();
                      return ListView(children: [
                        if (selectedId != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () {
                                _focusedId = null;
                                _reload();
                              },
                              child: const Text('Xem tất cả phiếu'),
                            ),
                          ),
                        Wrap(spacing: 8, children: [
                          ChoiceChip(
                            label: Text('Phiếu nhập/xuất (${transactions.length})'),
                            selected: !_showLots,
                            onSelected: (_) => setState(() => _showLots = false),
                          ),
                          ChoiceChip(
                            label: Text('Lô cấp đông (${lots.length})'),
                            selected: _showLots,
                            onSelected: (_) => setState(() => _showLots = true),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        if (_showLots) ...[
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
                            transactions: transactions.where((row) =>
                                _value(row, 'frozenLotId') == _value(lot, 'id')).toList(),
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
                                'Không xác định mã lô',
                            onChanged: _reload,
                          ),
                        ] else ...[
                          Wrap(spacing: 8, children: [
                            ChoiceChip(
                              label: Text('Chờ duyệt (${pending.length})'),
                              selected: _pendingOnly,
                              onSelected: (_) => setState(() => _pendingOnly = true),
                            ),
                            ChoiceChip(
                              label: const Text('Tất cả phiếu'),
                              selected: !_pendingOnly,
                              onSelected: (_) => setState(() => _pendingOnly = false),
                            ),
                          ]),
                          if (shownTransactions.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(_pendingOnly ? 'Không có phiếu chờ duyệt.' : 'Chưa có phiếu nhập/xuất.'),
                            ),
                        for (final row in shownTransactions)
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          '${frozenTransactionTypeLabel(_value(row, 'type'))} · ${_value(row, 'transactionCode')} · ${frozenTransactionStatusLabel(row)}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold)),
                                      Text(
                                        'Lô: ${lotCodes[_value(row, 'frozenLotId')] ?? 'Không xác định mã lô'}',
                                      ),
                                      Text(
                                          'Yêu cầu: ${_value(row, 'requestedQuantity')} cua · ${_value(row, 'requestedWeightKg')} kg'),
                                      if (parseHarvestInstant(_value(row, 'createdAt')) != null)
                                        Text('Gửi: ${formatHarvestInstant(_value(row, 'createdAt'), relative: true)}'),
                                      ExpansionTile(
                                        key: ValueKey(_value(row, "id")),
                                        initiallyExpanded: _value(row, "id") == selectedId,
                                        tilePadding: EdgeInsets.zero,
                                        title: const Text('Chi tiết phiếu'),
                                        children: [_transactionCrabDetails(row, lots)],
                                      ),
                                      if (_value(row, 'rejectionReason') != '—')
                                        Text(
                                            'Lý do từ chối: ${_value(row, 'rejectionReason')}'),
                                      if ((_isPending(row) ||
                                              _value(row, 'status').toLowerCase() == 'approved') &&
                                          expiredLotIds.contains(_value(row, 'frozenLotId')))
                                        const Text('Lô đã quá hạn.'),
                                      if (_value(row, 'status').toLowerCase() ==
                                          'pendingapproval')
                                        Wrap(spacing: 8, children: [
                                          FilledButton(
                                              onPressed: _busy ||
                                                      expiredLotIds.contains(_value(row, 'frozenLotId'))
                                                  ? null
                                                  : () => _decide(row, true),
                                              child: const Text('Duyệt')),
                                          OutlinedButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _decide(row, false),
                                              child: const Text('Từ chối')),
                                        ]),
                                      if (_value(row, 'type').toLowerCase() ==
                                              'outbound' &&
                                          _value(row, 'status').toLowerCase() ==
                                              'approved')
                                        OutlinedButton(
                                          onPressed: _busy
                                              ? null
                                              : () => _cancelOutbound(row),
                                          child: const Text('Hủy phiếu xuất'),
                                        ),
                                    ],
                                  ))),
                        ],
                      ]);
                    })),
          ],
        ));
  }
}
