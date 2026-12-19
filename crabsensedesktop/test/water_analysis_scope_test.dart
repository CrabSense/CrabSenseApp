import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:crab_farm_monitor_desktop/services/water_bench_monitor_service.dart';

const a = FarmSummary(
    id: '11111111-1111-1111-1111-111111111111', code: 'A', name: 'A');
const b = FarmSummary(
    id: '22222222-2222-2222-2222-222222222222', code: 'B', name: 'B');
const x = FarmSummary(
    id: '33333333-3333-3333-3333-333333333333', code: 'X', name: 'X');
const session = AuthSession(
    token: 'test',
    user: AuthUser(
        id: 'm', email: '', displayName: 'M', role: UserRoles.farmManager),
    farms: [a, b],
    selectedFarm: a,
    isOrgAdmin: false,
    allAreasSelected: true);

void main() {
  setUpAll(
      () => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));
  test('all-area overview uses assigned area GETs only', () async {
    final requests = <http.Request>[];
    final service = WaterBenchMonitorService(client: MockClient((r) async {
      requests.add(r);
      final data = r.url.path.endsWith('/station') ? null : [];
      return http.Response(jsonEncode({'success': true, 'data': data}), 200);
    }));
    addTearDown(service.dispose);
    await service.overviewForArea(session, a);
    await service.overviewForArea(session, b);
    expect(requests, hasLength(4));
    expect(requests.every((r) => r.method == 'GET'), isTrue);
    expect(requests.where((r) => r.headers['x-farm-id'] == a.id), hasLength(2));
    expect(requests.where((r) => r.headers['x-farm-id'] == b.id), hasLength(2));
    await expectLater(
        service.overviewForArea(session, x), throwsA(isA<CloudApiException>()));
    await expectLater(
        service.overview(session), throwsA(isA<CloudApiException>()));
    expect(requests, hasLength(4));
  });
}
