import 'dart:async';

import 'package:crabsensemobile/core/constants/api_constants.dart';
import 'package:crabsensemobile/core/network/interceptors/token_refresh_interceptor.dart';
import 'package:crabsensemobile/features/authentication/data/datasources/auth_local_data_source.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AuthLocalDataSourceImpl store;
  late Dio dio;
  late int refreshes;
  late int reads;
  late int status;
  late String role;
  late Completer<void> started;
  late Completer<void> resume;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    store = AuthLocalDataSourceImpl(
      secureStorage: const FlutterSecureStorage(),
    );
    await store.saveAccessToken('old');
    await store.saveRefreshToken('original');
    dio = Dio();
    reads = refreshes = 0;
    status = 200;
    role = 'FarmStaff';
    started = Completer<void>();
    resume = Completer<void>();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path == ApiConstants.refreshToken) {
            refreshes++;
            if (!started.isCompleted) started.complete();
            await resume.future;
            if (status == 200) {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'data': {
                      'accessToken': 'new',
                      'refreshToken': 'rotated',
                      'user': {'id': 'staff', 'role': role},
                    },
                  },
                ),
              );
              return;
            }
          } else {
            reads++;
          }
          handler.reject(
            DioException(
              requestOptions: options,
              response: Response(
                requestOptions: options,
                statusCode: options.path == ApiConstants.refreshToken
                    ? status
                    : 401,
              ),
            ),
            true,
          );
        },
      ),
    );
    dio.interceptors.add(
      TokenRefreshInterceptor(
        localDataSource: store,
        dio: dio,
        logger: Logger(),
      ),
    );
    addTearDown(() => dio.close(force: true));
  });

  Future<void> rejected() async {
    await expectLater(
      dio
          .get(
            '/private',
            options: Options(headers: {'Authorization': 'Bearer old'}),
          )
          .timeout(const Duration(seconds: 3)),
      throwsA(isA<DioException>()),
    );
  }

  test(
    'a second 401 ends the retry and concurrent callers share one refresh',
    () async {
      final requests = [rejected(), rejected()];
      await started.future;
      await Future<void>.delayed(Duration.zero);
      resume.complete();
      await Future.wait(requests);
      expect(refreshes, 1);
      expect(reads, 4);
      expect(await store.getRefreshToken(), 'rotated');
    },
  );

  test('late refresh cannot overwrite a different login', () async {
    final request = rejected();
    await started.future;
    await store.clearAuthData();
    await store.saveAccessToken('other');
    await store.saveRefreshToken('other-refresh');
    resume.complete();
    await request;
    expect(await store.getAccessToken(), 'other');
    expect(reads, 1);
  });

  test(
    'opting out removes remembered tokens and only retains this run',
    () async {
      await store.configurePersistence(false);
      await store.saveAccessToken('ram-only');
      await store.saveRefreshToken('temporary');
      expect(await store.getAccessToken(), 'ram-only');
      final restarted = AuthLocalDataSourceImpl(
        secureStorage: const FlutterSecureStorage(),
      );
      await expectLater(restarted.getAccessToken(), throwsA(anything));
      await expectLater(restarted.getRefreshToken(), throwsA(anything));
      await store.clearAuthData();
      await expectLater(store.getAccessToken(), throwsA(anything));
    },
  );

  for (final scenario in ['revoked', 'wrong role', 'offline']) {
    test('refresh handles $scenario', () async {
      if (scenario == 'revoked') {
        status = 401;
      }
      if (scenario == 'wrong role') {
        role = 'FarmManager';
      }
      if (scenario == 'offline') {
        status = 503;
      }
      resume.complete();
      await rejected();
      expect(refreshes, 1);
      if (scenario == 'offline') {
        expect(await store.getRefreshToken(), 'original');
      } else {
        await expectLater(store.getRefreshToken(), throwsA(anything));
        await expectLater(store.getAccessToken(), throwsA(anything));
      }
    });
  }
}
