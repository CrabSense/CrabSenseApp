import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_inspection_models.dart';
import '../../domain/validators/crab_lot_inspection_validator.dart';
import '../providers/crab_lot_inspection_provider.dart';

/// Online-only details for a server-assigned Staff inspection.
///
/// The Scheduled Tasks screen owns the provider. This route must never
/// dispose it or render details belonging to another assignment/session.
class CrabLotInspectionDetailScreen extends StatelessWidget {
  const CrabLotInspectionDetailScreen({
    required this.provider,
    required this.task,
    required this.expectedScopeGeneration,
    this.onBack,
    super.key,
  });

  final CrabLotInspectionProvider provider;
  final CrabLotInspectionTask task;
  final int expectedScopeGeneration;
  final VoidCallback? onBack;

  bool _sameId(String first, String second) =>
      first.toLowerCase() == second.toLowerCase();

  bool get _scopeCurrent => provider.isScopeCurrent(expectedScopeGeneration);

  bool _matchesDetails(CrabLotInspectionDetails details) {
    final assignment = details.assignment;
    final staffId = provider.staffUserId;

    return _scopeCurrent &&
        staffId != null &&
        assignment != null &&
        assignment.isStaffInspection &&
        _sameId(details.crabLotId, task.crabLotId) &&
        _sameId(assignment.crabLotId, task.crabLotId) &&
        _sameId(assignment.id, task.inspectionAssignmentId) &&
        _sameId(assignment.inspectorUserId, task.inspectorUserId) &&
        _sameId(assignment.inspectorUserId, staffId);
  }

  Future<void> _refresh() async {
    if (!_scopeCurrent ||
        provider.loadingDetails ||
        provider.submitting ||
        provider.refreshingAfterSubmission) {
      return;
    }

    if (!provider.canRefreshDetails(task)) {
      await provider.loadTasks();
    }

    if (!_scopeCurrent || !provider.canRefreshDetails(task)) {
      return;
    }

    await provider.loadDetails(task);
  }

  String _formatDate(DateTime value) {
    final date = value.toLocal();

    String two(int number) => number.toString().padLeft(2, '0');

    return '${two(date.day)}/${two(date.month)}/${date.year}'
        ' - ${two(date.hour)}:${two(date.minute)}';
  }

  String _inspectionStatus(CrabLotInspectionDetails details) =>
      switch (details.latestReport?.status) {
        'Submitted' => 'Đã gửi báo cáo - Chờ duyệt',
        'Accepted' => 'Báo cáo đã được chấp nhận',
        'ChangesRequested' => 'Báo cáo đã bị từ chối',
        _ =>
          details.canSubmitReport
              ? 'Chờ thực hiện kiểm tra'
              : 'Xem thông tin kiểm tra',
      };

  String _lotStatus(String value) => switch (value) {
    'Pending' => 'Chờ kiểm tra',
    'Allocating' || 'InProgress' => 'Đang phân bổ',
    'PendingApproval' => 'Chờ phê duyệt',
    'Completed' => 'Hoàn thành',
    'Cancelled' => 'Đã hủy',
    _ => value,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: provider,
    builder: (context, _) {
      final current = _scopeCurrent;
      final loading = current && provider.loadingDetails;
      final details = current ? provider.details : null;

      final canDisplay = details != null && _matchesDetails(details);

      return Scaffold(
        backgroundColor: CrabSenseColors.background,
        appBar: AppBar(
          leading: onBack == null ? null : BackButton(onPressed: onBack),
          title: const Text('Chi tiết kiểm tra'),
          actions: [
            IconButton(
              tooltip: 'Tải lại thông tin kiểm tra',
              onPressed:
                  current &&
                      !loading &&
                      !provider.submitting &&
                      !provider.refreshingAfterSubmission
                  ? _refresh
                  : null,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: !current
              ? _buildNotice(
                  context,
                  icon: Icons.lock_outline,
                  message:
                      'Phiên đăng nhập đã thay đổi. '
                      'Vui lòng quay lại danh sách nhiệm vụ.',
                )
              : loading && !canDisplay
              ? const Center(
                  child: CircularProgressIndicator(
                    color: CrabSenseColors.primary,
                  ),
                )
              : !canDisplay
              ? _buildNotice(
                  context,
                  icon: Icons.cloud_off_outlined,
                  message:
                      provider.detailError ??
                      'Chưa xác minh được chi tiết nhiệm vụ kiểm tra.',
                  onRetry: _refresh,
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (provider.loadingDetails ||
                          provider.refreshingAfterSubmission) ...[
                        const LinearProgressIndicator(),
                        const SizedBox(height: 12),
                      ],
                      if (provider.detailError != null) ...[
                        _InspectionDetailPanel(
                          title: 'Thông tin đồng bộ',
                          icon: Icons.sync_problem_outlined,
                          children: [Text(provider.detailError!)],
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (details.latestReport != null &&
                          provider.taskError != null &&
                          !provider.refreshingAfterSubmission) ...[
                        _InspectionDetailPanel(
                          title: 'Danh sách nhiệm vụ',
                          icon: Icons.info_outline,
                          children: [
                            const Text(
                              'Báo cáo đã được xác nhận. '
                              'Danh sách nhiệm vụ chưa được đồng bộ.',
                            ),
                            OutlinedButton.icon(
                              onPressed:
                                  provider.loadingTasks || provider.submitting
                                  ? null
                                  : provider.loadTasks,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Tải lại danh sách'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      _buildHeader(context, details),
                      const SizedBox(height: 14),
                      _buildDeclaredQuantities(context, details),
                      const SizedBox(height: 14),
                      _buildAssignment(context, details.assignment!),
                      const SizedBox(height: 14),
                      _buildReport(context, details),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
        ),
      );
    },
  );

  Widget _buildHeader(BuildContext context, CrabLotInspectionDetails details) {
    final textTheme = Theme.of(context).textTheme;
    final report = details.latestReport;
    final reportStatusColor = switch (report?.status) {
      'Submitted' => CrabSenseColors.warning,
      'Accepted' => CrabSenseColors.success,
      'ChangesRequested' => CrabSenseColors.danger,
      _ => CrabSenseColors.primary,
    };

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: CrabSenseColors.primaryDark,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.fact_check_outlined,
                  size: 23,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Lô cua được phân công',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      details.lotCode,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _headerStatusChip(
                _inspectionStatus(details),
                background: reportStatusColor,
              ),
              _headerStatusChip(
                'Lô: ${_lotStatus(details.crabLotStatus)}',
                background: Colors.white.withValues(alpha: 0.12),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerStatusChip(String label, {required Color background}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  Widget _buildDeclaredQuantities(
    BuildContext context,
    CrabLotInspectionDetails details,
  ) => _InspectionDetailPanel(
    title: 'Thông tin khai báo',
    icon: Icons.inventory_2_outlined,
    children: [
      Row(
        children: [
          _InspectionQuantityTile(
            label: 'Tổng khai báo',
            value: details.declaredQuantity,
          ),
          const SizedBox(width: 8),
          _InspectionQuantityTile(
            label: 'Cua chết',
            value: details.declaredDeadOnArrival,
          ),
          const SizedBox(width: 8),
          _InspectionQuantityTile(
            label: 'Cua sống',
            value: details.declaredQuantity - details.declaredDeadOnArrival,
          ),
        ],
      ),
    ],
  );

  Widget _buildAssignment(
    BuildContext context,
    CrabLotInspectionAssignment assignment,
  ) => _InspectionDetailPanel(
    title: 'Thông tin phân công',
    icon: Icons.assignment_ind_outlined,
    children: [
      _InspectionDetailValue(
        label: 'Ngày phân công',
        value: _formatDate(assignment.assignedAt),
      ),
      _InspectionDetailValue(
        label: 'Trạng thái phân công',
        value: assignment.isCompleted ? 'Đã hoàn thành' : 'Đã phân công',
      ),
      if (assignment.notes?.trim().isNotEmpty == true) ...[
        Text(
          'Ghi chú của quản lý',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: CrabSenseColors.textSecondary),
        ),
        Text(assignment.notes!),
      ] else
        const Text(
          'Không có ghi chú phân công.',
          style: TextStyle(color: CrabSenseColors.textSecondary),
        ),
    ],
  );

  Widget _buildReport(BuildContext context, CrabLotInspectionDetails details) {
    final report = details.latestReport;

    if (details.canSubmitReport) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (report != null) ...[
            _InspectionDetailPanel(
              title: 'Yêu cầu chỉnh sửa báo cáo',
              icon: Icons.edit_note_outlined,
              children: [
                const Text('Quản lý yêu cầu cập nhật nội dung kiểm tra.'),
                if (report.reviewNotes?.trim().isNotEmpty == true) ...[
                  const Text(
                    'Ghi chú của quản lý',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(report.reviewNotes!),
                ],
              ],
            ),
            const SizedBox(height: 14),
          ],
          _InspectionSubmissionForm(
            key: ValueKey(
              '$expectedScopeGeneration:${details.assignment!.id}:'
              '${details.assignment!.concurrencyVersion}:'
              '${details.latestReport?.id ?? 'initial'}:'
              '${details.latestReport?.concurrencyVersion ?? 0}:'
              '${details.crabLotConcurrencyVersion}',
            ),
            provider: provider,
            task: task,
            snapshot: details,
            expectedScopeGeneration: expectedScopeGeneration,
          ),
        ],
      );
    }

    if (report == null) {
      return _InspectionDetailPanel(
        title: 'Báo cáo kiểm tra',
        icon: Icons.description_outlined,
        children: [
          const Text('Chưa có báo cáo kiểm tra.'),
          Text(
            details.canSubmitReport
                ? 'Nhiệm vụ đang chờ thực hiện kiểm tra.'
                : 'Vui lòng tải lại để xác minh trạng thái nhiệm vụ.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: CrabSenseColors.textSecondary,
            ),
          ),
        ],
      );
    }

    final isGood = report.result == CrabLotInspectionResult.good;

    final notice = switch (report.status) {
      'Submitted' =>
        'Báo cáo đã được gửi. '
            'Vui lòng chờ quản lý phê duyệt.',
      'Accepted' => 'Quản lý đã chấp nhận báo cáo kiểm tra.',
      'ChangesRequested' =>
        'Quản lý đã từ chối báo cáo và sẽ thực hiện kiểm tra trực tiếp.',
      _ => 'Thông tin báo cáo kiểm tra.',
    };

    return _InspectionDetailPanel(
      title: 'Kết quả kiểm tra thực tế',
      icon: Icons.fact_check_outlined,
      children: [
        _InspectionDetailValue(
          label: 'Tổng số cua thực tế',
          value: report.actualQuantity.toString(),
        ),
        _InspectionDetailValue(
          label: 'Số cua chết thực tế',
          value: report.actualDeadOnArrival.toString(),
        ),
        _InspectionDetailValue(
          label: 'Số cua sống thực tế',
          value: report.actualLiveQuantity.toString(),
        ),
        const Divider(color: CrabSenseColors.border),
        _InspectionDetailValue(
          label: 'Kết quả kiểm tra',
          value: isGood ? 'Đạt' : 'Không đạt',
          valueColor: isGood
              ? CrabSenseColors.primary
              : CrabSenseColors.danger,
        ),
        _InspectionDetailValue(
          label: 'Phiên bản báo cáo',
          value: report.revisionNumber.toString(),
        ),
        _InspectionDetailValue(
          label: 'Thời gian gửi',
          value: _formatDate(report.submittedAt),
        ),
        if (report.reviewedAt != null)
          _InspectionDetailValue(
            label: 'Thời gian duyệt',
            value: _formatDate(report.reviewedAt!),
          ),
        if (report.conditionNotes?.trim().isNotEmpty == true) ...[
          const Text(
            'Ghi chú tình trạng',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(report.conditionNotes!),
        ],
        if (report.rejectionReason?.trim().isNotEmpty == true) ...[
          const Text(
            'Lý do không đạt',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(report.rejectionReason!),
        ],
        if (report.reviewNotes?.trim().isNotEmpty == true) ...[
          const Text(
            'Phản hồi của quản lý',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(report.reviewNotes!),
        ],
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: report.isChangesRequested
                ? CrabSenseColors.danger
                : CrabSenseColors.primaryLight,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                report.isChangesRequested ? Icons.cancel_outlined : Icons.info_outline,
                size: 20,
                color: report.isChangesRequested
                    ? Colors.white
                    : CrabSenseColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  notice,
                  style: TextStyle(
                    color: report.isChangesRequested
                        ? Colors.white
                        : CrabSenseColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNotice(
    BuildContext context, {
    required IconData icon,
    required String message,
    VoidCallback? onRetry,
  }) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: CrabSenseColors.textSecondary),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tải lại'),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Collects an initial inspection report for one authoritative snapshot.
///
/// This widget does not own the provider, authentication or HTTP transport.
class _InspectionSubmissionForm extends StatefulWidget {
  const _InspectionSubmissionForm({
    required this.provider,
    required this.task,
    required this.snapshot,
    required this.expectedScopeGeneration,
    super.key,
  });

  final CrabLotInspectionProvider provider;
  final CrabLotInspectionTask task;
  final CrabLotInspectionDetails snapshot;
  final int expectedScopeGeneration;

  @override
  State<_InspectionSubmissionForm> createState() =>
      _InspectionSubmissionFormState();
}

class _InspectionSubmissionFormState extends State<_InspectionSubmissionForm> {
  final _formKey = GlobalKey<FormState>();

  final _quantity = TextEditingController();
  final _deadOnArrival = TextEditingController(text: '0');
  final _conditionNotes = TextEditingController();

  CrabLotInspectionResult? _result;
  bool _sending = false;
  bool _submitted = false;
  String? _message;

  CrabLotInspectionProvider get _provider => widget.provider;

  bool get _busy => _sending || _provider.submitting;

  bool get _scopeCurrent =>
      _provider.isScopeCurrent(widget.expectedScopeGeneration);

  bool get _canSubmit =>
      !_busy &&
      _scopeCurrent &&
      identical(_provider.details, widget.snapshot) &&
      _provider.canSubmitReport(widget.task);

  int? get _receivedCount =>
      CrabLotInspectionValidator.parseQuantity(_quantity.text);

  int? get _actualQuantity => _receivedCount;

  int? get _actualDOA =>
      CrabLotInspectionValidator.parseQuantity(_deadOnArrival.text);

  int? get _actualLiveQuantity {
    final received = _receivedCount;
    final doa = _actualDOA;

    if (CrabLotInspectionValidator.validateReceivedCounts(received, doa) != null ||
        received == null || doa == null) {
      return null;
    }

    return received - doa;
  }

  void _onInputChanged(String _) {
    setState(() {
      _message = null;
      _submitted = false;
    });
  }

  void _selectResult(CrabLotInspectionResult result) {
    if (_busy || !_scopeCurrent) {
      return;
    }

    setState(() {
      _result = result;
      _message = null;
    });
  }

  Future<void> _submit() async {
    if (!_canSubmit) {
      return;
    }

    _submitted = true;
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final quantity = _actualQuantity;
    final doa = _actualDOA;
    final result = _result;
    final assignment = widget.snapshot.assignment;

    final resultError = CrabLotInspectionValidator.validateResult(
      result,
      quantity,
      doa,
    );

    if (quantity == null ||
        doa == null ||
        result == null ||
        assignment == null ||
        resultError != null) {
      setState(() {
        _message = resultError ?? 'Vui lòng nhập đầy đủ kết quả kiểm tra.';
      });
      return;
    }

    final request = SubmitCrabLotInspectionReportRequest(
      actualQuantity: quantity,
      actualDeadOnArrival: doa,
      result: result,
      expectedAssignmentVersion: assignment.concurrencyVersion,
      previousReportId: widget.snapshot.latestReport?.id,
      conditionNotes: _conditionNotes.text,
    );

    final validationError =
        CrabLotInspectionValidator.validateSubmissionRequest(request);

    if (validationError != null) {
      setState(() {
        _message = validationError;
      });
      return;
    }

    // Lock this form before the first asynchronous confirmation step.
    setState(() {
      _sending = true;
      _message = null;
    });

    FocusScope.of(context).unfocus();

    final messenger = ScaffoldMessenger.maybeOf(context);

    try {
      final approved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          final passed = result == CrabLotInspectionResult.good;
          final resultColor = passed ? CrabSenseColors.primary : Colors.red.shade700;
          Widget metric(String label, int value) => Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 76),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(
                color: CrabSenseColors.surfaceAlt,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: CrabSenseColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(label, style: const TextStyle(color: CrabSenseColors.textSecondary, fontSize: 11)),
                  const SizedBox(height: 5),
                  Text('$value con', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: CrabSenseColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 14)),
                ],
              ),
            ),
          );
          return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 10),
          contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
          actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          title: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: CrabSenseColors.primaryLight,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.fact_check_outlined, color: CrabSenseColors.primary),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Xác nhận gửi báo cáo',
                  style: TextStyle(
                    color: CrabSenseColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.58),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: CrabSenseColors.primaryLight,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.inventory_2_outlined, color: CrabSenseColors.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Lô cua', style: TextStyle(color: CrabSenseColors.textSecondary, fontSize: 12)),
                                const SizedBox(height: 3),
                                Text(widget.snapshot.lotCode, style: const TextStyle(color: CrabSenseColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 16)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        metric('Số cua thực nhận', quantity),
                        const SizedBox(width: 8),
                        metric('Số cua chết thực tế', doa),
                        const SizedBox(width: 8),
                        metric('Số cua sống thực tế', quantity - doa),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: resultColor.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: resultColor.withValues(alpha: 0.28)),
                      ),
                      child: Row(
                        children: [
                          Icon(passed ? Icons.check_circle_outline : Icons.cancel_outlined, color: resultColor, size: 20),
                          const SizedBox(width: 9),
                          const Text('Kết quả kiểm tra', style: TextStyle(color: CrabSenseColors.textSecondary)),
                          const Spacer(),
                          Text(passed ? 'Đạt' : 'Không đạt', style: TextStyle(color: resultColor, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Xác nhận gửi'),
            ),
          ],
        );
        },
      );

      if (!mounted ||
          approved != true ||
          !_scopeCurrent ||
          !identical(_provider.details, widget.snapshot) ||
          !_provider.canSubmitReport(widget.task)) {
        return;
      }

      // Capture the operation context before the form can be removed
      // by the confirmed read-only report.
      final operationProvider = _provider;
      final operationTask = widget.task;
      final operationGeneration = widget.expectedScopeGeneration;

      final submission = await operationProvider.submitReport(
        operationTask,
        request,
        expectedScopeGeneration: operationGeneration,
      );

      if (!operationProvider.isScopeCurrent(operationGeneration)) {
        return;
      }

      if (submission.outcome ==
          CrabLotInspectionSubmissionOutcome.scopeChanged) {
        return;
      }

      if (mounted) {
        setState(() {
          _message = submission.message;
        });
      }

      // The form may be replaced by the authoritative report after POST.
      // Use the captured messenger only while the original scope is valid.
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(submission.message)));
      }

      // Confirmed submission is independent of subsequent GET results.
      // The form may already have been removed from the widget tree.
      if (submission.isConfirmed) {
        await operationProvider.refreshAfterSubmission(
          operationTask,
          expectedScopeGeneration: operationGeneration,
        );
      }
    } on Object {
      if (mounted && _scopeCurrent) {
        setState(() {
          _message =
              'Không thể hoàn tất thao tác. '
              'Vui lòng tải lại thông tin để xác minh.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Widget _quantityField({
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
    required bool enabled,
  }) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.number,
    maxLength: 10,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      counterText: '',
    ),
    validator: validator,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    onChanged: _onInputChanged,
  );

  Widget _notesField({
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
    required bool enabled,
  }) => TextFormField(
    controller: controller,
    enabled: enabled,
    minLines: 2,
    maxLines: 4,
    maxLength: CrabLotInspectionValidator.maxNotesLength,
    decoration: InputDecoration(
      labelText: label,
      alignLabelWithHint: true,
      border: const OutlineInputBorder(),
    ),
    validator: validator,
    onChanged: _onInputChanged,
  );

  Widget _resultOption({
    required CrabLotInspectionResult result,
    required String label,
    required bool enabled,
  }) {
    final selected = _result == result;
    final color = result == CrabLotInspectionResult.good
        ? CrabSenseColors.primary
        : Colors.red;

    return InkWell(
      onTap: enabled ? () => _selectResult(result) : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.08) : null,
          border: Border.all(
            color: selected ? color : CrabSenseColors.border,
            width: selected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Radio<CrabLotInspectionResult>(
              value: result,
              groupValue: _result,
              activeColor: color,
              onChanged: enabled
                  ? (value) {
                      if (value != null) _selectResult(value);
                    }
                  : null,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && _scopeCurrent;
    final liveQuantity = _actualLiveQuantity;

    return PopScope(
      canPop: !_busy,
      child: _InspectionDetailPanel(
        title: 'Kiểm tra trực tiếp lô cua',
        icon: Icons.fact_check_outlined,
        subtitle: widget.snapshot.lotCode,
        children: [
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _quantityField(
                  controller: _quantity,
                  label: 'Số lượng cua thực nhận *',
                  validator: (value) => !_submitted && (value ?? '').trim().isEmpty
                      ? null
                      : CrabLotInspectionValidator.validateCountField(value, live: true),
                  enabled: enabled,
                ),
                const SizedBox(height: 14),
                _quantityField(
                  controller: _deadOnArrival,
                  label: 'Số lượng cua chết thực tế *',
                  validator: (value) => !_submitted && (value ?? '').trim().isEmpty
                      ? null
                      : CrabLotInspectionValidator.validateCountField(value, live: false),
                  enabled: enabled,
                ),
                if (CrabLotInspectionValidator.validateReceivedCounts(_receivedCount, _actualDOA) case final error?) ...[
                  const SizedBox(height: 8),
                  Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                if (liveQuantity != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CrabSenseColors.primaryLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Tổng số cua sống thực tế'),
                        const SizedBox(height: 4),
                        Text(
                          liveQuantity.toString(),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: CrabSenseColors.primary,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (liveQuantity != null && _receivedCount != widget.snapshot.declaredQuantity) ...[
                  const SizedBox(height: 8),
                  Text('Chênh lệch so với khai báo: ${_receivedCount! - widget.snapshot.declaredQuantity > 0 ? '+' : ''}${_receivedCount! - widget.snapshot.declaredQuantity} con (khai báo ${widget.snapshot.declaredQuantity} con).'),
                ],
                const SizedBox(height: 16),
                const Text(
                  'Kết quả kiểm tra *',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                _resultOption(
                  result: CrabLotInspectionResult.good,
                  label: 'Đạt',
                  enabled: enabled,
                ),
                const SizedBox(height: 8),
                _resultOption(
                  result: CrabLotInspectionResult.bad,
                  label: 'Không đạt',
                  enabled: enabled,
                ),
                if (_result == CrabLotInspectionResult.good &&
                    liveQuantity == 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Kết quả Đạt yêu cầu ít nhất một cua sống.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _notesField(
                  controller: _conditionNotes,
                  label: 'Ghi chú kiểm tra',
                  validator: CrabLotInspectionValidator.validateConditionNotes,
                  enabled: enabled,
                ),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Text(_message!),
                ],
                if (!_canSubmit && !_busy) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Chưa đủ điều kiện gửi báo cáo. '
                    'Vui lòng tải lại để xác minh thông tin. '
                    'Không gửi lại báo cáo khi kết quả lần trước chưa rõ.',
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _canSubmit ? _submit : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: CrabSenseColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_outlined),
                  label: Text(_busy ? 'Đang xử lý...' : 'Gửi báo cáo kiểm tra'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _quantity.dispose();
    _deadOnArrival.dispose();
    _conditionNotes.dispose();

    super.dispose();
  }
}

class _InspectionDetailPanel extends StatelessWidget {
  const _InspectionDetailPanel({
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: CrabSenseColors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: CrabSenseColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: CrabSenseColors.primaryLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                size: 20,
                color: CrabSenseColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: CrabSenseColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: CrabSenseColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (var index = 0; index < children.length; index++)
          Padding(
            padding: EdgeInsets.only(
              bottom: index == children.length - 1 ? 0 : 10,
            ),
            child: children[index],
          ),
      ],
    ),
  );
}

class _InspectionQuantityTile extends StatelessWidget {
  const _InspectionQuantityTile({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 11),
      decoration: BoxDecoration(
        color: CrabSenseColors.surfaceAlt,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: CrabSenseColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: CrabSenseColors.textSecondary,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '$value con',
            maxLines: 1,
            style: const TextStyle(
              color: CrabSenseColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
  );
}

class _InspectionDetailValue extends StatelessWidget {
  const _InspectionDetailValue({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          label,
          style: const TextStyle(color: CrabSenseColors.textSecondary),
        ),
      ),
      const SizedBox(width: 12),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: TextStyle(
            color: valueColor ?? CrabSenseColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );
}
