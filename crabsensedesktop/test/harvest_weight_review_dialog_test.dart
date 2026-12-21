import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/screens/harvest/harvest_weight_review_dialog.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_sales_service.dart';

void main() {
  for (final approve in [true, false]) {
    testWidgets('Manager records a weight decision (approve: $approve)',
        (tester) async {
      dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080');
      const area = FarmSummary(id: 'area', code: 'A', name: 'Khu kiểm thử');
      const session = AuthSession(
        token: 'test',
        user: AuthUser(
            id: 'manager',
            email: '',
            displayName: 'Manager',
            role: UserRoles.farmManager),
        farms: [area],
        selectedFarm: area,
        isOrgAdmin: false,
      );
      var decisions = 0;
      final service = HarvestSalesService(
          session: session,
          api: CloudApiClient(
            client: MockClient((request) async {
              if (request.method == 'POST') {
                expect(request.url.path,
                    '/api/harvest-weight-reviews/review/decision');
                final decision = jsonDecode(request.body) as Map;
                expect(decision['approved'], approve);
                if (!approve) expect(decision['note'], 'Kiểm tra bì cân');
                decisions++;
                return http.Response('{"success":true}', 200);
              }
              expect(request.url.path, '/api/harvest-weight-reviews');
              return http.Response(
                  jsonEncode({
                    'success': true,
                    'data': [
                      if (decisions == 0)
                        {
                          'id': 'review',
                          'farmingAreaId': 'area',
                          'crabCode': 'CRAB-TEST',
                          'fromAssignment': true,
                          'referenceWeightGram': 200,
                          'firstWeightGram': 11,
                          'reweighedGram': 130,
                          'note': 'Mất càng'
                        },
                    ],
                  }),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }),
          ));
      addTearDown(service.dispose);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: HarvestWeightReviewDialog(service: service))));
      await tester.pumpAndSettle();
      expect(find.text('CRAB-TEST'), findsOneWidget,
          reason: tester
              .widgetList<Text>(find.byType(Text))
              .map((text) => text.data)
              .join(' | '));
      if (approve) {
        await tester.tap(find.widgetWithText(FilledButton, 'Duyệt cân nặng'));
      } else {
        await tester.tap(find.text('Yêu cầu cân lại'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Kiểm tra bì cân');
        await tester.tap(find.text('Gửi yêu cầu'));
      }
      await tester.pumpAndSettle();
      expect(decisions, 1);
      expect(find.text('Không có yêu cầu chờ duyệt.'), findsOneWidget);
    });
  }
}
