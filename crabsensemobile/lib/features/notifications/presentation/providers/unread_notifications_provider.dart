import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

/// Số notification chưa đọc từ `GET /api/notifications/unread/count`.
/// Badge tự đồng bộ định kỳ khi còn màn hình đang sử dụng provider.
final unreadNotificationsCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
    ref.invalidateSelf();
  });
  ref.onDispose(refreshTimer.cancel);

  try {
    final result = await sl<ApiClient>().safeGet<dynamic>(
      ApiConstants.unreadNotificationCount,
    );
    if (result.failure != null || result.data.statusCode != 200) return 0;

    final raw = result.data.data;
    if (raw is! Map) return 0;
    final body = raw.map((key, value) => MapEntry(key.toString(), value));
    final data = body['data'] is Map
        ? (body['data'] as Map).map(
            (key, value) => MapEntry(key.toString(), value),
          )
        : body;
    final count = data['unreadCount'] ?? data['count'] ?? data['unread_count'];
    if (count is num) {
      final parsed = count.toInt();
      return parsed < 0 ? 0 : parsed;
    }
    final parsed = int.tryParse(count?.toString() ?? '');
    return parsed == null || parsed < 0 ? 0 : parsed;
  } catch (_) {
    return 0;
  }
});
