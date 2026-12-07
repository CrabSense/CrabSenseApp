import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/notification_center_service.dart';
import '../lib/widgets/notifications/notification_center_panel.dart';

void main() {
  testWidgets('Manager sees staff outcomes as informational notifications',
      (tester) async {
    dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080');
    const farm = FarmSummary(id: 'area-a', code: 'A', name: 'A');
    const session = AuthSession(
      token: 'test',
      user: AuthUser(
        id: 'manager',
        email: '',
        displayName: 'Manager',
        role: UserRoles.farmManager,
      ),
      farms: [farm],
      selectedFarm: farm,
      isOrgAdmin: false,
    );
    const death = 'Nhân viên đã ghi nhận cua C-01 chết tại hộp BOX-0001.';
    const harvest = 'Staff đã thu hoạch 1 cua. Phiếu HAR-001.';
    const pending = 'Nhân viên báo cua chết tại hộp BOX-0002. Cần xác nhận.';
    const notifications = [
      {
        'id': 'death',
        'typeCode': 'mortality_recorded',
        'title': 'Đã ghi nhận cua chết',
        'body': death,
        'createdAt': '2026-12-07T03:00:00Z',
      },
      {
        'id': 'harvest',
        'typeCode': 'direct_harvest_recorded',
        'title': 'Đã ghi nhận thu hoạch',
        'body': harvest,
        'createdAt': '2026-12-07T02:59:00Z',
      },
      {
        'id': 'pending',
        'typeCode': 'mortality_pending',
        'title': 'Báo cáo cua chết',
        'body': pending,
        'createdAt': '2026-12-07T02:58:00Z',
      },
    ];
    final readPaths = <String>[];
    final openedDeathBoxes = <String>[];
    final client = CloudApiClient(client: MockClient((request) async {
      if (request.method == 'PATCH') readPaths.add(request.url.path);
      return http.Response(
        jsonEncode({
          'success': true,
          'data': request.method == 'GET' ? notifications : null,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }));
    final service = NotificationCenterService(session: session, api: client);
    addTearDown(service.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showNotificationCenter(
              context,
              service,
              onOpenDeathBox: openedDeathBoxes.add,
            ),
            child: const Text('Open inbox'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open inbox'));
    await tester.pumpAndSettle();

    expect(find.text('Đã ghi nhận cua chết'), findsOneWidget);
    expect(find.text('Đã ghi nhận thu hoạch'), findsOneWidget);
    expect(service.unreadCount, 3);

    await tester.tap(find.text(death));
    await tester.pumpAndSettle();
    await tester.tap(find.text(harvest));
    await tester.pumpAndSettle();
    expect(find.text('Thông báo'), findsOneWidget);
    expect(openedDeathBoxes, isEmpty);
    expect(service.unreadCount, 1);
    expect(readPaths, [
      '/api/notifications/death/read',
      '/api/notifications/harvest/read',
    ]);

    await tester.tap(find.text(pending));
    await tester.pumpAndSettle();
    expect(openedDeathBoxes, ['BOX-0002']);
    expect(find.text('Thông báo'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
