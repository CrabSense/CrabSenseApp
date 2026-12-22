import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_inspection_models.dart';
import '../providers/crab_lot_inspection_provider.dart';

/// Independent section for server-assigned crab lot inspection tasks.
///
/// Personal task calendar, completion toggles and recurrence rules do not
/// participate in this workflow. The caller owns the provider and navigation.
class CrabLotInspectionTasksSection extends StatelessWidget {
  const CrabLotInspectionTasksSection({
    super.key,
    required this.provider,
    required this.selectedDate,
    required this.onOpenTask,
    this.focusedLotCode,
    this.areaTasks,
    this.hasAreaTasks = false,
    this.visibleLimit,
    this.onLoadMore,
  });

  final CrabLotInspectionProvider provider;
  final DateTime? selectedDate;
  final ValueChanged<CrabLotInspectionTask> onOpenTask;
  final String? focusedLotCode;
  final Widget? areaTasks;
  final bool hasAreaTasks;
  final int? visibleLimit;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: provider,
      builder: (context, _) {
        final tasks = provider.tasks
            .where(
              (task) =>
                  selectedDate == null ||
                  DateUtils.isSameDay(task.assignedAt.toLocal(), selectedDate!),
            )
            .toList(growable: false);
        if (focusedLotCode != null) {
          tasks.sort(
            (a, b) =>
                (a.lotCode.toLowerCase() == focusedLotCode!.toLowerCase()
                        ? 0
                        : 1)
                    .compareTo(
                      b.lotCode.toLowerCase() == focusedLotCode!.toLowerCase()
                          ? 0
                          : 1,
                    ),
          );
        }
        final loading = provider.loadingTasks;
        final error = provider.taskError;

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
              _buildHeader(context, loading),
              const SizedBox(height: 16),
              if (areaTasks != null) areaTasks!,
              if (loading)
                const _InspectionLoading()
              else if (error != null)
                _InspectionNotice(
                  icon: Icons.cloud_off_outlined,
                  message: error,
                  onRetry: provider.loadTasks,
                )
              else if (provider.staffUserId == null)
                _InspectionNotice(
                  icon: Icons.assignment_outlined,
                  message: 'Hãy tải danh sách nhiệm vụ kiểm tra.',
                  onRetry: provider.loadTasks,
                )
              else if (tasks.isEmpty && !hasAreaTasks)
                _InspectionNotice(
                  icon: Icons.assignment_outlined,
                  message: selectedDate == null
                      ? 'Hiện không có nhiệm vụ kiểm tra nào được phân công.'
                      : 'Không có nhiệm vụ kiểm tra được phân công trong ngày này.',
                )
              else
                for (final task in tasks.take(visibleLimit ?? tasks.length))
                  Padding(
                    key: ValueKey(task.inspectionAssignmentId),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border:
                            focusedLotCode != null &&
                                task.lotCode.toLowerCase() ==
                                    focusedLotCode!.toLowerCase()
                            ? Border.all(
                                color: CrabSenseColors.primary,
                                width: 2,
                              )
                            : null,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: _InspectionTaskCard(
                        task: task,
                        onOpen: provider.canOpenTask(task)
                            ? () {
                                if (provider.canOpenTask(task)) {
                                  onOpenTask(task);
                                }
                              }
                            : null,
                      ),
                    ),
                  ),
              if (!loading &&
                  error == null &&
                  onLoadMore != null &&
                  tasks.length > (visibleLimit ?? tasks.length))
                OutlinedButton(
                  onPressed: onLoadMore,
                  child: const Text('Xem thêm nhiệm vụ kiểm tra'),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, bool loading) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: CrabSenseColors.primaryLight,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.fact_check_outlined,
            color: CrabSenseColors.primary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kiểm tra lô cua',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: CrabSenseColors.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Nhiệm vụ được quản lý phân công',
                style: textTheme.bodySmall?.copyWith(
                  color: CrabSenseColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Tải lại nhiệm vụ kiểm tra',
          onPressed: loading ? null : provider.loadTasks,
          icon: const Icon(
            Icons.refresh_rounded,
            color: CrabSenseColors.primary,
          ),
        ),
      ],
    );
  }
}

class _InspectionTaskCard extends StatelessWidget {
  const _InspectionTaskCard({required this.task, required this.onOpen});

  final CrabLotInspectionTask task;
  final VoidCallback? onOpen;

  String get _statusLabel => switch (task.latestReportStatus) {
    'Submitted' => 'Chờ duyệt',
    'Accepted' => 'Đã duyệt',
    'ChangesRequested' => 'Đã từ chối',
    _ => task.canSubmitReport ? 'Chờ kiểm tra' : 'Xem trạng thái',
  };

  String get _statusDescription => switch (task.latestReportStatus) {
    'Submitted' => 'Đã gửi báo cáo kiểm tra.',
    'Accepted' => 'Quản lý đã chấp nhận báo cáo.',
    'ChangesRequested' => 'Quản lý đã từ chối và sẽ kiểm tra trực tiếp.',
    _ =>
      task.canSubmitReport
          ? 'Chưa gửi báo cáo kiểm tra.'
          : 'Mở chi tiết để xem thông tin kiểm tra.',
  };

  String _formatAssignedAt(DateTime value) {
    final date = value.toLocal();

    String twoDigits(int number) => number.toString().padLeft(2, '0');

    return '${twoDigits(date.day)}/${twoDigits(date.month)}/${date.year}'
        ' - ${twoDigits(date.hour)}:${twoDigits(date.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: CrabSenseColors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CrabSenseColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                task.lotCode,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: CrabSenseColors.textPrimary,
                ),
              ),
              _InspectionStatus(
                label: _statusLabel,
                accepted: task.latestReportStatus == 'Accepted',
                rejected: task.latestReportStatus == 'ChangesRequested',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Phân công: ${_formatAssignedAt(task.assignedAt)}',
            style: textTheme.bodySmall?.copyWith(
              color: CrabSenseColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _InspectionQuantity(
                  label: 'Số lượng khai báo',
                  value: task.declaredQuantity,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _InspectionQuantity(
                  label: 'Số cua chết khai báo',
                  value: task.declaredDeadOnArrival,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _statusDescription,
            style: textTheme.bodySmall?.copyWith(
              color: CrabSenseColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          if (task.canSubmitReport)
            FilledButton.icon(
              onPressed: onOpen,
              style: FilledButton.styleFrom(
                backgroundColor: CrabSenseColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: Text(
                task.canSubmitCorrection
                    ? 'Chỉnh sửa và gửi lại'
                    : 'Thực hiện kiểm tra',
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: onOpen,
              style: OutlinedButton.styleFrom(
                foregroundColor: CrabSenseColors.primary,
                minimumSize: const Size(0, 44),
                side: const BorderSide(color: CrabSenseColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('Xem chi tiết'),
            ),
        ],
      ),
    );
  }
}

class _InspectionStatus extends StatelessWidget {
  const _InspectionStatus({
    required this.label,
    required this.accepted,
    required this.rejected,
  });

  final String label;
  final bool accepted;
  final bool rejected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: rejected
            ? Theme.of(context).colorScheme.errorContainer
            : accepted
            ? CrabSenseColors.primaryLight
            : CrabSenseColors.secondaryLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: rejected
              ? Theme.of(context).colorScheme.onErrorContainer
              : accepted
              ? CrabSenseColors.primary
              : CrabSenseColors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _InspectionQuantity extends StatelessWidget {
  const _InspectionQuantity({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: CrabSenseColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: CrabSenseColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              color: CrabSenseColors.textSecondary,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            value.toString(),
            style: textTheme.titleLarge?.copyWith(
              color: CrabSenseColors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectionLoading extends StatelessWidget {
  const _InspectionLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 18),
      child: Column(
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: CrabSenseColors.primary,
            ),
          ),
          SizedBox(height: 12),
          Text('Đang tải nhiệm vụ kiểm tra...'),
        ],
      ),
    );
  }
}

class _InspectionNotice extends StatelessWidget {
  const _InspectionNotice({
    required this.icon,
    required this.message,
    this.onRetry,
  });

  final IconData icon;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          Icon(icon, size: 30, color: CrabSenseColors.textSecondary),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: CrabSenseColors.textSecondary,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tải lại'),
            ),
          ],
        ],
      ),
    );
  }
}
