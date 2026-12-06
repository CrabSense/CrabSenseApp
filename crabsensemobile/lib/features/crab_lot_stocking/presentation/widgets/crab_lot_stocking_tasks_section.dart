import 'package:flutter/material.dart';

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
    required this.onOpenTask,
  });
  final CrabLotStockingProvider provider;
  final Future<void> Function(CrabLotStockingTask) onOpenTask;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: provider,
    builder: (context, _) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Nhiệm vụ thả cua',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Tải lại nhiệm vụ',
                  onPressed: provider.loadingTasks || provider.loadingDetails
                      ? null
                      : provider.loadTasks,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (provider.loadingTasks || provider.loadingDetails)
              const LinearProgressIndicator(),
            if (provider.taskError != null) Text(provider.taskError!),
            if (!provider.loadingTasks &&
                provider.taskError == null &&
                provider.tasks.isEmpty)
              const Text('Chưa có nhiệm vụ thả cua được giao.'),
            for (final task in provider.tasks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(task.lotCode),
                subtitle: Text(
                  '${stockingStatusLabel(task.assignmentStatus)} • ${task.registeredQuantity}/${task.targetQuantity} cua',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: provider.loadingDetails || !provider.canOpenTask(task)
                    ? null
                    : () => onOpenTask(task),
              ),
          ],
        ),
      ),
    ),
  );
}
