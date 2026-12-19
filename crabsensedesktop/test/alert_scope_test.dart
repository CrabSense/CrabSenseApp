import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/alert_service.dart';
import '../lib/services/cloud_api_client.dart';
import 'qualified_live_water_test.dart' show session;

class FakeAlerts extends CloudApiClient {
  final requests = <Completer<List<Map<String, dynamic>>>>[];
  @override
  Future<List<Map<String, dynamic>>> fetchAlerts(String token,
      {String? farmingAreaId, String? boxId, bool activeOnly = true}) {
    final c = Completer<List<Map<String, dynamic>>>();
    requests.add(c);
    return c.future;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAlertHistory(String token,
          {String? farmingAreaId, int days = 30}) async =>
      [];
}

class PartialAlerts extends FakeAlerts {
  @override
  Future<List<Map<String, dynamic>>> fetchAlerts(String token,
          {String? farmingAreaId,
          String? boxId,
          bool activeOnly = true}) async =>
      [
        {'id': 'a', 'status': 'Active'},
        {'id': 'b', 'status': 'Active'}
      ];
  @override
  Future<void> acknowledgeAlert(String token, String alertId,
      {String? userId, String? note}) async {
    if (alertId == 'b')
      throw CloudApiException('already closed', statusCode: 409);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAlertHistory(String token,
          {String? farmingAreaId, int days = 30}) async =>
      throw CloudApiException('unavailable', statusCode: 503);
}

void main() {
  test(
      'a history error leaves active rows usable and bulk keeps failed selection',
      () async {
    final svc = AlertService(session: session, api: PartialAlerts());
    addTearDown(svc.dispose);
    await svc.load();
    expect(svc.historyError, isNotNull);
    expect(svc.alerts.length, 2);
    svc.toggleCheckAll(['a', 'b']);
    await svc.acknowledgeChecked();
    expect(svc.checked, {'b'});
    expect(svc.batchResult, contains('Thành công: 1'));
    expect(svc.batching, isFalse);
  });

  test(
      'coalesce polling, ignore stale session, identify replacement at equal count',
      () async {
    final api = FakeAlerts(), svc = AlertService(session: session, api: api);
    addTearDown(svc.dispose);
    final old = svc.load();
    expect(identical(old, svc.load()), isTrue);
    await Future<void>.delayed(Duration.zero);
    svc.updateSession(session);
    final fresh = svc.load();
    await Future<void>.delayed(Duration.zero);
    api.requests.last.complete([
      {'id': 'new', 'status': 'Active'}
    ]);
    await fresh;
    api.requests.first.complete([
      {'id': 'old'}
    ]);
    await old;
    expect(svc.alerts.single.id, 'new');
    final poll = svc.load(silent: true);
    await Future<void>.delayed(Duration.zero);
    api.requests.last.complete([
      {'id': 'next', 'status': 'Active'}
    ]);
    await poll;
    expect(svc.newCount, 1);
    final denied = svc.load(silent: true);
    await Future<void>.delayed(Duration.zero);
    api.requests.last
        .completeError(CloudApiException('denied', statusCode: 403));
    await denied;
    expect(svc.alerts, isEmpty);
  });
}
