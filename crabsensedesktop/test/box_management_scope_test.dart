import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/box_management_service.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';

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

class Fixture {
  final requests = <Uri>[];
  Completer<http.Response>? pending;
  late final api = CloudApiClient(client: MockClient((request) async {
    requests.add(request.url);
    if (pending != null && request.url.path.endsWith('/farming-areas')) {
      final response = pending!;
      pending = null;
      return response.future;
    }
    return responseFor(request.url);
  }));

  http.Response responseFor(Uri uri) {
    final path = uri.path;
    final data = path.endsWith('/farming-areas')
        ? [
            for (final id in ['a', 'b', 'x']) {'id': id, 'name': id},
          ]
        : path.endsWith('/farming-rows')
            ? [
                for (final id in ['a', 'b', 'x'])
                  {'id': 'r$id', 'farmingAreaId': id, 'name': 'R$id'},
              ]
            : [
                for (final id in ['a', 'b', 'x'])
                  {
                    'id': 'box$id',
                    'boxCode': 'BOX-$id',
                    'farmingRowId': 'r$id',
                    'farmingAreaId': id,
                    'status': 'empty'
                  },
                {
                  'id': 'bad',
                  'boxCode': 'BAD',
                  'farmingRowId': 'ra',
                  'farmingAreaId': 'b'
                },
              ];
    return http.Response(jsonEncode({'data': data}), 200);
  }
}

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost'));

  test(
      'all and individual scopes include only assigned boxes and matching rows',
      () async {
    final fixture = Fixture();
    final service = BoxManagementService(session: session, api: fixture.api);
    await service.load();
    expect(service.error, isNull);
    expect(service.areas.map((a) => a.id), ['a', 'b']);
    expect(service.items.map((i) => i.box.id), ['boxa', 'boxb']);
    expect(service.kpi.total, 2);
    expect(fixture.requests.last.queryParameters, isEmpty);

    service.setAreaFilter('b');
    await _waitForLoad(service);
    expect(service.items.map((i) => i.box.id), ['boxb']);
    expect(service.rowsForFilter.map((r) => r.id), ['rb']);
    expect(fixture.requests.last.queryParameters['farmingAreaId'], 'b');

    service.setAreaFilter(null);
    await _waitForLoad(service);
    expect(service.items.length, 2);
    service.setAreaFilter('x');
    expect(service.areaFilterId, isNull);

    service.updateSession(
        session.copyWith(allAreasSelected: false, selectedFarm: a));
    await service.load();
    expect(service.items.map((i) => i.box.id), ['boxa']);
    service.setAreaFilter(null);
    expect(service.areaFilterId, 'a');
    service.dispose();
  });

  test('late responses cannot replace a newly selected area', () async {
    final fixture = Fixture();
    final pending = Completer<http.Response>();
    fixture.pending = pending;
    final service = BoxManagementService(session: session, api: fixture.api);
    final old = service.load();
    while (fixture.pending != null) {
      await Future<void>.delayed(Duration.zero);
    }
    service.updateSession(
        session.copyWith(allAreasSelected: false, selectedFarm: b));
    await service.load();
    pending.complete(
        fixture.responseFor(Uri.parse('http://localhost/api/farming-areas')));
    await old;
    expect(service.items.map((i) => i.box.id), ['boxb']);
    service.dispose();
  });
}

Future<void> _waitForLoad(BoxManagementService service) async {
  while (service.loading) {
    await Future<void>.delayed(Duration.zero);
  }
}
