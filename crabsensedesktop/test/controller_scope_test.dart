import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:crab_farm_monitor_desktop/services/controller_service.dart';

const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');
const session = AuthSession(
  token: 'test',
  user: AuthUser(
      id: 'u', email: '', displayName: 'Manager', role: UserRoles.farmManager),
  farms: [a, b],
  selectedFarm: a,
  isOrgAdmin: false,
  allAreasSelected: true,
);

http.Response response() => http.Response(
    jsonEncode({
      'data': [
        {
          'id': '1',
          'deviceCode': 'Z',
          'farmingAreaId': 'a',
          'status': 'online'
        },
        {
          'id': '2',
          'deviceCode': 'A',
          'farmingAreaId': 'a',
          'status': 'offline'
        },
        {'id': '3', 'deviceCode': 'B', 'farmingAreaId': 'b'},
      ]
    }),
    200);

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost'));

  test('overview reads only assigned area and rejects unassigned areas',
      () async {
    final requests = <Uri>[];
    final service = ControllerService(
        session: session,
        api: CloudApiClient(
          client: MockClient((request) async {
            requests.add(request.url);
            return response();
          }),
        ));
    addTearDown(service.dispose);
    expect((await service.readAreaControllers('a')).map((d) => d.deviceCode),
        ['A', 'Z']);
    expect((await service.readAreaControllers('b')).map((d) => d.id), ['3']);
    await expectLater(service.readAreaControllers('x'), throwsStateError);
    expect(requests.map((u) => u.queryParameters['farmingAreaId']), ['a', 'b']);
    expect(service.items, isEmpty);
  });

  test('pending overview response is discarded after scope changes', () async {
    final pending = Completer<http.Response>();
    final started = Completer<void>();
    final service = ControllerService(
        session: session,
        api: CloudApiClient(
          client: MockClient((request) async {
            started.complete();
            return pending.future;
          }),
        ));
    addTearDown(service.dispose);
    final old = service.readAreaControllers('a');
    await started.future;
    service.updateSession(
        session.copyWith(allAreasSelected: false, selectedFarm: b));
    pending.complete(response());
    await expectLater(old, throwsStateError);
  });
}
