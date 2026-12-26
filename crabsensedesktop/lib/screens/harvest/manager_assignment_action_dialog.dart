import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../services/cloud_api_client.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/harvest_time.dart';
import 'manager_harvest_feedback.dart';

class ManagerAssignmentActionDialog extends StatefulWidget {
  const ManagerAssignmentActionDialog({
    super.key,
    required this.action,
    required this.onSubmit,
    this.line,
    this.assignmentName,
  });

  final String action;
  final Map? line;
  final String? assignmentName;
  final Future<void> Function(Map<String, dynamic> body, String? deadCrabId)
      onSubmit;

  @override
  State<ManagerAssignmentActionDialog> createState() =>
      _ManagerAssignmentActionDialogState();
}

class _ManagerAssignmentActionDialogState
    extends State<ManagerAssignmentActionDialog> {
  final _form = GlobalKey<FormState>();
  final _notes = TextEditingController();
  final _weight = TextEditingController();
  final _length = TextEditingController();
  final _width = TextEditingController();
  String _outcome = 'Harvested';
  DateTime _harvestedAt = DateTime.now();
  bool _molted = false;
  bool _softshell = false;
  bool _saving = false;
  bool _reloadRequired = false;
  bool _uncertain = false;
  bool _validateOnChange = false;
  String? _error;

  bool get _results => widget.action == 'results';
  bool get _harvest => _outcome == 'Harvested';
  bool get _takeOver => widget.action == 'take-over';
  bool get _defer => _outcome == 'ContinueRaising';
  bool get _died => _outcome == 'Died';

  Object? _field(String key) =>
      widget.line?[key] ??
      widget.line?['${key[0].toUpperCase()}${key.substring(1)}'];

  @override
  void initState() {
    super.initState();
    if (!_results) return;
    _outcome = switch (_field('outcome')?.toString().toLowerCase()) {
      'continueraising' => 'ContinueRaising',
      'died' => 'Died',
      _ => 'Harvested',
    };
    _weight.text = _field('pendingWeightGram')?.toString() ?? '';
    _length.text = _field('pendingCarapaceLengthMm')?.toString() ?? '';
    _width.text = _field('pendingCarapaceWidthMm')?.toString() ?? '';
    _notes.text =
        (_defer ? _field('eligibilityReason') : _field('pendingHarvestNotes'))
                ?.toString() ??
            '';
    _molted = _field('pendingMoltConfirmed') == true;
    _softshell = _field('pendingIsSoftshell') == true;
    _harvestedAt =
        DateTime.tryParse(_field('pendingHarvestedAt')?.toString() ?? '')
                ?.toLocal() ??
            DateTime.now();
  }

  @override
  void dispose() {
    for (final controller in [_notes, _weight, _length, _width]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _number(String value) =>
      double.tryParse(value.trim().replaceAll(',', '.'));

  Widget _measurement(
          TextEditingController controller, String label, double max) =>
      TextFormField(
        controller: controller,
        enabled: !_saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          final n = _number(value ?? '');
          return n == null || !n.isFinite || n <= 0 || n > max
              ? 'Nhập số lớn hơn 0 và không quá ${max.toInt()}.'
              : null;
        },
      );

  Future<void> _selectTime() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _harvestedAt,
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_harvestedAt),
    );
    if (!mounted || time == null) return;
    setState(() => _harvestedAt =
        DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _submit() async {
    if (_saving || _reloadRequired) return;
    if (!_validateOnChange) setState(() => _validateOnChange = true);
    if (!_form.currentState!.validate()) return;
    if (_results && _harvest && _harvestedAt.isAfter(DateTime.now())) {
      setState(() => _error = 'Thời điểm thu hoạch không được ở tương lai.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final notes = _notes.text.trim();
    final body = <String, dynamic>{
      if (_takeOver) 'reason': notes,
      if (widget.action == 'complete' && notes.isNotEmpty)
        'voucherNotes': notes,
      if (_results)
        'lines': [
          {
            'assignmentLineId': _field('id'),
            'outcome': _outcome,
            'moltConfirmed': _molted,
            if (notes.isNotEmpty) (_defer ? 'reason' : 'notes'): notes,
            if (_harvest) ...{
              'weightGram': _number(_weight.text),
              'carapaceLengthMm': _number(_length.text),
              'carapaceWidthMm': _number(_width.text),
              'harvestedAt': _harvestedAt.toUtc().toIso8601String(),
              'isSoftshell': _softshell,
              if (_field('pendingPhotoUrls') case final List photos)
                'photoUrls': photos,
            },
          },
        ],
    };
    try {
      await widget.onSubmit(
          body, _results && _died ? _field('crabId')?.toString() : null);
      if (mounted) Navigator.pop(context, true);
    } catch (error, stackTrace) {
      developer.log('Không xử lý được nhiệm vụ thu hoạch.',
          name: 'ManagerAssignmentActionDialog',
          error: error,
          stackTrace: stackTrace);
      if (!mounted) return;
      final status = error is CloudApiException ? error.statusCode : null;
      setState(() {
        _uncertain = error is TimeoutException ||
            error is! CloudApiException ||
            (status ?? 0) >= 500;
        // Khi máy chủ có thể đã ghi nhận, phải mở lại chi tiết trước khi gửi lại.
        _reloadRequired =
            _uncertain || const {401, 403, 404, 409}.contains(status);
        _error = _uncertain
            ? 'Chưa xác định máy chủ đã ghi nhận hay chưa. Hãy tải lại nhiệm vụ để kiểm tra.'
            : managerHarvestError(error);
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (widget.action) {
      'take-over' => 'Tiếp nhận để tự thực hiện',
      'accept' => 'Bắt đầu nhiệm vụ',
      'complete' => 'Hoàn tất nhiệm vụ',
      _ => 'Xử lý ${_field('crabCode') ?? 'cua'}',
    };
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        backgroundColor: DashboardColors.card,
        surfaceTintColor: Colors.transparent,
        title: Text(title),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Form(
            key: _form,
            autovalidateMode: _validateOnChange
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (widget.assignmentName case final name?)
                  Text(name, style: Theme.of(context).textTheme.titleSmall),
                if (_takeOver)
                  const Text(
                      'Chỉ tiếp nhận khi Staff chưa ghi kết quả. Sau khi tiếp nhận, Manager sẽ là người thực hiện nhiệm vụ này.'),
                if (widget.action == 'accept')
                  const Text('Bắt đầu để ghi kết quả cho từng con cua.'),
                if (widget.action == 'complete')
                  const Text(
                      'Kiểm tra kết quả từng con trước khi hoàn tất. Cua thu hoạch sẽ được ghi vào phiếu và tạo barcode.'),
                if (_results) ...[
                  DropdownButtonFormField<String>(
                    initialValue: _outcome,
                    decoration: const InputDecoration(labelText: 'Kết quả'),
                    items: const [
                      DropdownMenuItem(
                          value: 'Harvested', child: Text('Thu hoạch')),
                      DropdownMenuItem(
                          value: 'ContinueRaising', child: Text('Nuôi tiếp')),
                      DropdownMenuItem(value: 'Died', child: Text('Đã chết')),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            setState(() {
                              _outcome = value!;
                              _molted = false;
                              _softshell = false;
                              _notes.clear();
                            });
                          },
                  ),
                  if (_harvest) ...[
                    _measurement(_weight, 'Khối lượng (g)', 10000),
                    _measurement(_length, 'Chiều dài mai (mm)', 1000),
                    _measurement(_width, 'Chiều rộng mai (mm)', 1000),
                    TextButton.icon(
                      onPressed: _saving ? null : _selectTime,
                      icon: const Icon(Icons.schedule),
                      label: Text(
                          'Thu hoạch lúc ${formatHarvestInstant(_harvestedAt.toUtc().toIso8601String())}'),
                    ),
                  ],
                  if (_died)
                    const Text(
                        'Chỉ lưu khi đã kiểm tra thực tế và xác nhận cua chết.'),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _molted,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _molted = value ?? false),
                    title: Text(_died
                        ? 'Có dấu hiệu đã lột trước khi chết'
                        : 'Cua đã lột'),
                  ),
                  if (_harvest)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _softshell,
                      onChanged: _saving
                          ? null
                          : (value) =>
                              setState(() => _softshell = value ?? false),
                      title: const Text('Vỏ mềm lúc thu hoạch'),
                    ),
                ],
                if (widget.action != 'accept')
                  TextFormField(
                    controller: _notes,
                    enabled: !_saving,
                    maxLength: 1000,
                    maxLines: 2,
                    decoration: InputDecoration(
                        labelText: _takeOver
                            ? 'Lý do tiếp nhận'
                            : _results && _defer
                                ? 'Lý do nuôi tiếp'
                                : 'Ghi chú'),
                    validator: (value) => (_takeOver || (_results && _defer)) &&
                            (value?.trim().isEmpty ?? true)
                        ? (_takeOver
                            ? 'Nhập lý do tiếp nhận.'
                            : 'Nhập lý do nuôi tiếp.')
                        : null,
                  ),
                if (_saving) const LinearProgressIndicator(),
                if (_error != null)
                  ManagerHarvestFeedback(
                    title: _uncertain
                        ? 'Chưa xác định kết quả'
                        : 'Chưa thể xử lý nhiệm vụ',
                    message: _error!,
                    warning: _uncertain,
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: _saving
                ? null
                : _reloadRequired
                    ? () => Navigator.pop(context, false)
                    : _submit,
            child: Text(_reloadRequired
                ? 'Tải lại nhiệm vụ'
                : _results
                    ? 'Lưu kết quả'
                    : title),
          ),
        ],
      ),
    );
  }
}
