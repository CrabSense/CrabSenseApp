import 'dart:async';

import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

import '../../../features/authentication/data/datasources/auth_local_data_source.dart';
import '../../../features/authentication/data/models/user_model.dart';
import '../../../features/authentication/domain/entities/user.dart';
import '../../../features/authentication/presentation/bloc/auth_bloc.dart'
    show AuthBloc;
import '../../constants/api_constants.dart';
import '../../errors/exceptions.dart';
import 'auth_interceptor.dart' show AuthInterceptor;

/// Dio interceptor that handles transparent JWT token refresh on 401.
///
/// When a request receives a 401 Unauthorized response this interceptor:
///   1. Acquires a soft lock so only **one** refresh runs at a time.
///   2. Calls [ApiConstants.refreshToken] with the stored refresh token.
///   3. Persists the new access (and optionally refresh) token via
///      [AuthLocalDataSource].
///   4. Retries **all queued** 401 requests with the new token.
///   5. On refresh failure it rejects every queued request and propagates
///      the error to the caller (typically causing the [AuthBloc] / router
///      guard to redirect the user to the login screen).
///
/// This interceptor is intentionally separated from [AuthInterceptor] so
/// that each class has a single responsibility:
///   - [AuthInterceptor] — attaches the `Authorization` header.
///   - [TokenRefreshInterceptor] — handles 401 recovery.
///
/// Add it **after** [AuthInterceptor] in the Dio interceptor list so that
/// the auth header is already present when the refresh request is issued.
///
/// Requirements: 1.3, 1.10, 23.4
class TokenRefreshInterceptor extends Interceptor {
  TokenRefreshInterceptor({
    required AuthLocalDataSource localDataSource,
    required Dio dio,
    required Logger logger,
  }) : _localDataSource = localDataSource,
       _dio = dio,
       _logger = logger;

  final AuthLocalDataSource _localDataSource;

  /// Shared [Dio] instance — used to issue the refresh request **outside**
  /// of the normal interceptor chain (avoids triggering this interceptor
  /// recursively).
  final Dio _dio;

  final Logger _logger;

  // A retry must never join its own refresh. Share only the token exchange
  // and only between requests that used the same access token.
  final _pending = <String, Future<String>>{};

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final request = err.requestOptions;
    final header =
        request.headers['Authorization'] ?? request.headers['authorization'];
    if (request.extra['skipTokenRefresh'] == true ||
        err.response?.statusCode != 401 ||
        request.path.contains(ApiConstants.refreshToken) ||
        request.path.contains(ApiConstants.login) ||
        header is! String ||
        !header.startsWith('Bearer ')) {
      handler.next(err);
      return;
    }
    final access = header.substring(7);
    try {
      final token = await _pending.putIfAbsent(
        access,
        () => _doRefresh(access).whenComplete(() {
          _pending.remove(access);
        }),
      );
      if (token != await _localDataSource.getAccessToken()) {
        handler.next(err);
        return;
      }
      handler.resolve(await _retryWithToken(request, token));
    } on DioException catch (error) {
      handler.next(error);
    } catch (_) {
      // A missing session or invalid response must also complete the request.
      handler.next(err);
    }
  }

  /// Calls the refresh endpoint and persists the new tokens.
  ///
  /// Throws a [DioException] when:
  ///   - No refresh token is stored (user must log in again).
  ///   - The server rejects the refresh token (expired / revoked).
  ///   - Network error occurs during the refresh request.
  Future<String> _doRefresh(String access) async {
    try {
      final refreshToken = await _localDataSource.getRefreshToken();
      if (access != await _localDataSource.getAccessToken()) {
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.refreshToken),
        );
      }

      if (refreshToken.startsWith('mock_')) {
        await _localDataSource.clearAuthData();
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.refreshToken),
          message: 'Mock session cleared — please log in again.',
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: RequestOptions(path: ApiConstants.refreshToken),
            statusCode: 401,
          ),
        );
      }

      // Skip bearer injection on the shared Dio client during refresh.
      late final Response<Map<String, dynamic>> response;
      try {
        response = await _dio.post<Map<String, dynamic>>(
          ApiConstants.refreshToken,
          data: {'refreshToken': refreshToken},
          options: Options(
            // Signal to AuthInterceptor that this request should skip
            // automatic header attachment.
            extra: const {'skipAuthInterceptor': true},
          ),
        );
      } on DioException catch (error) {
        if ((error.response?.statusCode == 401 ||
                error.response?.statusCode == 403) &&
            refreshToken == await _localDataSource.getRefreshToken()) {
          await _localDataSource.clearAuthData();
          _dio.options.headers.remove('Authorization');
        }
        rethrow;
      }
      if (refreshToken != await _localDataSource.getRefreshToken()) {
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.refreshToken),
        );
      }
      final data = response.data;
      if (data == null) {
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.refreshToken),
          message: 'Empty body in refresh response',
        );
      }

      // BE wraps payloads: { success, data: { accessToken, refreshToken, expiresAt, user } }
      final payload = (data['data'] is Map)
          ? Map<String, dynamic>.from(data['data'] as Map)
          : data;

      final newAccess =
          payload['accessToken']?.toString() ??
          payload['access_token']?.toString();
      final newRefresh =
          payload['refreshToken']?.toString() ??
          payload['refresh_token']?.toString();

      if (newAccess == null || newAccess.isEmpty) {
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.refreshToken),
          message: 'Missing accessToken in refresh response',
        );
      }

      final rawUser = payload['user'];
      final user = rawUser is Map
          ? UserModel.fromJson(Map<String, dynamic>.from(rawUser))
          : null;
      if (user == null ||
          rawUser is! Map ||
          rawUser['isActive'] == false ||
          !user.role.canUseMobile) {
        await _localDataSource.clearAuthData();
        _dio.options.headers.remove('Authorization');
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.refreshToken),
          message: 'Mobile is only available to Farm Staff.',
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: RequestOptions(path: ApiConstants.refreshToken),
            statusCode: 403,
          ),
        );
      }
      await _localDataSource.cacheUser(user);

      // Persist to Keychain / Keystore — never log the value (req 23.5).
      await _localDataSource.saveAccessToken(newAccess);

      if (newRefresh != null && newRefresh.isNotEmpty) {
        await _localDataSource.saveRefreshToken(newRefresh);
      }

      final expiresAtRaw =
          payload['expiresAt'] ?? payload['accessTokenExpiresAt'];
      if (expiresAtRaw != null) {
        final expiry = DateTime.tryParse(expiresAtRaw.toString());
        if (expiry != null) {
          await _localDataSource.saveAccessTokenExpiry(expiry);
        }
      } else {
        final expiresIn = payload['expiresIn'] as int?;
        if (expiresIn != null) {
          final expiry = DateTime.now().add(Duration(seconds: expiresIn));
          await _localDataSource.saveAccessTokenExpiry(expiry);
        }
      }

      _logger.d('TokenRefreshInterceptor: token refreshed successfully');
      return newAccess;
    } on CacheException catch (e) {
      // No refresh token in secure storage — session is gone.
      throw DioException(
        requestOptions: RequestOptions(path: ApiConstants.refreshToken),
        message: 'No refresh token available: ${e.message}',
      );
    }
  }

  /// Retries [original] with [newToken] in the Authorization header.
  Future<Response<dynamic>> _retryWithToken(
    RequestOptions original,
    String newToken,
  ) {
    final updated = original.copyWith(
      extra: {
        ...original.extra,
        'skipTokenRefresh': true,
        'skipAuthInterceptor': true,
      },
      headers: {...original.headers, 'Authorization': 'Bearer $newToken'},
    );
    return _dio.fetch<dynamic>(updated);
  }
}
