import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/alert_service.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';

const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');
const session = AuthSession(
    token: 'test',
    user: AuthUser(
        id: 'm', email: '', displayName: 'M', role: UserRoles.farmManager),
    farms: [a, b],
    selectedFarm: a,
    isOrgAdmin: false);

class ScopedApi extends CloudApiClient {
  final calls = <String?>[];
  @override
  Future<List<Map<String, dynamic>>> fetchAlerts(String token,
      {String? farmingAreaId, String? boxId, bool activeOnly = true}) async {
    calls.add(farmingAreaId);
    if (farmingAreaId == 'b')
      throw CloudApiException('denied', statusCode: 403);
    return [
      {'id': 'a1', 'farmingAreaId': 'a', 'status': 'Active'},
      {'id': 'b1', 'farmingAreaId': 'b', 'status': 'Active'},
      {'id': 'unknown', 'status': 'Active'},
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAlertHistory(String token,
          {String? farmingAreaId, int days = 30}) async =>
      [];
}

void main() {
  test('strict area snapshots reject foreign rows and clear on denial',
      () async {
    final api = ScopedApi();
    final service = AlertService(session: session, api: api, strictArea: true);
    addTearDown(service.dispose);
    await service.load();
    expect(service.alerts.map((a) => a.id), ['a1']);
    service.updateSession(session.copyWith(selectedFarm: b));
    await service.load();
    expect(service.alerts, isEmpty);
    expect(service.error, isNotNull);
    expect(api.calls, ['a', 'b']);
  });
}
