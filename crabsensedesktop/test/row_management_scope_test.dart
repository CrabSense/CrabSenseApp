import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:crab_farm_monitor_desktop/services/row_management_service.dart';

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
    final data = uri.path.endsWith('/farming-areas')
        ? [
            for (final id in ['a', 'b', 'x']) {'id': id, 'name': id},
          ]
        : [
            for (final id in ['a', 'b', 'x'])
              {
                'id': 'r$id',
                'farmingAreaId': id,
                'name': 'R$id',
                'boxCount': 3
              },
          ];
    return http.Response(jsonEncode({'data': data}), 200);
  }
}

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost'));

  test('all and individual scopes show only assigned rows and totals',
      () async {
    final fixture = Fixture();
    final service = RowManagementService(session: session, api: fixture.api);
    await service.load();
    expect(service.error, isNull);
    expect(service.areas.map((a) => a.id), ['a', 'b']);
    expect(service.items.map((r) => r.rowId), ['ra', 'rb']);
    expect(service.summary.totalBoxes, 6);
    service.setAreaFilter('b');
    await waitForLoad(service);
    expect(service.items.map((r) => r.rowId), ['rb']);
    expect(fixture.requests.last.queryParameters['farmingAreaId'], 'b');
    service.setAreaFilter(null);
    await waitForLoad(service);
    expect(service.items.length, 2);
    service.setAreaFilter('x');
    expect(service.areaFilterId, isNull);
    service.updateSession(
        session.copyWith(allAreasSelected: false, selectedFarm: a));
    await service.load();
    expect(service.items.map((r) => r.rowId), ['ra']);
    service.setAreaFilter(null);
    expect(service.areaFilterId, 'a');
    service.dispose();
  });

  test('late response cannot overwrite new scope', () async {
    final fixture = Fixture();
    final pending = Completer<http.Response>();
    fixture.pending = pending;
    final service = RowManagementService(session: session, api: fixture.api);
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
    expect(service.items.map((r) => r.rowId), ['rb']);
    service.dispose();
  });
}

Future<void> waitForLoad(RowManagementService service) async {
  while (service.loading) {
    await Future<void>.delayed(Duration.zero);
  }
}
