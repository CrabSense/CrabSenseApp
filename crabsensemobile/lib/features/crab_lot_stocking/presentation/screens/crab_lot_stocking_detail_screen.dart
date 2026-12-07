import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../box_management/presentation/providers/boxes_provider.dart';
import '../../../crab_management/presentation/providers/crab_management_provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_registration_models.dart';
import '../providers/crab_lot_stocking_provider.dart';
import 'crab_lot_stocking_summary_screen.dart';
import '../../../harvest/presentation/utils/harvest_time.dart';
import '../widgets/crab_lot_stocking_progress.dart';
import '../widgets/crab_lot_registration_dialog.dart';

class CrabLotStockingDetailScreen extends ConsumerWidget {
  const CrabLotStockingDetailScreen({
    super.key,
    required this.provider,
    required this.task,
    required this.expectedScopeGeneration,
  });
  final CrabLotStockingProvider provider;
  final CrabLotStockingTask task;
  final int expectedScopeGeneration;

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

  Future<void> _register(BuildContext context, WidgetRef ref) async {
    final usedBoxIds = <String>{};
    bool isCurrent() =>
        context.mounted && provider.isScopeCurrent(expectedScopeGeneration);

    while (isCurrent() && provider.canRegister(task)) {
      final details = provider.details!;
      final request = await showDialog<RegistrationRequest>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CrabLotRegistrationDialog(
          details: details,
          usedBoxIds: usedBoxIds,
          loadBoxes: () => provider.registrationBoxes(
            task,
            details,
            expectedScopeGeneration,
          ),
        ),
      );
      if (!context.mounted || !isCurrent() || request == null) return;

      final result = await provider.register(
        task,
        details,
        request,
        expectedScopeGeneration,
      );
      if (!context.mounted || !isCurrent()) return;

      final uncertain = provider.registrationUncertain(task);
      if (result != null || uncertain) {
        ref.invalidate(boxesStateProvider);
        ref.invalidate(crabManagementProvider);
      }
      if (result == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              uncertain
                  ? 'Chưa xác nhận được kết quả lưu. Hãy kiểm tra hộp trước khi nhập lại.'
                  : 'Chưa lưu được cua. Hãy tải lại thông tin lô và hộp.',
            ),
          ),
        );
        return;
      }

      final crab = result.crabs.single;
      usedBoxIds.add(crab.boxId);
      final canContinue =
          result.remainingQuantity > 0 && provider.canRegister(task);
      final next = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: CrabSenseColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text('Đã lưu 1 con cua'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${crab.crabCode} · Hộp ${crab.boxCode}',
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Lô đã nhập ${result.registeredQuantity}/${result.targetQuantity} con.',
              ),
              if (result.remainingQuantity == 0)
                const Text('Đã nhập đủ số cua của lô.')
              else if (!canContinue)
                const Text('Tải lại chi tiết lô để tiếp tục nhập cua.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Xong'),
            ),
            if (canContinue)
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: FilledButton.styleFrom(
                  backgroundColor: CrabSenseColors.primary,
                  foregroundColor: CrabSenseColors.textOnDark,
                ),
                child: const Text('Nhập hộp tiếp theo'),
              ),
          ],
        ),
      );
      if (next != true) return;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: provider,
    builder: (context, _) => PopScope(
      canPop: !provider.starting(task) && !provider.registering(task),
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
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  88 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (provider.loadingDetails ||
                      provider.starting(task) ||
                      provider.registering(task))
                    const LinearProgressIndicator(),
                  if (provider.registering(task))
                    const Text('Đang lưu cua vào hộp…'),
                  if (provider.registrationUncertain(task))
                    const Text('Chưa xác định kết quả đăng ký. Không gửi lại.'),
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
                    CrabLotStockingProgress(
                      lotCode: details.lotCode,
                      areaId: details.assignment.farmingAreaId,
                      status: details.assignment.status,
                      target: details.assignment.targetQuantity,
                      registered: details.registeredQuantity,
                      remaining: details.remainingQuantity,
                    ),
                    const SizedBox(height: 12),
                    if (details.assignment.isInProgress &&
                        details.remainingQuantity > 0)
                      FilledButton.icon(
                        onPressed: provider.canRegister(task)
                            ? () => _register(context, ref)
                            : null,
                        icon: const Icon(Icons.add_box),
                        label: const Text('Nhập lần lượt theo hộp'),
                      ),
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
                    if (provider.canOpenSummary(task))
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => CrabLotStockingSummaryScreen(
                              provider: provider,
                              task: task,
                              generation: expectedScopeGeneration,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.assignment),
                        label: const Text('Xem kết quả thả cua'),
                      ),
                    if (details.assignment.isInProgress &&
                        details.remainingQuantity == 0)
                      const Text('Đã đăng ký đủ cua. Chờ lập tổng kết.'),
                    const Divider(height: 28),
                    Text(
                      'Phân công lúc: ${harvestTimeLabel(details.assignment.assignedAt)}',
                    ),
                    if (details.assignment.startedAt != null)
                      Text(
                        'Bắt đầu thả: ${harvestTimeLabel(details.assignment.startedAt)}',
                      ),
                    if (details.assignment.notes?.trim().isNotEmpty == true)
                      Text('Ghi chú: ${details.assignment.notes}'),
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
