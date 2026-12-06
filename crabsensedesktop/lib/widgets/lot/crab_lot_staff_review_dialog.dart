import 'package:flutter/material.dart';

import '../../models/crab_lot_inspection_models.dart';
import '../../utils/crab_lot_inspection_validator.dart';

/// Collect an Accept request for one immutable Staff report snapshot.
///
/// The caller owns session authorization, report identity checks,
/// duplicate execution protection and the actual review mutation.
Future<ReviewCrabLotInspectionReportRequest?>
    showCrabLotStaffReviewDialog(
  BuildContext context, {
  required CrabLotInspectionDetails details,
}) {
  final assignment = details.assignment;
  final report = details.latestReport;

  if (assignment == null ||
      report == null ||
      assignment.inspectionMode != 'StaffInspection' ||
      assignment.status != 'Assigned' ||
      details.crabLotStatus != 'Pending' ||
      report.status != 'Submitted' ||
      report.inspectionAssignmentId != assignment.id ||
      report.inspectorUserId != assignment.inspectorUserId ||
      assignment.crabLotId != details.crabLotId ||
      report.concurrencyVersion < 0 ||
      report.concurrencyVersion >= CrabLotInspectionValidator.maxSafeConcurrencyVersion ||
      report.revisionNumber < 1) {
    return Future<ReviewCrabLotInspectionReportRequest?>.value();
  }

  return showDialog<ReviewCrabLotInspectionReportRequest>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => _CrabLotStaffReviewDialog(
      details: details,
      report: report,
    ),
  );
}

class _CrabLotStaffReviewDialog extends StatefulWidget {
  const _CrabLotStaffReviewDialog({
    required this.details,
    required this.report,
  });

  final CrabLotInspectionDetails details;
  final CrabLotInspectionReport report;

  @override
  State<_CrabLotStaffReviewDialog> createState() =>
      _CrabLotStaffReviewDialogState();
}

class _CrabLotStaffReviewDialogState
    extends State<_CrabLotStaffReviewDialog> {
  final _formKey = GlobalKey<FormState>();
  final _reviewNotes = TextEditingController();

  bool _returning = false;
  String? _formError;

  CrabLotInspectionReport get _report => widget.report;

  bool get _isGood =>
      _report.result == CrabLotInspectionResult.good;

  String _formatDate(DateTime value) {
    final local = value.toLocal();

    String twoDigits(int number) =>
        number.toString().padLeft(2, '0');

    return '${twoDigits(local.day)}/${twoDigits(local.month)}/'
        '${local.year} - ${twoDigits(local.hour)}:'
        '${twoDigits(local.minute)}';
  }

  void _cancel() {
    if (_returning || !mounted) {
      return;
    }

    _returning = true;
    Navigator.of(context).pop();
  }

  void _confirm() {
    if (_returning || !mounted) {
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final request = ReviewCrabLotInspectionReportRequest(
      action: CrabLotInspectionReviewAction.accept,
      expectedReportVersion: _report.concurrencyVersion,
      reviewNotes: _reviewNotes.text,
    );

    final error =
        CrabLotInspectionValidator.validateReviewRequest(request);

    if (error != null) {
      setState(() => _formError = error);
      return;
    }

    // Return the typed request once without network I/O.
    _returning = true;
    Navigator.of(context).pop(request);
  }

  Widget _valueRow(
    BuildContext context,
    String label,
    String value, {
    Color? color,
  }) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: SelectableText(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  TableRow _quantityRow(
    BuildContext context,
    String label,
    int declared,
    int actual,
  ) {
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            declared.toString(),
            textAlign: TextAlign.end,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            actual.toString(),
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _quantityComparison(BuildContext context) {
    final theme = Theme.of(context);
    final details = widget.details;

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(),
        2: FlexColumnWidth(),
      },
      defaultVerticalAlignment:
          TableCellVerticalAlignment.middle,
      border: TableBorder(
        horizontalInside: BorderSide(
          color: theme.dividerColor,
        ),
      ),
      children: [
        TableRow(
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Thông tin'),
            ),
            Text(
              'Khai báo',
              textAlign: TextAlign.end,
              style: theme.textTheme.labelMedium,
            ),
            Text(
              'Thực tế',
              textAlign: TextAlign.end,
              style: theme.textTheme.labelMedium,
            ),
          ],
        ),
        _quantityRow(
          context,
          'Tổng số cua',
          details.declaredQuantity,
          _report.actualQuantity,
        ),
        _quantityRow(
          context,
          'Số cua chết',
          details.declaredDeadOnArrival,
          _report.actualDeadOnArrival,
        ),
        _quantityRow(
          context,
          'Số cua sống',
          details.declaredQuantity -
              details.declaredDeadOnArrival,
          _report.actualLiveQuantity,
        ),
      ],
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: theme.textTheme.titleSmall?.fontSize,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _reportContent(BuildContext context) {
    final theme = Theme.of(context);

    final color = _isGood
        ? theme.colorScheme.primary
        : theme.colorScheme.error;

    final conditionNotes = _report.conditionNotes?.trim();
    final rejectionReason = _report.rejectionReason?.trim();

    return _section(
      context,
      title: 'Kết quả kiểm tra của nhân viên',
      children: [
        _valueRow(
          context,
          'Kết quả',
          _isGood ? 'Good - Đạt' : 'Bad - Không đạt',
          color: color,
        ),
        const Divider(),
        const Text(
          'Ghi chú tình trạng',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        SelectableText(
          conditionNotes == null || conditionNotes.isEmpty
              ? 'Không có ghi chú.'
              : conditionNotes,
        ),
        if (!_isGood) ...[
          const SizedBox(height: 12),
          const Text(
            'Lý do không đạt',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          SelectableText(
            rejectionReason == null || rejectionReason.isEmpty
                ? 'Không có lý do bổ sung.'
                : rejectionReason,
          ),
        ],
      ],
    );
  }

  Widget _reviewConsequences(BuildContext context) {
    final theme = Theme.of(context);

    final color = _isGood
        ? theme.colorScheme.primary
        : theme.colorScheme.error;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                _isGood
                    ? Icons.info_outline
                    : Icons.warning_amber_rounded,
                color: color,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _isGood
                      ? 'Lô cua sẽ chuyển sang phân bổ.'
                      : 'Lô cua sẽ bị hủy.',
                  style: TextStyle(
                    color: color,
                    fontSize: theme.textTheme.titleSmall?.fontSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Chấp nhận báo cáo là xác nhận nội dung kiểm tra '
            'của nhân viên, không phải thay đổi kết quả Good/Bad.',
          ),
          const SizedBox(height: 10),
          _valueRow(
            context,
            'Báo cáo',
            'Accepted',
          ),
          _valueRow(
            context,
            'Phân công',
            'Completed',
          ),
          _valueRow(
            context,
            'Lô cua',
            _isGood ? 'Allocating' : 'Cancelled',
            color: color,
          ),
          const SizedBox(height: 4),
          const Text(
            'Trạng thái chỉ được cập nhật sau khi Backend '
            'xác nhận thành công.',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.fact_check_outlined),
          SizedBox(width: 10),
          Expanded(
            child: Text('Duyệt báo cáo kiểm tra'),
          ),
        ],
      ),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.details.lotCode,
                  style: TextStyle(
                    fontSize: theme.textTheme.titleLarge?.fontSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                _valueRow(
                  context,
                  'Nhân viên kiểm tra (ID)',
                  _report.inspectorUserId,
                ),
                _valueRow(
                  context,
                  'Phiên bản báo cáo',
                  _report.revisionNumber.toString(),
                ),
                _valueRow(
                  context,
                  'Thời gian gửi',
                  _formatDate(_report.submittedAt),
                ),
                _valueRow(
                  context,
                  'Trạng thái',
                  'Submitted - Chờ duyệt',
                ),
                const SizedBox(height: 14),
                _section(
                  context,
                  title: 'Đối chiếu số lượng cua',
                  children: [
                    _quantityComparison(context),
                  ],
                ),
                const SizedBox(height: 14),
                _reportContent(context),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _reviewNotes,
                  enabled: !_returning,
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText:
                        'Ghi chú phê duyệt (không bắt buộc)',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                  validator:
                      CrabLotInspectionValidator.validateReviewNotes,
                  onChanged: (_) {
                    if (_formError != null) {
                      setState(() => _formError = null);
                    }
                  },
                ),
                const SizedBox(height: 12),
                _reviewConsequences(context),
                if (_formError != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _formError!,
                    style: TextStyle(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _returning ? null : _cancel,
          child: const Text('Hủy'),
        ),
        FilledButton.icon(
          onPressed: _returning ? null : _confirm,
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Chấp nhận báo cáo'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _reviewNotes.dispose();
    super.dispose();
  }
}
