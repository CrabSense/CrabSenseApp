import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_inbound_table.dart';

void main() {
  testWidgets('lot links, quick view, selection and menu are independent', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lot = FarmingBatchRecord(id: 'lot', boxId: '', batchCode: 'LOT-001',
      name: 'Lô thử', startDate: DateTime(2026), initialQuantity: 5,
      currentQuantity: 5, status: 'Pending', approvedStockingShortfallQuantity: 1);
    final events = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CrabLotInboundTable(
      lots: [lot], selectedId: null, checkedIds: const {},
      onToggle: (_) => events.add('select'), onToggleAll: () => events.add('all'),
      onOpenCode: (_) => events.add('detail'), onView: (_) => events.add('quick'),
      onMenu: (_, action) => events.add(action.name),
    ))));
    expect(find.text('Thực nhận'), findsOneWidget);
    expect(find.text('Chết khi kiểm tra'), findsOneWidget);
    expect(find.text('Thiếu khi thả'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text('LOT-001'));
    await tester.pump();
    await tester.tap(find.text('Lô thử'));
    await tester.pump();
    await tester.tap(find.byTooltip('Xem nhanh lô nhập'));
    await tester.pump();
    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    await tester.tap(find.byTooltip('Thao tác'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In phiếu nhập'));
    await tester.pumpAndSettle();
    expect(events, ['detail', 'detail', 'quick', 'select', 'printSlip']);
  });
}
