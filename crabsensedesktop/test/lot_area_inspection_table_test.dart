import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/harvest_assignment.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/services/crab_lot_inbound_service.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_area_inspection_panel.dart';

class _Service implements CrabLotInboundService {
  String secondStatus = 'Accepted';
  int capacityRequests = 0;

  @override
  int get inspectionScopeGeneration => 0;

  @override
  Future<Map<String, int>> loadInspectedAreaCapacity(FarmingBatchRecord lot) async {
    capacityRequests++;
    return {'1': 8, '2': 10};
  }

  @override
  String get currentUserId => 'manager';
  @override
  String get currentUserDisplayName => 'Manager';
  @override
  String inspectionAreaName(String id) => 'Khu $id';
  @override
  Future<List<HarvestAssignmentStaff>> fetchAreaInspectionStaff(
          String area) async =>
      [];
  @override
  Future<List<Map<String, dynamic>>> fetchAreaInspections(String lot) async => [
        {
          'farmingAreaId': '1',
          'status': 'Accepted',
          'result': 'Bad',
          'actualQuantity': 5,
          'deadQuantity': 5,
          'disposition': 'RejectArea',
          'acceptedLiveQuantity': 0,
          'dispositionNotes': 'Cua chết hết'
        },
        {
          'farmingAreaId': '2',
          'status': secondStatus,
          'result': 'Good',
          'actualQuantity': 5,
          'deadQuantity': 0,
          'disposition': 'Accepted',
          'acceptedLiveQuantity': 5
        },
      ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('report approval, quality and disposition stay separate',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final lot = FarmingBatchRecord(
        id: 'lot',
        boxId: '',
        batchCode: 'LOT',
        startDate: DateTime(2026),
        initialQuantity: 10,
        currentQuantity: 0,
        status: 'Pending',
        plannedAreaQuantities: const {'1': 5, '2': 5});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: CrabLotAreaInspectionPanel(
                    service: _Service(),
                    lot: lot,
                    compactTable: true,
                    enabled: false)))));
    await tester.pumpAndSettle();
    expect(find.text('Báo cáo'), findsOneWidget);
    expect(find.text('Chất lượng'), findsOneWidget);
    expect(find.text('Tiếp nhận cua'), findsOneWidget);
    expect(find.text('Đã duyệt'), findsNWidgets(3));
    expect(find.text('Không đạt'), findsNWidgets(2));
    expect(find.text('Không tiếp nhận cua ở khu này'), findsOneWidget);
    expect(find.text('Cua chết hết'), findsNothing);
    await tester.tap(find.byTooltip('Xem chi tiết').first);
    await tester.pumpAndSettle();
    expect(find.text('Tiếp nhận cua'), findsNWidgets(2));
    expect(find.text('Không tiếp nhận cua ở khu này · 0 con'), findsOneWidget);
    expect(find.text('Lý do: Cua chết hết'), findsOneWidget);
  });

  testWidgets('new report appears without a manual refresh', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = _Service()..secondStatus = 'Assigned';
    final lot = FarmingBatchRecord(
      id: 'lot',
      boxId: '',
      batchCode: 'LOT',
      startDate: DateTime(2026),
      initialQuantity: 10,
      currentQuantity: 0,
      status: 'Pending',
      plannedAreaQuantities: const {'1': 5, '2': 5},
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CrabLotAreaInspectionPanel(
          service: service,
          lot: lot,
          compactTable: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Chờ duyệt'), findsOneWidget);

    expect(find.text('Sức chứa từng khu'), findsNothing);
    expect(service.capacityRequests, 0);

    service.secondStatus = 'Submitted';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Chờ duyệt'), findsNWidgets(2));
    expect(find.text('Sức chứa từng khu'), findsNothing);
    expect(service.capacityRequests, 0);

    service.secondStatus = 'Accepted';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Sức chứa từng khu'), findsOneWidget);
    expect(find.text('8 hộp khả dụng'), findsOneWidget);
    expect(find.text('10 hộp khả dụng'), findsOneWidget);
    expect(service.capacityRequests, 1);
  });
}
