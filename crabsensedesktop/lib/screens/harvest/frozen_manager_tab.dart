
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../utils/frozen_lot_name.dart';
import '../../services/cloud_api_client.dart';
import '../../services/harvest_sales_service.dart';
import '../../utils/harvest_time.dart';
import 'frozen_lot_tools.dart';
import 'frozen_dispatch_tracking.dart';
import 'frozen_stock_summary.dart';
import 'manager_harvest_feedback.dart';

class FrozenManagerTab extends StatefulWidget {
  const FrozenManagerTab({super.key, required this.service, this.initialTargetId, this.dispatchTargetId,
    this.refreshRevision = 0});
  final int refreshRevision;
  final String? initialTargetId;
  final String? dispatchTargetId;
  final HarvestSalesService service;
  @override
  State<FrozenManagerTab> createState() => _FrozenManagerTabState();
}

class _FrozenManagerTabState extends State<FrozenManagerTab> {
  late Future<List<List<Map<String, dynamic>>>> _data;
  bool _busy = false;
  // Mở danh sách phiếu chờ duyệt trước để Manager thấy ngay việc cần xử lý.
  late Future<int?> _pendingDispatches;
  bool _showLots = false;
  bool _showDispatches = false;
  bool _stockOnly = false;
  bool _expiredStockOnly = false;
  bool _pendingOnly = true;
  String? _transactionType;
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
  Future<int?> _loadPendingDispatches() async {
    try {
      return (await widget.service.loadDispatches()).where((row) =>
          const {'approved', 'assigned'}.contains(_value(row, 'status').toLowerCase())).length;
    } catch (_) {
      return null;
    }
  }

  void _refreshDispatchCount() => setState(() {
    _pendingDispatches = _loadPendingDispatches();
  });

  @override
  void initState() {
    super.initState();
    _focusedId = widget.initialTargetId;
    _pendingOnly = _focusedId == null;
    _data = _fetch();
    _pendingDispatches = _loadPendingDispatches();
    _showDispatches = widget.dispatchTargetId != null;
  }

  @override
  void didUpdateWidget(covariant FrozenManagerTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshRevision != widget.refreshRevision) _reload();
    if (widget.dispatchTargetId != null &&
        widget.dispatchTargetId != oldWidget.dispatchTargetId) {
      _showDispatches = true;
    }
  }

  void _reload() => setState(() {
        _frozenItemFutures.clear();
        _barcodeImageFutures.clear();
        _data = _fetch();
        _pendingDispatches = _loadPendingDispatches();
      });

  void _showTransactions({required bool pendingOnly}) {
    final wasFocused = _focusedId != null;
    setState(() {
      _focusedId = null;
      _pendingOnly = pendingOnly;
    });
    if (wasFocused) _reload();
  }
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

  String _value(Map<String, dynamic> row, String key) {
    final value = (row[key] ?? row[key[0].toUpperCase() + key.substring(1)])
        ?.toString().trim() ?? '';
    return value == '—' ? '' : value;
  }

  String _frozenItemStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'pendinginbound' => 'Chờ nhập kho',
        'available' => 'Trong kho',
        'reserved' => 'Đã giữ cho phiếu xuất',
        'dispatched' => 'Đã giao',
        'unverified' => 'Chưa xác minh',
        _ => status.isEmpty ? 'Không rõ trạng thái' : status,
      };

  Widget _crabItemTile(Map<String, dynamic> item) {
    final crabCode = _value(item, 'crabCode');
    final barcode = _value(item, 'barcodeValue');
    return ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(crabCode),
        subtitle: Text([
          if (barcode.isNotEmpty) 'Barcode: $barcode',
          if (_value(item, 'weightGram').isNotEmpty) "${_value(item, 'weightGram')} g",
          if (_value(item, 'grade').isNotEmpty) "Hạng ${_value(item, 'grade')}",
          _frozenItemStatusLabel(_value(item, 'stockState')),
        ].where((part) => part.isNotEmpty).join(' · ')),
        trailing: barcode.isEmpty ? null : _barcodePreview(barcode, crabCode),
      );
  }

  Widget _barcodePreview(String barcode, String crabCode) {
    final service = widget.service;
    final key = '${service.scopeGeneration}:${service.areaId}:$barcode';
    final label = crabCode.isEmpty ? barcode : crabCode;
    final image = _barcodeImageFutures.putIfAbsent(key, () => service.loadFrozenBarcodePng(barcode));
    return FutureBuilder<Uint8List>(
      future: image,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          if (bytes != null)
            SizedBox(
              width: 150,
              height: 48,
              child: InkWell(
                onTap: () => showFrozenCrabBarcode(context, service, barcodeValue: barcode, crabCode: label),
                child: Image.memory(bytes, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
              ),
            )
          else if (snapshot.hasError)
            IconButton(
              tooltip: 'Thử xem lại barcode',
              icon: const Icon(Icons.broken_image_outlined),
              onPressed: () => showFrozenCrabBarcode(context, service, barcodeValue: barcode, crabCode: label),
            )
          else
            const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          if (bytes != null)
            IconButton(
              tooltip: 'Lưu ảnh barcode cua',
              icon: const Icon(Icons.download_outlined),
              onPressed: () => saveFrozenBarcodeImage(context, bytes, barcodeName: label),
            ),
        ]);
      },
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
    if (voucherId.isNotEmpty && lotVoucherId.isNotEmpty && voucherId != lotVoucherId) {
      return const Text('Voucher của phiếu nhập không khớp với lô.');
    }
    if (voucherId.isEmpty) {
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
                child: Text('Không tải được danh sách cua của phiếu nhập.'),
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
          return const Text('Phiếu nhập chưa có chi tiết từng cua.');
        }
        final voucherCode = _value(items.first, 'harvestVoucherCode');
        final voucherLabel = voucherCode.isEmpty ? '' : ' $voucherCode';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Text(
              'Cua thuộc phiếu thu hoạch$voucherLabel (${items.length} con)',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            for (final item in items) _crabItemTile(item),
          ],
        );
      },
    );
  }

  Widget _outboundCrabDetails(
    Map<String, dynamic> transaction,
    List<Map<String, dynamic>> lots,
  ) {
    final status = _value(transaction, 'status').toLowerCase();
    if (status == 'rejected') {
      return const Text('Phiếu bị từ chối, chưa xuất cua khỏi lô.');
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
          return Text('Không tải được danh sách cua của lô: ${snapshot.error}');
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
          return const Text('Phiếu xuất chưa có chi tiết từng cua.');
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
            for (final item in items) _crabItemTile(item),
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

  Future<void> _cancelOutbound(Map<String, dynamic> row) =>
      _showMovementDecision(row, cancel: true);

  Future<void> _decide(
    Map<String, dynamic> row,
    bool approve, {
    Map<String, dynamic>? lot,
  }) => _showMovementDecision(row, approve: approve, lot: lot);

  Future<void> _showMovementDecision(
    Map<String, dynamic> row, {
    bool approve = false,
    bool cancel = false,
    Map<String, dynamic>? lot,
  }) async {
    if (_busy) return;
    final service = widget.service;
    final generation = service.scopeGeneration;
    bool sameScope() =>
        mounted &&
        widget.service == service &&
        generation == service.scopeGeneration;

    final id = _value(row, 'id');
    final outbound = _value(row, 'type').toLowerCase() == 'outbound';
    final voucher = _value(row, 'harvestVoucherId');
    final voucherInbound = !outbound && voucher.isNotEmpty;
    final action = cancel
        ? 'Hủy phiếu xuất'
        : approve
        ? 'Duyệt phiếu'
        : 'Từ chối phiếu';
    final expectedStatus = cancel ? 'approved' : 'pendingapproval';
    final successMessage = cancel
        ? 'Đã hủy phiếu xuất.'
        : !approve
        ? 'Đã từ chối phiếu.'
        : voucherInbound
        ? 'Đã duyệt và cập nhật tồn kho từ Voucher thu hoạch.'
        : outbound
        ? 'Đã duyệt phiếu xuất. Staff có thể xác nhận giao trên Mobile.'
        : 'Đã duyệt. Chờ Staff thực hiện trên Mobile.';

    var current = row;
    var reason = '';
    var confirmed = false;
    var working = false;
    var checkRequired = false;
    var outcomeUncertain = false;
    String? reasonError;
    String? submitError;

    setState(() => _busy = true);
    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> checkStatus() async {
              setDialogState(() => working = true);
              try {
                final latest = await service.loadFrozenTransaction(id);
                final lots = approve && outbound
                    ? await service.loadFrozenLots()
                    : const <Map<String, dynamic>>[];
                if (!ctx.mounted || !sameScope()) return;
                setDialogState(() {
                  current = latest;
                  if (approve && outbound) {
                    lot = lots
                        .where(
                          (item) =>
                              _value(item, 'id') ==
                              _value(latest, 'frozenLotId'),
                        )
                        .firstOrNull;
                  }
                  checkRequired = false;
                  outcomeUncertain = false;
                  submitError =
                      _value(current, 'status').toLowerCase() == expectedStatus
                      ? null
                      : 'Trạng thái phiếu đã thay đổi. Đóng hộp thoại để xem dữ liệu mới.';
                });
                _reload();
              } catch (error) {
                if (ctx.mounted && sameScope()) {
                  setDialogState(
                    () => submitError = managerHarvestError(error),
                  );
                }
              } finally {
                if (ctx.mounted) setDialogState(() => working = false);
              }
            }

            Future<void> submit() async {
              if (working || checkRequired || !sameScope()) return;
              if (!approve && reason.trim().isEmpty) {
                setDialogState(() {
                  reasonError = cancel
                      ? 'Nhập lý do hủy phiếu.'
                      : 'Nhập lý do từ chối.';
                });
                return;
              }
              setDialogState(() {
                working = true;
                submitError = null;
              });
              try {
                if (cancel) {
                  await service.cancelFrozenOutbound(current, reason: reason);
                } else {
                  await service.decideFrozen(
                    current,
                    approve: approve,
                    reason: reason,
                  );
                }
                if (ctx.mounted && sameScope())
                  Navigator.pop(dialogContext, true);
              } catch (error) {
                if (ctx.mounted && sameScope()) {
                  setDialogState(() {
                    outcomeUncertain = error is! CloudApiException ||
                        (error.statusCode ?? 400) >= 500;
                    submitError = outcomeUncertain
                        ? 'Chưa rõ máy chủ đã ghi nhận thao tác. Hãy tải lại phiếu trước khi gửi lại.'
                        : managerHarvestError(error);
                    checkRequired = true;
                  });
                }
              } finally {
                if (ctx.mounted) setDialogState(() => working = false);
              }
            }

            final eligible =
                _value(current, 'status').toLowerCase() == expectedStatus;
            final currentLot = lot;
            final stockMismatch =
                approve &&
                outbound &&
                currentLot != null &&
                (num.tryParse(_value(currentLot, 'quantity')) !=
                        num.tryParse(_value(current, 'requestedQuantity')) ||
                    num.tryParse(_value(currentLot, 'weightKg')) !=
                        num.tryParse(_value(current, 'requestedWeightKg')));
            final feedback =
                submitError ??
                (stockMismatch
                    ? 'Tồn hiện tại không khớp phiếu. Hãy kiểm tra trước khi duyệt.'
                    : null);
            return PopScope(
              canPop: !working,
              child: AlertDialog(
                title: Text(action),
                scrollable: true,
                content: SizedBox(
                  width: 400,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Phiếu ${_value(current, 'transactionCode')}'),
                      Text(
                        'Yêu cầu: ${_value(current, 'requestedQuantity')} cua · '
                        '${_value(current, 'requestedWeightKg')} kg',
                      ),
                      if (currentLot != null)
                        Text(
                          'Tồn hiện tại: ${_value(currentLot, 'quantity')} cua · '
                          '${_value(currentLot, 'weightKg')} kg',
                        ),
                      if (approve && outbound)
                        const Text(
                          'Sau khi duyệt, lô được giữ để Staff xuất toàn bộ trên Mobile.',
                        ),
                      if (_value(current, 'softshellStorageLocation').isNotEmpty)
                        Text('Vị trí cua lột: ${_value(current, 'softshellStorageLocation')}'),
                      if (_value(current, 'hardshellStorageLocation').isNotEmpty)
                        Text('Vị trí cua thịt: ${_value(current, 'hardshellStorageLocation')}'),
                      if (_value(current, 'softshellStorageLocation').isEmpty &&
                          _value(current, 'hardshellStorageLocation').isEmpty &&
                          _value(current, 'storageLocation').isNotEmpty)
                        Text('Vị trí: ' + _value(current, 'storageLocation')),
                      if (!approve)
                        TextField(
                          enabled: !working,
                          maxLines: 3,
                          maxLength: 500,
                          onChanged: (value) => setDialogState(() {
                            reason = value;
                            reasonError = null;
                          }),
                          decoration: InputDecoration(
                            labelText: cancel ? 'Lý do hủy' : 'Lý do từ chối',
                            errorText:
                                cancel && confirmed && reason.trim().isEmpty
                                ? 'Nhập lý do hủy phiếu.'
                                : reasonError,
                          ),
                        ),
                      if (cancel) ...[
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('Tôi xác nhận hàng chưa rời kho'),
                          value: confirmed,
                          onChanged: working
                              ? null
                              : (value) {
                                  setDialogState(() {
                                    confirmed = value == true;
                                  });
                                },
                        ),
                      ],
                      if (feedback != null) ...[
                        const SizedBox(height: 12),
                        ManagerHarvestFeedback(
                          title: outcomeUncertain
                              ? 'Chưa xác định trạng thái phiếu'
                              : 'Chưa thể xử lý phiếu',
                          message: feedback,
                          warning: outcomeUncertain,
                        ),
                      ],
                      if (working) const LinearProgressIndicator(),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: working
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('Đóng'),
                  ),
                  if (checkRequired || stockMismatch)
                    TextButton(
                      onPressed: working ? null : checkStatus,
                      child: const Text('Tải lại phiếu'),
                    ),
                  FilledButton(
                    onPressed:
                        working ||
                            checkRequired ||
                            stockMismatch ||
                            !eligible ||
                            (cancel && (!confirmed || reason.trim().isEmpty))
                        ? null
                        : submit,
                    child: Text(
                      cancel
                          ? 'Xác nhận hủy'
                          : approve
                          ? 'Duyệt'
                          : 'Từ chối',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
      if (saved == true && sameScope()) {
        _reload();
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(successMessage)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showCabinets() async {
    var overview = widget.service.loadCabinets();
    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Tủ đông trong khu'),
          content: SizedBox(
            width: 520,
            child: FutureBuilder<Map<String, dynamic>>(
              future: overview,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: () => setDialogState(
                        () => overview = widget.service.loadCabinets()),
                    child: const Text('Không tải được tủ đông. Thử lại'),
                  );
                }
                final data = snapshot.data!;
                final cabinets = (data['cabinets'] as List).whereType<Map>();
                final stock = (data['stock'] as List).whereType<Map>();
                if (cabinets.isEmpty) {
                  return const Text('Khu này chưa có tủ đông.');
                }
                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final cabinet in cabinets)
                        ExpansionTile(
                          title: Text('${cabinet['name']}'),
                          subtitle: Text(cabinet['active'] == true
                              ? 'Đang sử dụng'
                              : 'Đã ngừng sử dụng'),
                          children: [
                            if ((cabinet['bins'] as List).isEmpty)
                              const ListTile(title: Text('Tủ này chưa có ngăn.')),
                            for (final bin in (cabinet['bins'] as List).whereType<Map>())
                              ListTile(
                                title: Text([
                                  bin['name'],
                                  if (bin['occupied'] == 0)
                                    'Trống'
                                  else ...[
                                    if (bin['isSoftshell'] != null)
                                      bin['isSoftshell'] == true ? 'Cua lột' : 'Cua thịt',
                                    if ((bin['grade'] ?? '').toString().isNotEmpty)
                                      'Size ${bin['grade']}',
                                  ],
                                ].join(' · ')),
                                subtitle: Text([
                                  '${bin['occupied']}/${bin['capacity']} chỗ đã chiếm',
                                  if (bin['active'] != true) 'Đã ngừng sử dụng',
                                  for (final row in stock.where((row) => row['binId'] == bin['id']))
                                    '${frozenLotDisplayName(Map<String, dynamic>.from(row))} · '
                                    '${row['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng'} · '
                                    '${row['available']} con có thể xuất',
                                ].join('\n')),
                              ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Đóng')),
          ],
        ),
      ),
    );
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
              IconButton(
                  tooltip: 'Xem tủ đông',
                  onPressed: _showCabinets,
                  icon: const Icon(Icons.storage_outlined)),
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
                      final shownLots = lots
                          .where((lot) => !_stockOnly || frozenLotHasStock(lot))
                          .where((lot) => !_expiredStockOnly ||
                              (_value(lot, 'status').toLowerCase() == 'expired' &&
                                  (int.tryParse(_value(lot, 'quantity')) ?? 0) > 0))
                          .toList()
                        ..sort((a, b) => _value(a, 'expiryDate')
                            .compareTo(_value(b, 'expiryDate')));
                      final nowVn = DateTime.now().toUtc().add(const Duration(hours: 7));
                      final monthStart = DateTime.utc(nowVn.year, nowVn.month);
                      final needsMonthClose = lots.any((lot) {
                        final frozen = DateTime.tryParse(_value(lot, 'frozenDate'));
                        return _value(lot, 'lotCode').startsWith('FZM-') &&
                            _value(lot, 'isOpenForInbound') == 'true' &&
                            frozen != null &&
                            frozen.isBefore(monthStart);
                      });
                      final transactions = snap.data?[1] ?? [];
                      final balances = snap.data?[2] ?? [];
                      final lotCodes = {
                        for (final lot in lots)
                          _value(lot, 'id'): frozenLotDisplayName(lot)
                      };
                      final expiredLotIds = {
                        for (final lot in lots)
                          if (_value(lot, 'status').toLowerCase() == 'expired')
                            _value(lot, 'id'),
                      };
                      final filteredTransactions = transactions.where((row) =>
                          _transactionType == null ||
                          _value(row, 'type').trim().toLowerCase() == _transactionType);
                      final pending = filteredTransactions.where(_isPending).toList();
                      // Đưa đúng phiếu lên đầu, kể cả khi phiếu đã xử lý.
                      final selectedId = _focusedId;
                      final shownTransactions = selectedId == null
                          ? (_pendingOnly ? pending : filteredTransactions.toList())
                          : transactions.where((row) => _value(row, 'id') == selectedId).toList();
                      final stockSummary = FrozenStockSummary(
                          lots: lots,
                          pendingDispatches: _pendingDispatches,
                          onShowDispatches: () => setState(() => _showDispatches = true),
                          onShowStock: () => setState(() {
                            _showLots = true;
                            _showDispatches = false;
                            _stockOnly = true;
                          }),
                        );
                      final navigation = <Widget>[
                        if (selectedId != null && !_showDispatches)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () => _showTransactions(pendingOnly: false),
                              child: const Text('Xem tất cả phiếu'),
                            ),
                          ),
                        Wrap(spacing: 8, children: [
                          ChoiceChip(
                            label: Text('Phiếu nhập/xuất (${transactions.length})'),
                            selected: !_showLots && !_showDispatches,
                            onSelected: (_) => setState(() {
                              _showLots = false;
                              _showDispatches = false;
                            }),
                          ),
                          ChoiceChip(
                            label: Text('Lô cấp đông (${lots.length})'),
                            selected: _showLots && !_showDispatches,
                            onSelected: (_) => setState(() {
                              _showLots = true;
                              _showDispatches = false;
                              _stockOnly = false;
                            }),
                          ),
                          ChoiceChip(
                            selected: _showDispatches,
                            onSelected: (_) => setState(() => _showDispatches = true),
                            label: const Text('Yêu cầu xuất kho'),
                          ),
                        ]),
                        const SizedBox(height: 12),
                      ];
                      if (_showDispatches) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...navigation,
                            Expanded(child: FrozenDispatchTracking(
                              service: widget.service,
                              initialTargetId: widget.dispatchTargetId,
                              onChanged: _refreshDispatchCount,
                              refreshRevision: widget.refreshRevision,
                            )),
                          ],
                        );
                      }
                      return ListView(children: [
                        stockSummary,
                        const SizedBox(height: 12),
                        ...navigation,
                        if (needsMonthClose) ...[
                          const Text(
                            'Chờ chốt lô tháng trước. Hãy xử lý các phiếu đã gửi, '
                            'rồi chọn Sửa và bỏ chọn Mở lô nhận cua.',
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (_showLots) ...[
                        if (_stockOnly)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilterChip(
                              label: const Text('Chỉ lô còn tồn'),
                              selected: true,
                              onSelected: (_) => setState(() => _stockOnly = false),
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilterChip(
                            label: const Text('Hết hạn còn tồn'),
                            selected: _expiredStockOnly,
                            onSelected: (value) => setState(() {
                              _expiredStockOnly = value;
                              _stockOnly = false;
                            }),
                          ),
                        ),
                        Text('Lô cấp đông (${shownLots.length})',
                            style: Theme.of(context).textTheme.titleMedium),
                        if (shownLots.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(_expiredStockOnly
                                ? 'Không có lô hết hạn còn tồn.'
                                : _stockOnly
                                ? 'Trại này không còn lô tồn kho.'
                                : 'Chưa có lô cấp đông.'),
                          ),
                        for (final lot in shownLots)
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
                                'Không xác định lô',
                            onChanged: _reload,
                          ),
                        ] else ...[
                          Wrap(spacing: 8, children: [
                            ChoiceChip(
                              label: Text('Chờ duyệt (${pending.length})'),
                              selected: selectedId == null && _pendingOnly,
                              onSelected: (_) => _showTransactions(pendingOnly: true),
                            ),
                            ChoiceChip(
                              label: const Text('Tất cả phiếu'),
                              selected: selectedId == null && !_pendingOnly,
                              onSelected: (_) => _showTransactions(pendingOnly: false),
                            ),
                          ]),
                          if (selectedId == null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final (type, label) in const <(String?, String)>[
                                    (null, 'Tất cả loại phiếu'),
                                    ('inbound', 'Phiếu nhập'),
                                    ('outbound', 'Phiếu xuất'),
                                  ])
                                    ChoiceChip(
                                      label: Text(label),
                                      selected: _transactionType == type,
                                      onSelected: (_) => setState(() => _transactionType = type),
                                    ),
                                ],
                              ),
                            ),
                          if (shownTransactions.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(_transactionType != null && selectedId == null
                                  ? 'Không có phiếu phù hợp với bộ lọc.'
                                  : _pendingOnly
                                      ? 'Không có phiếu chờ duyệt.'
                                      : 'Chưa có phiếu nhập/xuất.'),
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
                                        'Lô: ${lotCodes[_value(row, 'frozenLotId')] ?? 'Không xác định lô'}',
                                      ),
                                      Text(
                                          'Yêu cầu: ${_value(row, 'requestedQuantity')} cua · ${_value(row, 'requestedWeightKg')} kg'),
                                      if (parseHarvestInstant(_value(row, 'createdAt')) != null)
                                        Text('Gửi: ${formatHarvestInstant(_value(row, 'createdAt'), relative: true)}'),
                                      if (formatHarvestInstant(_value(row, 'inboundDeadlineUtc')) case final deadline
                                          when deadline.isNotEmpty)
                                        Text('Hạn nhập kho: $deadline'
                                            '${_value(row, "inboundSubmittedLate").toLowerCase() == "true" ? " · Quá hạn" : ""}'),
                                      ExpansionTile(
                                        key: ValueKey(_value(row, "id")),
                                        initiallyExpanded: _value(row, "id") == selectedId,
                                        tilePadding: EdgeInsets.zero,
                                        title: const Text('Chi tiết phiếu'),
                                        children: [_transactionCrabDetails(row, lots)],
                                      ),
                                      if (_value(row, 'softshellStorageLocation').isNotEmpty)
                                        Text('Vị trí cua lột: ${_value(row, 'softshellStorageLocation')}'),
                                      if (_value(row, 'hardshellStorageLocation').isNotEmpty)
                                        Text('Vị trí cua thịt: ${_value(row, 'hardshellStorageLocation')}'),
                                      if (_value(row, 'softshellStorageLocation').isEmpty &&
                                          _value(row, 'hardshellStorageLocation').isEmpty &&
                                          _value(row, 'storageLocation').isNotEmpty)
                                        Text('Vị trí lưu kho: ${_value(row, 'storageLocation')}'),
                                      if (_value(row, 'rejectionReason').isNotEmpty)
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
                                                  : () => _decide(row, true,
                                                      lot: lots.where((lot) =>
                                                          _value(lot, 'id') == _value(row, 'frozenLotId')).firstOrNull),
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
