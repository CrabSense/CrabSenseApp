import 'package:flutter/material.dart';

import '../../domain/models/crab_lot_stocking_models.dart';
import '../providers/crab_lot_stocking_provider.dart';
import '../widgets/crab_lot_stocking_tasks_section.dart';

class CrabLotStockingDetailScreen extends StatelessWidget {
  const CrabLotStockingDetailScreen({
    super.key,
    required this.provider,
    required this.task,
    required this.expectedScopeGeneration,
  });
  final CrabLotStockingProvider provider;
  final CrabLotStockingTask task;
  final int expectedScopeGeneration;

  String _time(DateTime? value) =>
      value == null ? 'Chưa có' : value.toLocal().toString();

  Future<void> _start(
    BuildContext context,
    CrabLotStockingDetails snapshot,
  ) async {
    if (!provider.isScopeCurrent(expectedScopeGeneration) ||
        !provider.canStart(task))
      return;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bắt đầu thả cua'),
        content: Text(
          'Xác nhận bắt đầu thả ${snapshot.assignment.targetQuantity} cua cho lô ${snapshot.lotCode}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!context.mounted ||
        accepted != true ||
        !provider.isScopeCurrent(expectedScopeGeneration))
      return;
    final outcome = await provider.startStocking(
      task,
      snapshot,
      expectedScopeGeneration: expectedScopeGeneration,
    );
    if (!context.mounted || !provider.isScopeCurrent(expectedScopeGeneration))
      return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(switch (outcome) {
          StockingStartOutcome.confirmed => 'Đã bắt đầu thả cua.',
          StockingStartOutcome.uncertain =>
            'Chưa xác định kết quả. Không gửi lại thao tác.',
          StockingStartOutcome.rejected =>
            'Dữ liệu đã thay đổi hoặc chưa đủ điều kiện. Hãy tải lại.',
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: provider,
    builder: (context, _) => PopScope(
      canPop: !provider.starting(task),
      child: Scaffold(
        appBar: AppBar(title: const Text('Chi tiết nhiệm vụ thả cua')),
        body: ListenableBuilder(
          listenable: provider,
          builder: (context, _) {
            if (!provider.isScopeCurrent(expectedScopeGeneration)) {
              return const Center(
                child: Text('Phiên làm việc đã thay đổi. Vui lòng quay lại.'),
              );
            }
            final details = provider.details;
            return RefreshIndicator(
              onRefresh: () async {
                await provider.loadTasks();
                if (provider.isScopeCurrent(expectedScopeGeneration)) {
                  await provider.loadDetails(task);
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (provider.loadingDetails || provider.starting(task))
                    const LinearProgressIndicator(),
                  if (provider.startUncertain(task))
                    const Text(
                      'Chưa xác định kết quả bắt đầu. Không gửi lại thao tác.',
                    ),
                  if (provider.startConfirmed(task) && details == null)
                    const Text('Đã bắt đầu. Hãy tải lại chi tiết.'),
                  if (provider.detailError != null) Text(provider.detailError!),
                  if (details == null && !provider.loadingDetails)
                    OutlinedButton(
                      onPressed: provider.starting(task)
                          ? null
                          : () async {
                              await provider.loadTasks();
                              if (provider.isScopeCurrent(
                                expectedScopeGeneration,
                              )) {
                                await provider.loadDetails(task);
                              }
                            },
                      child: const Text('Tải lại chi tiết'),
                    ),
                  if (details != null &&
                      details.assignment.id.toLowerCase() ==
                          task.assignmentId.toLowerCase()) ...[
                    Text(
                      details.lotCode,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Trạng thái: ${stockingStatusLabel(details.assignment.status)}',
                    ),
                    Text(
                      'Khu vực thực hiện (ID): ${details.assignment.farmingAreaId}',
                    ),
                    Text(
                      'Số cua cần thả: ${details.assignment.targetQuantity}',
                    ),
                    Text('Đã đăng ký: ${details.registeredQuantity}'),
                    Text('Còn lại: ${details.remainingQuantity}'),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value:
                          details.registeredQuantity /
                          details.assignment.targetQuantity,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Phân công lúc: ${_time(details.assignment.assignedAt)}',
                    ),
                    Text('Bắt đầu lúc: ${_time(details.assignment.startedAt)}'),
                    if (details.assignment.notes?.isNotEmpty == true)
                      Text('Ghi chú: ${details.assignment.notes}'),
                    if (details.assignment.isAssigned) ...[
                      const Text('Nhiệm vụ đang chờ bắt đầu thả cua.'),
                      FilledButton.icon(
                        onPressed: provider.canStart(task)
                            ? () => _start(context, details)
                            : null,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Bắt đầu thả cua'),
                      ),
                    ],
                    Text('Thả cua lúc: ${_time(details.stockedAt)}'),
                    if (details.assignment.isInProgress)
                      const Text(
                        'Đã bắt đầu. Đăng ký cua và phân bổ hộp thuộc bước tiếp theo.',
                      ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}
