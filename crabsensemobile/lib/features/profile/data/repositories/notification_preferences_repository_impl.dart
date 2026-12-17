import 'package:dio/dio.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/entities/notification_preferences.dart';
import '../../domain/repositories/notification_preferences_repository.dart';
import '../datasources/notification_preferences_local_data_source.dart';

/// Local Hive + remote `/auth/me/notification-preferences`.
class NotificationPreferencesRepositoryImpl
    implements NotificationPreferencesRepository {
  NotificationPreferencesRepositoryImpl({
    required NotificationPreferencesLocalDataSourceImpl localDataSource,
    required ApiClient api,
    required this.owner,
  }) : _localDataSource = localDataSource,
       _api = api;

  final NotificationPreferencesLocalDataSourceImpl _localDataSource;
  final Future<String> Function() owner;
  bool pending = false;
  Future<String> _key() async {
    final id = await owner();
    if (id.isEmpty) throw Exception('Phiên đăng nhập không hợp lệ');
    return 'preferences.v2.$id';
  }

  Future<void> _check(String key) async {
    if (await _key() != key) throw Exception('Phiên đăng nhập đã thay đổi');
  }

  final ApiClient _api;

  @override
  Future<NotificationPreferences> getPreferences() async {
    final key = await _key();
    final record = _localDataSource.box.get(key);
    final cached = record is Map
        ? Map<String, dynamic>.from(record)
        : <String, dynamic>{};
    pending = cached.remove('pending') == true;
    if (pending) {
      await _upload(key, cached);
      return _fromJson(cached);
    }
    try {
      final res = await _api.get(ApiConstants.notificationPreferences);
      await _check(key);
      final raw = res.data;
      if (raw is! Map || raw['success'] == false)
        throw Exception('Không đọc được cấu hình');
      final prefs = _fromJson(Map<String, dynamic>.from(raw['data'] ?? raw));
      await _localDataSource.box.put(key, _payload(prefs));
      return prefs;
    } on DioException catch (e) {
      if (e.response != null) rethrow;
      await _check(key);
      return _fromJson(cached);
    }
  }

  Map<String, dynamic> _payload(NotificationPreferences prefs) => {
    'warningsEnabled': prefs.warningsEnabled,
    'taskRemindersEnabled': prefs.taskRemindersEnabled,
    'systemUpdatesEnabled': prefs.systemUpdatesEnabled,
    'soundEnabled': prefs.soundEnabled,
    'vibrationEnabled': prefs.vibrationEnabled,
    'ledIndicatorEnabled': prefs.ledIndicatorEnabled,
  };

  @override
  Future<void> savePreferences(NotificationPreferences prefs) async {
    final key = await _key();
    final payload = _payload(prefs);
    await _localDataSource.box.put(key, {...payload, 'pending': true});
    await _upload(key, payload);
  }

  Future<void> _upload(String key, Map<String, dynamic> payload) async {
    pending = true;
    await _check(key);
    try {
      final res = await _api.put(
        ApiConstants.notificationPreferences,
        data: payload,
      );
      if (res.data is Map && res.data['success'] == false)
        throw Exception('Chưa đồng bộ cài đặt');
      await _check(key);
      await _localDataSource.box.put(key, payload);
      pending = false;
    } on DioException catch (e) {
      await _check(key);
      if (e.response != null && (e.response?.statusCode ?? 0) < 500) rethrow;
    }
  }

  NotificationPreferences _fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      warningsEnabled: json['warningsEnabled'] as bool? ?? true,
      taskRemindersEnabled: json['taskRemindersEnabled'] as bool? ?? true,
      systemUpdatesEnabled: json['systemUpdatesEnabled'] as bool? ?? true,
      soundEnabled: json['soundEnabled'] as bool? ?? true,
      vibrationEnabled: json['vibrationEnabled'] as bool? ?? true,
      ledIndicatorEnabled: json['ledIndicatorEnabled'] as bool? ?? true,
    );
  }
}
