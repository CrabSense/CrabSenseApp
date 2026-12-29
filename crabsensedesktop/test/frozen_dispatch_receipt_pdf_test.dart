import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../lib/screens/harvest/frozen_dispatch_receipt.dart';

void main() {
  test('Phiếu PDF xuất được nhiều trang với danh sách cua dài', () async {
    final fontPath = Platform.isWindows
        ? '${Platform.environment['WINDIR'] ?? 'C:/Windows'}/Fonts/segoeui.ttf'
        : '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
    final font = ByteData.sublistView(await File(fontPath).readAsBytes());
    final receipt = FrozenDispatchReceipt({
      'id': 'dispatch-test',
      'staffName': 'Nhân viên thử nghiệm',
      'isSoftshell': true,
      'lines': [
        {
          'lotCode': 'FZM-202610-TEST',
          'quantity': 120,
          'weightKg': 24,
          'items': [
            for (var i = 1; i <= 120; i++)
              {'crabCode': 'CRAB-$i', 'weightGram': 200, 'barcode': 'FC-$i'},
          ],
        },
        {'lotCode': 'FZM-202611-TEST', 'quantity': 1, 'weightKg': 0.25},
      ],
    });
    expect(receipt.total, '121 con · 24.25 kg');
    final pdf = latin1.decode(await receipt.buildPdf(font));
    expect(pdf, startsWith('%PDF-'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf).length, greaterThan(1));
  });
}
