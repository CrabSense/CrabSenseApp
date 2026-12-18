import 'dart:async';
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_test/flutter_test.dart';

import '../lib/models/auth_models.dart';
import '../lib/models/production_models.dart';
import '../lib/services/area_management_service.dart';
import '../lib/services/cloud_api_client.dart';

class _AreasApi {
  final requests = <Completer<http.Response>>[];
  late final client = CloudApiClient(client: MockClient((request) {
    final response = Completer<http.Response>();
    requests.add(response);
    return response.future;
  }));
  void complete(int index) {
    requests[index].complete(http.Response(
        jsonEncode({
          'data': [
            {'id': 'a', 'name': 'A', 'boxCount': 3},
            {'id': 'b', 'name': 'B', 'boxCount': 5},
            {'id': 'x', 'name': 'X', 'boxCount': 9},
          ]
        }),
        200));
  }
}

const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');
const session = AuthSession(
  token: 'token',
  user: AuthUser(
      id: 'u', email: '', displayName: 'Manager', role: UserRoles.farmManager),
  farms: [a, b],
  selectedFarm: a,
  isOrgAdmin: false,
  allAreasSelected: true,
);

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost'));
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost'));
  test('all and individual scopes only include assigned areas and totals',
      () async {
    final api = _AreasApi();
    final service = AreaManagementService(session: session, api: api.client);
    final all = service.load();
    await Future<void>.delayed(Duration.zero);
    api.complete(0);
    await all;
    expect(service.areas.map((a) => a.id), ['a', 'b']);
    expect(service.summary.totalBoxes, 8);
    expect(
        () => service.loadAreaDetail('x'), throwsA(isA<CloudApiException>()));

    service.updateSession(
        session.copyWith(allAreasSelected: false, selectedFarm: b));
    final single = service.load();
    await Future<void>.delayed(Duration.zero);
    api.complete(1);
    await single;
    expect(service.areas.map((a) => a.id), ['b']);
    expect(service.summary.totalBoxes, 5);
    service.dispose();
  });

  test('old response cannot overwrite a new scope', () async {
    final api = _AreasApi();
    final service = AreaManagementService(session: session, api: api.client);
    final old = service.load();
    await Future<void>.delayed(Duration.zero);
    service.updateSession(
        session.copyWith(allAreasSelected: false, selectedFarm: b));
    final newer = service.load();
    await Future<void>.delayed(Duration.zero);
    api.complete(1);
    await newer;
    api.complete(0);
    await old;
    expect(service.areas.map((a) => a.id), ['b']);
    service.dispose();
  });
}
