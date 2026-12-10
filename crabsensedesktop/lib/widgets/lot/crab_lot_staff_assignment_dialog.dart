import 'package:flutter/material.dart';

import '../../models/crab_lot_inspection_models.dart';
import '../../models/harvest_assignment.dart';
import '../../models/production_models.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/app_formatters.dart';
import '../../utils/crab_lot_inspection_validator.dart';

/// Collect a validated Staff assignment request without mutating the API.
///
/// The caller must verify the current inspection scope before executing
/// the returned request through CrabLotInboundService.
Future<AssignCrabLotInspectionRequest?> showCrabLotStaffAssignmentDialog(
  BuildContext context, {
  required FarmingBatchRecord lot,
  required List<HarvestAssignmentStaff> candidates,
}) {
  final unique = <String, HarvestAssignmentStaff>{};

  for (final candidate in candidates) {
    if (CrabLotInspectionValidator.validateStaffUserId(candidate.id) == null) {
      unique.putIfAbsent(
        candidate.id.toLowerCase(),
        () => candidate,
      );
    }
  }

  return showDialog<AssignCrabLotInspectionRequest>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => _CrabLotStaffAssignmentDialog(
      lot: lot,
      candidates: List<HarvestAssignmentStaff>.unmodifiable(
        unique.values,
      ),
    ),
  );
}

class _CrabLotStaffAssignmentDialog extends StatefulWidget {
  const _CrabLotStaffAssignmentDialog({
    required this.lot,
    required this.candidates,
  });

  final FarmingBatchRecord lot;
  final List<HarvestAssignmentStaff> candidates;

  @override
  State<_CrabLotStaffAssignmentDialog> createState() =>
      _CrabLotStaffAssignmentDialogState();
}

class _CrabLotStaffAssignmentDialogState
    extends State<_CrabLotStaffAssignmentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _notes = TextEditingController();

  String? _selectedStaffId;
  String? _formError;
  bool _returning = false;

  bool get _hasCandidates => widget.candidates.isNotEmpty;

  String _staffLabel(HarvestAssignmentStaff staff) {
    final name = staff.fullName.trim();

    return name.isEmpty ? staff.id : name;
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  void _cancel() {
    if (_returning) return;

    _returning = true;
    Navigator.of(context).pop();
  }

  void _confirm() {
    if (_returning || !_hasCandidates) return;

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final staffId = _selectedStaffId;

    if (staffId == null ||
        !widget.candidates.any((staff) => staff.id == staffId)) {
      setState(() {
        _formError = 'Vui lòng chọn nhân viên hợp lệ.';
      });
      return;
    }

    final request = AssignCrabLotInspectionRequest(
      staffUserId: staffId,
      notes: _notes.text,
    );

    final error = CrabLotInspectionValidator.validateAssignmentRequest(request);

    if (error != null) {
      setState(() {
        _formError = error;
      });
      return;
    }

    // Prevent duplicate dialog results. The service owns the POST lock.
    _returning = true;
    Navigator.of(context).pop(request);
  }

  Widget _lotSummary() {
    final lot = widget.lot;
    final rows = <Widget>[
      _summaryRow('Mã lô', lot.batchCode),
      _summaryRow('Tên lô', lot.lotName),
      _summaryRow('Ngày nhập', formatDate(lot.startDate)),
      _summaryRow('Nhà cung cấp', _displayValue(lot.supplierName)),
      _summaryRow('Số cua khai báo', formatInt(lot.initialQuantity)),
      _summaryRow('Cua chết khi nhập', formatInt(lot.deadOnArrival)),
      _summaryRow(
        'Cua sống dự kiến',
        formatInt(
          (lot.initialQuantity - lot.deadOnArrival)
              .clamp(0, lot.initialQuantity)
              .toInt(),
        ),
      ),
      if (lot.totalWeightKg != null)
        _summaryRow(
          'Tổng khối lượng',
          '${formatInt((lot.totalWeightKg! * 1000).round())} g',
        ),
      if (lot.weightMinGram != null && lot.weightMaxGram != null)
        _summaryRow(
          'Khoảng trọng lượng',
          '${formatInt(lot.weightMinGram!.round())} – '
              '${formatInt(lot.weightMaxGram!.round())} g',
        ),
      if (lot.averageWeightGram != null)
        _summaryRow(
          'Khối lượng trung bình',
          '${formatInt(lot.averageWeightGram!.round())} g/con',
        ),
      _summaryRow('Tình trạng ban đầu', _conditionLabel(lot.condition)),
      _summaryRow('Ghi chú', _displayValue(lot.notes)),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Thông tin lô cua',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: DashboardColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            rows[i],
          ],
        ],
      ),
    );
  }

  String _displayValue(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? '—' : normalized;
  }

  String _conditionLabel(String condition) => switch (condition) {
        'Good' => 'Tốt',
        'Average' => 'Trung bình',
        'Problem' => 'Có vấn đề',
        _ => condition,
      };

  Widget _summaryRow(String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: DashboardColors.textMuted,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: DashboardColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _staffField() {
    if (!_hasCandidates) {
      return const Text(
        'Không có nhân viên kiểm tra phù hợp trong các khu vực của lô.',
      );
    }

    return DropdownButtonFormField<String>(
      initialValue: _selectedStaffId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Nhân viên kiểm tra *',
        hintText: 'Chọn nhân viên',
        prefixIcon: Icon(Icons.person_outline),
        border: OutlineInputBorder(),
      ),
      items: widget.candidates
          .map(
            (staff) => DropdownMenuItem<String>(
              value: staff.id,
              child: Text(
                _staffLabel(staff),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(growable: false),
      onChanged: (value) {
        if (_returning) return;

        setState(() {
          _selectedStaffId = value;
          _formError = null;
        });
      },
      validator: CrabLotInspectionValidator.validateStaffUserId,
    );
  }

  Widget _notesField() => TextFormField(
        controller: _notes,
        enabled: !_returning,
        minLines: 3,
        maxLines: 5,
        maxLength: CrabLotInspectionValidator.maxAssignmentNotesLength,
        decoration: const InputDecoration(
          labelText: 'Ghi chú phân công (không bắt buộc)',
          hintText: 'Nhập hướng dẫn kiểm tra cho nhân viên...',
          alignLabelWithHint: true,
          border: OutlineInputBorder(),
        ),
        validator: CrabLotInspectionValidator.validateAssignmentNotes,
        onChanged: (_) {
          if (_formError != null) {
            setState(() {
              _formError = null;
            });
          }
        },
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      title: Row(
        children: [
          const Icon(Icons.assignment_ind_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Phân công kiểm tra lô cua',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: DashboardColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _lotSummary(),
                const SizedBox(height: 20),
                _staffField(),
                const SizedBox(height: 20),
                _notesField(),
                if (_formError != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _formError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      actions: [
        TextButton(
          onPressed: _returning ? null : _cancel,
          child: const Text('Hủy'),
        ),
        FilledButton.icon(
          onPressed: !_hasCandidates || _selectedStaffId == null || _returning
              ? null
              : _confirm,
          icon: const Icon(Icons.assignment_turned_in_outlined),
          label: const Text('Phân công kiểm tra'),
        ),
      ],
    );
  }
}
