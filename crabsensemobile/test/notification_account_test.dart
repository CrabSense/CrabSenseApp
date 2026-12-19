import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:dio/dio.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/profile/data/datasources/notification_preferences_local_data_source.dart';
import 'package:crabsensemobile/features/profile/data/repositories/notification_preferences_repository_impl.dart';
import 'package:crabsensemobile/features/profile/domain/entities/notification_preferences.dart';

class _Box extends Fake implements Box<dynamic> {
  final records = <dynamic, dynamic>{};
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      records[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, dynamic value) async {
    records[key] = value;
  }
}

class _Api extends Fake implements ApiClient {
  bool offline = true;
  int sent = 0;
  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(
    requestOptions: RequestOptions(path: path),
    type: DioExceptionType.connectionError,
  );
  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final req = RequestOptions(path: path);
    if (offline)
      throw DioException(
        requestOptions: req,
        type: DioExceptionType.connectionError,
      );
    sent++;
    return Response<T>(requestOptions: req, statusCode: 200);
  }
}

void main() {
  test(
    'unsynced notification preferences survive a user change without leaking',
    () async {
      final box = _Box(), api = _Api();
      var user = 'one';
      final repo = NotificationPreferencesRepositoryImpl(
        localDataSource: NotificationPreferencesLocalDataSourceImpl(box: box),
        api: api,
        owner: () async => user,
      );
      await repo.savePreferences(
        const NotificationPreferences(soundEnabled: false),
      );
      expect(repo.pending, isTrue);
      user = 'two';
      expect((await repo.getPreferences()).soundEnabled, isTrue);
      expect(repo.pending, isFalse);
      user = 'one';
      api.offline = false;
      expect((await repo.getPreferences()).soundEnabled, isFalse);
      expect(repo.pending, isFalse);
      expect(api.sent, 1);
    },
  );
}
