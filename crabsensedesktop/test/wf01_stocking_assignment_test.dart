import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/models/auth_models.dart';
import '../lib/models/production_models.dart';
import '../lib/models/crab_lot_stocking_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/crab_lot_stocking_service.dart';

const _staff = '00000000-0000-0000-0000-000000000201';
const _other = '00000000-0000-0000-0000-000000000202';
const _manager = '00000000-0000-0000-0000-000000000203';
const _lot = '00000000-0000-0000-0000-000000000204';
const _assignment = '00000000-0000-0000-0000-000000000205';
const _report = '00000000-0000-0000-0000-000000000206';
const _area = '00000000-0000-0000-0000-000000000207';
const _inspection = '00000000-0000-0000-0000-000000000208';
const _date = '2026-12-06T08:00:00Z';
const _started = '2026-12-06T09:00:00Z';
Map<String, dynamic> _assignmentJson({
  bool started = false,
  String staff = _staff,
}) => {
  'id': _assignment,
  'crabLotId': _lot,
  'inspectionReportId': _report,
  'farmingAreaId': _area,
  'assignedByUserId': _manager,
  'assignedStaffUserId': staff,
  'targetQuantity': 95,
  'status': started ? 'InProgress' : 'Assigned',
  'assignedAt': _date,
  'startedAt': started ? _started : null,
  'notes': null,
  'concurrencyVersion': started ? 1 : 0,
  'createdAt': _date,
  'updatedAt': started ? _started : null,
};
Map<String, dynamic> _lotFields({bool started = false}) => {
  'crabLotId': _lot,
  'lotCode': 'WF01-06',
  'lotStatus': 'Allocating',
  'stockedAt': started ? _started : null,
  'closedAt': null,
  'lotConcurrencyVersion': started ? 3 : 2,
};
Map<String, dynamic> _operation({bool started = false}) => {
  ..._lotFields(started: started),
  'assignment': _assignmentJson(started: started),
  'capacity': {
    'farmingAreaId': _area,
    'targetQuantity': 95,
    'availableBoxCount': 1,
    'remainingCapacity': 0,
    'shortageQuantity': 94,
    'hasSufficientCapacity': false,
    'isReservation': false,
  },
  'changed': true,
};
Map<String, dynamic> _details({
  bool started = false,
  String staff = _staff,
  bool manager = false,
}) => {
  ..._lotFields(started: started),
  'assignment': _assignmentJson(started: started, staff: staff),
  'registeredQuantity': 0,
  'remainingQuantity': 95,
  'isResponsibleManager': manager,
  'isAssignedStaff': !manager,
};

const _farm = FarmSummary(id: _area, code: 'A', name: 'A');
const _session = AuthSession(
  token: 'fixture',
  user: AuthUser(
    id: _manager,
    email: 'fixture@example.invalid',
    displayName: 'Manager',
    role: UserRoles.farmManager,
  ),
  farms: [_farm],
  selectedFarm: _farm,
  isOrgAdmin: false,
);
Map<String, dynamic> _lotJson({bool partial = false}) => {
  'id': _lot,
  'lotCode': 'WF01-06',
  'quantity': 100,
  'deadOnArrival': 5,
  'placedCount': 0,
  'registeredQuantity': 0,
  'workflowStatus': 'Allocating',
  'status': 'Allocating',
  'importDate': _date,
  'farmingAreaIds': [_area],
  'isPartialScope': partial,
};
Map<String, dynamic> _inspectionJson() {
  final report = <String, dynamic>{
    'id': _report,
    'inspectionAssignmentId': _inspection,
    'inspectorUserId': _manager,
    'revisionNumber': 1,
    'declaredQuantity': 100,
    'declaredDeadOnArrival': 5,
    'actualQuantity': 98,
    'actualDeadOnArrival': 3,
    'actualLiveQuantity': 95,
    'result': 'Good',
    'evidenceUrls': <String>[],
    'status': 'Accepted',
    'inspectedAt': _date,
    'submittedAt': _date,
    'reviewedByUserId': _manager,
    'reviewedAt': _date,
    'concurrencyVersion': 1,
    'createdAt': _date,
    'updatedAt': _date,
  };
  return {
    'crabLotId': _lot,
    'lotCode': 'WF01-06',
    'crabLotStatus': 'Allocating',
    'declaredQuantity': 100,
    'declaredDeadOnArrival': 5,
    'crabLotConcurrencyVersion': 1,
    'assignment': {
      'id': _inspection,
      'crabLotId': _lot,
      'farmingAreaId': null,
      'responsibleManagerId': _manager,
      'inspectorUserId': _manager,
      'inspectionMode': 'SelfInspection',
      'status': 'Completed',
      'assignedAt': _date,
      'createdAt': _date,
      'concurrencyVersion': 1,
      'updatedAt': _date,
    },
    'latestReport': report,
    'reports': [report],
  };
}

class _Backend {
  int posts = 0;
  int staffReads = 0;
  bool assigned = false;
  bool bad404 = false;
  Future<http.Response> handle(http.Request r) async {
    Object? data;
    final path = r.url.path;
    expect(r.headers['authorization'], 'Bearer fixture');
    if (r.method == 'GET' && path == '/api/crab-lots/$_lot') {
      data = _lotJson();
    } else if (r.method == 'GET' &&
        path == '/api/crab-lots/$_lot/inspections') {
      data = _inspectionJson();
    } else if (r.method == 'GET' && path == '/api/crab-lots/$_lot/stocking') {
      if (!assigned)
        return http.Response(
          jsonEncode({
            'success': false,
            'message': bad404
                ? 'Route not found.'
                : 'CrabLotStockingAssignment not found.',
          }),
          404,
        );
      data = _details(manager: true);
    } else if (r.method == 'GET' && path == '/api/crab-lots/stocking-tasks') {
      data = [];
    } else if (r.method == 'GET' && path == '/api/harvest-assignments/staff') {
      staffReads++;
      expect(r.url.queryParameters['farmingAreaId'], _area);
      data = [
        {'id': _staff, 'fullName': 'Z Staff'},
        {'id': _other, 'fullName': 'A Staff'},
        {'id': _staff, 'fullName': 'Z Staff'},
      ];
    } else if (r.method == 'POST' &&
        path == '/api/crab-lots/$_lot/stocking/assign') {
      posts++;
      expect(jsonDecode(r.body), {
        'staffUserId': _staff,
        'farmingAreaId': _area,
        'expectedLotVersion': 1,
        'notes': 'fixture',
      });
      assigned = true;
      data = _operation();
    } else {
      fail('Unexpected request: ${r.method} $path');
    }
    return http.Response(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  setUp(
    () => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'),
  );
  test('All areas can view a lot in another assigned area', () {
    const otherFarm = FarmSummary(id: _other, code: 'B', name: 'B');
    final session = _session.copyWith(
      farms: [_farm, otherFarm],
      selectedFarm: otherFarm,
      allAreasSelected: true,
    );
    final svc = CrabLotStockingService(session: session);
    addTearDown(svc.dispose);
    expect(svc.canManageLot(FarmingBatchRecord.fromJson(_lotJson())), isTrue);
  });
  test('Capacity reads scoped area and rejects invalid responses', () async {
    var valid = true;
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/crab-lots/$_lot/stocking/capacity');
      expect(request.url.queryParameters['areaId'], _area);
      return http.Response(jsonEncode({'success': true, 'data': valid ? 42 : -1}), 200);
    });
    addTearDown(client.close);
    final api = CloudApiClient(client: client);
    expect(await api.fetchStockingCapacity('fixture', _lot, _area), 42);
    valid = false;
    await expectLater(api.fetchStockingCapacity('fixture', _lot, _area),
        throwsFormatException);
  });
  test('CT-01 eligibility exact absence and Area Staff candidates', () async {
    final be = _Backend();
    final client = MockClient(be.handle);
    addTearDown(client.close);
    final svc = CrabLotStockingService(
      session: _session,
      api: CloudApiClient(client: client),
    );
    addTearDown(svc.dispose);
    final lot = FarmingBatchRecord.fromJson(_lotJson());
    expect(svc.canAssignStocking(lot), isFalse);
    be.bad404 = true;
    await svc.loadDetails(_lot);
    expect(svc.canAssignStocking(lot), isFalse);
    be.bad404 = false;
    await svc.loadDetails(_lot);
    expect(svc.canAssignStocking(lot), isTrue);
    expect(svc.stateFor(_lot).targetQuantity, 95);
    expect(
      svc.canAssignStocking(
        FarmingBatchRecord.fromJson(_lotJson(partial: true)),
      ),
      isFalse,
    );
    final candidates = await svc.loadStaffCandidates(
      lot,
      farmingAreaId: _area,
      expectedScopeGeneration: svc.scopeGeneration,
    );
    expect(candidates.map((x) => x.id), [_other, _staff]);
    await expectLater(
      svc.loadStaffCandidates(
        lot,
        farmingAreaId: _other,
        expectedScopeGeneration: svc.scopeGeneration,
      ),
      throwsStateError,
    );
    expect(be.staffReads, 1);
    expect(be.posts, 0);
  });
  test('Assigning another area accepts the existing lot start time', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/crab-lots/$_lot/stocking/assign');
      return http.Response(jsonEncode({
        'success': true,
        'data': {
          ..._operation(),
          'stockedAt': _started,
          'lotConcurrencyVersion': 3,
        },
      }), 200);
    });
    addTearDown(client.close);
    final result = await CloudApiClient(client: client).assignCrabLotStocking(
      'fixture',
      _lot,
      const AssignCrabLotStockingRequest(
        staffUserId: _staff,
        farmingAreaId: _area,
        expectedLotVersion: 2,
      ),
      managerUserId: _manager,
      expectedInspectionReportId: _report,
      expectedTargetQuantity: 95,
      expectedLotCode: 'WF01-06',
    );
    expect(result.stockedAt, DateTime.parse(_started));
    expect(result.assignment.isAssigned, isTrue);
    expect(result.assignment.startedAt, isNull);
  });
  test('CT-02 exact Assign POST confirmed and duplicate blocked', () async {
    final be = _Backend();
    final client = MockClient(be.handle);
    addTearDown(client.close);
    final svc = CrabLotStockingService(
      session: _session,
      api: CloudApiClient(client: client),
    );
    addTearDown(svc.dispose);
    final lot = FarmingBatchRecord.fromJson(_lotJson());
    await svc.loadDetails(_lot);
    const req = AssignCrabLotStockingRequest(
      staffUserId: _staff,
      farmingAreaId: _area,
      expectedLotVersion: 1,
      notes: ' fixture ',
    );
    Future<CrabLotStockingExecutionResult> assign() => svc.assignStocking(
      lot,
      req,
      expectedScopeGeneration: svc.scopeGeneration,
      expectedInspectionReportId: _report,
      expectedTargetQuantity: 95,
    );
    final result = await assign();
    expect(result.status, CrabLotStockingExecutionStatus.confirmed);
    expect(result.operation!.lotConcurrencyVersion, 2);
    expect(result.operation!.stockedAt, isNull);
    expect(svc.stateFor(_lot).details!.assignment.isAssigned, isTrue);
    expect((await assign()).status, CrabLotStockingExecutionStatus.rejected);
    expect(be.posts, 1);
  });
}
