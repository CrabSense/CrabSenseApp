import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/utils/inbound_slip_print.dart';
import 'package:flutter_test/flutter_test.dart';

FarmingBatchRecord lot(String code, {String stage = 'COMPLETED'}) =>
    FarmingBatchRecord(
      id: code,
      boxId: '',
      batchCode: code,
      supplierName: 'Nhà cung cấp <A>',
      startDate: DateTime(2026, 12, 31),
      initialQuantity: 5,
      currentQuantity: 4,
      actualReceivedQuantity: 5,
      inspectionDeadQuantity: 1,
      status: stage,
      inboundStage: stage,
    );

void main() {
  test('one lot yields one printable slip with escaped Vietnamese data', () {
    final html = buildInboundSlipPrintDocument([lot('LOT-A')]);
    expect('<section>'.allMatches(html), hasLength(1));
    expect(html, contains('LOT-A'));
    expect(html, contains('Nhà cung cấp &lt;A&gt;'));
    expect(html, contains('Chết khi kiểm tra</dt><dd>1 con'));
    expect(html, contains('window.print()'));
  });

  test('multiple lots share a document, excluding cancelled and rejected', () {
    final html = buildInboundSlipPrintDocument([
      lot('LOT-A'),
      lot('LOT-CANCELLED', stage: 'CANCELLED'),
      lot('LOT-B'),
      lot('LOT-REJECTED', stage: 'REJECTED'),
    ]);
    expect('<section>'.allMatches(html), hasLength(2));
    expect(html.indexOf('LOT-A'), lessThan(html.indexOf('LOT-B')));
    expect(html, isNot(contains('LOT-CANCELLED')));
    expect(html, isNot(contains('LOT-REJECTED')));
    expect(html, contains('break-before: page'));
  });
}
