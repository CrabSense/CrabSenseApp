import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

/// Debug-only logging interceptor for Dio HTTP requests.
///
/// Logs request and response information to assist with debugging.
/// Only the HTTP method, URL path and status are logged.
///
/// This interceptor is a no-op in release builds — all log calls are
/// guarded by [kDebugMode] so no sensitive data can leak in production.
///
/// Requirements: 23.5 — never log sensitive data.
class LoggingInterceptor extends Interceptor {
  LoggingInterceptor({required this.logger});

  // ignore: unreachable_from_main
  final Logger logger;

  // Omit headers, query strings and bodies, including nested auth responses.
  void _trace(RequestOptions request, String status) {
    if (kDebugMode && request.extra['skipSensitiveLogging'] != true) {
      logger.d('$status ${request.method} ${request.uri.path}');
    }
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    _trace(options, '→');
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    _trace(response.requestOptions, '← ${response.statusCode}');
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _trace(err.requestOptions, '× ${err.response?.statusCode ?? err.type.name}');
    handler.next(err);
  }
}
