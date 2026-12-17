import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/core/constants/api_constants.dart';
import 'package:crabsensemobile/features/alert/data/repositories/alert_delivery.dart';
import 'package:crabsensemobile/features/alert/data/repositories/alerts_command_repository_impl.dart';
import 'package:crabsensemobile/features/alert/domain/models/alerts_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:dio/dio.dart';

class Api extends Fake implements ApiClient {
  String status = 'Active';
  final calls = <String>[];
  Object? body;
  bool offline = false;
  final alertQueries = <Map<String, dynamic>>[];
  final pages = <int, List<String>>{};
  Response<T> reply<T>(String path, Object data) {
    final req = RequestOptions(path: path);
    if (offline)
      throw DioException(
        requestOptions: req,
        type: DioExceptionType.connectionError,
      );
    return Response<T>(
      requestOptions: req,
      statusCode: 200,
      data: {'data': data} as T,
    );
  }

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path == ApiConstants.farmingAreas) {
      return reply<T>(path, [{'id': 'area', 'name': 'A'}]);
    }
    final query = queryParameters ?? const <String, dynamic>{};
    alertQueries.add(query);
    final ids = pages[query['page']] ?? ['one'];
    return reply<T>(path, [
      for (final id in ids) {'id': id, 'status': status},
    ]);
  }
  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add('POST $path');
    return reply<T>(path, {'id': 'one', 'status': 'InProgress'});
  }

  @override
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    calls.add('PATCH $path');
    body = data;
    return reply<T>(path, {'id': 'one', 'status': 'Resolved'});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('append the next alert page in the same scope without duplicates', () async {
    final api = Api();
    api.pages[1] = List.generate(20, (index) => 'alert-$index');
    api.pages[2] = ['alert-19', 'alert-20'];
    final repo = AlertsCommandRepositoryImpl(
      api: api,
      currentUser: () async => 'owner',
    );

    final first = await repo.getAlertsSummary(farmingAreaId: 'area');
    expect(first.page, 1);
    expect(first.hasMore, isTrue);

    final next = await repo.loadMore(first);
    expect(next.page, 2);
    expect(next.hasMore, isFalse);
    expect(next.allAlerts.map((alert) => alert.id).toSet(), hasLength(21));
    expect(next.allAlerts, hasLength(21));
    expect(api.alertQueries.map((query) => query['page']), [1, 2]);
    expect(api.alertQueries.last['farmingAreaId'], 'area');
    expect(api.alertQueries.last['to'], api.alertQueries.first['to']);
  });
  test('Vietnam today and inclusive custom calendar dates', () {
    final now = DateTime.utc(2026, 12, 31, 17);
    expect(historyWindow(now, 1)['from'], now.toIso8601String());
    expect(
      historyWindow(
        now,
        1,
        start: DateTime(2026, 12, 30),
        end: DateTime(2026, 12, 31),
      )['to'],
      now.toIso8601String(),
    );
  });
  test('HTTP denials and conflicts are never queued', () {
    for (final status in [400, 401, 403, 404, 409]) {
      final req = RequestOptions(path: '/alerts');
      expect(
        alertOffline(
          DioException(
            requestOptions: req,
            type: DioExceptionType.badResponse,
            response: Response<void>(requestOptions: req, statusCode: status),
          ),
        ),
        isFalse,
      );
    }
  });
  test(
    'process has distinct endpoint and read-all does not acknowledge incidents',
    () async {
      final api = Api();
      final repo = AlertsCommandRepositoryImpl(
        api: api,
        currentUser: () async => 'owner',
      );
      await repo.getAlertsSummary(farmingAreaId: 'area');
      final result = await repo.startProgress(
        'one',
        userId: 'owner',
        userName: 'staff',
      );
      expect(result?.status, AlertLifecycleStatus.inProgress);
      await repo.markAllRead();
      expect(api.calls, [
        'POST /alerts/one/process',
        'PATCH ${ApiConstants.markAllNotificationsRead}',
      ]);
      await repo.dismiss('one');
      expect(api.calls.length, 2);
    },
  );
  test(
    'recovered is closed and failed area switch cannot return a different cache',
    () async {
      final api = Api()..status = 'Recovered';
      final repo = AlertsCommandRepositoryImpl(
        api: api,
        currentUser: () async => 'owner',
      );
      final data = await repo.getAlertsSummary(farmingAreaId: 'area');
      expect(data.allAlerts.single.status, AlertLifecycleStatus.recovered);
      api.offline = true;
      await expectLater(
        repo.getAlertsSummary(farmingAreaId: 'other'),
        throwsA(isA<DioException>()),
      );
    },
  );
  test(
    'offline note survives restart and is replayed only for originating user and area',
    () async {
      final api = Api();
      final repo = AlertsCommandRepositoryImpl(
        api: api,
        currentUser: () async => 'owner',
      );
      await repo.getAlertsSummary(farmingAreaId: 'area');
      api.offline = true;
      await expectLater(
        repo.resolve(
          'one',
          userId: 'owner',
          userName: 'staff',
          reason: 'pH',
          action: 'sample',
          note: 'fixed',
        ),
        throwsA(isA<AlertQueued>()),
      );
      api.offline = false;
      api.calls.clear();
      await AlertsCommandRepositoryImpl(
        api: api,
        currentUser: () async => 'second',
      ).getAlertsSummary(farmingAreaId: 'area');
      expect(api.calls, isEmpty);
      await AlertsCommandRepositoryImpl(
        api: api,
        currentUser: () async => 'owner',
      ).getAlertsSummary(farmingAreaId: 'area');
      expect(api.calls, ['PATCH /alerts/one/resolve']);
      expect(api.body, {'reason': 'pH', 'action': 'sample', 'note': 'fixed'});
    },
  );
}
