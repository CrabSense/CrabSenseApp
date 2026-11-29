// 2026-11-30 01:02 (+07): gọi API khung ray của CrabSenseBE cho Quản lý trại.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/rail.dart';

class RailApiException implements Exception {
  RailApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class RailApi {
  RailApi({required this.baseUrl, required this.token, http.Client? client})
      : _client = client ?? http.Client();

  final String baseUrl;
  final String token;
  final http.Client _client;

  static const _timeout = Duration(seconds: 20);

  Map<String, String> get headers => {'Authorization': 'Bearer $token'};

  /// Đường dẫn tải ảnh; cần gửi kèm [headers].
  String mediaUrl(String mediaId) => '$baseUrl/api/media/$mediaId/content';

  Future<List<RailStatus>> rails() async =>
      _list(await _send('GET', '/api/rails'), RailStatus.fromJson);

  Future<List<RailSlot>> slots(String railId) async =>
      _list(await _send('GET', '/api/rails/$railId/slots'), RailSlot.fromJson);

  Future<List<RailRun>> runs(
    String railId, {
    String? boxId,
    String? phase,
    DateTime? from,
    DateTime? to,
    int take = 200,
  }) async =>
      _list(
        await _send('GET', '/api/rails/$railId/runs', query: {
          if (boxId != null) 'boxId': boxId,
          if (phase != null) 'phase': phase,
          if (from != null) 'from': railDayQuery(from, end: false),
          if (to != null) 'to': railDayQuery(to, end: true),
          'take': '$take',
        }),
        RailRun.fromJson,
      );

  Future<List<RailCapture>> openCaptures(String railId) async => _list(
      await _send('GET', '/api/rails/$railId/capture-requests'),
      RailCapture.fromJson);

  /// Trả về mã yêu cầu; hộp đang chờ thì máy chủ trả lại đúng mã cũ.
  Future<String> requestCapture(String railId, String boxId) async {
    final data = await _send('POST', '/api/rails/$railId/capture-requests',
        body: {'boxId': boxId});
    return '$data';
  }

  Future<RailCapture> capture(String railId, String requestId) async {
    final data =
        await _send('GET', '/api/rails/$railId/capture-requests/$requestId');
    return RailCapture.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> cancelCapture(String railId, String requestId) =>
      _send('DELETE', '/api/rails/$railId/capture-requests/$requestId');

  Future<void> setPaused(String railId, String boxId,
          {required bool paused, String? reason}) =>
      _send('PUT', '/api/rails/$railId/boxes/$boxId/pause',
          body: {'paused': paused, 'reason': reason});

  List<T> _list<T>(Object? data, T Function(Map<String, dynamic>) parse) => [
        if (data is List)
          for (final item in data.whereType<Map>())
            parse(Map<String, dynamic>.from(item)),
      ];

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    var uri = Uri.parse('$baseUrl$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(
              await _client.send(request).timeout(_timeout))
          .timeout(_timeout);
    } on TimeoutException {
      throw RailApiException('Máy chủ không trả lời.');
    } catch (_) {
      throw RailApiException('Không kết nối được máy chủ.');
    }
    Object? decoded;
    try {
      decoded = response.body.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      decoded = null;
    }
    final map = decoded is Map ? decoded : null;
    final ok = response.statusCode >= 200 &&
        response.statusCode < 300 &&
        map?['success'] != false;
    if (!ok) {
      final message =
          (map?['message'] ?? map?['error'] ?? map?['title'])?.toString();
      throw RailApiException(
          railErrorMessage(message, response.statusCode), response.statusCode);
    }
    return map?['data'];
  }
}
