import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

bool alertOffline(DioException e) =>
    e.response == null &&
    const {
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
    }.contains(e.type);

class AlertQueued implements Exception {}

class AlertOutbox {
  AlertOutbox(this.user, {this.storage = const FlutterSecureStorage()});
  final Future<String> Function() user;
  final FlutterSecureStorage storage;
  bool busy = false;
  int count = 0;
  String key(String owner, String area) =>
      'alerts.v1.${Uri.encodeComponent(owner)}.${Uri.encodeComponent(area)}';
  Future<List<Map<String, dynamic>>> read(String key) async {
    final raw = await storage.read(key: key);
    return raw == null
        ? []
        : (jsonDecode(raw) as List).cast<Map<String, dynamic>>().toList();
  }

  Future<void> persist(String key, List<Map<String, dynamic>> rows) async {
    await storage.write(key: key, value: jsonEncode(rows));
    count = rows.length;
  }

  Future<void> send(
    String owner,
    String area,
    Map<String, dynamic> command,
    Future<void> Function(Map<String, dynamic>) submit,
  ) async {
    if (busy || area.isEmpty || owner.isEmpty)
      throw StateError('Thao tác chưa sẵn sàng');
    busy = true;
    try {
      final id = key(owner, area);
      final rows = await read(id);
      if (await user() != owner) throw StateError('Phiên đã thay đổi');
      if (rows.any((r) => r['id'] == command['id']))
        throw StateError('Đang chờ đồng bộ');
      try {
        await submit(command);
      } on DioException catch (e) {
        if (!alertOffline(e)) rethrow;
        rows.add(command);
        await persist(id, rows);
        throw AlertQueued();
      }
    } finally {
      busy = false;
    }
  }

  Future<int> replay(
    String owner,
    String area,
    Future<void> Function(Map<String, dynamic>) submit,
  ) async {
    if (busy || area.isEmpty || owner.isEmpty) return 0;
    busy = true;
    try {
      final id = key(owner, area);
      final rows = await read(id);
      count = rows.length;
      int done = 0;
      for (final row in rows.toList()) {
        if (await user() != owner) break;
        try {
          await submit(row);
          done++;
        } on DioException catch (e) {
          if (!{400, 403, 404, 409, 422}.contains(e.response?.statusCode))
            break;
          // Preserve rejected input separately. It must never be replayed as a new command.
          await storage.write(
            key: '$id.rejected.${row['id']}',
            value: jsonEncode(row),
          );
          rows.remove(row);
          await persist(id, rows);
          rethrow;
        }
        rows.remove(row);
        await persist(id, rows);
      }
      return done;
    } finally {
      busy = false;
    }
  }
}

Map<String, dynamic> historyWindow(
  DateTime now,
  int days, {
  DateTime? start,
  DateTime? end,
}) {
  final vn = now.toUtc().add(const Duration(hours: 7));
  DateTime midnight(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day).subtract(const Duration(hours: 7));
  final to = midnight(end ?? vn).add(const Duration(days: 1));
  final from = start == null
      ? to.subtract(Duration(days: days))
      : midnight(start);
  if (!from.isBefore(to) || to.difference(from).inDays > 90)
    throw ArgumentError('Chọn tối đa 90 ngày');
  return {'from': from.toIso8601String(), 'to': to.toIso8601String()};
}
