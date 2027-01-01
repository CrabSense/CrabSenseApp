import 'dart:async';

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
      currentQuantity: 5, status: 'Pending', registeredQuantity: 0, approvedStockingShortfallQuantity: 1);
    final events = <String>[];
    final verification = Completer<bool>();
    var allowed = false;
    var verified = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CrabLotInboundTable(
      lots: [lot], selectedId: null, checkedIds: const {},
      onToggle: (_) => events.add('select'), onToggleAll: () => events.add('all'),
      onOpenCode: (_) => events.add('detail'), onView: (_) => events.add('quick'),
      onMenu: (_, action) => events.add(action.name),
      prepareMenu: (row) async {
        expect(row.id, lot.id);
        if (!verified) {
          allowed = await verification.future;
          verified = true;
        }
        return allowed;
      },
      canManageLot: (_) => true,
      canDeleteLot: (_) => true,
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
    await tester.pump();
    expect(find.text('Chỉnh sửa thông tin'), findsNothing);
    verification.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Chỉnh sửa thông tin'), findsOneWidget);
    expect(find.text('Xóa lô'), findsOneWidget);
    await tester.tap(find.text('In phiếu nhập'));
    await tester.pumpAndSettle();
    expect(events, ['detail', 'detail', 'quick', 'select', 'printSlip']);

    allowed = false;
    await tester.tap(find.byTooltip('Thao tác'));
    await tester.pumpAndSettle();
    expect(find.text('Chỉnh sửa thông tin'), findsNothing);
    expect(find.text('Xóa lô'), findsNothing);
    expect(find.text('In phiếu nhập'), findsOneWidget);
  });

  for (final stage in ['CANCELLED', 'REJECTED']) {
    testWidgets('$stage offers details without a print slip', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final lot = FarmingBatchRecord(
        id: 'lot',
        boxId: '',
        batchCode: 'LOT-001',
        startDate: DateTime(2026),
        initialQuantity: 5,
        currentQuantity: 0,
        status: stage,
        inboundStage: stage,
      );
      final actions = <CrabLotRowMenu>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CrabLotInboundTable(
            lots: [lot],
            selectedId: null,
            checkedIds: const {},
            onToggle: (_) {},
            onToggleAll: () {},
            onOpenCode: (_) {},
            onView: (_) {},
            onMenu: (row, action) {
              expect(row.id, lot.id);
              actions.add(action);
            },
            prepareMenu: (_) async => fail('No inspection check needed'),
          ),
        ),
      ));

      await tester.tap(find.byTooltip('Thao tác'));
      await tester.pumpAndSettle();
      expect(find.text('In phiếu nhập'), findsNothing);
      await tester.tap(find.text('Xem chi tiết'));
      await tester.pumpAndSettle();
      expect(actions, [CrabLotRowMenu.detail]);
    });
  }
}
