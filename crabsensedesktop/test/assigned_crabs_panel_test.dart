import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/crab_individual.dart';
import 'package:crab_farm_monitor_desktop/models/crab_status.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/assigned_crabs_panel.dart';

void main() {
  final crab = CrabIndividual(
    id: 'id-1',
    displayCode: 'CRAB-0117',
    boxId: 'box',
    boxName: 'BOX-0123',
    batchId: 'lot',
    gender: CrabGender.unknown,
    weightGram: 100,
    shellSizeCm: 50,
    releaseDate: DateTime(2026),
    moltCount: 0,
    healthStatus: CrabHealthStatus.healthy,
    lifeStatus: CrabLifeStatus.raising,
    healthScore: 100,
  );

  testWidgets('Wide panel shows columns and opens selected crab',
      (tester) async {
    String? selected;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 1000,
          child: AssignedCrabsPanel(
              crabs: [crab], onOpenCrab: (id) => selected = id),
        ),
      ),
    ));
    expect(find.text('Mã cua'), findsOneWidget);
    expect(find.text('1 con'), findsOneWidget);
    await tester.tap(find.text('CRAB-0117'));
    expect(selected, 'id-1');
  });

  testWidgets('Narrow panel displays location and box without table',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Center(
              child: SizedBox(
        width: 360,
        child: AssignedCrabsPanel(crabs: [crab]),
      ))),
    ));
    expect(find.text('Mã cua'), findsNothing);
    expect(find.textContaining('BOX-0123'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Newest registration appears first without changing input',
      (tester) async {
    final older = crab.copyWith(
        displayCode: 'CRAB-0001', registeredAt: DateTime(2026, 1, 1));
    final newer = crab.copyWith(
        displayCode: 'CRAB-0002', registeredAt: DateTime(2026, 1, 2));
    final input = [older, newer];
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssignedCrabsPanel(crabs: input))));
    expect(tester.getTopLeft(find.text('CRAB-0002')).dy,
        lessThan(tester.getTopLeft(find.text('CRAB-0001')).dy));
    expect(input.first, same(older));
  });

  testWidgets('Pagination changes displayed crabs', (tester) async {
    final crabs = [
      for (var i = 1; i <= 12; i++)
        crab.copyWith(
          id: 'id-$i',
          displayCode: 'CRAB-${i.toString().padLeft(4, '0')}',
          registeredAt: DateTime(2026, 1, i),
        ),
    ];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: SingleChildScrollView(child: AssignedCrabsPanel(crabs: crabs)),
    )));
    expect(find.text('Trang 1 / 2'), findsOneWidget);
    expect(find.text('CRAB-0012'), findsOneWidget);
    expect(find.text('CRAB-0001'), findsNothing);
    await tester.ensureVisible(find.byTooltip('Trang sau'));
    await tester.tap(find.byTooltip('Trang sau'));
    await tester.pumpAndSettle();
    expect(find.text('Trang 2 / 2'), findsOneWidget);
    expect(find.text('CRAB-0001'), findsOneWidget);
    expect(find.text('CRAB-0012'), findsNothing);
  });
  testWidgets('Empty state offers assignment only when provided',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AssignedCrabsPanel(
      crabs: const [],
      onManageAssignment: () => opened = true,
    ))));
    expect(find.text('Chưa có cua được phân vào hộp'), findsOneWidget);
    await tester.tap(find.text('Đến phân công thả cua'));
    expect(opened, isTrue);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
      body: AssignedCrabsPanel(crabs: []),
    )));
    expect(find.text('Đến phân công thả cua'), findsNothing);
  });

  testWidgets('Search filters rows and can be cleared', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: AssignedCrabsPanel(crabs: [
        crab,
        crab.copyWith(id: 'id-2', displayCode: 'CRAB-0118'),
      ]),
    ))));
    await tester.enterText(find.byType(TextField), '0118');
    await tester.pump();
    expect(find.text('CRAB-0117'), findsNothing);
    expect(find.text('CRAB-0118'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pump();
    expect(find.text('Không có cua phù hợp với bộ lọc.'), findsOneWidget);
    await tester.tap(find.text('Xóa bộ lọc'));
    await tester.pump();
    expect(find.text('CRAB-0117'), findsOneWidget);
  });
}
