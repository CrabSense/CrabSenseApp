import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:crab_farm_monitor_desktop/services/harvest_assignment_service.dart';

const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');
const session = AuthSession(
    token: 'test',
    user: AuthUser(
        id: 'm', email: '', displayName: 'M', role: UserRoles.farmManager),
    farms: [a, b],
    selectedFarm: a,
    isOrgAdmin: false,
    allAreasSelected: true);

class FakeApi extends CloudApiClient {
  final calls = <String>[];
  Completer<List<Map<String, dynamic>>>? pending;
  @override
  Future<List<Map<String, dynamic>>> fetchHarvestAssignments(String token,
      {required String farmingAreaId}) async {
    calls.add(farmingAreaId);
    if (pending != null) return pending!.future;
    return [
      {'id': 'task-a', 'farmingAreaId': 'a'},
      {'id': 'task-b', 'farmingAreaId': 'b'},
      {'id': 'foreign', 'farmingAreaId': 'x'},
    ];
  }
}

void main() {
  test('overview scopes each area and disallows writes in all-area mode',
      () async {
    final api = FakeApi();
    final svc = HarvestAssignmentService(session: session, api: api);
    expect((await svc.loadAssignedAreaOverview('a')).single['id'], 'task-a');
    expect((await svc.loadAssignedAreaOverview('b')).single['id'], 'task-b');
    await expectLater(
        svc.loadAssignedAreaOverview('x'), throwsA(isA<CloudApiException>()));
    expect(
        () => svc.createAssignment(
            farmingAreaId: 'a', assignedToUserId: 's', crabIds: ['c']),
        throwsA(isA<CloudApiException>()));
    expect(api.calls, ['a', 'b']);
  });

  test('late overview cannot survive a session change', () async {
    final api = FakeApi()..pending = Completer<List<Map<String, dynamic>>>();
    final svc = HarvestAssignmentService(session: session, api: api);
    final old = svc.loadAssignedAreaOverview('a');
    svc.updateSession(
        session.copyWith(selectedFarm: b, allAreasSelected: false));
    api.pending!.complete([
      {'id': 'old', 'farmingAreaId': 'a'}
    ]);
    await expectLater(old, throwsA(isA<CloudApiException>()));
  });
}
