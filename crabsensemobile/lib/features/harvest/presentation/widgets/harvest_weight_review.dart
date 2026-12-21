import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import 'harvest_feedback.dart';

typedef HarvestWeightResult = ({
  double grams,
  String? note,
  bool ready,
  String? message,
});

double normalizeHarvestWeight(num value) =>
    double.parse(value.toStringAsFixed(2));

Future<HarvestWeightResult?> checkHarvestWeight(
  BuildContext context, {
  required String crabId,
  required String areaId,
  required double grams,
  String? assignmentLineId,
  String? existingNote,
}) async {
  Future<Map> check({double? reweighed, String? note}) async {
    final response = await sl<ApiClient>().post<dynamic>(
      '/harvest-weight-reviews/check',
      data: {
        'crabId': crabId,
        'farmingAreaId': areaId,
        'weightGram': normalizeHarvestWeight(grams),
        if (assignmentLineId != null) 'assignmentLineId': assignmentLineId,
        if (reweighed != null) 'reweighedGram': reweighed,
        if (note != null) 'note': note,
      },
    );
    final body = response.data;
    final result = body is Map ? body['data'] : null;
    if (result is! Map || result['weightGram'] is! num) {
      throw StateError('Không đọc được kết quả kiểm tra cân nặng.');
    }
    return result;
  }

  HarvestWeightResult result(Map data, String? note) {
    final status = data['status'];
    return (
      grams: (data['weightGram'] as num).toDouble(),
      note: note,
      ready: status == 'Ready' || status == 'Approved',
      message: status == 'Pending'
          ? 'Đã gửi Manager duyệt cân nặng. Mở lại kết quả sau khi được duyệt.'
          : null,
    );
  }

  try {
    final first = await check();
    if (!context.mounted) return null;
    if (first['status'] != 'Reweigh') return result(first, existingNote);
    final reference = (first['referenceWeightGram'] as num).toDouble();
    return await showDialog<HarvestWeightResult>(
      context: context,
      builder: (dialog) => _ReweighDialog(
        reference: reference,
        original: grams,
        existingNote: existingNote,
        reviewNote: first['reviewNote']?.toString(),
        onSubmit: (weight, note) async =>
            result(await check(reweighed: weight, note: note), note),
      ),
    );
  } on Object catch (error) {
    return (
      grams: grams,
      note: existingNote,
      ready: false,
      message: harvestErrorMessage(error),
    );
  }
}

class _ReweighDialog extends StatefulWidget {
  const _ReweighDialog({
    required this.reference,
    required this.original,
    required this.existingNote,
    required this.reviewNote,
    required this.onSubmit,
  });
  final double reference, original;
  final String? existingNote, reviewNote;
  final Future<HarvestWeightResult> Function(double, String?) onSubmit;

  @override
  State<_ReweighDialog> createState() => _ReweighDialogState();
}

class _ReweighDialogState extends State<_ReweighDialog> {
  final _weight = TextEditingController();
  late final _note = TextEditingController(text: widget.existingNote);
  final _form = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  double? get _grams =>
      double.tryParse(_weight.text.trim().replaceAll(',', '.'));
  bool get _outside {
    final grams = _grams;
    if (grams == null || !grams.isFinite) return false;
    final measuredCents = (grams * 100).round();
    final referenceCents = (widget.reference * 100).round();
    return measuredCents * 100 < referenceCents * 70 ||
        measuredCents * 100 > referenceCents * 150;
  }

  @override
  void dispose() {
    _weight.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.onSubmit(
        normalizeHarvestWeight(_grams!),
        _note.text.trim(),
      );
      if (mounted) Navigator.pop(context, result);
    } on Object catch (error) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = harvestErrorMessage(error);
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Cân lại cua'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Cân tham chiếu: ${widget.reference} g · Vừa nhập: ${widget.original} g',
            ),
            if (widget.reviewNote?.isNotEmpty == true)
              Text('Manager yêu cầu: ${widget.reviewNote}'),
            const SizedBox(height: 12),
            TextFormField(
              controller: _weight,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Cân nặng sau khi cân lại (g)',
              ),
              onChanged: (_) => setState(() {}),
              validator: (_) {
                final grams = _grams;
                return grams == null ||
                        !grams.isFinite ||
                        normalizeHarvestWeight(grams) <= 0 ||
                        grams > 10000
                    ? 'Nhập cân nặng lớn hơn 0 và không quá 10.000 g.'
                    : null;
              },
            ),
            if (_outside)
              TextFormField(
                controller: _note,
                enabled: !_saving,
                maxLength: 1000,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú gửi Manager',
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : 'Cần ghi chú khi vẫn vượt ngưỡng.',
              ),
            if (_error case final error?)
              HarvestFeedback(
                title: 'Không thể lưu lần cân lại',
                message: error,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_outside ? 'Gửi Manager duyệt' : 'Xác nhận cân lại'),
        ),
      ],
    ),
  );
}
