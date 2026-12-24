import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import '../providers/crab_lot_stocking_provider.dart';

String stockingStatusLabel(CrabLotStockingAssignmentStatus status) =>
    switch (status) {
      CrabLotStockingAssignmentStatus.assigned => 'Chờ bắt đầu',
      CrabLotStockingAssignmentStatus.inProgress => 'Đang thả cua',
      CrabLotStockingAssignmentStatus.summarySubmitted => 'Đã gửi báo cáo',
      CrabLotStockingAssignmentStatus.completed => 'Hoàn thành',
    };

class CrabLotStockingTasksSection extends StatelessWidget {
  const CrabLotStockingTasksSection({
    super.key,
    required this.provider,
    required this.selectedDate,
    required this.onOpenTask,
    this.visibleLimit,
    this.onLoadMore,
  });
  final CrabLotStockingProvider provider;
  final DateTime? selectedDate;
  final Future<void> Function(CrabLotStockingTask) onOpenTask;
  final int? visibleLimit;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: provider,
        builder: (context, _) {
          final tasks = provider.tasks
              .where((task) => selectedDate == null ||
                  DateUtils.isSameDay(
                    task.assignedAt.toLocal(),
                    selectedDate!,
                  ))
              .toList(growable: false);
          final theme = Theme.of(context);
          final visibleTasks = tasks.take(visibleLimit ?? tasks.length).toList();

          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: CrabSenseColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: CrabSenseColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: CrabSenseColors.primaryLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.sailing_rounded,
                        color: CrabSenseColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nhiệm vụ thả cua',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: CrabSenseColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Công việc được quản lý phân công',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: CrabSenseColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tải lại nhiệm vụ',
                      onPressed: provider.loadingTasks || provider.loadingDetails
                          ? null
                          : provider.loadTasks,
                      icon: const Icon(
                        Icons.refresh_rounded,
                        color: CrabSenseColors.primary,
                      ),
                    ),
                  ],
                ),
                if (provider.loadingTasks || provider.loadingDetails) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(
                    minHeight: 3,
                    color: CrabSenseColors.primary,
                    backgroundColor: CrabSenseColors.primaryLight,
                  ),
                ],
                if (provider.taskError != null) ...[
                  const SizedBox(height: 12),
                  _Notice(
                    icon: Icons.cloud_off_outlined,
                    text: provider.taskError!,
                    color: CrabSenseColors.danger,
                    background: CrabSenseColors.dangerLight,
                  ),
                ] else if (!provider.loadingTasks && tasks.isEmpty) ...[
                  const SizedBox(height: 14),
                  _Notice(
                    icon: Icons.event_available_outlined,
                    text: selectedDate == null
                        ? 'Hiện không có nhiệm vụ thả cua nào được phân công.'
                        : 'Không có nhiệm vụ thả cua trong ngày này.',
                    color: CrabSenseColors.textSecondary,
                    background: CrabSenseColors.surfaceAlt,
                  ),
                ] else ...[
                  const SizedBox(height: 14),
                  for (var i = 0; i < visibleTasks.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _StockingTaskCard(
                      task: visibleTasks[i],
                      enabled: !provider.loadingDetails &&
                          provider.canOpenTask(visibleTasks[i]),
                      onTap: () => onOpenTask(visibleTasks[i]),
                    ),
                  ],
                  if (onLoadMore != null && visibleTasks.length < tasks.length)
                    OutlinedButton(
                      onPressed: onLoadMore,
                      child: const Text('Xem thêm nhiệm vụ thả cua'),
                    ),
                ],
              ],
            ),
          );
        },
  );
}

class _StockingTaskCard extends StatelessWidget {
  const _StockingTaskCard({
    required this.task,
    required this.enabled,
    required this.onTap,
  });

  final CrabLotStockingTask task;
  final bool enabled;
  final VoidCallback onTap;

  (Color, Color) get _statusColors => switch (task.assignmentStatus) {
        CrabLotStockingAssignmentStatus.assigned =>
          (CrabSenseColors.warning, CrabSenseColors.warningLight),
        CrabLotStockingAssignmentStatus.inProgress =>
          (CrabSenseColors.info, CrabSenseColors.infoLight),
        CrabLotStockingAssignmentStatus.summarySubmitted =>
          (CrabSenseColors.primary, CrabSenseColors.primaryLight),
        CrabLotStockingAssignmentStatus.completed =>
          (CrabSenseColors.success, CrabSenseColors.successLight),
      };

  String get _statusDescription => switch (task.assignmentStatus) {
        CrabLotStockingAssignmentStatus.assigned =>
          'Nhiệm vụ mới được giao, sẵn sàng bắt đầu.',
        CrabLotStockingAssignmentStatus.inProgress =>
          'Tiếp tục đăng ký cua đã thả vào hộp.',
        CrabLotStockingAssignmentStatus.summarySubmitted =>
          'Báo cáo đã gửi và đang chờ quản lý duyệt.',
        CrabLotStockingAssignmentStatus.completed =>
          'Nhiệm vụ đã hoàn thành.',
      };

  String _assignedTime(DateTime value) {
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} · '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress =
        task.targetQuantity == 0 ? 1.0 :
            (task.registeredQuantity / task.targetQuantity).clamp(0.0, 1.0);
    final (foreground, background) = _statusColors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(17),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: CrabSenseColors.surfaceAlt,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: CrabSenseColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      task.lotCode,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: CrabSenseColors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: background,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      task.assignmentStatus == CrabLotStockingAssignmentStatus.inProgress &&
                              task.remainingQuantity == 0
                          ? 'Đủ chỉ tiêu · Chờ xác nhận'
                          : stockingStatusLabel(task.assignmentStatus),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  const Icon(
                    Icons.schedule_rounded,
                    size: 16,
                    color: CrabSenseColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Phân công: ${_assignedTime(task.assignedAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: CrabSenseColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: CrabSenseColors.surface,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: CrabSenseColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Tiến độ đăng ký',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: CrabSenseColors.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          '${task.registeredQuantity}/${task.targetQuantity} con',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: CrabSenseColors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 7,
                        color: foreground,
                        backgroundColor: CrabSenseColors.primaryLight,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _statusDescription,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: CrabSenseColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 19,
                    color: enabled
                        ? CrabSenseColors.primary
                        : CrabSenseColors.textHint,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: color,
                    ),
              ),
            ),
          ],
        ),
      );
}
