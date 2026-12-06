import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/crab_lot_inspection_models.dart';
import '../../models/production_models.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/crab_lot_inspection_validator.dart';
import '../crab/crab_auth_image.dart';

/// Collect a validated request without performing an API mutation.
///
/// The caller must capture the current inspection scope before opening
/// this dialog, and revalidate that scope before executing the request.
Future<CreateDirectCrabLotInspectionRequest?> showCrabLotDirectInspectionDialog(
  BuildContext context, {
  required FarmingBatchRecord lot,
  required String token,
}) {
  return showDialog<CreateDirectCrabLotInspectionRequest>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => _CrabLotDirectInspectionDialog(
      lot: lot,
      token: token,
    ),
  );
}

class _CrabLotDirectInspectionDialog extends StatefulWidget {
  const _CrabLotDirectInspectionDialog({
    required this.lot,
    required this.token,
  });

  final FarmingBatchRecord lot;
  final String token;

  @override
  State<_CrabLotDirectInspectionDialog> createState() =>
      _CrabLotDirectInspectionDialogState();
}

class _CrabLotDirectInspectionDialogState
    extends State<_CrabLotDirectInspectionDialog> {
  final _formKey = GlobalKey<FormState>();

  final _actualQuantity = TextEditingController();
  final _actualDoa = TextEditingController();
  final _conditionNotes = TextEditingController();
  final _rejectionReason = TextEditingController();

  final Set<String> _selectedEvidence = {};

  CrabLotInspectionResult? _result;
  String? _formError;
  bool _returning = false;

  int? get _quantity => CrabLotInspectionValidator.parseQuantity(
        _actualQuantity.text,
      );

  int? get _doa => CrabLotInspectionValidator.parseQuantity(
        _actualDoa.text,
      );

  int? get _liveQuantity {
    final quantity = _quantity;
    final doa = _doa;

    if (quantity == null || quantity < 1 || doa == null || doa > quantity) {
      return null;
    }

    return quantity - doa;
  }

  @override
  void dispose() {
    _actualQuantity.dispose();
    _actualDoa.dispose();
    _conditionNotes.dispose();
    _rejectionReason.dispose();
    super.dispose();
  }

  void _onInputChanged(String _) {
    setState(() => _formError = null);
  }

  void _selectResult(CrabLotInspectionResult result) {
    setState(() {
      _result = result;
      _formError = null;

      if (result == CrabLotInspectionResult.good) {
        _rejectionReason.clear();
      }
    });
  }

  void _toggleEvidence(String url) {
    setState(() {
      if (_selectedEvidence.contains(url)) {
        _selectedEvidence.remove(url);
        _formError = null;
        return;
      }

      if (_selectedEvidence.length >=
          CrabLotInspectionValidator.maxEvidenceCount) {
        _formError = 'Chỉ được chọn tối đa 10 ảnh minh chứng.';
        return;
      }

      _selectedEvidence.add(url);
      _formError = null;
    });
  }

  void _confirm() {
    if (_returning) return;

    final formValid = _formKey.currentState?.validate() ?? false;

    final quantity = _quantity;
    final doa = _doa;
    final result = _result;

    if (!formValid || quantity == null || doa == null) {
      setState(() {
        _formError = 'Vui lòng kiểm tra dữ liệu thực tế.';
      });
      return;
    }

    if (result == null) {
      setState(() {
        _formError = 'Vui lòng chọn kết quả kiểm tra.';
      });
      return;
    }

    final request = CreateDirectCrabLotInspectionRequest(
      actualQuantity: quantity,
      actualDeadOnArrival: doa,
      result: result,
      conditionNotes: _conditionNotes.text,
      rejectionReason:
          result == CrabLotInspectionResult.bad ? _rejectionReason.text : null,
      evidenceUrls: CrabLotInspectionValidator.distinctEvidenceUrls(
        _selectedEvidence,
      ),
    );

    final error = CrabLotInspectionValidator.validateRequest(
      request,
      registeredLotImageUrls: widget.lot.imageUrls,
    );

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
            const SizedBox(height: 10),
            Text(
              'Thông tin khai báo chỉ đọc.',
              style: TextStyle(
                fontSize: 12,
                color: DashboardColors.textMuted,
              ),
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
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(10),
      ],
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
                controller: _actualQuantity,
                label: 'Số lượng thực tế *',
                validator: (value) =>
                    CrabLotInspectionValidator.validateActualQuantity(
                  value ?? '',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _quantityField(
                controller: _actualDoa,
                label: 'Số cua chết thực tế *',
                validator: (value) =>
                    CrabLotInspectionValidator.validateActualDeadOnArrival(
                  value ?? '',
                  actualQuantity: _quantity,
                ),
              ),
            ),
          ],
        ),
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
                  'Số cua sống thực tế',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _liveQuantity == null ? '—' : '$_liveQuantity con',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.healthy,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _resultOption({
    required CrabLotInspectionResult value,
    required String title,
    required String description,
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
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: const TextStyle(fontSize: 12),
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
        _sectionTitle('Kết quả kiểm tra *'),
        const SizedBox(height: 10),
        _resultOption(
          value: CrabLotInspectionResult.good,
          title: 'Đạt — Good',
          description: 'Lô đủ điều kiện chuyển sang quy trình thả cua.',
          color: DashboardColors.healthy,
        ),
        const SizedBox(height: 8),
        _resultOption(
          value: CrabLotInspectionResult.bad,
          title: 'Không đạt — Bad',
          description: 'Lô sẽ bị hủy nếu kết quả được hệ thống chấp nhận.',
          color: DashboardColors.risk,
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _conditionNotes,
          minLines: 2,
          maxLines: 4,
          maxLength: CrabLotInspectionValidator.maxNotesLength,
          decoration: const InputDecoration(
            labelText: 'Ghi chú tình trạng',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
          onChanged: _onInputChanged,
          validator: CrabLotInspectionValidator.validateConditionNotes,
        ),
        if (_result == CrabLotInspectionResult.bad) ...[
          const SizedBox(height: 8),
          TextFormField(
            controller: _rejectionReason,
            minLines: 2,
            maxLines: 4,
            maxLength: CrabLotInspectionValidator.maxNotesLength,
            decoration: const InputDecoration(
              labelText: 'Lý do không đạt (không bắt buộc)',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
            onChanged: _onInputChanged,
            validator: (value) =>
                CrabLotInspectionValidator.validateRejectionReason(
              value,
              result: _result,
            ),
          ),
        ],
      ],
    );
  }

  Widget _evidenceCard(String url, int originalIndex) {
    final selected = _selectedEvidence.contains(url);

    return SizedBox(
      width: 136,
      child: Semantics(
        label: 'Ảnh minh chứng ${originalIndex + 1}',
        selected: selected,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _toggleEvidence(url),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected
                    ? DashboardColors.healthy
                    : Theme.of(context).dividerColor,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 86,
                    width: double.infinity,
                    child: CrabAuthImage(
                      crabId: '',
                      index: originalIndex,
                      token: widget.token,
                      proxyUrl: CrabAuthImage.lotProxyUrl(
                        widget.lot.id,
                        originalIndex,
                      ),
                      fit: BoxFit.cover,
                      error: const Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Icon(
                      selected
                          ? Icons.check_box
                          : Icons.check_box_outline_blank,
                      color: selected
                          ? DashboardColors.healthy
                          : DashboardColors.textMuted,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Ảnh ${originalIndex + 1}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _evidenceInformation() {
    final seen = <String>{};
    final cards = <Widget>[];

    // Keep the original lot image index for the authenticated proxy.
    // Never use filtered-list indices or individual crab fallback images.
    for (var i = 0; i < widget.lot.imageUrls.length; i++) {
      final url = widget.lot.imageUrls[i];

      if (!CrabLotInspectionValidator.isValidEvidenceUrl(url) ||
          !seen.add(url)) {
        continue;
      }

      cards.add(_evidenceCard(url, i));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _sectionTitle('Ảnh minh chứng'),
            ),
            Text(
              '${_selectedEvidence.length}/10 ảnh',
              style: TextStyle(
                color: DashboardColors.textMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Chỉ chọn ảnh đã đăng ký với lô cua hiện tại.',
          style: TextStyle(
            fontSize: 12,
            color: DashboardColors.textMuted,
          ),
        ),
        const SizedBox(height: 12),
        if (cards.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).dividerColor,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Chưa có ảnh minh chứng hợp lệ. '
              'Bạn vẫn có thể thực hiện kiểm tra.',
            ),
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: cards,
          ),
      ],
    );
  }

  Widget _workflowNotice() {
    final result = _result;

    if (result == null) {
      return const SizedBox.shrink();
    }

    final good = result == CrabLotInspectionResult.good;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              good
                  ? 'Nếu Backend chấp nhận, lô sẽ chuyển '
                      'sang trạng thái Allocating.'
                  : 'Nếu Backend chấp nhận, lô sẽ chuyển '
                      'sang trạng thái Cancelled.',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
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
                const SizedBox(height: 16),
                _evidenceInformation(),
                const SizedBox(height: 16),
                _workflowNotice(),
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
