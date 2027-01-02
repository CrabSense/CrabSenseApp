part of 'harvest_assignments_screen.dart';


class _LineResult {
  const _LineResult(this.body, this.photos, this.uploaded);
  final Map<String, dynamic> body;
  final List<XFile> photos;
  final Map<XFile, String> uploaded;
}

/// Hộp thoại nhập kết quả cho một cua trong Assignment.
///
/// Thu hoạch cần thông số thu hoạch; nuôi tiếp cần lý do; cua chết cần ghi nhận
/// tử vong trước khi gửi kết quả Assignment.
class _LineEditor extends StatefulWidget {
  const _LineEditor({
    required this.line,
    required this.loadBeforeMetrics,
    required this.areaId,
    required this.sizeConfig,
    required this.onSave,
  });
  final Map<String, dynamic> line;
  final Future<Map<String, dynamic>> Function() loadBeforeMetrics;
  final String areaId;
  final FarmHarvestSizeConfig sizeConfig;
  final Future<String?> Function(_LineResult result) onSave;
  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  static const _conditions = [
    'Normal',
    'Premolt',
    'Molting',
    'Softshell',
    'Problem',
    'Weak',
  ];
  static const _moltingStages = [
    'hard-shell',
    'pre-molt',
    'molting',
    'softshell',
    'post-molt',
  ];

  final _form = GlobalKey<FormState>();
  late final _beforeMetrics = widget.loadBeforeMetrics();

  Widget _buildBeforeMetrics() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _beforeMetrics,
      builder: (context, snapshot) {
        final String details;
        if (snapshot.connectionState != ConnectionState.done) {
          details = 'Đang tải số đo từ hồ sơ cua…';
        } else if (snapshot.hasError) {
          details = 'Không tải được số đo từ hồ sơ cua.';
        } else {
          final crab = snapshot.data ?? const <String, dynamic>{};
          String reading(String key, String unit, [String? fallback]) {
            final pascalKey = key[0].toUpperCase() + key.substring(1);
            final raw = crab[key] ?? crab[pascalKey] ?? crab[fallback];
            final value = double.tryParse(raw?.toString() ?? '');
            return value != null && value.isFinite && value > 0
                ? '${value.toStringAsFixed(1)} $unit'
                : 'Chưa ghi nhận';
          }

          details = [
            'Cân nặng: ${reading('weightGram', 'g', 'weight')}',
            'Chiều dài mai: ${reading('carapaceLengthMm', 'mm')}',
            'Chiều rộng mai: ${reading('carapaceWidthMm', 'mm')}',
          ].join('\n');
        }

        return InputDecorator(
          decoration: const InputDecoration(labelText: 'Trước thu hoạch'),
          child: Text(details),
        );
      },
    );
  }
  late String _outcome =
      (widget.line['outcome'] ?? widget.line['Outcome'] ?? 'Harvested')
          .toString();
  bool get _harvest => _outcome == 'Harvested';
  bool get _mustHarvest => widget.line['mustHarvest'] == true;
  // Nhiệm vụ đủ 45 ngày vẫn có thể thu hoạch cua vỏ cứng.
  bool get _confirmedMolt => _harvest && !_mustHarvest;
  bool get _continueRaising => _outcome == 'ContinueRaising';
  bool get _died => _outcome == 'Died';
  late bool _molt =
      (_continueRaising || _harvest) &&
      widget.line['pendingMoltConfirmed'] == true;
  late bool _diedMoltObserved =
      _died && widget.line['pendingMoltConfirmed'] == true;
  late String? _currentCondition = _initialSelection(
    widget.line['pendingCurrentCondition'],
    _conditions,
  );
  late String? _currentMoltingStage = _initialSelection(
    widget.line['pendingCurrentMoltingStage'],
    _moltingStages,
  );
  late bool _soft = widget.line['pendingIsSoftshell'] == true;
  late final _weight = TextEditingController(
    text: widget.line['pendingWeightGram']?.toString() ?? '',
  );
  late final _length = TextEditingController(
    text: widget.line['pendingCarapaceLengthMm']?.toString() ?? '',
  );
  late final _width = TextEditingController(
    text: widget.line['pendingCarapaceWidthMm']?.toString() ?? '',
  );
  late final _reason = TextEditingController(
    text: widget.line['eligibilityReason']?.toString() ?? '',
  );
  late final _notes = TextEditingController(
    text: widget.line['pendingHarvestNotes']?.toString() ?? '',
  );
  late final _mortalityNotes = TextEditingController(
    text: 'Phát hiện chết khi kiểm tra Assignment',
  );
  final _photos = <XFile>[];
  final _localPhotoBytes = <XFile, Uint8List>{};
  final _uploadedPhotos = <XFile, String>{};
  late final List<String> _savedPhotos = _photoReferences(
    widget.line['pendingPhotoUrls'] ?? widget.line['PendingPhotoUrls'],
  );
  int get _photoCount => _savedPhotos.length + _photos.length;
  final _photoField = GlobalKey();
  bool _picking = false;
  String? _photoError;
  String? _timeError;
  String? _saveError;
  bool _saving = false;
  DateTime? _selectedHarvestTime;
  DateTime _harvestTime(DateTime now) {
    final selected = harvestVietnamClock(
      _selectedHarvestTime ?? parseHarvestInstant(widget.line['pendingHarvestedAt']) ?? now,
    );
    return harvestTimeOnVietnamDay(now, selected.hour, selected.minute);
  }

  Future<void> _pickHarvestTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(harvestVietnamClock(_harvestTime(DateTime.now()))),
    );
    if (time == null || !mounted) return;
    final now = DateTime.now();
    final instant = harvestTimeOnVietnamDay(now, time.hour, time.minute);
    setState(() {
      if (instant.isAfter(now)) {
        _timeError = 'Giờ thu hoạch không được ở tương lai.';
      } else {
        _selectedHarvestTime = instant;
        _timeError = null;
      }
    });
  }
  late DateTime _at =
      DateTime.tryParse(
        widget.line['pendingHarvestedAt']?.toString() ?? '',
      )?.toLocal() ??
      DateTime.now();
  @override
  void dispose() {
    for (final c in [
      _weight,
      _length,
      _width,
      _reason,
      _notes,
      _mortalityNotes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _number(String? v) => double.tryParse((v ?? '').replaceAll(',', '.'));

  static String? _initialSelection(Object? value, List<String> options) {
    final raw = value?.toString().trim().toLowerCase();
    if (raw == null || raw.isEmpty) return null;
    for (final option in options) {
      if (option.toLowerCase() == raw) return option;
    }
    return null;
  }

  String? _conditionForStage(String stage) => switch (stage) {
    'hard-shell' => 'Normal',
    'pre-molt' => 'Premolt',
    'molting' => 'Molting',
    'softshell' || 'post-molt' => 'Softshell',
    _ => null,
  };

  bool get _conditionStageMismatch {
    final condition = _currentCondition;
    final stage = _currentMoltingStage;
    if (condition == null || stage == null) return false;
    if (condition == 'Problem' || condition == 'Weak') return false;
    return condition != _conditionForStage(stage);
  }

  Widget _numeric(
    String title,
    TextEditingController c, {
    double max = 10000,
  }) => TextFormField(
    controller: c,
    decoration: InputDecoration(labelText: title, errorMaxLines: 2),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: (v) {
      final n = _number(v);
      if (v == null || v.trim().isEmpty) return 'Vui lòng nhập $title.';
      if (n == null || !n.isFinite || n <= 0) return 'Nhập số lớn hơn 0.';
      if (n > max) return 'Giá trị tối đa là ${max.toInt()}.';
      return null;
    },
  );
  Future<void> _pick(ImageSource source) async {
    if (_picking || _saving || _photoCount >= 3) return;
    setState(() => _picking = true);
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (source == ImageSource.camera || 3 - _photoCount == 1) {
        final file = source == ImageSource.camera
            ? await captureHarvestPhoto(context)
            : await picker.pickImage(source: source, imageQuality: 80);
        files = file == null ? [] : [file];
      } else {
        files = await picker.pickMultiImage(
          imageQuality: 80,
          limit: 3 - _photoCount,
        );
      }
      final remaining = 3 - _photoCount;
      final previews = <XFile, Uint8List>{};
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        _harvestPhotoMime(bytes);
        if (bytes.length > 8 * 1024 * 1024) {
          throw StateError('Mỗi ảnh tối đa 8 MB.');
        }
        previews[file] = bytes;
      }
      if (!mounted) return;
      setState(() {
        if (files.isNotEmpty) {
          _photoError = files.length > remaining
              ? 'Mỗi con cua chỉ được lưu tối đa 3 ảnh minh chứng.'
              : null;
        }
        _photos.addAll(previews.keys);
        _localPhotoBytes.addAll(previews);
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _photoError = error is StateError
              ? error.message
              : 'Không mở được ảnh. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _date() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (t != null && mounted)
      setState(() {
        _at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
        _timeError = null;
      });
  }

  Future<void> _save() async {
    // Bản nháp trước hạn có thể vẫn đang chọn Tiếp tục nuôi.
    if (_mustHarvest && _continueRaising) {
      setState(() => _saveError = 'Cua đã đủ 45 ngày nuôi. Hãy chọn kết quả khác.');
      return;
    }
    if (_saving || _picking) return;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      Scrollable.ensureVisible(
        invalid.first.context,
        duration: const Duration(milliseconds: 180),
      );
      return;
    }
    final now = DateTime.now();
    if ((_harvest && _harvestTime(now).isAfter(now)) ||
        (_died && _at.isAfter(now))) {
      setState(
        () => _timeError = 'Thời điểm ghi nhận phải trước hoặc bằng hiện tại.',
      );
      return;
    }
    if (_photoCount == 0 || _photoCount > 3) {
      FocusScope.of(context).unfocus();
      setState(
        () => _photoError = _photoCount == 0
            ? 'Vui lòng chụp hoặc chọn ít nhất 1 ảnh minh chứng.'
            : 'Mỗi con cua chỉ được lưu tối đa 3 ảnh minh chứng.',
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = _photoField.currentContext;
        if (field != null) {
          Scrollable.ensureVisible(
            field,
            duration: const Duration(milliseconds: 180),
          );
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    double? checkedWeight;
    if (_harvest) {
      final result = await checkHarvestWeight(context,
        crabId: (widget.line['crabId'] ?? widget.line['CrabId']).toString(),
        areaId: widget.areaId,
        assignmentLineId: (widget.line['id'] ?? widget.line['Id']).toString(),
        grams: _number(_weight.text)!.toDouble(), existingNote: _notes.text);
      if (!mounted) return;
      if (result == null || !result.ready) {
        setState(() {
          _saving = false;
          _saveError = result?.message;
          if (result != null) {
            _weight.text = result.grams.toString();
            if (result.note != null) _notes.text = result.note!;
          }
        });
        return;
      }
      checkedWeight = result.grams;
      _weight.text = checkedWeight.toString();
      if (result.note != null) _notes.text = result.note!;
    }
    final savedAt = DateTime.now();
    final harvestedAt = _harvestTime(savedAt);
    if (_harvest && harvestedAt.isAfter(savedAt)) {
      setState(() {
        _saving = false;
        _timeError = 'Giờ thu hoạch không được ở tương lai.';
      });
      return;
    }
    final error = await widget.onSave(
      _LineResult(
        {
          'assignmentLineId': widget.line['id'] ?? widget.line['Id'],
          'outcome': _outcome,
          // Xác nhận đã lột và xác nhận vỏ còn mềm là hai lựa chọn riêng.
          if (_continueRaising || _harvest)
            'moltConfirmed': _confirmedMolt || _molt,
          if (_harvest) ...{
            'weightGram': checkedWeight,
            'sizeConfigVersion': widget.sizeConfig.version,
            'carapaceLengthMm': _number(_length.text),
            'carapaceWidthMm': _number(_width.text),
            'isSoftshell': _soft,
            'harvestedAt': harvestedAt.toIso8601String(),
            'notes': _notes.text,
          },
          'photoUrls': _savedPhotos,
          if (_continueRaising) 'reason': _reason.text.trim(),
          if (_continueRaising && _currentCondition != null)
            'currentCondition': _currentCondition,
          if (_continueRaising && _currentMoltingStage != null)
            'currentMoltingStage': _currentMoltingStage,
          if (_died) ...{
            'mortalityDate': _at.toUtc().toIso8601String(),
            'mortalityNotes': _mortalityNotes.text.trim(),
            'moltConfirmed': _diedMoltObserved,
          },
        },
        List.of(_photos),
        _uploadedPhotos,
      ),
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveError = error?.isNotEmpty == true ? error : null;
    });
    if (error == null) Navigator.pop(context);
  }

  static const _outcomeOptions = {
    'Harvested': 'Thu hoạch',
    'ContinueRaising': 'Tiếp tục nuôi',
    'Died': 'Đã chết',
  };

  Future<void> _selectOutcome() async {
    FocusScope.of(context).unfocus();
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Chọn kết quả',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              if (_mustHarvest)
                const ListTile(title: Text('Cua đã đủ 45 ngày nuôi.')),
              for (final option in _outcomeOptions.entries.where(
                (option) => option.key != 'ContinueRaising',
              ))
                ListTile(
                  title: Text(option.value),
                  selected: _outcome == option.key,
                  trailing: _outcome == option.key
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, option.key),
                ),
            ],
          ),
        ),
      ),
    );

    // Chỉ đặt lại xác nhận lột khi nhân viên đổi kết quả.
    if (!mounted || selected == null || selected == _outcome) return;
    setState(() {
      _outcome = selected;
      _molt = false;
      _diedMoltObserved = false;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AbsorbPointer(absorbing: _saving, child: _buildDialog(context)),
  );

  Widget _buildDialog(BuildContext context) => AlertDialog(
    title: Text('Xử lý ${widget.line['crabCode']}'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: _selectOutcome,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kết quả',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          Text(_outcomeOptions[_outcome] ?? 'Chọn kết quả'),
                        ],
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down),
                  ],
                ),
              ),
              if (_continueRaising)
                CheckboxListTile(
                  title: const Text('Đã xác nhận cua lột'),
                  subtitle: const Text(
                    'Xác nhận sự kiện lột; không tự đổi condition hiện tại.',
                  ),
                  value: _molt,
                  onChanged: (v) => setState(() => _molt = v ?? false),
                ),
              if (_died)
                CheckboxListTile(
                  title: const Text('Có dấu hiệu cua đã lột trước khi chết'),
                  subtitle: const Text(
                    'Ghi nhận thời điểm kiểm tra này là thời điểm quan sát '
                    'dấu hiệu lột.',
                  ),
                  value: _diedMoltObserved,
                  onChanged: (v) =>
                      setState(() => _diedMoltObserved = v ?? false),
                ),
              if (_continueRaising) ...[
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: _currentCondition,
                  decoration: const InputDecoration(
                    labelText: 'Tình trạng hiện tại',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Không thay đổi condition'),
                    ),
                    for (final condition in _conditions)
                      DropdownMenuItem<String?>(
                        value: condition,
                        child: Text(condition),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _currentCondition = value),
                  validator: (_) => _conditionStageMismatch
                      ? 'Condition không khớp với giai đoạn lột.'
                      : null,
                ),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: _currentMoltingStage,
                  decoration: const InputDecoration(
                    labelText: 'Giai đoạn lột hiện tại',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Không thay đổi giai đoạn'),
                    ),
                    for (final stage in _moltingStages)
                      DropdownMenuItem<String?>(
                        value: stage,
                        child: Text(stage),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _currentMoltingStage = value),
                ),
              ],
              if (_harvest) ...[
                _buildBeforeMetrics(),
                // Các trường này là dữ liệu đầu vào để BE tạo Harvest Line.
                _numeric('Cân nặng (g)', _weight),
                _numeric('Chiều dài mai (mm)', _length, max: 1000),
                _numeric('Chiều rộng mai (mm)', _width, max: 1000),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _weight,
                  builder: (context, value, child) => InputDecorator(
                    decoration: const InputDecoration(),
                    child: Row(
                      children: [
                        const Expanded(child: Text('Cỡ')),
                        Text(
                          harvestSizeCode(
                                _number(value.text),
                                widget.sizeConfig.limits,
                              ) ??
                              '',
                        ),
                      ],
                    ),
                  ),
                ),
                if (_mustHarvest)
                  CheckboxListTile(
                    title: const Text('Cua đã lột'),
                    value: _molt,
                    onChanged: (v) => setState(() => _molt = v ?? false),
                  ),
                CheckboxListTile(
                  title: const Text('Vỏ mềm lúc thu hoạch'),
                  value: _soft,
                  onChanged: (v) => setState(() => _soft = v ?? false),
                ),
                TextButton.icon(
                  onPressed: _pickHarvestTime,
                  icon: const Icon(Icons.schedule),
                  label: Text('Thời điểm: ${harvestTimeLabel(_harvestTime(DateTime.now()))}'),
                ),
                TextFormField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                ),
              ],
              if (_continueRaising)
                TextFormField(
                  controller: _reason,
                  decoration: const InputDecoration(
                    labelText: 'Lý do nuôi tiếp (bắt buộc)',
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Nhập lý do' : null,
                ),
              if (_died) ...[
                const Text(
                  'Ứng dụng sẽ ghi nhận tử vong trước khi gửi kết quả Assignment.',
                ),
                TextButton.icon(
                  onPressed: _date,
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    'Thời điểm phát hiện: ${_at.toString().substring(0, 16)}',
                  ),
                ),
                TextFormField(
                  controller: _mortalityNotes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú tử vong',
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Nhập ghi chú tử vong'
                      : null,
                ),
              ],
              Text(
                _harvest
                    ? 'Ảnh thu hoạch (bắt buộc) · $_photoCount/3'
                    : 'Ảnh minh chứng (bắt buộc) · $_photoCount/3',
                key: _photoField,
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _saving || _picking || _photoCount >= 3
                        ? null
                        : () => _pick(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Chụp ảnh'),
                  ),
                  TextButton.icon(
                    onPressed: _saving || _picking || _photoCount >= 3
                        ? null
                        : () => _pick(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Chọn ảnh'),
                  ),
                ],
              ),
              if (_savedPhotos.isNotEmpty)
                _HarvestPhotoStrip(
                  references: _savedPhotos,
                  onRemove: _saving || _picking
                      ? null
                      : (url) => setState(() {
                          _savedPhotos.remove(url);
                          _photoError = null;
                        }),
                ),
              if (_photos.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final photo in _photos)
                      _EditablePhoto(
                        image: _HarvestPhotoImage(
                          bytes: _localPhotoBytes[photo]!,
                          label: 'Ảnh vừa chụp hoặc chọn',
                        ),
                        onRemove: _saving || _picking
                            ? null
                            : () => setState(() {
                                _photos.remove(photo);
                                _uploadedPhotos.remove(photo);
                                _localPhotoBytes.remove(photo);
                                _photoError = null;
                              }),
                      ),
                  ],
                ),
              if (_photoError != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _photoError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      if (_timeError != null)
        HarvestFeedback(title: 'Kiểm tra thời điểm', message: _timeError!),
      if (_saveError != null)
        HarvestFeedback(title: 'Chưa lưu được kết quả', message: _saveError!),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(foregroundColor: Colors.white),
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Đang lưu...' : 'Lưu kết quả'),
      ),
    ],
  );
}

DioMediaType _harvestPhotoMime(Uint8List bytes) {
  bool startsWith(List<int> signature, [int offset = 0]) =>
      bytes.length >= offset + signature.length &&
      Iterable<int>.generate(
        signature.length,
      ).every((index) => bytes[offset + index] == signature[index]);

  if (startsWith([0xff, 0xd8, 0xff])) return DioMediaType('image', 'jpeg');
  if (startsWith([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return DioMediaType('image', 'png');
  }
  if (startsWith([0x52, 0x49, 0x46, 0x46]) &&
      startsWith([0x57, 0x45, 0x42, 0x50], 8)) {
    return DioMediaType('image', 'webp');
  }
  throw StateError('Ảnh phải có định dạng JPEG, PNG hoặc WebP.');
}

List<String> _photoReferences(Object? value) => value is List
    ? value.whereType<String>().where((url) => url.trim().isNotEmpty).toList()
    : [];

class _HarvestPhotoStrip extends StatelessWidget {
  const _HarvestPhotoStrip({required this.references, this.onRemove});

  final List<String> references;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) {
    if (references.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final url in references.toSet())
            _EditablePhoto(
              key: ValueKey(url),
              image: _HarvestPhotoPreview(url: url),
              onRemove: onRemove == null ? null : () => onRemove!(url),
            ),
        ],
      ),
    );
  }
}

class _EditablePhoto extends StatelessWidget {
  const _EditablePhoto({super.key, required this.image, this.onRemove});

  final Widget image;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      image,
      if (onRemove != null)
        IconButton(
          tooltip: 'Bỏ ảnh này',
          onPressed: onRemove,
          icon: const Icon(Icons.close, size: 18),
        ),
    ],
  );
}

class _HarvestPhotoPreview extends StatefulWidget {
  const _HarvestPhotoPreview({super.key, required this.url});

  final String url;

  @override
  State<_HarvestPhotoPreview> createState() => _HarvestPhotoPreviewState();
}

class _HarvestPhotoPreviewState extends State<_HarvestPhotoPreview> {
  late Future<Uint8List> _bytes = _load();

  Future<Uint8List> _load() async {
    final path = Uri.tryParse(widget.url)?.path ?? '';
    final match = RegExp(
      r'^/api/media/([0-9a-fA-F-]{36})/content$',
    ).firstMatch(path);
    if (match == null)
      throw StateError('Đường dẫn ảnh thu hoạch không hợp lệ.');
    final result = await sl<ApiClient>().get<List<int>>(
      '/media/${match[1]}/content',
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = result.data;
    if (bytes == null || bytes.isEmpty)
      throw StateError('Ảnh thu hoạch trống.');
    return Uint8List.fromList(bytes);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return IconButton(
          tooltip: 'Tải lại ảnh thu hoạch',
          onPressed: () => setState(() => _bytes = _load()),
          icon: const Icon(Icons.broken_image_outlined),
        );
      }
      final bytes = snapshot.data;
      if (bytes == null) {
        return const SizedBox.square(
          dimension: 56,
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      return _HarvestPhotoImage(bytes: bytes, label: 'Ảnh thu hoạch');
    },
  );
}

class _HarvestPhotoImage extends StatelessWidget {
  const _HarvestPhotoImage({required this.bytes, required this.label});

  final Uint8List bytes;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ảnh thu hoạch'),
        content: Image.memory(bytes, fit: BoxFit.contain),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      ),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(
        bytes,
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        semanticLabel: label,
      ),
    ),
  );
}
