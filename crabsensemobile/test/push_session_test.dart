import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/authentication/data/datasources/auth_local_data_source.dart';
import 'package:crabsensemobile/features/notifications/data/datasources/notification_history_local_data_source.dart';
import 'package:crabsensemobile/shared/services/notification_service.dart';
import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';

class _Auth extends Fake implements AuthLocalDataSource {}

class _History extends Fake implements NotificationHistoryLocalDataSource {}

class _Granted extends Fake implements NotificationSettings {
  @override
  AuthorizationStatus get authorizationStatus => AuthorizationStatus.authorized;
}

class _Messaging extends Fake implements FirebaseMessaging {
  final refresh = StreamController<String>();
  @override
  Stream<String> get onTokenRefresh => refresh.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getToken)
      return Future<String?>.value('synthetic-device');
    if (invocation.memberName == #requestPermission)
      return Future<NotificationSettings>.value(_Granted());
    return super.noSuchMethod(invocation);
  }
}

class _Local extends Fake implements FlutterLocalNotificationsPlugin {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #initialize) return Future<bool?>.value(true);
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'FCM waits for login, unbinds before logout and can bind a different user',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final messaging = _Messaging();
      final logger = Logger(level: Level.off);
      final api = ApiClient(logger: logger, authLocalDataSource: _Auth());
      final requests = <RequestOptions>[];
      api.dio.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true},
              ),
            );
          },
        ),
      );
      var access = '';
      final service = NotificationServiceImpl(
        logger: logger,
        apiClient: api,
        secureStorage: const FlutterSecureStorage(),
        historyDataSource: _History(),
        readAccessToken: () async => access,
        firebaseMessaging: messaging,
        localNotifications: _Local(),
      );
      addTearDown(service.dispose);
      addTearDown(messaging.refresh.close);
      await service.initialize();
      expect(requests, isEmpty);
      access = 'first';
      await service.bindSession();
      await service.unbindSession();
      messaging.refresh.add('rotated-after-logout');
      await pumpEventQueue();
      expect(requests.map((r) => r.method), ['POST', 'POST']);
      expect(requests.last.uri.path, '/api/notifications/register/release');
      expect(
        requests.last.data['removalKey'],
        requests.first.data['removalKey'],
      );
      expect(requests.last.headers.containsKey('Authorization'), isFalse);
      access = 'second';
      await service.bindSession();
      expect(requests.last.method, 'POST');
      expect(requests.last.headers['Authorization'], 'Bearer second');
      expect(requests.first.headers['Authorization'], 'Bearer first');
      for (final request in requests) {
        expect(request.uri.path, startsWith('/api/notifications/register'));
        expect(request.extra['skipSensitiveLogging'], isTrue);
      }
    },
  );
  test(
    'offline release survives restart and never uses the next account JWT',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final messaging = _Messaging();
      final logger = Logger(level: Level.off);
      final api = ApiClient(logger: logger, authLocalDataSource: _Auth());
      addTearDown(messaging.refresh.close);
      var offline = false;
      var access = 'first';
      final requests = <RequestOptions>[];
      api.dio.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            if (offline) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.connectionError,
                ),
              );
            } else {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'success': true},
                ),
              );
            }
          },
        ),
      );
      NotificationServiceImpl instance() => NotificationServiceImpl(
        logger: logger,
        apiClient: api,
        secureStorage: storage,
        historyDataSource: _History(),
        readAccessToken: () async => access,
        firebaseMessaging: messaging,
        localNotifications: _Local(),
      );
      final first = instance();
      await first.initialize();
      final key = requests.single.data['removalKey'] as String;
      final digest =
          'push-v1:${sha256.convert(ascii.encode(key)).toString().toUpperCase()}';
      expect(await acceptsPush(storage, digest), isTrue);
      offline = true;
      await first.unbindSession();
      expect(await acceptsPush(storage, digest), isFalse);
      first.dispose();
      access = 'second';
      offline = false;
      final second = instance();
      addTearDown(second.dispose);
      await second.initialize();
      expect(requests.last.data['removalKey'], isNot(key));
      expect(requests.last.headers['Authorization'], 'Bearer second');
      final releases = requests
          .where((r) => r.path.endsWith('/release'))
          .toList();
      expect(releases, hasLength(2));
      for (final r in releases) {
        expect(r.data, {'removalKey': key});
        expect(r.headers.containsKey('Authorization'), isFalse);
      }
      expect(await acceptsPush(storage, digest), isFalse);
    },
  );
}
