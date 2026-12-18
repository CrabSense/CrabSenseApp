import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

String harvestErrorMessage(Object error) {
  if (error is DioException) {
    final response = error.response;
    if (response == null) return 'Không kết nối được máy chủ. Hãy thử lại.';
    if (response.statusCode == 401)
      return 'Phiên đã hết hạn. Hãy đăng nhập lại.';
    if (response.statusCode == 403)
      return 'Bạn không có quyền thực hiện thao tác này.';
    final body = response.data;
    if ((response.statusCode ?? 500) < 500 && body is Map) {
      final message = body['message'] ?? body['Message'];
      if (message is String && message.trim().isNotEmpty) return message;
    }
  }
  if (error is StateError) return error.message;
  return 'Không thể thực hiện thao tác. Hãy thử lại.';
}

class HarvestFeedback extends StatelessWidget {
  const HarvestFeedback({
    super.key,
    required this.title,
    required this.message,
    this.warning = false,
  });

  final String title;
  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = warning ? CrabSenseColors.warning : theme.colorScheme.error;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: warning
              ? CrabSenseColors.warningLight
              : CrabSenseColors.dangerLight,
          border: Border.all(color: accent.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                warning ? Icons.warning_amber_rounded : Icons.error_outline,
                color: accent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
