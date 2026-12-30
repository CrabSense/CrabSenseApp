import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:get_it/get_it.dart';

import '../../../../shared/services/notification_service.dart';

import '../../../../core/providers/selected_farm_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../box_management/presentation/providers/boxes_provider.dart';
import '../../../crab_management/presentation/providers/crab_management_provider.dart';

import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_registration_models.dart';
import '../providers/crab_lot_stocking_provider.dart';
import '../widgets/crab_lot_stocking_tasks_section.dart';
import '../widgets/crab_lot_registration_dialog.dart';

class CrabLotStockingDetailScreen extends ConsumerStatefulWidget {
  const CrabLotStockingDetailScreen({
    super.key,
    required this.provider,
    required this.task,
    required this.expectedScopeGeneration,
    this.registrationBoxId,
    this.pendingContent,
    this.onBack,
  }) : assert((task == null) == (expectedScopeGeneration == null)),
       assert((task == null) == (pendingContent != null));
  final String? registrationBoxId;
  final VoidCallback? onBack;
  final CrabLotStockingProvider provider;
  final CrabLotStockingTask? task;
  final Widget? pendingContent;
  final int? expectedScopeGeneration;

  @override
  ConsumerState<CrabLotStockingDetailScreen> createState() =>
      _CrabLotStockingDetailScreenState();
}

class _CrabLotStockingDetailScreenState
    extends ConsumerState<CrabLotStockingDetailScreen> with WidgetsBindingObserver {
  CrabLotStockingProvider get provider => widget.provider;
  CrabLotStockingTask get task => widget.task!;
  int get expectedScopeGeneration => widget.expectedScopeGeneration!;
  String? get registrationBoxId => widget.registrationBoxId;
  VoidCallback? get onBack => widget.onBack;
  late final Timer _progressTimer;
  StreamSubscription<RemoteMessage>? _stockingUpdates;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (GetIt.I.isRegistered<NotificationService>()) {
      _stockingUpdates = GetIt.I<NotificationService>().foregroundMessages.listen(
        (message) {
          final assignment = widget.task?.assignmentId;
          if (assignment != null &&
              message.data['targetType'] == 'crab_lot_stocking_assignment' &&
              message.data['targetId']?.toString().toLowerCase() ==
                  assignment.toLowerCase()) {
            _refreshProgress();
          }
        },
      );
    }
    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) => _refreshProgress());
  }

  void _refreshProgress() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (widget.task != null &&
        (lifecycle == AppLifecycleState.resumed ||
            lifecycle == AppLifecycleState.inactive) &&
        provider.isScopeCurrent(expectedScopeGeneration)) {
      unawaited(provider.refreshProgress(task));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshProgress();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressTimer.cancel();
    unawaited(_stockingUpdates?.cancel());
    super.dispose();
  }

  String _time(DateTime? value) {
    if (value == null) return 'Chưa có';
    final local = value.toLocal();
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${twoDigits(local.day)}/${twoDigits(local.month)}/${local.year} '
        '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
  }

  Color _statusColor(CrabLotStockingAssignmentStatus status) => switch (status) {
    CrabLotStockingAssignmentStatus.assigned => CrabSenseColors.warning,
    CrabLotStockingAssignmentStatus.inProgress => CrabSenseColors.info,
    CrabLotStockingAssignmentStatus.summarySubmitted => CrabSenseColors.info,
    CrabLotStockingAssignmentStatus.completed => CrabSenseColors.success,
  };

  Color _statusBackground(CrabLotStockingAssignmentStatus status) =>
      switch (status) {
        CrabLotStockingAssignmentStatus.assigned =>
          CrabSenseColors.warningLight,
        CrabLotStockingAssignmentStatus.inProgress => CrabSenseColors.infoLight,
        CrabLotStockingAssignmentStatus.summarySubmitted =>
          CrabSenseColors.infoLight,
        CrabLotStockingAssignmentStatus.completed =>
          CrabSenseColors.successLight,
      };

  Widget _metric({
    required IconData icon,
    required String label,
    required int value,
    required Color color,
  }) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: CrabSenseColors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: const TextStyle(
              color: CrabSenseColors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: CrabSenseColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _infoRow({
    required IconData icon,
    required String label,
    required String value,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: CrabSenseColors.textSecondary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: CrabSenseColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  String _areaName(WidgetRef ref, String id, {bool listen = true}) {
    final normalizedId = id.trim().toLowerCase();
    final areas = (listen
            ? ref.watch(crabManagementProvider)
            : ref.read(crabManagementProvider))
        .dropdown
        .farmAreas;
    for (final area in areas) {
      if (area.id.trim().toLowerCase() == normalizedId &&
          area.name.trim().isNotEmpty) {
        return area.name;
      }
    }

    final selectedArea = listen
        ? ref.watch(selectedFarmProvider)
        : ref.read(selectedFarmProvider);
    if (selectedArea.id?.trim().toLowerCase() == normalizedId &&
        selectedArea.name.trim().isNotEmpty) {
      return selectedArea.name;
    }

    return 'Khu vực được phân công';
  }

  Future<void> _start(
    BuildContext context,
    CrabLotStockingDetails snapshot,
  ) async {
    if (!provider.isScopeCurrent(expectedScopeGeneration) ||
        !provider.canStart(task))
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

  Future<void> _reportShortfall(BuildContext context, int remaining) async {
    var quantity = '';
    var reason = '';
    final request = await showDialog<(int, String)>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final count = int.tryParse(quantity, radix: 10);
          final validCount = count != null && count > 0 && count <= remaining;
          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            title: const Text('Báo thiếu khi thả'),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: CrabSenseColors.primaryLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Còn $remaining con cần phân hộp',
                        style: const TextStyle(
                          color: CrabSenseColors.primaryDark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      label: const Text.rich(
                        TextSpan(
                          text: 'Số cua thiếu',
                          children: [
                            TextSpan(
                              text: ' *',
                              style: TextStyle(color: CrabSenseColors.danger),
                            ),
                          ],
                        ),
                      ),
                      suffixText: 'con',
                      errorText: quantity.isNotEmpty && !validCount
                          ? 'Số cua thiếu phải là số nguyên từ 1 đến $remaining con.'
                          : null,
                    ),
                    onChanged: (value) => update(() => quantity = value.trim()),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    minLines: 2,
                    maxLines: 3,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      label: const Text.rich(
                        TextSpan(
                          text: 'Lý do thiếu',
                          children: [
                            TextSpan(
                              text: ' *',
                              style: TextStyle(color: CrabSenseColors.danger),
                            ),
                          ],
                        ),
                      ),
                      counterText: '',
                      alignLabelWithHint: true,
                    ),
                    onChanged: (value) => update(() => reason = value.trim()),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Hủy'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  backgroundColor: CrabSenseColors.primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: validCount && reason.isNotEmpty
                    ? () => Navigator.pop(dialogContext, (count, reason))
                    : null,
                child: const Text('Gửi báo thiếu'),
              ),
            ],
          );
        },
      ),
    );
    if (!context.mounted || request == null ||
        !provider.isScopeCurrent(expectedScopeGeneration)) return;
    final sent = await provider.reportShortfall(task, request.$1, request.$2);
    if (!context.mounted || !provider.isScopeCurrent(expectedScopeGeneration)) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(sent
        ? 'Đã gửi báo thiếu khi thả.' : 'Chưa xác nhận được kết quả gửi báo thiếu khi thả.')));
  }

  Future<void> _register(
    BuildContext context,
    WidgetRef ref,
    CrabLotStockingDetails d,
  ) async {
    if (!provider.canRegister(task)) return;
    final result = await showDialog<RegistrationResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CrabLotRegistrationDialog(
        details: d,
        areaName: _areaName(
          ref,
          d.assignment.farmingAreaId,
          listen: false,
        ),
        initialBoxId: registrationBoxId,
        uploadPhotos: (files) => provider.uploadRegistrationPhotos(files, expectedScopeGeneration),
        detailsUpdates: provider,
        currentDetails: () => provider.isScopeCurrent(expectedScopeGeneration)
            ? provider.details : null,
        submitError: () => provider.registrationError(task) ??
            'Không thể đăng ký. Hãy kiểm tra lại chỉ tiêu và hộp.',
        isUncertain: () => provider.registrationUncertain(task),
        submit: (request) async {
          final current = provider.details;
          if (current == null) return null;
          return provider.register(task, current, request, expectedScopeGeneration);
        },
        lockBoxes: (ids, sessionId) =>
            provider.lockRegistrationBoxes(task, expectedScopeGeneration, ids, sessionId),
        releaseBoxes: (sessionId) =>
            provider.releaseRegistrationBoxes(sessionId, expectedScopeGeneration),
        loadBoxes: () {
          final current = provider.details;
          if (current == null) throw StateError('Registration details unavailable.');
          return provider.registrationBoxes(task, current, expectedScopeGeneration);
        },
      ),
    );
    if (!context.mounted || !provider.isScopeCurrent(expectedScopeGeneration))
      return;
    if (result == null && provider.registrationUncertain(task)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            provider.registrationUncertain(task)
                ? 'Chưa xác định kết quả. Không gửi lại.'
                : provider.registrationError(task) ?? 'Không thể đăng ký. Hãy tải lại.',
          ),
        ),
      );
    }
    if (result != null || provider.registrationUncertain(task)) {
      ref.invalidate(boxesStateProvider);
      ref.invalidate(crabManagementProvider);
    }
    if (result != null && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          final listHeight = (MediaQuery.sizeOf(ctx).height * .42)
              .clamp(190.0, 380.0)
              .toDouble();
          return AlertDialog(
            title: const Row(
              children: [
                Icon(
                  Icons.check_circle_outline,
                  color: CrabSenseColors.success,
                ),
                SizedBox(width: 10),
                Expanded(child: Text('Đăng ký thành công')),
              ],
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CrabSenseColors.primaryLight,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${result.registeredInOperation} cua đã được đăng ký',
                          style: const TextStyle(
                            color: CrabSenseColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Lô ${d.lotCode}',
                          style: const TextStyle(
                            color: CrabSenseColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: listHeight,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(ctx).copyWith(
                        scrollbars: false,
                      ),
                      child: ListView.separated(
                        padding: EdgeInsets.zero,
                        physics: const BouncingScrollPhysics(),
                        itemCount: result.crabs.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final crab = result.crabs[index];
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: CrabSenseColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: CrabSenseColors.border),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 17,
                                  backgroundColor:
                                      CrabSenseColors.primaryLight,
                                  foregroundColor: CrabSenseColors.primary,
                                  child: Text('${index + 1}'),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        crab.crabCode,
                                        style: const TextStyle(
                                          color: CrabSenseColors.textPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text('QR: ${crab.qrCode}'),
                                      Text('Hộp đã phân: ${crab.boxCode}'),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.check_circle,
                                  color: CrabSenseColors.success,
                                  size: 20,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Xong'),
              ),
            ],
          );
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: provider,
    builder: (context, _) => PopScope(
      canPop: widget.task == null ||
          (!provider.starting(task) &&
              !provider.registering(task) &&
              !provider.areaActionBusy(task)),
      child: Scaffold(
        backgroundColor: CrabSenseColors.background,
        appBar: AppBar(
          leading: onBack == null ? null : BackButton(onPressed: onBack),
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text(
            'Chi tiết thả cua',
            style: TextStyle(color: Colors.white),
          ),
        ),
        body: widget.pendingContent ?? ListenableBuilder(
          listenable: provider,
          builder: (context, _) {
            if (!provider.isScopeCurrent(expectedScopeGeneration)) {
              return const Center(
                child: Text('Phiên làm việc đã thay đổi. Vui lòng quay lại.'),
              );
            }
            final starting = provider.starting(task);
            final details = provider.startingDetails(task) ?? provider.details;
            final status = provider.areaCompletionConfirmed(task)
                ? CrabLotStockingAssignmentStatus.completed
                : details?.assignment.status ?? task.assignmentStatus;
            return RefreshIndicator(
              onRefresh: () async {
                if (provider.starting(task)) return;
                await provider.loadTasks();
                if (provider.isScopeCurrent(expectedScopeGeneration)) {
                  await provider.loadDetails(task);
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (!starting &&
                      (provider.loadingDetails || provider.registering(task)))
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: LinearProgressIndicator(),
                    ),
                  if (provider.registrationUncertain(task))
                    const _StockingNotice(
                      icon: Icons.info_outline,
                      message:
                          'Chưa xác định kết quả đăng ký. Không gửi lại thao tác.',
                      color: CrabSenseColors.warning,
                      background: CrabSenseColors.warningLight,
                    ),
                  if (provider.startUncertain(task))
                    const _StockingNotice(
                      icon: Icons.info_outline,
                      message:
                          'Chưa xác định kết quả bắt đầu. Không gửi lại thao tác.',
                      color: CrabSenseColors.warning,
                      background: CrabSenseColors.warningLight,
                    ),
                  if (provider.startConfirmed(task) && details == null)
                    const _StockingNotice(
                      icon: Icons.check_circle_outline,
                      message: 'Đã bắt đầu. Hãy tải lại chi tiết.',
                      color: CrabSenseColors.success,
                      background: CrabSenseColors.successLight,
                    ),
                  if (!starting && provider.detailError != null)
                    _StockingNotice(
                      icon: Icons.error_outline,
                      message: provider.detailError!,
                      color: CrabSenseColors.danger,
                      background: CrabSenseColors.dangerLight,
                    ),
                  if (details == null && !provider.loadingDetails)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.inbox_outlined,
                              size: 40,
                              color: CrabSenseColors.textHint,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Chưa tải được thông tin nhiệm vụ',
                              style: TextStyle(
                                color: CrabSenseColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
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
                              icon: const Icon(Icons.refresh),
                              label: const Text('Tải lại chi tiết'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (details != null &&
                      details.assignment.id.toLowerCase() ==
                          task.assignmentId.toLowerCase()) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: CrabSenseColors.primaryLight,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                    Icons.sailing_outlined,
                                    color: CrabSenseColors.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        details.lotCode,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        _areaName(
                                          ref,
                                          details.assignment.farmingAreaId,
                                        ),
                                        style: const TextStyle(
                                          color:
                                              CrabSenseColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (inboundStageLabel(details.inboundStage)
                                case final label?)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text('Trạng thái lô: $label'),
                              ),
                            const SizedBox(height: 14),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: _statusBackground(
                                    status,
                                  ),
                                  borderRadius: BorderRadius.circular(30),
                                ),
                                child: Text(
                                  stockingStatusLabel(
                                    status,
                                    remainingQuantity: details.remainingQuantity,
                                  ),
                                  style: TextStyle(
                                    color: _statusColor(
                                      status,
                                    ),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _metric(
                          icon: Icons.sailing_outlined,
                          label: 'Chỉ tiêu thả',
                          value: details.assignment.targetQuantity,
                          color: CrabSenseColors.primary,
                        ),
                        const SizedBox(width: 8),
                        _metric(
                          icon: Icons.check_circle_outline,
                          label: 'Đã phân hộp',
                          value: details.registeredQuantity,
                          color: CrabSenseColors.success,
                        ),
                        const SizedBox(width: 8),
                        _metric(
                          icon: Icons.hourglass_bottom,
                          label: 'Còn lại',
                          value: details.remainingQuantity,
                          color: CrabSenseColors.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Tiến độ phân hộp',
                                    style: TextStyle(
                                      color: CrabSenseColors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${details.registeredQuantity}/${details.assignment.targetQuantity}',
                                  style: const TextStyle(
                                    color: CrabSenseColors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: LinearProgressIndicator(
                                minHeight: 9,
                                value: (details.registeredQuantity /
                                        details.assignment.targetQuantity)
                                    .clamp(0.0, 1.0),
                                backgroundColor: CrabSenseColors.border,
                                color: CrabSenseColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Thời gian thực hiện',
                              style: TextStyle(
                                color: CrabSenseColors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _infoRow(
                              icon: Icons.assignment_outlined,
                              label: 'Được phân công',
                              value: _time(details.assignment.assignedAt),
                            ),
                            _infoRow(
                              icon: Icons.play_circle_outline,
                              label: 'Bắt đầu thả',
                              value: _time(details.assignment.startedAt),
                            ),
                            _infoRow(
                              icon: Icons.check_circle_outline,
                              label: 'Hoàn tất thả',
                              value: _time(details.stockingApprovedAt ??
                                  (details.assignment.isCompleted
                                      ? details.assignment.updatedAt : null)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (details.assignment.notes?.isNotEmpty == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Ghi chú phân công',
                                  style: TextStyle(
                                    color: CrabSenseColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(details.assignment.notes!),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            );
          },
        ),
        bottomNavigationBar: widget.task == null ? null : ListenableBuilder(
          listenable: provider,
          builder: (context, _) {
            final starting = provider.starting(task);
            final details = provider.startingDetails(task) ?? provider.details;
            if (details == null ||
                details.assignment.id.toLowerCase() !=
                    task.assignmentId.toLowerCase()) {
              return const SizedBox.shrink();
            }
            final actions = <Widget>[];
            if (details.assignment.isAssigned) {
              actions.add(
                FilledButton.icon(
                  onPressed: provider.canStart(task)
                      ? () => _start(context, details)
                      : null,
                  icon: starting
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow),
                  label: Text(starting ? 'Đang bắt đầu…' : 'Bắt đầu thả cua'),
                ),
              );
            }
            final completed = provider.areaCompletionConfirmed(task);
            final completing = provider.areaActionBusy(task);
            if (details.assignment.isInProgress && !completed) {
              if (details.remainingQuantity == 0)
                actions.add(FilledButton.icon(
                  onPressed: provider.canCompleteArea(task) ? () async {
                    final completed = await provider.completeArea(task);
                    if (!context.mounted || !provider.isScopeCurrent(expectedScopeGeneration)) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(completed
                          ? 'Khu đã hoàn thành.'
                          : 'Chưa xác nhận được. Hãy kiểm tra lại trạng thái nhiệm vụ.'),
                    ));
                  } : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    foregroundColor: Colors.white,
                    backgroundColor: CrabSenseColors.primary,
                  ),
                  icon: completing
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: Text(completing ? 'Đang xác nhận…' : 'Xác nhận hoàn thành khu'),
                ));
              else
                actions.add(
                FilledButton.icon(
                  onPressed: provider.canRegister(task)
                      ? () => _register(context, ref, details)
                      : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    foregroundColor: Colors.white,
                    backgroundColor: CrabSenseColors.primary,
                  ),
                  icon: const Icon(Icons.add_box_outlined, size: 20),
                  label: const Text('Đăng ký cua và phân bổ hộp'),
                ),
              );
              if (details.remainingQuantity > 0) {
                if (provider.shortfallPending(task)) {
                  actions.add(const Text('Chờ quản lý duyệt'));
                } else {
                  actions.add(
                    OutlinedButton.icon(
                      onPressed: provider.canRegister(task)
                          ? () => _reportShortfall(context, details.remainingQuantity)
                          : null,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        foregroundColor: CrabSenseColors.primary,
                      ),
                      icon: const Icon(Icons.report_problem_outlined, size: 20),
                      label: const Text('Báo thiếu khi thả'),
                    ),
                  );
                }
              }
            }
            if (actions.isEmpty) return const SizedBox.shrink();
            return SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: const BoxDecoration(
                  color: CrabSenseColors.surface,
                  border: Border(
                    top: BorderSide(color: CrabSenseColors.border),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: actions
                      .map(
                        (action) => Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: SizedBox(width: double.infinity, child: action),
                        ),
                      )
                      .toList(),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _StockingNotice extends StatelessWidget {
  const _StockingNotice({
    required this.icon,
    required this.message,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String message;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            style: TextStyle(color: color, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}
