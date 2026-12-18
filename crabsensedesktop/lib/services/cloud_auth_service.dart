import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' show ClientException;

import 'package:flutter/foundation.dart';

import '../config/app_env.dart';
import '../config/preview_policy.dart';
import '../models/auth_models.dart';
import 'auth_session_store.dart';
import 'cloud_api_client.dart';

/// Token mới nhất sau khi làm mới phiên. Service đang giữ bản cũ vẫn dùng được.
class LiveSession {
  static AuthSession? current;

  static String tokenOf(AuthSession fallback) {
    final live = current;
    return live != null && live.user.id == fallback.user.id
        ? live.token
        : fallback.token;
  }
}

class CloudAuthResult {
  const CloudAuthResult._({
    required this.success,
    this.token,
    this.refreshToken,
    this.user,
    this.errorMessage,
  });

  factory CloudAuthResult.success({
    required String token,
    required AuthUser user,
    String? refreshToken,
  }) =>
      CloudAuthResult._(
        success: true,
        token: token,
        refreshToken: refreshToken,
        user: user,
      );

  factory CloudAuthResult.failure(String message) =>
      CloudAuthResult._(success: false, errorMessage: message);

  final bool success;
  final String? token;
  final String? refreshToken;
  final AuthUser? user;
  final String? errorMessage;
}

class CloudAuthService {
  CloudAuthService({CloudApiClient? client, AuthSessionStore? store})
      : _api = client ?? CloudApiClient(),
        _store = store ?? AuthSessionStore();

  final CloudApiClient _api;
  final AuthSessionStore _store;

  Future<CloudAuthResult> signIn({
    required String username,
    required String password,
  }) async {
    if (kIsWeb &&
        PreviewPolicy.pagesBuild &&
        !PreviewPolicy.pagesTestApiConfigured) {
      return CloudAuthResult.failure(
          'Chưa cấu hình Backend test cho GitHub Pages. Chỉ xem được giao diện đăng nhập.');
    }
    final userTrim = username.trim();
    if (userTrim.isEmpty) {
      return CloudAuthResult.failure('Vui lòng nhập tên đăng nhập.');
    }
    if (password.trim().isEmpty) {
      return CloudAuthResult.failure('Vui lòng nhập mật khẩu.');
    }

    try {
      final reachable = await _api.healthCheck();
      if (!reachable) {
        return CloudAuthResult.failure(
          'Không kết nối CrabSenseBE tại ${AppEnv.cloudApiUrl}. Kiểm tra .env và API.',
        );
      }

      final login = await _api.login(username: userTrim, password: password);
      if (login.user.isSystemAdmin) {
        return CloudAuthResult.failure(
          'Tài khoản System Administrator (${login.user.username ?? userTrim}) '
          'dùng web CrabSenseFE (/system), không đăng nhập Desktop trại.',
        );
      }
      if (!UserRoles.canUseDesktop(login.user.role)) {
        return CloudAuthResult.failure(
          'Role "${login.user.role}" không được vào Desktop. '
          'Desktop chỉ dành cho Farm Manager.',
        );
      }
      return CloudAuthResult.success(
        token: login.token,
        refreshToken: login.refreshToken,
        user: login.user,
      );
    } on CloudApiException catch (e) {
      return CloudAuthResult.failure(e.message);
    } catch (e) {
      return CloudAuthResult.failure('Lỗi mạng: $e');
    }
  }

  Future<AuthMePayload> fetchMe(String token) async {
    return _api.authMe(token);
  }

  bool canSwitchFarms(AuthMePayload me) =>
      me.canViewAllFarms || me.farms.length > 1;

  Future<String?> loadRememberedUsername() => _store.loadUsername();

  Future<void> persistSession(AuthSession session, {String? username}) =>
      _store.save(session, username: username);

  Future<void> persistSessionIfRemembered(AuthSession session) =>
      _store.saveIfPersisted(session);

  Future<void> clearSession({bool keepUsername = true}) {
    _generation++;
    _refreshing = null;
    LiveSession.current = null;
    return keepUsername ? _store.clearTokensKeepUsername() : _store.clear();
  }

  Future<void> logoutRemote(String token) => _api.logout(token);

  /// Khôi phục phiên đã lưu. Access token hết hạn (1h) thì refresh (7 ngày).
  /// API tắt / lỗi mạng → vẫn vào bằng session cache, nhưng CHỈ khi token còn
  /// hạn: token chết mà vẫn vào thì mọi API trả 401 và app chỉ toàn lỗi kết nối.
  Future<AuthSession?> restorePersistedSession() async {
    final stored = await _store.load();
    if (stored == null) return null;

    var session = stored.session;
    if (!UserRoles.canUseDesktop(session.user.role)) {
      await _store.clearTokensKeepUsername();
      return null;
    }
    try {
      final me = await _api.authMe(session.token);
      return await _mergeMe(session, me, stored.username);
    } on CloudApiException catch (e) {
      if (e.statusCode != null &&
          e.statusCode! >= 400 &&
          e.statusCode! < 500 &&
          e.statusCode != 401) {
        await clearSession();
        return null;
      }
      if (e.statusCode != 401) {
        return await _offlineFallback(session);
      }
      final refresh = session.refreshToken?.trim();
      if (refresh == null || refresh.isEmpty) {
        await _store.clearTokensKeepUsername();
        return null;
      }
      try {
        final next = await _api.refresh(refresh);
        if (next.user == null ||
            next.user!.id != session.user.id ||
            !UserRoles.canUseDesktop(next.user!.role)) {
          await clearSession();
          return null;
        }
        session = session.copyWith(
          token: next.token,
          refreshToken: next.refreshToken ?? refresh,
          user: next.user ?? session.user,
        );
        final me = await _api.authMe(session.token);
        return await _mergeMe(session, me, stored.username);
      } catch (_) {
        await _store.clearTokensKeepUsername();
        return null;
      }
    } on ClientException {
      return await _offlineFallback(session);
    } on TimeoutException {
      return await _offlineFallback(session);
    } catch (_) {
      // A malformed server response or a storage failure is not a network outage.
      return null;
    }
  }

  /// Access token sống 1 giờ. Gọi khi API trả 401 trong lúc app đang mở.
  /// Nhiều chỗ cùng 401 chỉ được đổi refresh token một lần.
  static int _generation = 0;
  static Future<AuthSession?>? _refreshing;

  Future<AuthSession?> refreshSession(AuthSession session) {
    final live = LiveSession.current;
    if (live != null && live.user.id != session.user.id)
      return Future.value(null);
    if (live != null && live.token != session.token) return Future.value(live);
    final pending = _refreshing;
    if (pending != null) return pending;
    final run = _refreshOnce(session, _generation);
    _refreshing = run;
    return run.whenComplete(() {
      if (identical(_refreshing, run)) _refreshing = null;
    });
  }

  Future<AuthSession?> _refreshOnce(AuthSession session, int generation) async {
    final refresh = session.refreshToken?.trim();
    if (refresh == null || refresh.isEmpty) return null;
    try {
      final next = await _api.refresh(refresh);
      if (generation != _generation) return null;
      if (next.user == null ||
          next.user!.id != session.user.id ||
          !UserRoles.canUseDesktop(next.user!.role)) {
        await clearSession();
        return null;
      }
      final updated = session.copyWith(
        token: next.token,
        refreshToken: next.refreshToken ?? refresh,
        user: next.user ?? session.user,
      );
      LiveSession.current = updated;
      await persistSessionIfRemembered(updated);
      return generation == _generation ? updated : null;
    } on CloudApiException catch (error) {
      if (generation == _generation &&
          (error.statusCode == 401 || error.statusCode == 403)) {
        await clearSession();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Không gọi được API (BE tắt / mất mạng). Chỉ dùng cache khi token còn hạn;
  /// token hết hạn thì trả null để AuthGate đưa về màn đăng nhập.
  ///
  /// Đây là đường lui nên KHÔNG được ném lỗi: xoá cache hỏng cũng phải trả kết
  /// quả bình thường, nếu không lỗi storage sẽ làm hỏng luôn phiên khởi động.
  Future<AuthSession?> _offlineFallback(AuthSession session) async {
    if (!tokenExpired(session.token) &&
        !session.selectedFarm.isUnassigned &&
        session.farms.any((f) => f.id == session.selectedFarm.id)) {
      return session;
    }
    try {
      await _store.clearTokensKeepUsername();
    } catch (_) {
      // Bỏ qua: token đã chết thì dù xoá được hay không vẫn phải về đăng nhập.
    }
    return null;
  }

  /// Đọc claim `exp` của JWT, không cần gọi mạng. Token hỏng / thiếu `exp`
  /// cũng coi là hết hạn — thà bắt đăng nhập lại hơn là chạy bằng token chết.
  @visibleForTesting
  static bool tokenExpired(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return true;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final exp = payload is Map ? payload['exp'] : null;
      if (exp is! num) return true;
      return DateTime.now().millisecondsSinceEpoch >= exp.toInt() * 1000;
    } catch (_) {
      return true;
    }
  }

  Future<AuthSession?> _mergeMe(
    AuthSession session,
    AuthMePayload me,
    String? username,
  ) async {
    if (!UserRoles.canUseDesktop(me.user.role) ||
        me.user.id != session.user.id ||
        !me.farms.any((farm) => !farm.isUnassigned)) {
      await clearSession();
      return null;
    }
    final farms = me.farms.where((farm) => !farm.isUnassigned).toList();
    final selected = farms.any((f) => f.id == session.selectedFarm.id)
        ? farms.firstWhere((f) => f.id == session.selectedFarm.id)
        : (resolveDefaultFarm(farms, me) ?? farms.first);
    final next = AuthSession(
      token: session.token,
      refreshToken: session.refreshToken,
      user: me.user,
      farms: farms,
      selectedFarm: selected,
      allAreasSelected:
          session.allAreasSelected && me.user.role == UserRoles.farmManager,
      isOrgAdmin: me.isOrgAdmin,
    );
    await _store.save(next, username: username);
    return next;
  }

  FarmSummary? resolveDefaultFarm(List<FarmSummary> farms, AuthMePayload me) {
    if (farms.isEmpty) return null;
    if (farms.length == 1) return farms.single;
    final candidates = [
      AppEnv.defaultFarmId,
      me.defaultFarmId,
    ];
    for (final id in candidates) {
      if (id == null) continue;
      for (final f in farms) {
        if (f.id.toLowerCase() == id.toLowerCase()) return f;
      }
    }
    return farms.first;
  }
}
