import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/models/auth_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_sales_service.dart';

const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');
const session = AuthSession(token: 'test',
  user: AuthUser(id: 'manager', email: '', displayName: 'Manager', role: UserRoles.farmManager),
  farms: [a, b], selectedFarm: a, isOrgAdmin: false, allAreasSelected: true);

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));
  http.Response ok(Object data) => http.Response(jsonEncode({'success': true, 'data': data}), 200);

  test('harvest totals and slips include assigned areas only; writes require one area', () async {
    final api = CloudApiClient(client: MockClient((req) async {
      final area = req.url.queryParameters['farmingAreaId'];
      if (req.url.path == '/api/harvest-vouchers') {
        return ok([
          for (final id in ['a', 'b', 'x'])
            {'id': 'v-$id', 'voucherCode': 'V-$id', 'farmingAreaId': id,
             'status': 'PendingApproval', 'createdBy': 'staff',
             'harvestDate': DateTime.now().toUtc().toIso8601String(), 'lines': []}
        ]);
      }
      if (req.url.path.endsWith('/overview')) return ok({'harvestableCount': area == 'a' ? 2 : 3});
      return ok([]);
    }));
    final svc = HarvestSalesService(session: session, api: api);
    addTearDown(svc.dispose);
    await svc.load();
    expect(svc.error, isNull);
    expect(svc.harvests.map((v) => v.id), unorderedEquals(['v-a', 'v-b']));
    expect(svc.harvestKpi.harvestable, 5);
    expect(svc.canManageHarvest, isFalse);
    expect(svc.canManageFrozen, isFalse);
    await expectLater(svc.approveHarvest('v-a'), throwsA(isA<CloudApiException>()));
    svc.updateSession(session.copyWith(selectedFarm: b, allAreasSelected: false));
    await svc.load();
    expect(svc.harvests.map((v) => v.id), ['v-b']);
    expect(svc.canManageHarvest, isTrue);
  });

  test('frozen overview filters each response to its assigned area', () async {
    final api = CloudApiClient(client: MockClient((req) async => ok([
      for (final id in ['a', 'b', 'x']) {'id': id, 'farmingAreaId': id}
    ])));
    final svc = HarvestSalesService(session: session, api: api);
    addTearDown(svc.dispose);
    final areas = await svc.loadAssignedFrozenOverview();
    expect(areas.map((v) => v.farm.id), ['a', 'b']);
    for (final area in areas) {
      expect(area.lots.map((v) => v['id']), [area.farm.id]);
      expect(area.transactions.map((v) => v['id']), [area.farm.id]);
      expect(area.balances.map((v) => v['id']), [area.farm.id]);
    }
  });
}
