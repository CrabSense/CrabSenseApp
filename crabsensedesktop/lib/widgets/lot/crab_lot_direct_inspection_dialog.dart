import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/crab_lot_inspection_models.dart';
import '../../models/production_models.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/crab_lot_inspection_validator.dart';

/// Collect a validated request without performing an API mutation.
///
/// The caller must capture the current inspection scope before opening
/// this dialog, and revalidate that scope before executing the request.
Future<CreateDirectCrabLotInspectionRequest?> showCrabLotDirectInspectionDialog(
  BuildContext context, {
  required FarmingBatchRecord lot,
}) {
  return showDialog<CreateDirectCrabLotInspectionRequest>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => _CrabLotDirectInspectionDialog(
      lot: lot,
    ),
  );
}

class _CrabLotDirectInspectionDialog extends StatefulWidget {
  const _CrabLotDirectInspectionDialog({
    required this.lot,
  });

  final FarmingBatchRecord lot;

  @override
  State<_CrabLotDirectInspectionDialog> createState() =>
      _CrabLotDirectInspectionDialogState();
}

class _CrabLotDirectInspectionDialogState
    extends State<_CrabLotDirectInspectionDialog> {
  final _formKey = GlobalKey<FormState>();

  final _actualLive = TextEditingController();
  final _actualDoa = TextEditingController(text: '0');
  final _conditionNotes = TextEditingController();

  CrabLotInspectionResult? _result;
  String? _formError;
  String? _resultError;
  bool _submitted = false;
  bool _returning = false;

  @override
  void initState() {
    super.initState();
  }

  int? get _quantity => CrabLotInspectionValidator.parseQuantity(_actualLive.text);

  int? get _live {
    final received = _quantity;
    final dead = _doa;
    return received == null || dead == null || dead > received
        ? null
        : received - dead;
  }

  int? get _doa => CrabLotInspectionValidator.parseQuantity(
        _actualDoa.text,
      );

  int? get _liveQuantity {
    final quantity = _quantity;
    return quantity == null || quantity < 1 || quantity > 999 ? null : _live;
  }

  String? _quantityError(String? input, {bool live = false}) {
    final raw = (input ?? '').trim();
    if (raw.isEmpty) return _submitted ? 'Vui lòng nhập số lượng.' : null;
    if (!RegExp(r'^[0-9]+$').hasMatch(raw)) {
      if (raw.startsWith('-')) {
        return live
            ? 'Số lượng thực nhận không được âm.'
            : 'Số lượng cua chết phải lớn hơn hoặc bằng 0.';
      }
      return 'Số lượng cua phải là số nguyên không âm.';
    }
    final value = CrabLotInspectionValidator.parseQuantity(raw);
    if (value == null || value > CrabLotInspectionValidator.maxActualQuantity) {
      return 'Tối đa 999 con.';
    }
    return null;
  }

  String? get _totalError {
    final total = _quantity;
    if (total == null) return null;
    if (total == 0) return 'Tổng số cua phải ≥ 1.';
    if (total > CrabLotInspectionValidator.maxActualQuantity) {
      return 'Tổng số cua tối đa 999 con.';
    }
    if ((_doa ?? 0) > total) {
      return 'Số cua chết không được vượt quá số thực nhận.';
    }
    return null;
  }

  @override
  void dispose() {
    _actualLive.dispose();
    _actualDoa.dispose();
    _conditionNotes.dispose();
    super.dispose();
  }

  void _onInputChanged(String _) {
    setState(() {
      _formError = null;
      _resultError = null;
      _submitted = false;
    });
  }

  void _selectResult(CrabLotInspectionResult result) {
    setState(() {
      _result = result;
      _formError = null;
      _resultError = null;
    });
  }

  void _confirm() {
    if (_returning) return;

    _submitted = true;
    final formValid = _formKey.currentState?.validate() ?? false;

    final quantity = _quantity;
    final doa = _doa;
    final result = _result;

    if (!formValid || quantity == null || doa == null || _totalError != null) {
      return;
    }

    if (result == null) {
      setState(() {
        _resultError = 'Vui lòng chọn kết quả kiểm tra.';
      });
      return;
    }

    if (result == CrabLotInspectionResult.good && _live == 0) {
      setState(() {
        _resultError = 'Kết quả Đạt cần ít nhất 1 cua sống thực tế.';
      });
      return;
    }

    final request = CreateDirectCrabLotInspectionRequest(
      actualQuantity: quantity,
      actualDeadOnArrival: doa,
      result: result,
      conditionNotes: _conditionNotes.text,
      rejectionReason: null,
      evidenceUrls: const [],
    );

    final error = CrabLotInspectionValidator.validateRequest(request);

    if (error != null) {
      setState(() => _formError = error);
      return;
    }

    _returning = true;
    Navigator.of(context).pop(request);
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 15,
        color: DashboardColors.textPrimary,
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: DashboardColors.textMuted,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: DashboardColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _declaredInformation() {
    final lot = widget.lot;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Thông tin khai báo'),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _metric(
                    'Số lượng',
                    '${lot.initialQuantity}',
                  ),
                ),
                Expanded(
                  child: _metric(
                    'Số cua chết',
                    '${lot.deadOnArrival}',
                  ),
                ),
                Expanded(
                  child: _metric(
                    'Cua sống dự kiến',
                    '${lot.initialQuantity - lot.deadOnArrival}',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _quantityField({
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [LengthLimitingTextInputFormatter(10)],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        hintText: 'Nhập số lượng',
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      onChanged: _onInputChanged,
      validator: validator,
    );
  }

  Widget _actualInformation() {
    final liveQuantity = _liveQuantity == null ? null : _live;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Kết quả kiểm tra thực tế'),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _quantityField(
                controller: _actualLive,
                label: 'Số lượng cua thực nhận *',
                validator: (value) => _quantityError(value, live: true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _quantityField(
                controller: _actualDoa,
                label: 'Số lượng cua chết thực tế *',
                validator: _quantityError,
              ),
            ),
          ],
        ),
        if (_totalError != null) ...[
          const SizedBox(height: 8),
          Text(_totalError!,
              style: const TextStyle(color: DashboardColors.risk)),
        ],
        if (liveQuantity != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: DashboardColors.healthy.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: DashboardColors.healthy.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Tổng số cua sống thực tế',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  '$liveQuantity con',
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: DashboardColors.healthy,
                  ),
                ),
              ],
            ),
          ),
          if (_quantity != widget.lot.initialQuantity) ...[
            const SizedBox(height: 8),
            Text('Chênh lệch so với khai báo: ${_quantity! - widget.lot.initialQuantity > 0 ? '+' : ''}${_quantity! - widget.lot.initialQuantity} con (khai báo ${widget.lot.initialQuantity} con).'),
          ],
        ],
      ],
    );
  }

  Widget _resultOption({
    required CrabLotInspectionResult value,
    required String title,
    required Color color,
  }) {
    final selected = _result == value;

    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _selectResult(value),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color:
                selected ? color.withValues(alpha: 0.07) : Colors.transparent,
            border: Border.all(
              color: selected ? color : Theme.of(context).dividerColor,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? color : DashboardColors.textMuted,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultInformation() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _resultOption(
          value: CrabLotInspectionResult.good,
          title: 'Đạt',
          color: DashboardColors.healthy,
        ),
        const SizedBox(height: 8),
        _resultOption(
          value: CrabLotInspectionResult.bad,
          title: 'Không đạt',
          color: DashboardColors.risk,
        ),
        if (_resultError != null) ...[
          const SizedBox(height: 6),
          Text(
            _resultError!,
            style: const TextStyle(
              color: DashboardColors.risk,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
        const SizedBox(height: 16),
        TextFormField(
          controller: _conditionNotes,
          minLines: 2,
          maxLines: null,
          maxLength: CrabLotInspectionValidator.maxNotesLength,
          decoration: const InputDecoration(
            labelText: 'Ghi chú kiểm tra',
            hintText: 'Mô tả tình trạng lô cua hoặc nội dung cần lưu ý.',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
          onChanged: _onInputChanged,
          validator: CrabLotInspectionValidator.validateConditionNotes,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 24,
        vertical: 24,
      ),
      title: Row(
        children: [
          const Icon(
            Icons.fact_check_outlined,
            color: DashboardColors.healthy,
            size: 28,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Kiểm tra trực tiếp lô cua',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.lot.batchCode,
                  style: TextStyle(
                    fontSize: 13,
                    color: DashboardColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 680,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _declaredInformation(),
                  const SizedBox(height: 22),
                  _actualInformation(),
                  const SizedBox(height: 22),
                  _resultInformation(),
                  if (_formError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _formError!,
                      style: const TextStyle(
                        color: DashboardColors.risk,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton.icon(
          onPressed: _returning ? null : _confirm,
          style: FilledButton.styleFrom(
            backgroundColor: DashboardColors.healthy,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Xác nhận kiểm tra'),
        ),
      ],
    );
  }
}
