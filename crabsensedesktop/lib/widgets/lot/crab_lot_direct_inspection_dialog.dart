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
  required int availableCapacity,
  required int totalBoxCount,
}) {
  return showDialog<CreateDirectCrabLotInspectionRequest>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => _CrabLotDirectInspectionDialog(
      lot: lot,
      availableCapacity: availableCapacity,
      totalBoxCount: totalBoxCount,
    ),
  );
}

class _CrabLotDirectInspectionDialog extends StatefulWidget {
  const _CrabLotDirectInspectionDialog({
    required this.lot,
    required this.availableCapacity,
    required this.totalBoxCount,
  });

  final FarmingBatchRecord lot;
  final int availableCapacity;
  final int totalBoxCount;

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
  final _healthy = TextEditingController(text: '0');
  final _weak = TextEditingController(text: '0');
  final _injured = TextEditingController(text: '0');
  final _accepted = TextEditingController();

  CrabLotInspectionResult? _result;
  String? _formError;
  String? _resultError;
  bool _submitted = false;
  bool _returning = false;

  @override
  void initState() {
    super.initState();
  }

  int? _classifiedCount(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? 0 : CrabLotInspectionValidator.parseQuantity(text);
  }

  bool get _needsNotes =>
      _result == CrabLotInspectionResult.bad ||
      (_classifiedCount(_injured) ?? 0) > 0;

  String? _notesError(String? value) {
    if (_needsNotes && (value ?? '').trim().isEmpty) {
      return 'Vui lòng ghi rõ thương tích hoặc lý do không đạt.';
    }
    return CrabLotInspectionValidator.validateConditionNotes(value);
  }

  int? get _quantity =>
      CrabLotInspectionValidator.parseQuantity(_actualLive.text);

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

  int? get _liveQuantity => _receivedReady ? _live : null;

  bool get _receivedReady =>
      (_quantity ?? 0) >= 1 && (_quantity ?? 0) <= widget.totalBoxCount;

  bool get _classificationReady {
    if (!_receivedReady || _doa == null) return false;
    final counts =
        [_healthy, _weak, _injured, _actualDoa].map(_classifiedCount).toList();
    return counts.every((count) => count != null) &&
        counts.fold(0, (sum, count) => sum + count!) == _quantity;
  }

  bool get _allCrabsDead => _classificationReady && _live == 0;

  bool get _conclusionReady =>
      _classificationReady &&
      _result != null &&
      (_result != CrabLotInspectionResult.good || (_live ?? 0) > 0) &&
      _notesError(_conditionNotes.text) == null;

  int get _maxAccepted => (_live ?? 0).clamp(0, widget.availableCapacity);

  bool get _canConfirm {
    final accepted = CrabLotInspectionValidator.parseQuantity(_accepted.text);
    return _conclusionReady && accepted != null && accepted <= _maxAccepted;
  }

  Widget _lockedSection(String message) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          message,
          style: TextStyle(color: DashboardColors.textMuted),
        ),
      );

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
    if (value == null) return 'Số lượng vượt giới hạn lưu trữ.';
    return null;
  }

  String? get _totalError {
    final total = _quantity;
    if (total == null) return null;
    if (total == 0) return 'Tổng số cua phải ≥ 1.';
    if (total > widget.totalBoxCount) {
      return 'Số cua thực nhận tối đa là ${widget.totalBoxCount} con. Các khu đã chọn có tổng cộng ${widget.totalBoxCount} hộp.';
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
    _healthy.dispose();
    _weak.dispose();
    _injured.dispose();
    _accepted.dispose();
    super.dispose();
  }

  int? _previousReceivedQuantity;

  void _onReceivedChanged(String value) {
    final quantity = _quantity;
    if (quantity != _previousReceivedQuantity) {
      _previousReceivedQuantity = quantity;
      for (final controller in [_healthy, _weak, _injured, _actualDoa]) {
        controller.text = '0';
      }
      _conditionNotes.clear();
      _accepted.clear();
      _result = null;
    }
    _onInputChanged(value);
  }

  bool _autoFilledZero = false;

  void _onInputChanged(String _) {
    final allDead = _allCrabsDead;
    if (allDead && !_autoFilledZero) {
      _accepted.text = '0';
    } else if (!allDead && _autoFilledZero) {
      _accepted.clear();
    }
    _autoFilledZero = allDead;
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

  Future<void> _confirm() async {
    if (_returning || !_canConfirm) return;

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

    final healthy = _classifiedCount(_healthy);
    final weak = _classifiedCount(_weak);
    final injured = _classifiedCount(_injured);
    final accepted = int.tryParse(_accepted.text);
    if (healthy == null ||
        weak == null ||
        injured == null ||
        healthy + weak + injured != _live) {
      setState(() => _formError =
          'Tổng cua khỏe, yếu và bị thương phải bằng số cua sống.');
      return;
    }
    if (accepted == null || accepted < 0 || accepted > (_live ?? 0)) {
      setState(
          () => _formError = 'Số cua tiếp nhận phải từ 0 đến số cua sống.');
      return;
    }

    final request = CreateDirectCrabLotInspectionRequest(
      actualQuantity: quantity,
      actualDeadOnArrival: doa,
      result: result,
      healthyQuantity: healthy,
      weakQuantity: weak,
      injuredQuantity: injured,
      acceptedQuantity: accepted,
      conditionNotes: _conditionNotes.text,
      rejectionReason: null,
      evidenceUrls: const [],
    );

    final error = CrabLotInspectionValidator.validateRequest(request);

    if (error != null) {
      setState(() => _formError = error);
      return;
    }

    setState(() => _returning = true);
    if (accepted == 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Xác nhận không tiếp nhận'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doa == quantity
                      ? 'Toàn bộ $quantity con thực nhận đều đã chết.'
                      : 'Số cua tiếp nhận: 0 con.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Kết quả kiểm tra sẽ được lưu và lô sẽ chuyển sang Không tiếp nhận.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Xác nhận không tiếp nhận'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (confirmed != true) {
        setState(() => _returning = false);
        return;
      }
    }
    Navigator.of(context).pop(request);
  }

  Widget _sectionTitle(String text, {bool requiredField = false}) {
    return Text.rich(
      TextSpan(
        text: text,
        children: [
          if (requiredField)
            const TextSpan(
              text: ' *',
              style: TextStyle(color: DashboardColors.risk),
            ),
        ],
      ),
      style: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 15,
        color: DashboardColors.textPrimary,
      ),
    );
  }

  Color get _lockedFieldColor {
    final colors = Theme.of(context).colorScheme;
    return Color.alphaBlend(
        colors.onSurface.withValues(alpha: 0.06), colors.surface);
  }

  Widget _quantityField({
    required TextEditingController controller,
    String? label,
    required String? Function(String?) validator,
    bool enabled = true,
    ValueChanged<String>? onChanged,
    Widget? trailingAction,
    bool selectZeroOnTap = false,
  }) {
    return TextFormField(
      controller: controller,
      enabled: enabled,
      onTap: selectZeroOnTap
          ? () {
              if (controller.text == '0') {
                controller.selection =
                    const TextSelection(baseOffset: 0, extentOffset: 1);
              }
            }
          : null,
      keyboardType: TextInputType.number,
      inputFormatters: [LengthLimitingTextInputFormatter(10)],
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: trailingAction,
        filled: enabled ? null : true,
        fillColor: enabled ? null : _lockedFieldColor,
        border: const OutlineInputBorder(),
        hintText: label == null ? null : 'Nhập số lượng',
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      onChanged: onChanged ?? _onInputChanged,
      validator: validator,
    );
  }

  Widget _inlineFillAction({
    required String label,
    required VoidCallback? onPressed,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: TextButton(
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }

  Widget _actualInformation() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('01  Số cua thực nhận', requiredField: true),
        const SizedBox(height: 6),
        Text(
          'Số cua khai báo · ${widget.lot.initialQuantity} con',
          style: TextStyle(color: DashboardColors.textMuted),
        ),
        const SizedBox(height: 8),
        Semantics(
          key: const ValueKey('actual-received-quantity'),
          label: 'Số cua thực nhận, bắt buộc',
          child: _quantityField(
            controller: _actualLive,
            onChanged: _onReceivedChanged,
            validator: (value) => _quantityError(value, live: true),
            trailingAction: _inlineFillAction(
              onPressed: widget.lot.initialQuantity > 0
                  ? () {
                      final value = widget.lot.initialQuantity.toString();
                      _actualLive.text = value;
                      _onReceivedChanged(value);
                    }
                  : null,
              label: 'Điền số khai báo',
            ),
          ),
        ),
        if (_totalError != null) ...[
          const SizedBox(height: 8),
          Text(_totalError!,
              style: const TextStyle(color: DashboardColors.risk)),
        ],
        if (_receivedReady &&
            (_quantity ?? 0) > widget.lot.initialQuantity) ...[
          const SizedBox(height: 8),
          Text(
            'Thực nhận $_quantity con, nhiều hơn ${_quantity! - widget.lot.initialQuantity} con so với khai báo. '
            'Vui lòng kiểm tra lại số đã đếm.',
            style: const TextStyle(color: DashboardColors.warning),
          ),
        ],
      ],
    );
  }

  Widget _classificationSummary() {
    final total = _quantity;
    if (total == null || total <= 0) {
      return const SizedBox.shrink();
    }
    final counts =
        [_healthy, _weak, _injured, _actualDoa].map(_classifiedCount).toList();
    if (counts.contains(null)) return const SizedBox.shrink();

    final classified = counts.fold(0, (sum, count) => sum + count!);
    final color = switch (classified.compareTo(total)) {
      < 0 => DashboardColors.warning,
      > 0 => DashboardColors.risk,
      _ => DashboardColors.healthy,
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        border: Border.all(color: color.withValues(alpha: 0.2)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Tổng hợp phân loại'),
          const SizedBox(height: 6),
          Text('Đã phân loại: $classified / $total con',
              style: TextStyle(color: color)),
          if (classified < total)
            Text('Còn ${total - classified} con chưa phân loại.'),
          if (classified > total)
            Text(
              'Phân loại vượt ${classified - total} con so với thực nhận.',
              style: TextStyle(color: color),
            ),
          if (_liveQuantity case final live? when _classificationReady)
            Text('Cua sống thực tế: $live con'),
        ],
      ),
    );
  }

  Widget _resultOption({
    required CrabLotInspectionResult value,
    required String title,
    required Color color,
  }) {
    final enabled = _classificationReady &&
        (value != CrabLotInspectionResult.good || _live != 0);
    final selected = _result == value;
    final optionColor = enabled ? color : Theme.of(context).disabledColor;

    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? () => _selectResult(value) : null,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: selected
                ? optionColor.withValues(alpha: 0.07)
                : Colors.transparent,
            border: Border.all(
              color: selected ? optionColor : Theme.of(context).dividerColor,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? optionColor : DashboardColors.textMuted,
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
                        color: optionColor,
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
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth >= 320
                ? (constraints.maxWidth - 12) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: width,
                  child: _resultOption(
                    value: CrabLotInspectionResult.good,
                    title: 'Đạt',
                    color: DashboardColors.healthy,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _resultOption(
                    value: CrabLotInspectionResult.bad,
                    title: 'Không đạt',
                    color: DashboardColors.risk,
                  ),
                ),
              ],
            );
          },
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
          enabled: _classificationReady,
          minLines: 1,
          maxLines: 3,
          maxLength: CrabLotInspectionValidator.maxNotesLength,
          decoration: InputDecoration(
            labelText: _needsNotes ? null : 'Ghi chú',
            label: _needsNotes
                ? const Text.rich(TextSpan(
                    text: 'Ghi chú bắt buộc',
                    children: [
                      TextSpan(
                        text: ' *',
                        style: TextStyle(color: DashboardColors.risk),
                      ),
                    ],
                  ))
                : null,
            filled: _classificationReady ? null : true,
            fillColor: _classificationReady ? null : _lockedFieldColor,
            hintText:
                _needsNotes ? 'Mô tả thương tích hoặc lý do không đạt' : null,
            border: const OutlineInputBorder(),
            counterText: '',
          ),
          onChanged: _onInputChanged,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: _notesError,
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
                  'Kiểm tra chất lượng lô cua',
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
                  _actualInformation(),
                  const SizedBox(height: 22),
                  _sectionTitle('02  Phân loại chất lượng',
                      requiredField: true),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final fieldWidth = constraints.maxWidth >= 360
                          ? (constraints.maxWidth - 12) / 2
                          : constraints.maxWidth;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final (controller, label) in [
                            (_healthy, 'Cua khỏe'),
                            (_weak, 'Cua yếu'),
                            (_injured, 'Cua bị thương'),
                            (_actualDoa, 'Cua chết'),
                          ])
                            SizedBox(
                              width: fieldWidth,
                              child: _quantityField(
                                controller: controller,
                                label: label,
                                enabled: _receivedReady,
                                selectZeroOnTap: true,
                                validator: (value) =>
                                    controller != _actualDoa &&
                                            (value ?? '').trim().isEmpty
                                        ? null
                                        : _quantityError(value),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  _classificationSummary(),
                  const SizedBox(height: 22),
                  _sectionTitle('03  Kết luận kiểm tra', requiredField: true),
                  const SizedBox(height: 12),
                  if (_receivedReady && !_classificationReady)
                    _lockedSection('Phân loại đủ trước khi kết luận.'),
                  _resultInformation(),
                  const SizedBox(height: 12),
                  _sectionTitle('04  Chốt số cua tiếp nhận',
                      requiredField: true),
                  const SizedBox(height: 8),
                  Text(
                    _allCrabsDead
                        ? 'Không còn cua sống để tiếp nhận.'
                        : _classificationReady
                            ? 'Tiếp nhận tối đa $_maxAccepted con'
                            : 'Còn ${widget.availableCapacity} hộp khả dụng',
                    style: TextStyle(color: DashboardColors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  _quantityField(
                    controller: _accepted,
                    enabled: _conclusionReady && !_allCrabsDead,
                    label: 'Số cua tiếp nhận',
                    validator: (value) {
                      final error = _quantityError(value);
                      if (error != null) return error;
                      final accepted = int.tryParse(value?.trim() ?? '');
                      final live = _liveQuantity;
                      if (accepted != null && live != null && accepted > live) {
                        return 'Số cua tiếp nhận không được vượt quá số cua sống.';
                      }
                      if (accepted != null &&
                          accepted > widget.availableCapacity) {
                        return 'Số cua tiếp nhận không được vượt số hộp khả dụng.';
                      }
                      return null;
                    },
                    trailingAction: _allCrabsDead
                        ? null
                        : _inlineFillAction(
                            label: 'Điền số tiếp nhận tối đa',
                            onPressed: _conclusionReady
                                ? () {
                                    final value = _maxAccepted.toString();
                                    _accepted.text = value;
                                    _onInputChanged(value);
                                  }
                                : null,
                          ),
                  ),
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
          onPressed: _returning || !_canConfirm ? null : _confirm,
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
