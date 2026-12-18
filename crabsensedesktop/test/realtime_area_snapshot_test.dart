import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:crab_farm_monitor_desktop/services/realtime_area_snapshot.dart';

const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');
const session = AuthSession(
    token: 'test',
    user: AuthUser(
        id: 'u',
        email: '',
        displayName: 'Manager',
        role: UserRoles.farmManager),
    farms: [a, b],
    selectedFarm: a,
    isOrgAdmin: false,
    allAreasSelected: true);

class FakeApi extends CloudApiClient {
  final calls = <String?>[];
  @override
  Future<List<Map<String, dynamic>>> fetchIotLive(String token,
      {String? farmingAreaId}) async {
    calls.add(farmingAreaId);
    final now = DateTime.now().toUtc();
    Map<String, dynamic> row(String id, String area, String device, int age) =>
        {
          'sensorId': id,
          'farmingAreaId': area,
          'deviceCode': device,
          'deviceStatus': 'Online',
          'status': 'Online',
          'isActive': true,
          'dataQuality': 'Realtime',
          'sensorType': 'pH',
          'unit': 'pH',
          'latestValue': 7,
          'latestMeasuredAt':
              now.subtract(Duration(seconds: age + 1)).toIso8601String(),
          'lastReceivedAt':
              now.subtract(Duration(seconds: age)).toIso8601String(),
        };
    return [
      row('s1', 'a', 'c1', 0),
      row('s2', 'a', 'c1', 90),
      row('s3', 'b', 'c2', 0),
      {...row('invalid', 'a', 'c1', 0), 'isActive': false}
    ];
  }
}

void main() {
  test(
      'area snapshots isolate sensors and controllers and distinguish stale samples',
      () async {
    final api = FakeApi();
    final reader = RealtimeAreaReader(api: api);
    final first = await reader.read(session, 'a');
    final second = await reader.read(session, 'b');
    expect(first.sensorCount, 2);
    expect(first.liveCount, 1);
    expect(first.controllerCount, 1);
    expect(second.sensorCount, 1);
    expect(api.calls, ['a', 'b']);
    await expectLater(reader.read(session, 'x'), throwsStateError);
    expect(api.calls, hasLength(2));
  });
}
