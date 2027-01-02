import 'dart:async';

import 'package:crab_farm_monitor_desktop/models/crab_lot_stocking_models.dart';
import 'package:crab_farm_monitor_desktop/models/harvest_assignment.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/services/crab_lot_stocking_service.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_multi_area_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StockingService extends Fake implements CrabLotStockingService {
  @override
  String get currentManagerId => 'manager';

  @override
  String get currentManagerName => 'Quản lý A';
  final tasks = Completer<List<CrabLotStockingTask>>();
  final staff = Completer<List<HarvestAssignmentStaff>>();
  bool tasksRequested = false;
  List<CrabLotStockingTask>? refreshedTasks;
  bool staffRequested = false;
  int availableBoxes = 8;
  Map<String, int>? savedPlan;
  List<String>? assignedStaff;

  @override
  Future<(FarmingBatchRecord, Map<String, int>, int)> loadStockingPlan(
    FarmingBatchRecord lot,
  ) async =>
      (lot, {'area-1': availableBoxes}, 1);

  @override
  Future<void> saveStockingPlan(
    FarmingBatchRecord lot,
    int version,
    Map<String, int> plan,
  ) async {
    savedPlan = plan;
  }

  @override
  Future<CrabLotStockingTask> assignAreaTask(
    FarmingBatchRecord lot,
    String area,
    List<String> staffIds,
  ) async {
    assignedStaff = staffIds;
    final target = lot.plannedAreaQuantities[area] ?? lot.registrationTargetQuantity!;
    final task = CrabLotStockingTask(
      assignmentId: 'assignment-$area',
      crabLotId: lot.id,
      lotCode: lot.batchCode,
      lotStatus: 'Allocating',
      inspectionReportId: 'report-1',
      farmingAreaId: area,
      responsibleManagerId: 'manager-1',
      assignedStaffUserId: staffIds.first,
      activeStaffUserIds: staffIds,
      targetQuantity: target,
      registeredQuantity: 0,
      remainingQuantity: target,
      assignmentStatus: CrabLotStockingAssignmentStatus.assigned,
      assignedAt: DateTime(2026),
      startedAt: null,
      stockedAt: lot.stockedAt,
      closedAt: null,
      lotConcurrencyVersion: 2,
      assignmentConcurrencyVersion: 0,
      updatedAt: null,
      isResponsibleManager: true,
      isAssignedStaff: false,
    );
    refreshedTasks = [...?refreshedTasks, task];
    return task;
  }

  @override
  int get scopeGeneration => 0;

  @override
  bool isScopeCurrent(int generation) => generation == scopeGeneration;

  @override
  bool canManageLot(FarmingBatchRecord lot) => false;

  @override
  Future<List<CrabLotStockingTask>> loadAreaTasks(FarmingBatchRecord lot) {
    tasksRequested = true;
    return refreshedTasks == null ? tasks.future : Future.value(refreshedTasks);
  }

  @override
  Future<List<HarvestAssignmentStaff>> loadTeamCandidates(
    FarmingBatchRecord lot,
    String area,
    int generation,
  ) {
    staffRequested = true;
    return staff.future;
  }
}

void main() {
  testWidgets('loads the table in parallel and fills in staff names later',
      (tester) async {
    final service = _StockingService();
    final inspections = Completer<List<Map<String, dynamic>>>();
    var inspectionsRequested = false;
    final lot = FarmingBatchRecord.fromJson({
      'id': 'lot-1',
      'status': 'Allocating',
      'quantity': 5,
      'farmingAreaIds': ['area-1'],
    });
    CrabLotStockingTask task({
      CrabLotStockingAssignmentStatus status =
          CrabLotStockingAssignmentStatus.inProgress,
      int registered = 2,
    }) =>
        CrabLotStockingTask(
          assignmentId: 'assignment-1',
          crabLotId: lot.id,
          lotCode: 'LOT-1',
          lotStatus: 'Allocating',
          inspectionReportId: 'report-1',
          farmingAreaId: 'area-1',
          responsibleManagerId: 'manager-1',
          assignedStaffUserId: 'staff-1',
          activeStaffUserIds: const ['staff-1'],
          targetQuantity: 5,
          registeredQuantity: registered,
          remainingQuantity: 5 - registered,
          assignmentStatus: status,
          assignedAt: DateTime(2026),
          startedAt: DateTime(2026),
          stockedAt: null,
          closedAt: null,
          lotConcurrencyVersion: 1,
          assignmentConcurrencyVersion: 1,
          updatedAt: null,
          isResponsibleManager: true,
          isAssignedStaff: false,
        );

    Widget page(FarmingBatchRecord lot) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CrabLotMultiAreaSection(
                service: service,
                lot: lot,
                areaNames: const {'area-1': 'Khu 1'},
                enabled: false,
                scopeCurrent: () => true,
                onWorkflowRefresh: () async {},
                loadInspections: (_) {
                  inspectionsRequested = true;
                  return inspections.future;
                },
              ),
            ),
          ),
        );
    await tester.pumpWidget(page(lot));
    expect(service.tasksRequested, isTrue);
    expect(inspectionsRequested, isTrue);
    expect(service.staffRequested, isFalse);

    service.tasks.complete([task()]);
    await tester.pump();
    expect(service.staffRequested, isFalse);

    inspections.complete([]);
    await tester.pump();
    expect(service.staffRequested, isTrue);
    expect(find.text('Tiến độ khu'), findsOneWidget);
    expect(find.text('Đang thả'), findsOneWidget);
    expect(find.text('staff-1'), findsNothing);
    expect(
        tester
            .widget<IconButton>(find.byWidgetPredicate((widget) =>
                widget is IconButton && widget.tooltip == 'Tải lại'))
            .onPressed,
        isNotNull);

    service.staff.complete([
      const HarvestAssignmentStaff(id: 'staff-1', fullName: 'Nhân viên A'),
    ]);
    await tester.pump();
    expect(find.text('Nhân viên A'), findsOneWidget);
    expect(find.text('staff-1'), findsNothing);

    service.refreshedTasks = [
      task(registered: 5),
    ];
    FarmingBatchRecord updatedLot(int version, String stage) =>
        FarmingBatchRecord.fromJson({
          'id': lot.id,
          'status': stage == 'COMPLETED' ? 'Completed' : 'Allocating',
          'inboundStage': stage,
          'concurrencyVersion': version,
          'quantity': 5,
          'registeredQuantity': 5,
          'farmingAreaIds': ['area-1'],
        });
    await tester.pumpWidget(page(updatedLot(2, 'STOCKING_IN_PROGRESS')));
    await tester.pumpAndSettle();
    expect(find.text('Chờ xác nhận khu'), findsOneWidget);

    service.refreshedTasks = [
      task(status: CrabLotStockingAssignmentStatus.completed, registered: 5),
    ];
    await tester.pumpWidget(page(updatedLot(3, 'COMPLETED')));
    await tester.pumpAndSettle();
    expect(find.text('Hoàn thành khu'), findsOneWidget);
    expect(find.text('Chờ xác nhận khu'), findsNothing);
  });

  for (final (available, fromHeader) in [
    (8, false),
    (4, false),
    (8, true),
    (4, true)
  ]) {
    testWidgets(
        'single-area stocking with $available boxes (header: $fromHeader)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = _StockingService()..availableBoxes = available;
      var requested = fromHeader;
      var refreshedAfterPlan = false;
      service.tasks.complete([]);
      service.staff.complete([
        const HarvestAssignmentStaff(id: 'staff-1', fullName: 'Nhân viên A'),
      ]);
      final lot = FarmingBatchRecord.fromJson({
        'id': 'lot-1',
        'status': 'PendingStocking',
        'quantity': 5,
        'registrationTargetQuantity': 5,
        'farmingAreaIds': ['area-1'],
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CrabLotMultiAreaSection(
              service: service,
              lot: lot,
              areaNames: const {'area-1': 'Khu 1'},
              enabled: true,
              takeHeaderAssignmentRequest: fromHeader
                  ? () {
                      final pending = requested;
                      requested = false;
                      return pending;
                    }
                  : null,
              scopeCurrent: () => true,
              onWorkflowRefresh: () async {
                refreshedAfterPlan = service.savedPlan != null;
              },
              loadInspections: (_) async => [],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      if (!fromHeader) {
        expect(find.text('Chưa có chỉ tiêu'), findsOneWidget);
      }
      expect(find.text('Phân bổ cua theo sức chứa'), findsNothing);
      if (!fromHeader) {
        await tester.tap(find.text('Phân công thả cua'));
        await tester.pumpAndSettle();
      }
      expect(requested, isFalse);

      if (available < 5) {
        expect(find.textContaining('Thiếu 1 hộp'), findsOneWidget);
        expect(service.savedPlan, isNull);
        expect(service.staffRequested, isFalse);
      } else {
        expect(service.savedPlan, {'area-1': 5});
        expect(refreshedAfterPlan, isTrue);
        expect(find.text('Xác nhận phân bổ'), findsNothing);
        expect(find.text('Phân công thả cua · Khu 1'), findsOneWidget);
        await tester.tap(find.text('Nhân viên A'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Xác nhận'));
        await tester.pumpAndSettle();
        expect(service.assignedStaff, ['staff-1']);
      }
    });
  }

  testWidgets('approved shortage preserves unassigned area quotas',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = _StockingService();
    final refresh = Completer<void>();
    service.staff.complete([
      const HarvestAssignmentStaff(id: 'staff-1', fullName: 'Nhân viên A'),
    ]);
    final lot = FarmingBatchRecord(
      id: 'lot-1',
      boxId: '',
      batchCode: 'LOT-1',
      startDate: DateTime(2026),
      initialQuantity: 15,
      currentQuantity: 1,
      status: 'Allocating',
      inboundStage: 'STOCKING_IN_PROGRESS',
      farmingAreaIds: const ['area-1', 'area-2', 'area-3'],
      plannedAreaQuantities: const {'area-1': 4, 'area-2': 5, 'area-3': 5},
      registrationTargetQuantity: 11,
      approvedStockingShortfallQuantity: 3,
    );
    service.tasks.complete([
      CrabLotStockingTask(
        assignmentId: 'assignment-1',
        crabLotId: lot.id,
        lotCode: lot.batchCode,
        lotStatus: 'Allocating',
        inspectionReportId: 'report-1',
        farmingAreaId: 'area-1',
        responsibleManagerId: 'manager-1',
        assignedStaffUserId: 'staff-1',
        activeStaffUserIds: const ['staff-1'],
        targetQuantity: 1,
        registeredQuantity: 1,
        remainingQuantity: 0,
        assignmentStatus: CrabLotStockingAssignmentStatus.completed,
        assignedAt: DateTime(2026),
        startedAt: DateTime(2026),
        stockedAt: DateTime(2026),
        closedAt: null,
        lotConcurrencyVersion: 6,
        assignmentConcurrencyVersion: 5,
        updatedAt: null,
        isResponsibleManager: true,
        isAssignedStaff: false,
      ),
    ]);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CrabLotMultiAreaSection(
            service: service,
            lot: lot,
            areaNames: const {'area-1': 'Khu 1', 'area-2': 'Khu 2', 'area-3': 'Khu 3'},
            enabled: true,
            scopeCurrent: () => true,
            onWorkflowRefresh: () => refresh.future,
            loadInspections: (_) async => [],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Hoàn thành khu'), findsOneWidget);
    expect(find.text('Chưa có chỉ tiêu'), findsNothing);
    for (final name in ['Khu 2', 'Khu 3']) {
      final row = find.ancestor(of: find.text(name), matching: find.byType(Row)).first;
      expect(find.descendant(of: row, matching: find.text('5 con')), findsNWidgets(2));
      expect(find.descendant(of: row, matching: find.text('Chưa giao việc')), findsOneWidget);
      final assign = find.descendant(of: row, matching: find.text('Phân công thả cua'));
      expect(assign, findsOneWidget);
      await tester.tap(assign);
      await tester.pumpAndSettle();
      expect(find.text('Phân công thả cua · $name'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Phân công thả cua').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nhân viên A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(refresh.isCompleted, isFalse);
    expect(find.text('Đã giao việc'), findsOneWidget);
    expect(find.text('Chưa giao việc'), findsOneWidget);
    refresh.complete();
    await tester.pumpAndSettle();
  });
}
