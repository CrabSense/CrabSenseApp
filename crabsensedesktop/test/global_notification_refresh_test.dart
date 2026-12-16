import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/notification_center_service.dart';

void main() {
  test('Unread notifications update while AI suggestions are loading', () async {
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
    final aiResponse = Completer<http.Response>();
    var notificationRequests = 0;
    http.Response ok(Object data) => http.Response(
          jsonEncode({'success': true, 'data': data}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
    final api = CloudApiClient(client: MockClient((request) async {
      if (request.url.path == '/api/notifications/me') {
        notificationRequests++;
        return ok([
          for (var i = 0; i < notificationRequests; i++)
            {'id': 'notification-$i', 'title': 'Báo cáo', 'body': 'Lô cua'},
        ]);
      }
      if (request.url.path == '/api/harvest-assignments/ai-candidates') {
        return aiResponse.future;
      }
      throw StateError('Unexpected request');
    }));
    final center = NotificationCenterService(session: session, api: api);
    addTearDown(center.dispose);

    await center.load(silent: true);
    expect(center.unreadCount, 1);
    await center.load(silent: true);
    expect(center.unreadCount, 2);

    aiResponse.complete(ok([]));
    await Future<void>.delayed(Duration.zero);
    expect(center.unreadCount, 2);
  });
}