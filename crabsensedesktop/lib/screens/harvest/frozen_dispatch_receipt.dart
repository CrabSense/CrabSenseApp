import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../utils/frozen_lot_name.dart';
import '../../utils/harvest_time.dart';

List<Map<String, dynamic>> _rows(Object? value) => value is List
    ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
    : [];

String _text(Map<String, dynamic> row, String key) =>
    row[key]?.toString().trim() ?? '';

num _number(Map<String, dynamic> row, String key) =>
    num.tryParse(_text(row, key)) ?? 0;

String _weight(num value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

class FrozenDispatchReceipt {
  FrozenDispatchReceipt(Map<String, dynamic> row)
      : id = _text(row, 'id'),
        staff = _text(row, 'staffName'),
        deliveredAt = formatHarvestInstant(row['deliveredAt']),
        crabType = row['mixedTypes'] == true
            ? 'Nhiều loại cua'
            : (row['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng'),
        lines = _rows(row['lines']);

  final String id;
  final String staff;
  final String deliveredAt;
  final String crabType;
  final List<Map<String, dynamic>> lines;

  int get quantity =>
      lines.fold(0, (sum, line) => sum + _number(line, 'quantity').toInt());
  num get weightKg =>
      lines.fold(0, (sum, line) => sum + _number(line, 'weightKg'));
  String binDetail(Map<String, dynamic> line) => [
        _text(line, 'binLabel'),
        'Size ' + _text(line, 'grade'),
        line['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng',
      ].join(' · ');

  String get total => '$quantity con · ${_weight(weightKg)} kg';

  List<String> get details => [
        if (id.isNotEmpty) 'Mã yêu cầu: $id',
        if (staff.isNotEmpty) 'Người giao: $staff',
        if (deliveredAt.isNotEmpty) 'Đã giao: $deliveredAt (giờ Việt Nam)',
        'Loại cua: $crabType',
      ];

  String lotTotal(Map<String, dynamic> line) =>
      '${_number(line, "quantity")} con · ${_weight(_number(line, "weightKg"))} kg';

  List<List<String>> crabRows(Map<String, dynamic> line) => [
        for (final item in _rows(line['items']))
          [
            _text(item, 'crabCode'),
            _text(item, 'weightGram'),
            _text(item, 'barcode'),
          ],
      ];

  Future<Uint8List> buildPdf(ByteData fontData) {
    final font = pw.Font.ttf(fontData);
    final doc = pw.Document(title: 'Phiếu xuất kho');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 1000,
      theme: pw.ThemeData.withFont(base: font, bold: font),
      header: (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 12),
        child:
            pw.Text('PHIẾU XUẤT KHO', style: const pw.TextStyle(fontSize: 18)),
      ),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Trang ${context.pageNumber}/${context.pagesCount}'),
      ),
      build: (_) => [
        for (final detail in details) pw.Text(detail),
        pw.SizedBox(height: 8),
        pw.Text('Tổng thực xuất: $total',
            style: const pw.TextStyle(fontSize: 14)),
        for (final line in lines) ...[
          pw.SizedBox(height: 14),
          pw.Text('${frozenLotDisplayName(line)} · ${lotTotal(line)}'),
          if (_text(line, 'lotCode').isNotEmpty)
            pw.Text('Mã lô: ${_text(line, "lotCode")}'),
          if (line['binId'] != null) pw.Text(binDetail(line)),
          pw.TableHelper.fromTextArray(
            headers: const ['Mã cua', 'Cân nặng (g)', 'Barcode'],
            data: crabRows(line),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            columnWidths: const {
              0: pw.FlexColumnWidth(2),
              1: pw.FlexColumnWidth(1),
              2: pw.FlexColumnWidth(4),
            },
            cellStyle: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ],
    ));
    return doc.save();
  }
}

Future<void> showFrozenDispatchReceipt(
  BuildContext context,
  Map<String, dynamic> row,
) async {
  final receipt = FrozenDispatchReceipt(row);
  await showDialog<void>(
    context: context,
    builder: (_) => _ReceiptDialog(receipt: receipt),
  );
}

class _ReceiptDialog extends StatefulWidget {
  const _ReceiptDialog({required this.receipt});

  final FrozenDispatchReceipt receipt;

  @override
  State<_ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends State<_ReceiptDialog> {
  bool _saving = false;
  String? _message;

  Future<void> _export() async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final id = widget.receipt.id.replaceAll(RegExp(r'[^\w-]'), '_');
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Lưu phiếu xuất kho',
        fileName: 'phieu-xuat-kho-$id.pdf',
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (path == null || !mounted) return;
      final fontPath = Platform.isWindows
          ? '${Platform.environment['WINDIR'] ?? 'C:/Windows'}/Fonts/segoeui.ttf'
          : '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
      final font = ByteData.sublistView(await File(fontPath).readAsBytes());
      final pdf = await widget.receipt.buildPdf(font);
      final file =
          File(path.toLowerCase().endsWith('.pdf') ? path : '$path.pdf');
      await file.writeAsBytes(pdf, flush: true);
      if (mounted) setState(() => _message = 'Đã lưu PDF vào ${file.path}');
    } catch (error) {
      if (mounted) setState(() => _message = 'Không lưu được PDF. $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final receipt = widget.receipt;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Phiếu xuất kho'),
      content: SizedBox(
        width: 650,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tổng thực xuất: ${receipt.total}',
                  style: theme.textTheme.titleLarge),
              for (final detail in receipt.details) SelectableText(detail),
              for (final line in receipt.lines) ...[
                const Divider(height: 24),
                Text(frozenLotDisplayName(line),
                    style: theme.textTheme.titleMedium),
                Text(receipt.lotTotal(line)),
                if (line['binId'] != null) Text(receipt.binDetail(line)),
                if (_text(line, 'lotCode').isNotEmpty)
                  SelectableText('Mã lô: ${_text(line, "lotCode")}'),
                for (final crab in receipt.crabRows(line))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SelectableText(
                      '${crab[0]}${crab[1].isEmpty ? '' : ' · ${crab[1]} g'}\nBarcode: ${crab[2]}',
                    ),
                  ),
              ],
              if (_message != null) ...[
                const SizedBox(height: 12),
                SelectableText(_message!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _export,
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: Text(_saving ? 'Đang xuất PDF' : 'Xuất PDF'),
        ),
      ],
    );
  }
}
