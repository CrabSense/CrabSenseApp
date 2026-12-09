import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';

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
  required Future<FarmingBatchRecord?> Function(List<String> paths)
      onAddEvidence,
}) {
  return showDialog<CreateDirectCrabLotInspectionRequest>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => _CrabLotDirectInspectionDialog(
      lot: lot,
      token: token,
      onAddEvidence: onAddEvidence,
    ),
  );
}

class _CrabLotDirectInspectionDialog extends StatefulWidget {
  const _CrabLotDirectInspectionDialog({
    required this.lot,
    required this.token,
    required this.onAddEvidence,
  });

  final FarmingBatchRecord lot;
  final String token;
  final Future<FarmingBatchRecord?> Function(List<String> paths) onAddEvidence;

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

  final Set<String> _selectedEvidence = {};
  final List<String> _inspectionEvidenceUrls = [];
  late List<String> _registeredEvidenceUrls;

  CrabLotInspectionResult? _result;
  String? _formError;
  String? _resultError;
  String? _evidenceError;
  bool _returning = false;
  bool _uploadingEvidence = false;

  @override
  void initState() {
    super.initState();
    _registeredEvidenceUrls = List.of(widget.lot.imageUrls);
  }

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
    super.dispose();
  }

  void _onInputChanged(String _) {
    setState(() => _formError = null);
  }

  void _selectResult(CrabLotInspectionResult result) {
    setState(() {
      _result = result;
      _formError = null;
      _resultError = null;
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

  Future<void> _pickAndUploadEvidence() async {
    if (_uploadingEvidence) return;

    final remaining =
        CrabLotInspectionValidator.maxEvidenceCount - _selectedEvidence.length;
    if (remaining <= 0) {
      setState(() => _evidenceError = 'Đã chọn đủ 10 ảnh minh chứng.');
      return;
    }

    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const [
        'jpg',
        'jpeg',
        'png',
        'webp',
        'gif',
        'heic',
        'heif',
      ],
    );
    if (picked == null || !mounted) return;

    final paths = picked.files
        .take(remaining)
        .map((file) => file.path)
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toList();
    if (paths.isEmpty) {
      setState(() => _evidenceError = 'Không đọc được tệp ảnh đã chọn.');
      return;
    }

    setState(() {
      _uploadingEvidence = true;
      _evidenceError = null;
      _formError = null;
    });

    try {
      final updatedLot = await widget.onAddEvidence(paths);
      if (!mounted) return;
      if (updatedLot == null) {
        setState(() => _evidenceError = 'Không tải được ảnh lên lô cua.');
        return;
      }

      final previousUrls = _registeredEvidenceUrls.toSet();
      final updatedUrls = List<String>.of(updatedLot.imageUrls);
      final newUrls = updatedUrls
          .where(
            (url) =>
                !previousUrls.contains(url) &&
                CrabLotInspectionValidator.isValidEvidenceUrl(url),
          )
          .toList();
      setState(() {
        _registeredEvidenceUrls = updatedUrls;
        if (newUrls.isEmpty) {
          _evidenceError = 'Không nhận được ảnh minh chứng sau khi tải lên.';
        }
        for (final url in newUrls) {
          if (_selectedEvidence.length >=
              CrabLotInspectionValidator.maxEvidenceCount) {
            break;
          }
          if (!_inspectionEvidenceUrls.contains(url)) {
            _inspectionEvidenceUrls.add(url);
          }
          _selectedEvidence.add(url);
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _evidenceError = 'Không tải được ảnh lên lô cua.');
      }
    } finally {
      if (mounted) setState(() => _uploadingEvidence = false);
    }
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
        _resultError = 'Vui lòng chọn kết quả kiểm tra.';
      });
      return;
    }

    if (_selectedEvidence.isEmpty) {
      setState(() {
        _evidenceError = 'Vui lòng thêm ít nhất một ảnh minh chứng.';
      });
      return;
    }

    final request = CreateDirectCrabLotInspectionRequest(
      actualQuantity: quantity,
      actualDeadOnArrival: doa,
      result: result,
      conditionNotes: _conditionNotes.text,
      rejectionReason: null,
      evidenceUrls: CrabLotInspectionValidator.distinctEvidenceUrls(
        _selectedEvidence,
      ),
    );

    final error = CrabLotInspectionValidator.validateRequest(
      request,
      registeredLotImageUrls: _registeredEvidenceUrls,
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
    final liveQuantity = _liveQuantity;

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
                label: 'Số lượng cua sống thực tế *',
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
                label: 'Số lượng cua chết thực tế *',
                validator: (value) =>
                    CrabLotInspectionValidator.validateActualDeadOnArrival(
                  value ?? '',
                  actualQuantity: _quantity,
                ),
              ),
            ),
          ],
        ),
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
                    'Số lượng cua sống thực tế',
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
            labelText: 'Ghi chú kiểm tra (không bắt buộc)',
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

    // Only show evidence added during this inspection. Use the canonical lot
    // index for the authenticated proxy without showing its existing photos.
    for (final url in _inspectionEvidenceUrls) {
      final i = _registeredEvidenceUrls.indexOf(url);
      if (i < 0) continue;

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
              child: _sectionTitle('Ảnh minh chứng *'),
            ),
            Text(
              '${_selectedEvidence.length}/10 ảnh',
              style: TextStyle(
                color: DashboardColors.textMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (cards.isNotEmpty)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: cards,
          ),
        if (cards.isNotEmpty) const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _uploadingEvidence ? null : _pickAndUploadEvidence,
            icon: _uploadingEvidence
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_photo_alternate_outlined),
            label: Text(
              _uploadingEvidence
                  ? 'Đang tải ảnh lên...'
                  : 'Chọn ảnh minh chứng',
            ),
          ),
        ),
        if (_evidenceError != null) ...[
          const SizedBox(height: 6),
          Text(
            _evidenceError!,
            style: const TextStyle(color: DashboardColors.risk, fontSize: 12),
          ),
        ],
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
                  _evidenceInformation(),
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
