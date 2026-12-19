import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/models/farm_dashboard_overview.dart';
import '../lib/screens/all_assigned_areas_screen.dart';
import '../lib/services/cloud_api_client.dart';

const a = FarmSummary(id: 'area-a', code: 'A', name: 'Khu A');
const b = FarmSummary(id: 'area-b', code: 'B', name: 'Khu B');

FarmDashboardOverview overview(
        int? boxes, int? crabs, int? active, int? alerts) =>
    FarmDashboardOverview.fromCrabSense(
      totalBoxes: boxes,
      totalCrabs: crabs,
      activeBoxes: active,
      openAlerts: alerts,
      iotOnlinePercentage: null,
    );

void main() {
  setUp(
      () => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));

  test('totals sum verified counts and preserve unknown values', () {
    final totals = DashboardAreaTotals.fromOverviews([
      overview(10, 4, 3, 0),
      overview(20, 6, 5, 2),
    ]);
    expect([totals.boxes, totals.crabs, totals.activeBoxes, totals.openAlerts],
        [30, 10, 8, 2]);
    final partial = DashboardAreaTotals.fromOverviews([
      overview(10, null, 3, 0),
      overview(20, 6, 5, 2),
    ]);
    expect(partial.boxes, 30);
    expect(partial.crabs, isNull);
    expect(
        DashboardAreaTotals.fromOverviews([overview(10, 4, 3, 0), null]).boxes,
        isNull);
    expect(DashboardAreaTotals.fromOverviews([]).boxes, isNull);
  });

  testWidgets('dashboard shows totals and opens selected area', (tester) async {
    final requested = <String>[];
    final api = CloudApiClient(client: MockClient((request) async {
      final id = request.url.queryParameters['farmingAreaId']!;
      requested.add(id);
      final n = id == a.id ? 10 : 20;
      return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'totalBoxes': n,
              'totalCrabs': n ~/ 2,
              'activeBoxes': n ~/ 2,
              'openAlerts': 1,
            }
          }),
          200);
    }));
    FarmSummary? selected;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: AllAssignedAreasScreen(
        farms: const [a, b, a],
        token: 'token',
        api: api,
        dashboard: true,
        section: 'Dashboard',
        displayName: 'Lan',
        onSelect: (farm) => selected = farm,
        onDashboard: () {},
      ),
    )));
    await tester.pumpAndSettle();
    expect(requested, unorderedEquals(['area-a', 'area-b']));
    expect(find.text('30'), findsOneWidget);
    expect(find.text('Theo từng khu vực'), findsOneWidget);
    await tester.ensureVisible(find.text('Khu B'));
    await tester.tap(find.text('Vào khu').last);
    expect(selected?.id, b.id);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
