import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_inbound_detail_panel.dart';

void main() {
  testWidgets('quick view keeps actions visible without detail tabs', (tester) async {
    final lot = FarmingBatchRecord(id: 'lot', boxId: '', batchCode: 'LOT-001',
      name: 'Lô thử', startDate: DateTime(2026), initialQuantity: 5,
      currentQuantity: 5, status: 'Pending', supplierName: 'Nhà cung cấp');
    var closed = false;
    var opened = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 440, height: 360, child: CrabLotInboundDetailPanel(
        lot: lot, onClose: () => closed = true, onOpenFull: () => opened = true,
      )),
    ))));
    expect(find.text('XEM NHANH LÔ CUA'), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Mở trang chi tiết'), findsOneWidget);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mở trang chi tiết'));
    await tester.tap(find.byTooltip('Đóng'));
    expect(opened, isTrue);
    expect(closed, isTrue);
  });
}
