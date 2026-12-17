import 'package:flutter/material.dart';

import '../../../../../app/theme.dart';
import '../../../../../shared/services/notification_service.dart';
import '../../../../../shared/services/workflow_notification_route.dart';
import '../../domain/entities/notification_history_item.dart';

/// Widget that displays a single notification history item.
///
/// Shows the category icon (colour-coded), title, body, and a relative
/// timestamp. Read items are rendered at reduced opacity.
///
/// Requirements: 14.6
class NotificationHistoryItemWidget extends StatelessWidget {
  const NotificationHistoryItemWidget({
    required this.item,
    super.key,
    this.onTap,
  });

  final NotificationHistoryItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final rejected = item.typeCode == 'crab_lot_inspection_report_rejected';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: BoxDecoration(
            color: rejected
                ? theme.colorScheme.error.withValues(alpha: 0.035)
                : !item.isRead
                ? CrabSenseColors.primary.withValues(alpha: 0.035)
                : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: rejected
                  ? theme.colorScheme.error.withValues(alpha: 0.55)
                  : !item.isRead
                  ? CrabSenseColors.primary.withValues(alpha: 0.28)
                  : CrabSenseColors.outlineVariant.withValues(alpha: 0.75),
            ),
            boxShadow: [
              BoxShadow(
                color: CrabSenseColors.textPrimary.withValues(alpha: 0.035),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Category icon ─────────────────────────────────────
              _CategoryIcon(category: item.typeCode ?? item.category),
              const SizedBox(width: 12),

              // ── Text content ──────────────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Title
                    Text(
                      _localizedTitle,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: rejected ? theme.colorScheme.error : CrabSenseColors.textPrimary,
                        fontWeight: item.isRead
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),

                    // Message body
                    Text(
                      item.typeCode == 'assignment_assigned'
                          ? 'Bạn được giao nhiệm vụ thu hoạch. Mở để xem danh sách cua cần xử lý.'
                          : item.message,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: CrabSenseColors.textSecondary,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),

                    // Timestamp
                    Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 13,
                          color: CrabSenseColors.textDisabled,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Gửi ${_formatTimestamp(item.receivedAt)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: CrabSenseColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    if (!item.isRead)
                      Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: (rejected
                                    ? theme.colorScheme.error
                                    : CrabSenseColors.primary)
                                .withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            child: Text(
                              'Mới',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: rejected
                                    ? theme.colorScheme.error
                                    : CrabSenseColors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // ── Unread dot ────────────────────────────────────────
            ],
          ),
        ),
      ),
    );
  }

  String get _localizedTitle {
    final stocking = item.deepLink?.startsWith('/work/crab-lot-stocking?') == true ||
        assignedStockingLocation({
          'typeCode': item.typeCode,
          'body': item.message,
        }) != null;
    if (stocking) return 'Phân công thả cua vào hộp';
    return switch (item.typeCode) {
    'assignment_assigned' => 'Nhiệm vụ thu hoạch',
    'assignment_changed' => 'Phân công kiểm tra đã cập nhật',
    'assignment_completed' => 'Đã hoàn thành kiểm tra',
    _ => item.title,
    };
  }

  /// Formats [receivedAt] as a relative or absolute string.
  ///
  /// - < 1 min ago  → "Just now"
  /// - < 60 min     → "X min ago"
  /// - < 24 h       → "X hr ago" / "HH:mm"
  /// - older        → "HH:mm" (date shown in the group header)
  String _formatTimestamp(DateTime receivedAt) {
    final now = DateTime.now();
    final diff = now.difference(receivedAt);

    if (diff.inMinutes < 1) return 'Vừa xong';
    if (diff.inMinutes < 60) return '${diff.inMinutes} phút trước';
    if (diff.inHours < 24) return '${diff.inHours} giờ trước';

    // Older: show time only (date is shown in the group header)
    final h = receivedAt.hour.toString().padLeft(2, '0');
    final m = receivedAt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

// ── Private category icon ─────────────────────────────────────────────────────

/// Coloured rounded icon that represents the notification category.
class _CategoryIcon extends StatelessWidget {
  const _CategoryIcon({required this.category});

  final String category;

  @override
  Widget build(BuildContext context) {
    final (iconData, color) = _iconAndColor(category, Theme.of(context).colorScheme.error);

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Icon(iconData, size: 22, color: color),
    );
  }

  /// Maps a [NotificationCategory] constant to an icon + colour pair.
  (IconData, Color) _iconAndColor(String category, Color errorColor) {
    switch (category) {
      case NotificationCategory.criticalAlert:
        return (Icons.warning_rounded, CrabSenseColors.error);
      case NotificationCategory.warning:
        return (Icons.info_rounded, CrabSenseColors.warning);
      case 'crab_lot_inspection_report_rejected':
        return (Icons.cancel_rounded, errorColor);
      case 'assignment_assigned':
      case 'assignment_changed':
        return (Icons.assignment_turned_in_rounded, CrabSenseColors.primary);
      case NotificationCategory.taskReminder:
        return (Icons.task_rounded, CrabSenseColors.primary);
      case NotificationCategory.systemUpdate:
        return (Icons.system_update_rounded, CrabSenseColors.textSecondary);
      default:
        return (Icons.notifications_rounded, CrabSenseColors.textSecondary);
    }
  }
}
