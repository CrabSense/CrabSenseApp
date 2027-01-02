import 'dart:async';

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
  List<({String id, String code, String rowId, String rowName})> _boxes = [];
  bool _busy = true;
  String? _error;
  final _form = GlobalKey<FormState>();
  final _weight = TextEditingController();
  final _width = TextEditingController();
  final _length = TextEditingController();
  final _notes = TextEditingController();
  final _crabType = TextEditingController();
  String? _box;
  String? _rowId;
  String? _holdId;
  Timer? _renewal;
  bool _holding = false;
  String? _openPicker;
  final _batch = <({
    Map<String, dynamic> item,
    String boxCode,
    List<StockingRegistrationPhoto> photos
  })>[];

  List<String> get _batchBoxes =>
      _batch.map((entry) => entry.item['boxId'] as String).toList();
  List<String> _holdBoxes(String? current) =>
      [..._batchBoxes, if (current != null) current];

  Future<void> _syncHold(List<String> ids) async {
    if (ids.isEmpty) {
      final hold = _holdId;
      if (hold != null) {
        await widget.service.releaseExecutionBoxes(hold);
        _holdId = null;
      }
    } else {
      _holdId =
          await widget.service.holdExecutionBoxes(_details!, ids, _holdId);
    }
  }

  Future<bool> _changeHold(List<String> ids) async {
    if (_holding || _busy) return false;
    setState(() {
      _holding = true;
      _error = null;
    });
    try {
      await _syncHold(ids);
      return mounted;
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
      return false;
    } finally {
      if (mounted) setState(() => _holding = false);
    }
  }

  Future<void> _chooseBox(String? box) async {
    if (await _changeHold(_holdBoxes(box))) setState(() => _box = box);
  }

  Future<void> _removeCrab(int index) async {
    final ids = _holdBoxes(_box)..removeAt(index);
    if (await _changeHold(ids)) setState(() => _batch.removeAt(index));
  }

  void _clearDraft() {
    for (final controller in [_weight, _width, _length, _notes, _crabType]) {
      controller.clear();
    }
    _box = null;
    _condition = null;
    _photos = [];
  }

  bool get _hasDraft =>
      _box != null ||
      _condition != null ||
      _photos.isNotEmpty ||
      [_weight, _width, _length, _notes, _crabType]
          .any((controller) => controller.text.trim().isNotEmpty);

  String? _condition;
  List<StockingRegistrationPhoto> _photos = [];

  @override
  void initState() {
    super.initState();
    _run();
    _renewal = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _details != null && _holdBoxes(_box).isNotEmpty) {
        unawaited(_changeHold(_holdBoxes(_box)));
      }
    });
  }

  @override
  void dispose() {
    _renewal?.cancel();
    final hold = _holdId;
    if (hold != null) {
      unawaited(
          widget.service.releaseExecutionBoxes(hold).catchError((Object _) {}));
    }
    for (final controller in [_weight, _width, _length, _notes, _crabType]) {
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
            fields: fields,
            photoSets: action == 'register'
                ? _batch.map((entry) => entry.photos).toList()
                : const []);
        if (!mounted) return;
        // Require a fresh snapshot before accepting another write.
        setState(() => _details = null);
        if (action == 'register') {
          _batch.clear();
          _holdId = null;
          _clearDraft();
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
          final selected = _boxes.where((box) => box.id == _box).firstOrNull;
          _boxes = [
            ...boxes,
            if (selected != null && !boxes.any((box) => box.id == selected.id))
              selected,
          ];
          if (_box != null &&
              !_boxes.any((box) => box.id == _box) &&
              _holdId == null) _box = null;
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
                decoration: InputDecoration(label: _label('Số cua thiếu *')),
                keyboardType: TextInputType.number,
                onChanged: (value) =>
                    quantity = int.tryParse(value.trim()) ?? 0,
                validator: (_) => quantity < 1 || quantity > remaining
                    ? 'Nhập số nguyên từ 1 đến $remaining.'
                    : null,
              ),
              TextFormField(
                decoration: InputDecoration(label: _label('Lý do thiếu *')),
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
        decoration: InputDecoration(label: _label(label)),
        validator: (value) {
          final input = value?.trim() ?? '';
          final normalized = input.replaceAll(',', '.');
          final number = double.tryParse(normalized);
          if (number == null ||
              !number.isFinite ||
              !RegExp(r'^-?\d+(\.\d+)?$').hasMatch(normalized)) {
            return 'Nhập số hợp lệ.';
          }
          if (number <= 0) return 'Nhập số lớn hơn 0.';
          final isWeight = controller == _weight;
          if (number > (isWeight ? 1000 : 500)) {
            return isWeight
                ? 'Không được vượt 1.000 g/con.'
                : 'Không được vượt 500 mm.';
          }
          if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(normalized)) {
            return 'Chỉ hỗ trợ tối đa 2 chữ số thập phân.';
          }
          return null;
        },
      );

  double? _number(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.'));

  bool _addCrab() {
    if (!_form.currentState!.validate()) return false;
    if (_photos.isEmpty) {
      setState(() => _error = 'Chọn ít nhất 1 ảnh lúc thả.');
      return false;
    }
    if (_batch.length >= _details!.remainingQuantity || _batch.length >= 80) {
      setState(() => _error = 'Đợt đăng ký đã đủ số cua cho phép.');
      return false;
    }
    final box = _boxes.firstWhere((box) => box.id == _box);
    setState(() {
      _batch.add((
        boxCode: box.code,
        photos: List.of(_photos),
        item: {
          'boxId': _box,
          'weightGram': _number(_weight),
          'carapaceWidthMm': _number(_width),
          'carapaceLengthMm': _number(_length),
          'crabType': _crabType.text.trim(),
          'initialCondition': _condition,
          'notes': _notes.text.trim(),
        }
      ));
      _clearDraft();
      _error = null;
    });
    return true;
  }

  Future<void> _register() async {
    if ((_hasDraft || _batch.isEmpty) && !_addCrab()) return;
    if (!await _changeHold(_batchBoxes) || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xem lại đợt đăng ký'),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${_details!.lotCode} · ${_batch.length} con',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 14),
                for (final (index, entry) in _batch.indexed) ...[
                  if (index > 0) const SizedBox(height: 12),
                  _reviewCard(context, index + 1, entry.boxCode, entry.item,
                      entry.photos),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Quay lại')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Xác nhận đăng ký')),
        ],
      ),
    );
    if (!mounted || confirmed != true || _holding) return;
    await _run('register', {
      'allocationMode': 'Manual',
      'stockingHoldId': _holdId,
      'items': _batch.map((entry) => entry.item).toList(),
    });
  }

  Widget _reviewCard(
    BuildContext context,
    int number,
    String boxCode,
    Map<String, dynamic> item,
    List<StockingRegistrationPhoto> photos,
  ) {
    final theme = Theme.of(context);
    String measure(String key) {
      final value = item[key] as num;
      return value == value.roundToDouble()
          ? value.toStringAsFixed(0)
          : value.toString();
    }

    final condition = item['initialCondition'] as String;
    final color = switch (condition) {
      'Khỏe' => Colors.teal.shade700,
      'Yếu' => Colors.amber.shade900,
      _ => theme.colorScheme.error,
    };
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Cua $number', style: theme.textTheme.titleMedium),
                Chip(
                  avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                  label: Text(boxCode),
                ),
                Chip(label: Text(condition, style: TextStyle(color: color))),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 22,
              runSpacing: 10,
              children: [
                _reviewValue(
                    theme, 'Trọng lượng', '${measure('weightGram')} g'),
                _reviewValue(theme, 'Chiều rộng mai',
                    '${measure('carapaceWidthMm')} mm'),
                _reviewValue(theme, 'Chiều dài mai',
                    '${measure('carapaceLengthMm')} mm'),
                if ((item['crabType'] as String).isNotEmpty)
                  _reviewValue(theme, 'Loại cua', item['crabType'] as String),
              ],
            ),
            if ((item['notes'] as String).isNotEmpty) ...[
              const SizedBox(height: 12),
              _reviewValue(theme, 'Ghi chú', item['notes'] as String),
            ],
            const SizedBox(height: 14),
            Text('Ảnh lúc thả · ${photos.length}',
                style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final photo in photos) _photoTile(photo, removable: false)
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _reviewValue(ThemeData theme, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 3),
          Text(value,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
        ],
      );

  Widget _photoTile(StockingRegistrationPhoto photo, {bool removable = true}) =>
      SizedBox(
        width: 104,
        height: 84,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Tooltip(
                message: 'Xem ảnh',
                child: InkWell(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => Dialog(
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 720, maxHeight: 520),
                        child: InteractiveViewer(
                            child:
                                Image.memory(photo.bytes, fit: BoxFit.contain)),
                      ),
                    ),
                  ),
                  child: Image.memory(photo.bytes,
                      fit: BoxFit.cover, cacheWidth: 208),
                ),
              ),
              if (removable)
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton.filled(
                    tooltip: 'Bỏ ảnh',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.square(32),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.close, size: 17),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _photos.remove(photo)),
                  ),
                ),
            ],
          ),
        ),
      );

  Widget _label(String label) => Text.rich(TextSpan(children: [
        for (final (index, part) in label.split('*').indexed) ...[
          if (index > 0)
            const TextSpan(text: '*', style: TextStyle(color: Colors.red)),
          TextSpan(text: part),
        ],
      ]));

  Widget _inlinePicker({
    required String picker,
    required String label,
    required IconData icon,
    required String? selected,
    required List<({String id, String text, Color? color})> options,
    required ValueChanged<String> onSelected,
    required String validationMessage,
    required bool enabled,
    String emptyMessage = 'Không có hộp trống.',
  }) {
    final expanded = _openPicker == picker;
    final selectedOption =
        options.where((option) => option.id == selected).firstOrNull;
    return FormField<String>(
      key: ValueKey((picker, selected)),
      initialValue: selected,
      validator: (_) => selected == null ? validationMessage : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: enabled
                  ? () => setState(() => _openPicker = expanded ? null : picker)
                  : null,
              child: InputDecorator(
                isEmpty: selectedOption == null,
                decoration: InputDecoration(
                  label: _label(label),
                  prefixIcon: Icon(icon, size: 20),
                  suffixIcon: Icon(expanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down),
                  errorText: field.errorText,
                  enabled: enabled,
                ),
                child: Text(selectedOption?.text ?? '',
                    overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
          if (expanded && enabled)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 196),
                  child: options.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(emptyMessage),
                        )
                      : ListView.builder(
                          primary: false,
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          itemCount: options.length,
                          itemBuilder: (context, index) {
                            final option = options[index];
                            return ListTile(
                              dense: true,
                              leading: option.color == null
                                  ? null
                                  : Icon(Icons.circle,
                                      size: 9, color: option.color),
                              title: Text(option.text),
                              selected: option.id == selected,
                              trailing: option.id == selected
                                  ? const Icon(Icons.check, size: 18)
                                  : null,
                              onTap: () {
                                setState(() => _openPicker = null);
                                onSelected(option.id);
                              },
                            );
                          },
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _section(IconData icon, String label) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Row(children: [
          Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          DefaultTextStyle.merge(
              style: Theme.of(context).textTheme.titleSmall,
              child: _label(label)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final remaining = details?.remainingQuantity ?? 0;
    final active = details?.assignment.isInProgress == true;
    final available =
        _boxes.where((box) => !_batchBoxes.contains(box.id)).toList();
    final rows = {for (final box in available) box.rowId: box.rowName};
    final rowIds = rows.keys.toList()
      ..sort((a, b) {
        final order = rows[a]!.compareTo(rows[b]!);
        return order == 0 ? a.compareTo(b) : order;
      });
    final rowId = rows.containsKey(_rowId)
        ? _rowId
        : rowIds.length == 1
            ? rowIds.single
            : null;
    return PopScope(
      canPop: !_busy && !_holding,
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
                    if (details != null) const SizedBox(height: 16),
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
                    if (active && remaining > 0 && _batch.isNotEmpty) ...[
                      _section(Icons.list_alt_outlined,
                          '${_batch.length}/$remaining cua trong đợt đăng ký'),
                      for (var index = 0; index < _batch.length; index++)
                        ListTile(
                          title: Text(
                              'Cua ${index + 1} · ${_batch[index].boxCode}'),
                          trailing: IconButton(
                            tooltip: 'Bỏ cua khỏi đợt',
                            onPressed: _busy || _holding
                                ? null
                                : () => _removeCrab(index),
                            icon: const Icon(Icons.close),
                          ),
                        ),
                    ],
                    if (active &&
                        remaining > _batch.length &&
                        _batch.length < 80)
                      Form(
                          key: _form,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _inlinePicker(
                                  picker: 'row',
                                  label: 'Chọn dãy *',
                                  icon: Icons.view_column_outlined,
                                  selected: rowId,
                                  emptyMessage: 'Không có dãy có hộp trống.',
                                  options: [
                                    for (final (index, id) in rowIds.indexed)
                                      (
                                        id: id,
                                        text: rows[id]!.isEmpty
                                            ? 'Dãy ${index + 1}'
                                            : rows[id]!,
                                        color: null,
                                      ),
                                  ],
                                  enabled: !_busy && !_holding,
                                  onSelected: (id) async {
                                    if (id == rowId) return;
                                    if (_box != null &&
                                        !await _changeHold(_holdBoxes(null)))
                                      return;
                                    if (!mounted) return;
                                    setState(() {
                                      _rowId = id;
                                      _box = null;
                                    });
                                  },
                                  validationMessage: 'Chọn dãy có hộp trống.',
                                ),
                                const SizedBox(height: 10),
                                _inlinePicker(
                                  picker: 'box',
                                  label: 'Hộp trống *',
                                  icon: Icons.inventory_2_outlined,
                                  selected: _box,
                                  options: [
                                    for (final box in available
                                        .where((box) => box.rowId == rowId))
                                      (id: box.id, text: box.code, color: null),
                                  ],
                                  enabled: !_busy && !_holding && rowId != null,
                                  onSelected: _chooseBox,
                                  validationMessage: 'Chọn hộp trống.',
                                ),
                                _section(Icons.straighten_outlined, 'Số đo'),
                                _measurement(_weight, 'Trọng lượng (g) *'),
                                const SizedBox(height: 10),
                                _measurement(_width, 'Chiều rộng mai (mm) *'),
                                const SizedBox(height: 10),
                                _measurement(_length, 'Chiều dài mai (mm) *'),
                                _section(Icons.assignment_outlined,
                                    'Tình trạng lúc thả'),
                                TextFormField(
                                  controller: _crabType,
                                  maxLength: 100,
                                  decoration: const InputDecoration(
                                      labelText: 'Loại cua', counterText: ''),
                                ),
                                const SizedBox(height: 10),
                                _inlinePicker(
                                  picker: 'condition',
                                  label: 'Tình trạng cua *',
                                  icon: Icons.assignment_outlined,
                                  selected: _condition,
                                  options: const [
                                    (
                                      id: 'Khỏe',
                                      text: 'Khỏe',
                                      color: Colors.teal
                                    ),
                                    (
                                      id: 'Yếu',
                                      text: 'Yếu',
                                      color: Colors.amber
                                    ),
                                    (
                                      id: 'Bị thương',
                                      text: 'Bị thương',
                                      color: Colors.red
                                    ),
                                  ],
                                  enabled: !_busy,
                                  onSelected: (value) =>
                                      setState(() => _condition = value),
                                  validationMessage: 'Chọn tình trạng lúc thả.',
                                ),
                                const SizedBox(height: 10),
                                TextFormField(
                                  controller: _notes,
                                  decoration: InputDecoration(
                                      label: _label(_condition == 'Bị thương'
                                          ? 'Ghi chú thương tích *'
                                          : 'Ghi chú'),
                                      counterText: ''),
                                  maxLength: 1000,
                                  validator: (value) =>
                                      _condition == 'Bị thương' &&
                                              (value ?? '').trim().isEmpty
                                          ? 'Nhập ghi chú vết thương.'
                                          : null,
                                ),
                                _section(Icons.photo_library_outlined,
                                    'Ảnh cua * · ${_photos.length}/5'),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    for (final photo in _photos)
                                      _photoTile(photo),
                                    if (_photos.length < 5)
                                      SizedBox(
                                        width: 104,
                                        height: 84,
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                              padding: EdgeInsets.zero),
                                          onPressed: _busy ? null : _pickPhotos,
                                          child: const Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Icon(Icons
                                                  .add_photo_alternate_outlined),
                                              SizedBox(height: 4),
                                              Text('Thêm ảnh'),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ])),
                  ]),
            )),
        actions: [
          TextButton(
              onPressed:
                  _busy || _holding ? null : () => Navigator.pop(context),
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
                onPressed: _busy || _holding ? null : _register,
                child: const Text('Xem lại')),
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
