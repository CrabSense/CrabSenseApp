import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:crab_farm_monitor_desktop/services/crab_service.dart';

const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');
const session = AuthSession(
  token: 'test',
  user: AuthUser(id: 'u', email: '', displayName: 'Manager', role: UserRoles.farmManager),
  farms: [a, b], selectedFarm: a, isOrgAdmin: false, allAreasSelected: true,
);

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost'));

  test('all and individual scopes aggregate only assigned crabs', () async {
    final requests = <Uri>[];
    final api = CloudApiClient(client: MockClient((request) async {
      requests.add(request.url);
      final path = request.url.path;
      final data = path == '/api/crabs'
          ? [
              for (final id in ['a', 'b', 'x'])
                {'id': 'crab-$id', 'farmingAreaId': id, 'crabCode': 'C-$id',
                 'status': 'alive', 'weightGram': 100}
            ]
          : <dynamic>[];
      return http.Response(jsonEncode({'data': data}), 200);
    }));
    final service = CrabService(session: session, api: api);
    addTearDown(service.dispose);
    await service.load();
    expect(service.error, isNull);
    expect(service.crabs.map((c) => c.id), unorderedEquals(['crab-a', 'crab-b']));
    expect(service.summary.total, 2);
    expect(service.canManageCurrentArea, isFalse);
    expect(requests.where((u) => u.path == '/api/crabs')
        .map((u) => u.queryParameters['farmingAreaId']), [null]);
    service.updateSession(session.copyWith(allAreasSelected: false, selectedFarm: b));
    await service.load();
    expect(service.crabs.map((c) => c.id), ['crab-b']);
    expect(service.summary.total, 1);
    expect(service.canManageCurrentArea, isTrue);
    service.updateSession(session);
    await service.load();
    expect(service.summary.total, 2);
  });

  test('late all-area response cannot replace selected area', () async {
    final pending = Completer<http.Response>();
    final started = Completer<void>();
    final api = CloudApiClient(client: MockClient((request) async {
      if (request.url.path == '/api/crabs' &&
          !request.url.queryParameters.containsKey('farmingAreaId')) {
        if (!started.isCompleted) started.complete();
        return pending.future;
      }
      final data = request.url.path == '/api/crabs'
          ? [{'id': 'crab-b', 'farmingAreaId': 'b', 'status': 'alive'}]
          : <dynamic>[];
      return http.Response(jsonEncode({'data': data}), 200);
    }));
    final service = CrabService(session: session, api: api);
    addTearDown(service.dispose);
    final old = service.load();
    await started.future;
    service.updateSession(session.copyWith(allAreasSelected: false, selectedFarm: b));
    await service.load();
    pending.complete(http.Response(jsonEncode({'data': [
      {'id': 'crab-a', 'farmingAreaId': 'a', 'status': 'alive'}
    ]}), 200));
    await old;
    expect(service.crabs.map((c) => c.id), ['crab-b']);
  });
  test('lot-specific read includes newly placed crabs without using the list cache', () async {
    var visible = false;
    final api = CloudApiClient(client: MockClient((request) async {
      expect(request.url.path, '/api/crabs');
      expect(request.url.queryParameters['crabLotId'], 'lot-a');
      expect(request.url.queryParameters['farmingAreaId'], isNull);
      return http.Response(jsonEncode({'data': [
        if (visible)
          {'id': 'placed', 'crabLotId': 'lot-a', 'boxId': 'box1', 'farmingAreaId': 'a'},
        {'id': 'planned', 'crabLotId': 'lot-a', 'farmingAreaId': 'a'},
        {'id': 'other', 'crabLotId': 'lot-b', 'boxId': 'box2', 'farmingAreaId': 'b'},
        {'id': 'out-of-scope', 'crabLotId': 'lot-a', 'boxId': 'box3', 'farmingAreaId': 'x'},
      ]}), 200);
    }));
    final service = CrabService(session: session, api: api);
    addTearDown(service.dispose);
    expect(await service.loadPlacedCrabsForLot('lot-a'), isEmpty);
    visible = true;
    expect((await service.loadPlacedCrabsForLot('lot-a')).map((crab) => crab.id),
        ['placed']);
    expect(service.crabs, isEmpty);
  });

}
