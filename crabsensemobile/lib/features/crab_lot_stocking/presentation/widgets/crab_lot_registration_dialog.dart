import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_registration_models.dart';
import '../../domain/models/crab_lot_stocking_models.dart';

class CrabLotRegistrationDialog extends StatefulWidget {
  const CrabLotRegistrationDialog({
    super.key,
    required this.details,
    required this.loadBoxes,
    this.usedBoxIds = const {},
  });

  final CrabLotStockingDetails details;
  final Future<List<RegistrationBoxCandidate>> Function() loadBoxes;
  final Set<String> usedBoxIds;

  @override
  State<CrabLotRegistrationDialog> createState() =>
      _CrabLotRegistrationDialogState();
}

class _CrabLotRegistrationDialogState extends State<CrabLotRegistrationDialog> {
  final _form = GlobalKey<FormState>();
  final _weight = TextEditingController();
  final _width = TextEditingController();
  final _length = TextEditingController();
  final _crabType = TextEditingController();
  final _condition = TextEditingController();
  final _notes = TextEditingController();

  List<RegistrationBoxCandidate> _boxes = const [];
  String? _boxId;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadBoxes();
  }

  @override
  void dispose() {
    _weight.dispose();
    _width.dispose();
    _length.dispose();
    _crabType.dispose();
    _condition.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadBoxes() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final usedIds = widget.usedBoxIds.map((id) => id.toLowerCase()).toSet();
      final candidates = await widget.loadBoxes();
      if (!mounted) return;
      final available = candidates
          .where((box) => !usedIds.contains(box.id.toLowerCase()))
          .toList();
      setState(() {
        _boxes = available;
        if (!available.any((box) => box.id == _boxId)) {
          _boxId = available.firstOrNull?.id;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _boxes = const [];
        _boxId = null;
        _error = 'Không tải được danh sách hộp trống.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double? _measurement(String? text) =>
      double.tryParse(text?.trim().replaceAll(',', '.') ?? '');

  String? _optional(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  void _save() {
    if (_loading || _boxId == null || _form.currentState?.validate() != true) {
      return;
    }
    final details = widget.details;
    final request = RegistrationRequest(
      expectedLotVersion: details.lotConcurrencyVersion,
      expectedAssignmentVersion: details.assignment.concurrencyVersion,
      mode: RegistrationAllocationMode.manual,
      items: [
        RegistrationItem(
          boxId: _boxId,
          weightGram: _measurement(_weight.text)!,
          carapaceWidthMm: _measurement(_width.text)!,
          carapaceLengthMm: _measurement(_length.text)!,
          crabType: _optional(_crabType),
          initialCondition: _optional(_condition),
          notes: _optional(_notes),
        ),
      ],
    );
    try {
      request.validate(details);
    } on ArgumentError {
      setState(() => _error = 'Số đo vượt giới hạn cho phép.');
      return;
    } on StateError {
      setState(
        () => _error = 'Dữ liệu lô đã thay đổi. Hãy đóng form và tải lại.',
      );
      return;
    }
    Navigator.pop(context, request);
  }

  Widget _numberField(TextEditingController controller, String label) =>
      TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        validator: (text) {
          final number = _measurement(text);
          if (number == null || !number.isFinite || number <= 0) {
            return 'Nhập số lớn hơn 0';
          }
          if (number != double.parse(number.toStringAsFixed(2))) {
            return 'Tối đa 2 chữ số thập phân';
          }
          return null;
        },
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: CrabSenseColors.border),
    );
    final errorOutline = outline.copyWith(
      borderSide: BorderSide(color: theme.colorScheme.error),
    );
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: CrabSenseColors.background,
          labelStyle: const TextStyle(color: CrabSenseColors.textSecondary),
          floatingLabelStyle: const TextStyle(
            color: CrabSenseColors.primaryDark,
          ),
          border: outline,
          enabledBorder: outline,
          focusedBorder: outline.copyWith(
            borderSide: const BorderSide(
              color: CrabSenseColors.primary,
              width: 1.5,
            ),
          ),
          errorBorder: errorOutline,
          focusedErrorBorder: errorOutline,
        ),
      ),
      child: AlertDialog(
        backgroundColor: CrabSenseColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: CrabSenseColors.border),
        ),
        title: const Text('Nhập cua vào hộp'),
        titleTextStyle: theme.textTheme.titleLarge?.copyWith(
          color: CrabSenseColors.textPrimary,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
          color: CrabSenseColors.textSecondary,
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Lô ${widget.details.lotCode} · còn ${widget.details.remainingQuantity} con',
                  ),
                  const SizedBox(height: 12),
                  if (_loading)
                    const LinearProgressIndicator(
                      color: CrabSenseColors.primary,
                    )
                  else if (_boxes.isEmpty) ...[
                    Text(
                      _error ??
                          'Không còn hộp trống để nhập cua trong khu này.',
                    ),
                    TextButton(
                      onPressed: _loadBoxes,
                      child: const Text('Tải lại hộp'),
                    ),
                  ] else ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey(_boxId),
                      initialValue: _boxId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Hộp trống'),
                      items: [
                        for (final box in _boxes)
                          DropdownMenuItem(
                            value: box.id,
                            child: Text(box.code),
                          ),
                      ],
                      onChanged: (id) => setState(() => _boxId = id),
                    ),
                    const SizedBox(height: 8),
                    _numberField(_weight, 'Khối lượng (g)'),
                    const SizedBox(height: 8),
                    _numberField(_width, 'Chiều rộng mai (mm)'),
                    const SizedBox(height: 8),
                    _numberField(_length, 'Chiều dài mai (mm)'),
                    TextFormField(
                      controller: _crabType,
                      decoration: const InputDecoration(labelText: 'Loại cua'),
                      maxLength: 100,
                    ),
                    TextFormField(
                      controller: _condition,
                      decoration: const InputDecoration(
                        labelText: 'Tình trạng ban đầu',
                      ),
                      maxLength: 100,
                    ),
                    TextFormField(
                      controller: _notes,
                      decoration: const InputDecoration(labelText: 'Ghi chú'),
                      maxLength: 1000,
                    ),
                    if (_error != null)
                      Text(
                        _error!,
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
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(
              foregroundColor: CrabSenseColors.primaryDark,
            ),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: _loading || _boxId == null ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: CrabSenseColors.primary,
              foregroundColor: CrabSenseColors.textOnDark,
              disabledBackgroundColor: CrabSenseColors.secondaryLight,
              disabledForegroundColor: CrabSenseColors.textSecondary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text('Lưu cua'),
          ),
        ],
      ),
    );
  }
}
