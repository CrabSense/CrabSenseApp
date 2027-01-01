import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_models.dart';
import '../../services/crab_lot_stocking_service.dart';

class ManagerStockingDialog extends StatefulWidget {
  const ManagerStockingDialog({
    super.key,
    required this.service,
    required this.lotId,
    required this.areaId,
  });

  final CrabLotStockingService service;
  final String lotId;
  final String areaId;

  @override
  State<ManagerStockingDialog> createState() => _ManagerStockingDialogState();
}

class _ManagerStockingDialogState extends State<ManagerStockingDialog> {
  CrabLotStockingDetails? _details;
  List<({String id, String code})> _boxes = [];
  bool _busy = true;
  String? _error;
  final _form = GlobalKey<FormState>();
  final _weight = TextEditingController();
  final _width = TextEditingController();
  final _length = TextEditingController();
  final _notes = TextEditingController();
  String? _box;
  String _gender = 'Male';
  String _condition = 'Khỏe';
  List<StockingRegistrationPhoto> _photos = [];

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    for (final controller in [_weight, _width, _length, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _run(
      [String? action, Map<String, dynamic> fields = const {}]) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (action != null) {
        await widget.service.executeManagerStocking(_details!, action,
            fields: fields, photos: action == 'register' ? _photos : const []);
        if (!mounted) return;
        // Require a fresh snapshot before accepting another write.
        setState(() => _details = null);
        if (action == 'register') {
          for (final controller in [_weight, _width, _length, _notes]) {
            controller.clear();
          }
          _box = null;
          _photos = [];
        }
      }
      final details = await widget.service
          .loadManagerExecution(widget.lotId, widget.areaId);
      if (!details.isAssignedStaff)
        throw StateError('Khu chưa được giao cho bạn.');
      if (!mounted) return;
      setState(() => _details = details);
      if (details.assignment.isInProgress && details.remainingQuantity > 0) {
        final boxes = await widget.service.loadExecutionBoxes(widget.areaId);
        if (!mounted) return;
        setState(() {
          _boxes = boxes;
          if (!_boxes.any((box) => box.id == _box)) _box = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhotos() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
        allowMultiple: true,
        withData: true,
      );
      if (!mounted || result == null) return;
      if (result.files.length + _photos.length > 5) {
        throw const FormatException('Chọn tối đa 5 ảnh lúc thả.');
      }
      final photos = result.files.map((file) {
        final bytes = file.bytes;
        if (bytes == null)
          throw const FormatException('Không đọc được dữ liệu ảnh.');
        return StockingRegistrationPhoto(file.name, bytes);
      }).toList();
      setState(() => _photos.addAll(photos));
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Không mở được ảnh. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shortfall(int remaining) async {
    final form = GlobalKey<FormState>();
    var quantity = 0;
    var reason = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xác nhận báo thiếu khi thả'),
        content: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                decoration: const InputDecoration(labelText: 'Số cua thiếu'),
                keyboardType: TextInputType.number,
                onChanged: (value) =>
                    quantity = int.tryParse(value.trim()) ?? 0,
                validator: (_) => quantity < 1 || quantity > remaining
                    ? 'Nhập số nguyên từ 1 đến $remaining.'
                    : null,
              ),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Lý do thiếu'),
                maxLength: 1000,
                onChanged: (value) => reason = value.trim(),
                validator: (_) => reason.isEmpty ? 'Nhập lý do thiếu.' : null,
              ),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Quay lại')),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('Xác nhận báo thiếu'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _run('shortfall', {'missingQuantity': quantity, 'reason': reason});
    }
  }

  Widget _measurement(TextEditingController controller, String label) =>
      TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          final input = value?.trim() ?? '';
          final number = double.tryParse(input.replaceAll(',', '.'));
          return number == null || !number.isFinite || number <= 0
              ? 'Nhập số lớn hơn 0.'
              : null;
        },
      );

  double? _number(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.'));

  void _register() {
    if (!_form.currentState!.validate()) return;
    if (_photos.isEmpty) {
      setState(() => _error = 'Chọn ít nhất 1 ảnh lúc thả.');
      return;
    }
    _run('register', {
      'allocationMode': 'Manual',
      'items': [
        {
          'boxId': _box,
          'weightGram': _number(_weight),
          'carapaceWidthMm': _number(_width),
          'carapaceLengthMm': _number(_length),
          'gender': _gender,
          'initialCondition': _condition,
          'notes': _condition == 'Bị thương' ? _notes.text.trim() : null,
        }
      ],
    });
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final remaining = details?.remainingQuantity ?? 0;
    final active = details?.assignment.isInProgress == true;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Tự thả cua'),
        content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (details != null)
                      Text(
                          '${details.lotCode} · Đã phân hộp ${details.registeredQuantity}/${details.assignment.targetQuantity} con'),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (_error != null)
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    if (details?.assignment.status ==
                        CrabLotStockingAssignmentStatus.completed)
                      const Text('Đã hoàn thành khu.'),
                    if (active && remaining > 0)
                      Form(
                          key: _form,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                DropdownButtonFormField<String>(
                                  initialValue: _box,
                                  key: ValueKey(_box),
                                  decoration: const InputDecoration(
                                      labelText: 'Hộp trống'),
                                  items: [
                                    for (final box in _boxes)
                                      DropdownMenuItem(
                                          value: box.id, child: Text(box.code))
                                  ],
                                  onChanged: _busy
                                      ? null
                                      : (value) => setState(() => _box = value),
                                  validator: (_) =>
                                      _box == null ? 'Chọn hộp trống.' : null,
                                ),
                                _measurement(_weight, 'Trọng lượng (g)'),
                                _measurement(_width, 'Chiều rộng mai (mm)'),
                                _measurement(_length, 'Chiều dài mai (mm)'),
                                DropdownButtonFormField<String>(
                                  initialValue: _gender,
                                  decoration: const InputDecoration(
                                      labelText: 'Giới tính'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'Male', child: Text('Đực')),
                                    DropdownMenuItem(
                                        value: 'Female', child: Text('Cái')),
                                  ],
                                  onChanged: _busy
                                      ? null
                                      : (value) =>
                                          setState(() => _gender = value!),
                                ),
                                DropdownButtonFormField<String>(
                                  initialValue: _condition,
                                  decoration: const InputDecoration(
                                      labelText: 'Tình trạng lúc thả'),
                                  items: [
                                    for (final value in [
                                      'Khỏe',
                                      'Yếu',
                                      'Bị thương'
                                    ])
                                      DropdownMenuItem(
                                          value: value, child: Text(value))
                                  ],
                                  onChanged: _busy
                                      ? null
                                      : (value) =>
                                          setState(() => _condition = value!),
                                ),
                                if (_condition == 'Bị thương')
                                  TextFormField(
                                    controller: _notes,
                                    decoration: const InputDecoration(
                                        labelText: 'Ghi chú vết thương'),
                                    maxLength: 1000,
                                    validator: (value) => value!.trim().isEmpty
                                        ? 'Nhập ghi chú vết thương.'
                                        : null,
                                  ),
                                OutlinedButton.icon(
                                  onPressed: _busy || _photos.length >= 5
                                      ? null
                                      : _pickPhotos,
                                  icon: const Icon(
                                      Icons.add_photo_alternate_outlined),
                                  label: Text(_photos.isEmpty
                                      ? 'Chọn ảnh lúc thả'
                                      : 'Thêm ảnh (${_photos.length}/5)'),
                                ),
                                if (_photos.isNotEmpty)
                                  Wrap(spacing: 8, runSpacing: 8, children: [
                                    for (final photo in _photos)
                                      InputChip(
                                        avatar: Image.memory(photo.bytes,
                                            fit: BoxFit.cover, cacheWidth: 48),
                                        label: Text(photo.filename),
                                        deleteButtonTooltipMessage: 'Bỏ ảnh',
                                        onDeleted: _busy
                                            ? null
                                            : () => setState(
                                                () => _photos.remove(photo)),
                                      ),
                                  ]),
                              ])),
                  ]),
            )),
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Đóng')),
          if (_error != null)
            TextButton(
                onPressed: _busy ? null : _run, child: const Text('Tải lại')),
          if (details?.assignment.isAssigned == true)
            FilledButton(
                onPressed: _busy ? null : () => _run('start'),
                child: const Text('Bắt đầu thả cua')),
          if (active && remaining > 0) ...[
            OutlinedButton(
                onPressed: _busy ? null : () => _shortfall(remaining),
                child: const Text('Báo thiếu khi thả')),
            FilledButton(
                onPressed: _busy ? null : _register,
                child: const Text('Đăng ký cua vào hộp')),
          ],
          if (active && remaining == 0)
            FilledButton(
                onPressed: _busy ? null : () => _run('complete-area'),
                child: const Text('Xác nhận hoàn thành khu')),
        ],
      ),
    );
  }
}
