import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../services/harvest_sales_service.dart';
import '../../utils/harvest_time.dart';

String _text(Map<String, dynamic> row, String key) =>
    HarvestSalesService.frozenText(row, key);
num? _number(Map<String, dynamic> row, String key) =>
    HarvestSalesService.frozenNumber(row, key);
String _frozenLotStatusLabel(String status) {
  return switch (status.trim().toLowerCase()) {
    'available' => 'Sẵn sàng',
    'reserved' => 'Đã giữ cho phiếu xuất',
    'shipped' => 'Đã xuất hết',
    'expired' => 'Hết hạn',
    _ => status.isEmpty ? 'Không rõ' : status,
  };
}

String _date(DateTime date) => harvestCalendarDate(date);
String _dateField(Map<String, dynamic> row, String key) {
  final date = DateTime.tryParse(_text(row, key));
  return date == null ? '' : _date(date);
}

String frozenTransactionTypeLabel(String type) => switch (type.trim().toLowerCase()) {
      'inbound' => 'Nhập kho',
      'outbound' => 'Xuất kho',
      _ => type,
    };

String frozenTransactionStatusLabel(Map<String, dynamic> row) {
  final status = _text(row, 'status');
  final outbound = _text(row, 'type').toLowerCase() == 'outbound';
  return switch (status.trim().toLowerCase()) {
    'pendingapproval' => 'Chờ Manager duyệt',
    'approved' => outbound ? 'Đã duyệt · Chờ giao' : 'Đã duyệt',
    'completed' => outbound ? 'Đã giao' : 'Đã nhập kho',
    'rejected' => 'Đã từ chối',
    'cancelled' => 'Đã hủy',
    _ => status,
  };
}

void _message(BuildContext context, String value) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }
}

Future<void> saveFrozenBarcodeImage(
  BuildContext context,
  Uint8List bytes, {
  required String barcodeName,
}) async {
  final safeName = barcodeName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  String title;
  String message;
  try {
    final selectedPath = await FilePicker.platform.saveFile(
      dialogTitle: 'Lưu ảnh barcode',
      fileName: '$safeName-barcode.png',
      type: FileType.custom,
      allowedExtensions: const ['png'],
    );
    if (selectedPath == null) return;

    // Trên Windows, hộp thoại chỉ trả đường dẫn. Phải ghi ảnh xuống đĩa.
    final file = File(selectedPath);
    await file.writeAsBytes(bytes, flush: true);
    title = 'Đã lưu ảnh barcode';
    message = file.absolute.path;
  } catch (error) {
    title = 'Không lưu được ảnh barcode';
    message = error.toString();
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: 480, child: SelectableText(message)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Đóng'),
        ),
      ],
    ),
  );
}

Future<void> showFrozenCrabBarcode(
  BuildContext context,
  HarvestSalesService service, {
  required String barcodeValue,
  required String crabCode,
}) =>
    _showLotBarcode(context, service, area: service.areaId,
      lotId: '', lotCode: '', crabCode: crabCode, crabBarcode: barcodeValue);

Future<void> _showLotBarcode(
  BuildContext context,
  HarvestSalesService service, {
  required String area,
  required String lotId,
  required String lotCode,
  bool justCreated = false,
  String? crabCode,
  String? crabBarcode,
}) async {
  Future<Uint8List> loadImage() => crabBarcode == null
      ? service.loadFrozenLotBarcodePng(lotId, expectedArea: area)
      : service.loadFrozenBarcodePng(crabBarcode);
  var imageFuture = loadImage();
  final barcodeLabel = crabCode ?? lotCode;
  await showDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => FutureBuilder<Uint8List>(
        future: imageFuture,
        builder: (dialog, snapshot) => AlertDialog(
          title: Text(crabBarcode != null ? 'Barcode cua $barcodeLabel'
              : justCreated ? 'Đã tạo lô cấp đông $lotCode' : 'Barcode lô $lotCode'),
          content: SizedBox(
            width: 480,
            child: switch (snapshot.connectionState) {
              ConnectionState.waiting => const SizedBox(
                  height: 152,
                  child: Center(child: CircularProgressIndicator()),
                ),
              _ when snapshot.hasError => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Không tải được barcode: ${snapshot.error}'),
                    TextButton.icon(
                      onPressed: () => setState(() {
                        imageFuture = loadImage();
                      }),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Thử lại'),
                    ),
                  ],
                ),
              _ when snapshot.hasData => Image.memory(
                  snapshot.data!,
                  // Giữ kích thước vùng ảnh trong lúc Flutter giải mã PNG.
                  height: 152,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      const Center(child: Text('Không đọc được ảnh barcode.')),
                ),
              _ => const Text('Không nhận được ảnh barcode.'),
            },
          ),
          actions: [
            if (!justCreated && crabBarcode == null)
              TextButton(
                onPressed: () => _showFrozenCrabBarcodeList(dialog, service, area, lotId, lotCode),
                child: const Text('Barcode từng cua'),
              ),
            if (snapshot.hasData)
              FilledButton.icon(
                onPressed: () => saveFrozenBarcodeImage(
                  dialog,
                  snapshot.data!,
                  barcodeName: barcodeLabel,
                ),
                icon: const Icon(Icons.download),
                label: const Text('Lưu ảnh'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _showFrozenCrabBarcodeList(BuildContext context,
    HarvestSalesService service, String area, String lotId, String lotCode) async {
  final items = service.loadFrozenItems({'id': lotId, 'farmingAreaId': area});
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Barcode từng cua'),
      content: SizedBox(
        width: 420,
        height: 320,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: items,
          builder: (_, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return const Text('Không tải được danh sách cua.');
            final rows = (snapshot.data ?? []).where((row) => _text(row, 'barcodeValue').isNotEmpty);
            if (rows.isEmpty) return const Text('Lô chưa có barcode từng cua.');
            return ListView(
              children: [
                for (final row in rows)
                  ListTile(
                    leading: const Icon(Icons.qr_code),
                    title: Text(_text(row, 'crabCode')),
                    onTap: () => showFrozenCrabBarcode(dialog, service,
                      crabCode: _text(row, 'crabCode'), barcodeValue: _text(row, 'barcodeValue')),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Đóng'))],
    ),
  );
}

String? _capacityError(String value, {num currentKg = 0}) {
  final normalized = value.trim().replaceAll(',', '.');
  final capacity = num.tryParse(normalized);
  if (capacity == null ||
      capacity <= 0 ||
      capacity > 999999999.999 ||
      !RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(normalized)) {
    return 'Nhập sức chứa lớn hơn 0, tối đa 3 chữ số thập phân.';
  }
  if (capacity < currentKg) {
    return 'Sức chứa không được nhỏ hơn tồn hiện tại ($currentKg kg).';
  }
  return null;
}

Future<void> createFrozenLotDialog(
  BuildContext context,
  HarvestSalesService service, {
  required Map<String, dynamic>? openLot,
  required VoidCallback onChanged,
}) async {
  final area = service.areaId;
  var capacityInput = '';
  String? capacityError;
  final areaName = service.areaName;
  final generation = service.scopeGeneration;
  // Dự kiến theo giờ tạo lô của BE (UTC). Nếu gặp ngày 29/02 thì lấy
  // ngày cuối tháng ở năm hết hạn, giống DateTime.AddYears(1) của BE.
  final frozenAt = DateTime.now().toUtc();
  final expiryYear = frozenAt.year + 1;
  final lastExpiryDay = DateTime.utc(expiryYear, frozenAt.month + 1, 0).day;
  final expiryAt = DateTime.utc(
    expiryYear,
    frozenAt.month,
    frozenAt.day.clamp(1, lastExpiryDay),
    frozenAt.hour,
    frozenAt.minute,
  );
  var location = '';
  // Chỉ bật mặc định khi khu chưa có lô mở nhận cua.
  var isOpenForInbound = openLot == null;
  var busy = false;

  Future<void> showCreateError(BuildContext dialog, String message) =>
      showDialog<void>(
        context: dialog,
        builder: (errorDialog) => AlertDialog(
          title: const Text('Không thể tạo lô cấp đông'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(errorDialog),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );

  final created = await showDialog<({String id, String lotCode})>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('Tạo lô cấp đông mới'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    enabled: !busy,
                    decoration: const InputDecoration(
                      labelText: 'Vị trí lưu kho (tùy chọn)',
                      hintText: 'Ví dụ: Tủ 2, ngăn A',
                    ),
                    onChanged: (value) => location = value,
                  ),
                  TextFormField(
                    initialValue: capacityInput,
                    enabled: !busy,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Sức chứa tối đa (kg)',
                      errorText: capacityError,
                      errorMaxLines: 2,
                    ),
                    onChanged: (value) => setState(() {
                      capacityInput = value;
                      capacityError = null;
                    }),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isOpenForInbound,
                    title: const Text('Mở lô để nhận cua thu hoạch'),
                    subtitle: openLot == null
                        ? null
                        : const Text(
                            'Không thể tạo lô mới vì có lô đang mở',
                          ),
                    onChanged: busy || openLot != null
                        ? null
                        : (value) => setState(() => isOpenForInbound = value ?? false),
                  ),
                  const Divider(),
                  Text('Thông tin chỉ đọc', style: Theme.of(dialog).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  // Giá trị ngày chỉ để xem trước. BE chốt ngày khi tạo lô.
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth >= 420
                          ? (constraints.maxWidth - 12) / 2
                          : constraints.maxWidth;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final (label, value) in [
                            ('Khu nuôi', areaName),
                            ('Ngày cấp đông', _date(harvestVietnamCalendarDay(frozenAt))),
                            ('Ngày hết hạn', _date(harvestVietnamCalendarDay(expiryAt))),
                            ('Trạng thái kho', _frozenLotStatusLabel('Available')),
                          ])
                            SizedBox(
                              width: width,
                              child: InputDecorator(
                                decoration: InputDecoration(
                                  labelText: label,
                                  floatingLabelBehavior: FloatingLabelBehavior.always,
                                ),
                                child: Text(value),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialog),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: busy || openLot != null
                  ? null
                  : () async {
                      if (area != service.areaId || generation != service.scopeGeneration) {
                        await showCreateError(dialog, 'Khu nuôi hoặc phiên đã thay đổi.');
                        return;
                      }
                      final validation = _capacityError(capacityInput);
                      if (validation != null) {
                        setState(() => capacityError = validation);
                        return;
                      }
                      setState(() => busy = true);
                      try {
                        final lot = await service.createFrozenLot(
                          expectedArea: area,
                          location: location,
                          isOpenForInbound: isOpenForInbound,
                          capacityKg: num.parse(capacityInput.trim().replaceAll(',', '.')),
                        );
                        if (dialog.mounted) Navigator.pop(dialog, lot);
                      } catch (e) {
                        if (!dialog.mounted) return;
                        setState(() => busy = false);
                        await showCreateError(dialog, '$e');
                      }
                    },
              child: Text(busy ? 'Đang tạo...' : 'Tạo lô'),
            ),
          ],
        ),
      ),
    ),
  );
  if (created == null || !context.mounted || area != service.areaId ||
      generation != service.scopeGeneration) return;
  onChanged();
  await _showLotBarcode(
    context, service, area: area, lotId: created.id,
    lotCode: created.lotCode, justCreated: true,
  );
}

Future<void> editFrozenLotDialog(
  BuildContext context,
  HarvestSalesService service, {
  required Map<String, dynamic> lot,
  required VoidCallback onChanged,
}) async {
  final area = service.areaId;
  var datesLocked = true;
  try {
    datesLocked = (await service.loadFrozenItems(lot)).isNotEmpty;
  } catch (_) {
    // Metadata remains editable when the barcode check is unavailable.
  }
  if (!context.mounted || area != service.areaId) return;
  final location = TextEditingController(text: _text(lot, 'storageLocation'));
  DateTime? frozen = DateTime.tryParse(_text(lot, 'frozenDate'));
  DateTime? expiry = DateTime.tryParse(_text(lot, 'expiryDate'));
  var capacityInput = _number(lot, 'capacityKg')?.toString() ?? '';
  String? capacityError;
  String? error;
  bool busy = false;
  try {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
          builder: (dialog, setState) => PopScope(
                canPop: !busy,
                child: AlertDialog(
                  title: const Text('Sửa thông tin lô'),
                  content: SizedBox(
                      width: 480,
                      child: SingleChildScrollView(
                          child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Khu: ${service.areaName}'),
                          InputDecorator(
                            decoration: const InputDecoration(labelText: 'Mã lô'),
                            child: Text(_text(lot, 'lotCode')),
                          ),
                          const SizedBox(height: 12),
                          if (datesLocked) const Text('Ngày cấp đông và hạn sử dụng bị khóa khi lô có barcode hoặc chưa kiểm tra được barcode.'),
                          OutlinedButton(
                              onPressed: busy || datesLocked
                                  ? null
                                  : () async {
                                      final picked = await showDatePicker(
                                          context: dialog,
                                          initialDate: frozen ?? DateTime.now(),
                                          firstDate: DateTime(2000),
                                          lastDate: DateTime(2100));
                                      if (picked != null && dialog.mounted)
                                        setState(() => frozen = picked);
                                    },
                              child: Text(
                                  'Ngày cấp đông: ${frozen == null ? "Chọn ngày" : _date(frozen!)}')),
                          OutlinedButton(
                              onPressed: busy || datesLocked
                                  ? null
                                  : () async {
                                      final picked = await showDatePicker(
                                          context: dialog,
                                          initialDate: expiry ??
                                              (frozen ?? DateTime.now())
                                                  .add(const Duration(days: 1)),
                                          firstDate: DateTime(2000),
                                          lastDate: DateTime(2100));
                                      if (picked != null && dialog.mounted)
                                        setState(() => expiry = picked);
                                    },
                              child: Text(
                                  'Ngày hết hạn: ${expiry == null ? "Chọn ngày" : _date(expiry!)}')),
                          TextFormField(
                            initialValue: capacityInput,
                            enabled: !busy,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: 'Sức chứa tối đa (kg)',
                              errorText: capacityError,
                              errorMaxLines: 2,
                            ),
                            onChanged: (value) => setState(() {
                              capacityInput = value;
                              capacityError = null;
                            }),
                          ),
                          TextField(
                              controller: location,
                              enabled: !busy,
                              decoration: const InputDecoration(
                                  labelText: 'Vị trí lưu kho')),
                          const SizedBox(height: 12),
                          const Text('Số lượng, khối lượng và trạng thái được giữ nguyên.'),
                          if (error != null)
                            Text(error!,
                                style: TextStyle(
                                    color: Theme.of(dialog).colorScheme.error)),
                        ],
                      ))),
                  actions: [
                    TextButton(
                        onPressed:
                            busy ? null : () => Navigator.pop(dialog, false),
                        child: const Text('Hủy')),
                    FilledButton(
                        onPressed: busy
                            ? null
                            : () async {
                                if (frozen == null ||
                                    expiry == null ||
                                    !expiry!.isAfter(frozen!)) {
                                  setState(() => error =
                                      'Ngày hết hạn phải sau ngày cấp đông.');
                                  return;
                                }
                                if (service.areaId != area) {
                                  setState(
                                      () => error = 'Khu nuôi đã thay đổi.');
                                  return;
                                }
                                final validation = _capacityError(
                                  capacityInput,
                                  currentKg: _number(lot, 'weightKg') ?? 0,
                                );
                                if (validation != null) {
                                  setState(() => capacityError = validation);
                                  return;
                                }
                                setState(() {
                                  busy = true;
                                  error = null;
                                });
                                try {
                                  await service.editFrozenLot(lot,
                                      frozenDate: frozen!,
                                      expiryDate: expiry!,
                                      capacityKg: num.parse(capacityInput.trim().replaceAll(',', '.')),
                                      location: location.text.trim());
                                  if (dialog.mounted)
                                    Navigator.pop(dialog, true);
                                } catch (e) {
                                  if (dialog.mounted)
                                    setState(() {
                                      busy = false;
                                      error = '$e';
                                    });
                                }
                              },
                        child: Text(busy ? 'Đang lưu...' : 'Lưu')),
                  ],
                ),
              )),
    );
    if (saved == true && context.mounted && service.areaId == area) {
      onChanged();
      _message(context, 'Đã lưu thông tin lô.');
    }
  } finally {
    location.dispose();
  }
}

class FrozenLotCard extends StatefulWidget {
  const FrozenLotCard(
      {super.key,
      required this.service,
      required this.lot,
      required this.hasTransactions,
      required this.transactions,
      required this.onChanged});
  final HarvestSalesService service;
  final Map<String, dynamic> lot;
  final bool hasTransactions;
  final List<Map<String, dynamic>> transactions;
  final VoidCallback onChanged;
  @override
  State<FrozenLotCard> createState() => _FrozenLotCardState();
}

class _FrozenLotCardState extends State<FrozenLotCard> {
  bool _busy = false;
  Future<void> _details() async {
    final area = widget.service.areaId;
    setState(() => _busy = true);
    try {
      final data = await Future.wait([
        widget.service.loadFrozenItems(widget.lot),
        widget.service.loadFrozenAdjustments(widget.lot)
      ]);
      if (!mounted || area != widget.service.areaId) return;
      final changed = await showDialog<bool>(
          context: context,
          builder: (_) => _LotDetail(
              service: widget.service,
              lot: widget.lot,
              items: data[0],
              adjustments: data[1],
              transactions: widget.transactions));
      if (mounted && changed == true && area == widget.service.areaId)
        widget.onChanged();
    } catch (e) {
      if (mounted) _message(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final area = widget.service.areaId;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Xóa lô cấp đông?'),
              content: Text(
                  'Xóa lô rỗng ${_text(widget.lot, "lotCode")}. Backend sẽ kiểm tra lại lịch sử kho.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Xóa'))
              ],
            ));
    if (!mounted || accepted != true || area != widget.service.areaId) return;
    setState(() => _busy = true);
    try {
      await widget.service.deleteFrozenLot(widget.lot);
      if (mounted && area == widget.service.areaId) {
        widget.onChanged();
        _message(context, 'Đã xóa lô.');
      }
    } catch (e) {
      if (mounted) _message(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lot = widget.lot;
    final expiry = DateTime.tryParse(_text(lot, 'expiryDate'));
    final days = expiry == null ? null : harvestDaysRemaining(expiry);
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '${_text(lot, "lotCode")} · '
                    '${_frozenLotStatusLabel(_text(lot, "status"))}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                // Giúp Manager nhận biết lô đang được Assignment sử dụng.
                if ((lot['isOpenForInbound'] ?? lot['IsOpenForInbound']) ==
                    true)
                  const Text(
                    'Đang mở nhận cua từ Assignment',
                    style: TextStyle(
                        color: Colors.green, fontWeight: FontWeight.w600),
                  ),
                Text(
                    'Tồn: ${_text(lot, "quantity")} cua · ${_text(lot, "weightKg")} kg'),
                Text(_number(lot, 'capacityKg') == null
                    ? 'Chưa thiết lập sức chứa'
                    : 'Sức chứa tối đa: ${_number(lot, 'capacityKg')} kg'),
                Text(
                    'Cấp đông: ${_dateField(lot, "frozenDate")} · Hết hạn: ${_dateField(lot, "expiryDate")} · Kho: ${_text(lot, "storageLocation")}'),
                if (days != null && days <= 30)
                  Text(
                      days < 0
                          ? 'Đã quá hạn ${-days} ngày'
                          : 'Còn $days ngày bảo quản',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                Wrap(spacing: 8, children: [
                  TextButton.icon(
                      onPressed: _busy ? null : _details,
                      icon: const Icon(Icons.history),
                      label: const Text('Lịch sử lô')),
                  TextButton.icon(
                    onPressed: _busy ? null : () => _showLotBarcode(
                      context, widget.service,
                      area: widget.service.areaId,
                      lotId: _text(lot, 'id'),
                      lotCode: _text(lot, 'lotCode'),
                    ),
                    icon: const Icon(Icons.qr_code),
                    label: const Text('Xem barcode'),
                  ),
                  TextButton(
                      onPressed: _busy
                          ? null
                          : () => editFrozenLotDialog(context, widget.service,
                              lot: lot, onChanged: widget.onChanged),
                      child: const Text('Sửa')),
                  if (!widget.hasTransactions &&
                      HarvestSalesService.isEmptyDeletableFrozenLot(lot))
                    TextButton(
                        onPressed: _busy ? null : _delete,
                        child: const Text('Xóa lô rỗng')),
                ]),
              ],
            )));
  }
}

class _LotDetail extends StatefulWidget {
  const _LotDetail(
      {required this.service,
      required this.lot,
      required this.items,
      required this.adjustments,
      required this.transactions});
  final HarvestSalesService service;
  final Map<String, dynamic> lot;
  final List<Map<String, dynamic>> items, adjustments, transactions;
  @override
  State<_LotDetail> createState() => _LotDetailState();
}

class _LotDetailState extends State<_LotDetail> {
  final Set<String> _available = {};
  String _historyFilter = 'all';
  final _movementCrabs = <String, Future<List<Map<String, dynamic>>>>{};

  Future<List<Map<String, dynamic>>> _loadMovementCrabs(
      Map<String, dynamic> transaction, int? quantity, num? weightKg) async {
    if ((quantity ?? 0) <= 0 || weightKg == null ||
        _text(transaction, 'status').toLowerCase() != 'completed') return [];
    final type = _text(transaction, 'type').toLowerCase();
    final txId = _text(transaction, 'id');
    final voucherId = _text(transaction, 'harvestVoucherId');
    final items = switch (type) {
      'inbound' when voucherId.isNotEmpty =>
        await widget.service.loadInboundVoucherItems(widget.lot, voucherId),
      'outbound' when txId.isNotEmpty => widget.items
          .where((item) => _text(item, 'outboundTransactionId') == txId).toList(),
      _ => <Map<String, dynamic>>[],
    };
    final crabs = items.where((item) {
      final stockState = _text(item, 'stockState').toLowerCase();
      return _text(item, 'crabCode').isNotEmpty && _number(item, 'weightGram') != null
          && (type == 'outbound' || stockState == 'available' || stockState == 'dispatched');
    }).toList();
    final grams = crabs.fold<num>(0, (sum, item) => sum + _number(item, 'weightGram')!);
    if (crabs.length != quantity || grams.round() != (weightKg * 1000).round()) return [];
    return crabs;
  }

  List<({
    String group,
    String title,
    String detail,
    DateTime? at,
    bool isMovement,
    List<String> stages,
    List<Map<String, dynamic>>? crabs,
    String transactionId,
    Future<List<Map<String, dynamic>>> Function()? loadCrabs,
  })> _events() {
    final transactions = {
      for (final row in widget.transactions)
        if (_text(row, 'id').isNotEmpty) _text(row, 'id'): row,
    };
    final matchedTransactions = <String>{};
    final events = <({
      String group,
      String title,
      String detail,
      DateTime? at,
      bool isMovement,
      List<String> stages,
      List<Map<String, dynamic>>? crabs,
      String transactionId,
      Future<List<Map<String, dynamic>>> Function()? loadCrabs,
    })>[];

    List<String> stages(Map<String, dynamic> row) {
      final steps = <String>[];
      void add(String label, String key) {
        final at = parseHarvestInstant(_text(row, key));
        if (at != null) steps.add('$label: ${formatHarvestInstant(at)}');
      }

      add('Gửi phiếu', 'createdAt');
      add(_text(row, 'status').toLowerCase() == 'rejected'
          ? 'Từ chối phiếu' : 'Duyệt phiếu', 'approvedAt');
      add('Ghi nhận vào sổ kho', 'performedAt');
      add('Hủy phiếu', 'cancelledAt');
      return steps;
    }

    for (final row in widget.adjustments) {
      final transactionId = _text(row, 'frozenStorageTransactionId');
      final transaction = transactions[transactionId];
      if (transaction != null) matchedTransactions.add(transactionId);
      final reason = _text(row, 'reason');
      final code = transaction == null ? '' : _text(transaction, 'transactionCode');
      final delta = int.tryParse(_text(row, 'quantityDelta')) ?? 0;
      final rawCrabs = row['crabs'] ?? row['Crabs'];
      final crabs = rawCrabs is List
          ? rawCrabs.whereType<Map>().map(Map<String, dynamic>.from).toList()
          : <Map<String, dynamic>>[];
      final group = transaction == null
          ? (delta > 0 ? 'inbound' : delta < 0 ? 'outbound' : 'adjustment')
          : _text(transaction, 'type').toLowerCase();
      events.add((
        group: group,
        title: delta > 0 ? 'Nhập kho · +$delta cua'
            : delta < 0 ? 'Xuất kho · $delta cua' : 'Biến động tồn',
        detail: [
          if (code.isNotEmpty) code,
          '${_text(row, 'quantityBefore')} → ${_text(row, 'quantityAfter')} cua · ${_text(row, 'weightBeforeKg')} → ${_text(row, 'weightAfterKg')} kg',
          if (reason.isNotEmpty) reason,
        ].join('\n'),
        at: parseHarvestInstant(_text(row, 'createdAt')),
        isMovement: true,
        stages: [
          if (transaction != null) ...stages(transaction),
          if ((row['matchedByInventoryTime'] ?? row['MatchedByInventoryTime']) == true)
            'Danh sách cua đối chiếu theo thời điểm nhập kho.',
        ],
        crabs: crabs,
        transactionId: transactionId,
        loadCrabs: crabs.isEmpty && transaction != null
            ? () => _loadMovementCrabs(transaction, delta.abs(), _number(row, 'weightDeltaKg')?.abs())
            : null,
      ));
    }

    for (final row in widget.transactions) {
      if (matchedTransactions.contains(_text(row, 'id'))) continue;
      final type = _text(row, 'type').toLowerCase();
      final code = _text(row, 'transactionCode');
      final status = frozenTransactionStatusLabel(row);
      final performedAt = parseHarvestInstant(_text(row, 'performedAt'));
      final completed = _text(row, 'status').toLowerCase() == 'completed';
      final quantity = _text(row, completed ? 'actualQuantity' : 'requestedQuantity');
      final weight = _text(row, completed ? 'actualWeightKg' : 'requestedWeightKg');
      events.add((
        group: type,
        title: 'Phiếu ${frozenTransactionTypeLabel(type).toLowerCase()} · $status',
        detail: [
          if (code.isNotEmpty) code,
          if (quantity.isNotEmpty) '$quantity cua',
          if (weight.isNotEmpty) '$weight kg',
        ].join(' · '),
        at: performedAt ?? parseHarvestInstant(_text(row, 'approvedAt'))
            ?? parseHarvestInstant(_text(row, 'createdAt')),
        isMovement: false,
        stages: stages(row),
        crabs: completed ? [] : null,
        transactionId: _text(row, 'id'),
        loadCrabs: completed
            ? () => _loadMovementCrabs(row, int.tryParse(quantity), num.tryParse(weight))
            : null,
      ));
    }

    events.sort((a, b) {
      if (a.at == null) return b.at == null ? 0 : 1;
      if (b.at == null) return -1;
      return b.at!.compareTo(a.at!);
    });
    return events;
  }

  Widget _crabTile(Map<String, dynamic> crab) => ListTile(
    dense: true,
    title: Text(_text(crab, 'crabCode')),
    subtitle: Text([
      if (_text(crab, 'weightGram').isNotEmpty) '${_text(crab, 'weightGram')} g',
      if (_text(crab, 'harvestVoucherCode').isNotEmpty) 'Phiếu ${_text(crab, 'harvestVoucherCode')}',
    ].join(' · ')),
  );

  Widget _movementCrabDetails(
    String id, Future<List<Map<String, dynamic>>> Function() load,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _movementCrabs[id],
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return ListTile(
          dense: true,
          title: const Text('Không tải được chi tiết từng cua.'),
          trailing: TextButton(onPressed: () => setState(() {
            _movementCrabs[id] = load();
          }),
            child: const Text('Thử lại')),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
      }
      final crabs = snapshot.data ?? const [];
      if (crabs.isEmpty) {
        return const ListTile(dense: true, title: Text('Chưa có chi tiết từng cua.'));
      }
      return Column(children: crabs.map(_crabTile).toList());
    },
  );
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;
  bool get _legacy =>
      widget.items.isNotEmpty &&
      widget.items
          .every((r) => _text(r, 'stockState').toLowerCase() == 'unverified');
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grams = widget.items
        .where((r) => _available.contains(_text(r, 'id')))
        .fold<num>(0, (sum, r) => sum + (_number(r, 'weightGram') ?? 0));
    final lot = widget.lot;
    final events = _events().where((event) =>
        _historyFilter == 'all' || (_historyFilter == 'adjustment' ? event.isMovement : event.group == _historyFilter)).toList();
    return PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: Text('Lịch sử lô ${_text(lot, "lotCode")}'),
          content: SizedBox(
              width: 650,
              height: 470,
              child: ListView(children: [
                Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('Kho: ${_text(lot, "storageLocation")}'),
                  Text('Tồn: ${_text(lot, "quantity")} cua · ${_text(lot, "weightKg")} kg'),
                  Text('Hạn: ${_dateField(lot, "expiryDate")}'),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _showLotBarcode(
                      context, widget.service, area: widget.service.areaId,
                      lotId: _text(lot, 'id'), lotCode: _text(lot, 'lotCode'),
                    ),
                    icon: const Icon(Icons.qr_code),
                    label: const Text('Xem barcode'),
                  ),
                ]),
                const Divider(),
                const Text('Giờ Việt Nam (UTC+7) · Mới nhất trước'),
                Wrap(spacing: 8, children: [
                  for (final filter in const [('all', 'Tất cả'), ('inbound', 'Nhập kho'),
                    ('outbound', 'Xuất kho'), ('adjustment', 'Biến động tồn')])
                    ChoiceChip(
                      label: Text(filter.$2),
                      selected: _historyFilter == filter.$1,
                      onSelected: (_) => setState(() => _historyFilter = filter.$1),
                    ),
                ]),
                if (events.isEmpty) const Text('Chưa có sự kiện phù hợp.'),
                for (final event in events)
                  if (event.crabs == null && event.stages.isEmpty)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(event.title),
                      subtitle: Text('${formatHarvestInstant(event.at)}\n${event.detail}'),
                    )
                  else
                  ExpansionTile(
                    leading: const Icon(Icons.history),
                    title: Text(event.title),
                    subtitle: Text('${formatHarvestInstant(event.at)}\n${event.detail}'),
                    onExpansionChanged: event.loadCrabs == null ? null : (expanded) {
                      if (expanded && !_movementCrabs.containsKey(event.transactionId)) {
                        setState(() {
                          _movementCrabs[event.transactionId] = event.loadCrabs!();
                        });
                      }
                    },
                    children: [
                      for (final stage in event.stages) ListTile(dense: true, title: Text(stage)),
                      if (event.loadCrabs case final load?)
                        _movementCrabDetails(event.transactionId, load)
                      else if (event.crabs?.isEmpty == true)
                        const ListTile(dense: true, title: Text('Chưa có chi tiết từng cua.')),
                      for (final crab in event.crabs ?? const <Map<String, dynamic>>[])
                        _crabTile(crab),
                    ],
                  ),
                if (_legacy) ...[
                  const Divider(),
                  Text('Kiểm tra cua còn tồn',
                      style: Theme.of(context).textTheme.titleMedium),
                  const Text(
                      'Chỉ chọn những con thực tế còn trong kho.'),
                for (final row in widget.items)
                  CheckboxListTile(
                    value: _available.contains(_text(row, 'id')),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                              if (v == true) {
                                _available.add(_text(row, 'id'));
                              } else {
                                _available.remove(_text(row, 'id'));
                              }
                            }),
                    title: Text(_text(row, 'crabCode')),
                    subtitle: Text(
                        '${_text(row, "weightGram")} g · ${_text(row, "grade")} · ${_text(row, "stockState")} · Phiếu: ${_text(row, "harvestVoucherCode")}'),
                  ),
                  Text(
                      'Đã chọn: ${_available.length} cua · ${(grams / 1000).toStringAsFixed(3)} kg; tồn yêu cầu: ${_text(widget.lot, "quantity")} cua · ${_text(widget.lot, "weightKg")} kg'),
                  TextField(
                      controller: _reason,
                      enabled: !_busy,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                          labelText: 'Lý do kiểm tra bắt buộc')),
                ],
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ])),
          actions: [
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: const Text('Đóng')),
            if (_legacy)
              FilledButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() {
                            _busy = true;
                            _error = null;
                          });
                          try {
                            await widget.service.reconcileFrozenLot(
                                widget.lot, _available.toList(), _reason.text);
                            if (mounted) Navigator.pop(context, true);
                          } catch (e) {
                            if (mounted)
                              setState(() {
                                _busy = false;
                                _error = '$e';
                              });
                          }
                        },
                  child:
                      Text(_busy ? 'Đang xác nhận...' : 'Xác nhận kiểm tra')),
          ],
        ));
  }
}

class FrozenOpeningBalanceCard extends StatefulWidget {
  const FrozenOpeningBalanceCard(
      {super.key,
      required this.service,
      required this.row,
      required this.lotCode,
      required this.onChanged});
  final HarvestSalesService service;
  final Map<String, dynamic> row;
  final String lotCode;
  final VoidCallback onChanged;
  @override
  State<FrozenOpeningBalanceCard> createState() =>
      _FrozenOpeningBalanceCardState();
}

class _FrozenOpeningBalanceCardState extends State<FrozenOpeningBalanceCard> {
  Future<void> _verify() async {
    final row = widget.row;
    final area = widget.service.areaId;
    final q = TextEditingController(text: _text(row, 'openingQuantity'));
    final w = TextEditingController(text: _text(row, 'openingWeightKg'));
    final reason = TextEditingController();
    String? error;
    bool busy = false;
    try {
      final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => StatefulBuilder(
              builder: (ctx, setState) => PopScope(
                  canPop: !busy,
                  child: AlertDialog(
                    title: Text('Xác nhận số dư đầu kỳ — ${widget.lotCode}'),
                    content: SizedBox(
                        width: 430,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(
                              'Tồn hiện tại: ${_text(row, "actualCurrentQuantity")} cua · ${_text(row, "actualCurrentWeightKg")} kg'),
                          Text(
                              'Biến động đã ghi: ${_text(row, "recordedQuantityDelta")} cua · ${_text(row, "recordedWeightDeltaKg")} kg'),
                          TextField(
                              controller: q,
                              enabled: !busy,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                  labelText: 'Số lượng đầu kỳ')),
                          TextField(
                              controller: w,
                              enabled: !busy,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Khối lượng đầu kỳ (kg)')),
                          TextField(
                              controller: reason,
                              enabled: !busy,
                              decoration: const InputDecoration(
                                  labelText: 'Lý do và bằng chứng')),
                          const Text(
                              'Chỉ xác nhận sổ đầu kỳ, không thay đổi tồn kho hiện tại. Không thể sửa sau xác nhận.'),
                          if (error != null)
                            Text(error!,
                                style: TextStyle(
                                    color: Theme.of(ctx).colorScheme.error)),
                        ])),
                    actions: [
                      TextButton(
                          onPressed:
                              busy ? null : () => Navigator.pop(ctx, false),
                          child: const Text('Hủy')),
                      FilledButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  final quantity = int.tryParse(q.text.trim());
                                  final weight = num.tryParse(w.text.trim());
                                  if (quantity == null ||
                                      weight == null ||
                                      widget.service.areaId != area) {
                                    setState(() =>
                                        error = 'Số dư hoặc khu không hợp lệ.');
                                    return;
                                  }
                                  setState(() {
                                    busy = true;
                                    error = null;
                                  });
                                  try {
                                    await widget.service
                                        .verifyFrozenOpeningBalance(
                                            row, quantity, weight, reason.text);
                                    if (ctx.mounted) Navigator.pop(ctx, true);
                                  } catch (e) {
                                    if (ctx.mounted)
                                      setState(() {
                                        busy = false;
                                        error = '$e';
                                      });
                                  }
                                },
                          child: Text(busy ? 'Đang xác nhận...' : 'Xác nhận')),
                    ],
                  ))));
      if (mounted && saved == true && area == widget.service.areaId)
        widget.onChanged();
    } finally {
      q.dispose();
      w.dispose();
      reason.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final verified =
        _text(row, 'verificationStatus').toLowerCase() == 'verified';
    return Card(
        child: ListTile(
      title: Text('${widget.lotCode} · ${_text(row, "verificationStatus")}'),
      subtitle: Text(
          'Đầu kỳ: ${_text(row, "openingQuantity")} cua · ${_text(row, "openingWeightKg")} kg\n'
          'Dự kiến: ${_text(row, "expectedCurrentQuantity")} cua · ${_text(row, "expectedCurrentWeightKg")} kg; thực tế: ${_text(row, "actualCurrentQuantity")} cua · ${_text(row, "actualCurrentWeightKg")} kg'),
      trailing: verified
          ? const Icon(Icons.verified)
          : TextButton(onPressed: _verify, child: const Text('Xác nhận')),
    ));
  }
}
