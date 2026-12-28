import 'package:flutter/material.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/utils/crab_management_mapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:crab_farm_monitor_desktop/models/crab_individual.dart';
import 'package:crab_farm_monitor_desktop/models/crab_profile.dart';
import 'package:crab_farm_monitor_desktop/models/crab_status.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/assigned_crabs_panel.dart';

void main() {
  final crab = CrabIndividual(
    id: 'id-1',
    displayCode: 'CRAB-0117',
    boxId: 'box',
    boxName: 'BOX-0123',
    initialBoxCode: 'BOX-0123',
    batchId: 'lot',
    gender: CrabGender.unknown,
    weightGram: 100,
    initialWeightGram: 85,
    initialCondition: 'Bị thương',
    shellSizeCm: 50,
    releaseDate: DateTime(2026),
    moltCount: 0,
    healthStatus: CrabHealthStatus.healthy,
    lifeStatus: CrabLifeStatus.raising,
    healthScore: 100,
  );

  testWidgets('Shows four stocked crabs including three harvested', (tester) async {
    final crabs = [
      for (final (code, box, harvested) in [
        ('CRAB-0143', 'BOX-0419', true),
        ('CRAB-0144', 'BOX-0420', true),
        ('CRAB-0145', 'BOX-0421', false),
        ('CRAB-0146', 'BOX-0423', true),
      ])
        crabFromListItem(CrabManagementListItem.fromJson({
          'id': code,
          'tag': code,
          'boxCode': harvested ? null : 'BOX-0500',
          'initialBoxCode': box,
          'hasCurrentBox': !harvested,
          'status': harvested ? 'Harvested' : 'Alive',
          'isAlive': !harvested,
        })),
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: AssignedCrabsPanel(crabs: crabs)),
      ),
    ));
    expect(find.text('4 con'), findsOneWidget);
    expect(find.text('Đã thu hoạch'), findsNWidgets(3));
    expect(find.text('Còn trong hộp'), findsOneWidget);
    for (final crab in crabs) {
      expect(find.text(crab.code), findsOneWidget);
      expect(find.text(crab.initialBoxCode!), findsOneWidget);
    }
    expect(find.textContaining('BOX-0500'), findsNothing);
  });

  testWidgets('Wide panel shows columns and opens selected crab',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 1000,
          child: AssignedCrabsPanel(
            crabs: [crab],
            loadStockingProfile: (id) async => CrabProfile.fromJson({
              'crab': {'id': id, 'notes': 'Ghi chú hiện tại'},
              'initialStockingStaffName': 'Nhân viên A',
              'initialCrabType': 'Cua yếm vuông',
              'initialRegistrationNotes': 'Gãy một chân phải',
            }),
          ),
        ),
      ),
    ));
    expect(find.text('Mã cua'), findsOneWidget);
    expect(find.text('1 con'), findsOneWidget);
    await tester.tap(find.text('CRAB-0117'));
    await tester.pumpAndSettle();
    expect(find.text('Thông tin lúc thả'), findsOneWidget);
    expect(find.text('85 g'), findsOneWidget);
    expect(find.text('Nhân viên A'), findsOneWidget);
    expect(find.text('Cua yếm vuông'), findsOneWidget);
    expect(find.text('Gãy một chân phải'), findsOneWidget);
    expect(find.text('Ghi chú hiện tại'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('100 g'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('CRAB-0117'), findsOneWidget);
  });

  testWidgets('Shows all five stocking photos and opens the selected photo',
      (tester) async {
    dotenv.testLoad(fileInput: 'CLOUD_API_URL=https://example.test');
    final photos =
        List.generate(5, (index) => 'https://example.test/intake-$index.jpg');
    final profile = CrabProfile.fromJson({
      'intakePhotoUrls': photos,
      'imageUrls': [...photos, 'https://example.test/later.jpg'],
      'managementPhotoIndex': 5,
    });
    await tester.pumpWidget(MaterialApp(
      home: CrabStockingDetailsPage(
        crab: crab,
        loadProfile: (_) async => profile,
        photoToken: '',
      ),
    ));
    await tester.pumpAndSettle();
    for (var number = 1; number <= 5; number++) {
      expect(find.byTooltip('Xem ảnh lúc thả $number'), findsOneWidget);
    }
    expect(find.byTooltip('Xem ảnh lúc thả 6'), findsNothing);
    expect(profile.managementPhotoUrl, 'https://example.test/later.jpg');
    expect(
        CrabProfile.fromJson({
          'intakePhotoUrls': photos,
          'imageUrls': photos,
          'managementPhotoIndex': 0,
        }).managementPhotoUrl,
        isNull);

    final last = find.byTooltip('Xem ảnh lúc thả 5');
    await tester.ensureVisible(last);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.text('Ảnh 5 / 5'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Đóng ảnh'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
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
