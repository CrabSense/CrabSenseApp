import 'dart:async';
import 'dart:convert';

import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/auth_session_store.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_auth_service.dart';
import 'package:flutter_test/flutter_test.dart';

const manager = AuthUser(
    id: 'u', email: 'u@example.org', displayName: 'u', role: 'FarmManager');
const a = FarmSummary(id: 'a', code: 'A', name: 'A');
const b = FarmSummary(id: 'b', code: 'B', name: 'B');

class _Store extends Fake implements AuthSessionStore {
  AuthSession? value;
  @override
  Future<({AuthSession session, String? username})?> load() async =>
      value == null ? null : (session: value!, username: 'u');
  @override
  Future<void> clearTokensKeepUsername() async {
    value = null;
  }

  @override
  Future<void> save(AuthSession session, {String? username}) async {
    value = session;
  }
}

class _Api extends Fake implements CloudApiClient {
  List<FarmSummary> areas = [a];
  int? failure;
  final ready = Completer<void>();
  @override
  Future<AuthMePayload> authMe(String token) async {
    if (failure != null) throw CloudApiException('denied', statusCode: failure);
    return AuthMePayload(user: manager, farms: areas, isOrgAdmin: false);
  }

  @override
  Future<({String token, String? refreshToken, AuthUser? user})> refresh(
      String token) async {
    await ready.future;
    return (token: 'renewed', refreshToken: 'rotated', user: manager);
  }
}

void main() {
  late _Api api;
  late _Store store;
  late CloudAuthService auth;

  setUp(() {
    LiveSession.current = null;
    api = _Api();
    final payload = base64Url.encode(utf8.encode(jsonEncode({
      'exp':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000
    })));
    store = _Store()
      ..value = AuthSession(
          token: 'test.$payload.test',
          refreshToken: 'refresh',
          user: manager,
          farms: const [a, b],
          selectedFarm: b,
          isOrgAdmin: false);
    auth = CloudAuthService(client: api, store: store);
  });

  test('403 never opens a cached dashboard', () async {
    api.failure = 403;
    expect(await auth.restorePersistedSession(), isNull);
    expect(store.value, isNull);
  });
  test('a network outage allows a valid cached selection', () async {
    api.failure = 503;
    expect((await auth.restorePersistedSession())?.selectedFarm, b);
  });
  test('manager without assignments cannot open a placeholder area', () async {
    api.areas = [];
    expect(await auth.restorePersistedSession(), isNull);
    expect(store.value, isNull);
  });
  test('keep an assigned area and drop a removed assignment', () async {
    api.areas = [a, b];
    expect((await auth.restorePersistedSession())?.selectedFarm, b);
    api.areas = [a];
    expect((await auth.restorePersistedSession())?.selectedFarm, a);
    expect(store.value?.farms, [a]);
  });
  test('late refresh must not recreate the signed-out session', () async {
    final pending = auth.refreshSession(store.value!);
    await auth.clearSession();
    api.ready.complete();
    expect(await pending, isNull);
    expect(LiveSession.current, isNull);
    expect(store.value, isNull);
  });
  test('whitespace-only passwords are rejected before network calls', () async {
    expect((await auth.signIn(username: 'u', password: '  ')).errorMessage,
        'Vui lòng nhập mật khẩu.');
  });
}
