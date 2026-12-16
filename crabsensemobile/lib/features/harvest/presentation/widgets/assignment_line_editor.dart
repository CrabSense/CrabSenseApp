part of 'harvest_assignments_screen.dart';

class _LineResult {
  const _LineResult(this.body, this.photos);
  final Map<String, dynamic> body;
  final List<XFile> photos;
}

/// Hộp thoại nhập kết quả cho một cua trong Assignment.
///
/// Thu hoạch cần thông số thu hoạch; nuôi tiếp cần lý do; cua chết cần ghi nhận
/// tử vong trước khi gửi kết quả Assignment.
class _LineEditor extends StatefulWidget {
  const _LineEditor({required this.line, required this.sizeConfig});
  final Map<String, dynamic> line;
  final FarmHarvestSizeConfig sizeConfig;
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
  late String _outcome =
      (widget.line['outcome'] ?? widget.line['Outcome'] ?? 'Harvested')
          .toString();
  bool get _harvest => _outcome == 'Harvested';
  bool get _continueRaising => _outcome == 'ContinueRaising';
  bool get _died => _outcome == 'Died';
  late bool _molt =
      _continueRaising && widget.line['pendingMoltConfirmed'] == true;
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
  String? _photoError;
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
    decoration: InputDecoration(labelText: title),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: (v) {
      final n = _number(v);
      return n == null || !n.isFinite || n <= 0 || n > max
          ? 'Nhập số hợp lệ'
          : null;
    },
  );
  Future<void> _pick() async {
    try {
      final files = await ImagePicker().pickMultiImage(imageQuality: 80);
      if (mounted)
        setState(() => _photos.addAll(files.take(3 - _photos.length)));
    } catch (e) {
      if (mounted) setState(() => _photoError = 'Không chọn được ảnh: $e');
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
      setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    if ((_harvest || _died) && _at.isAfter(DateTime.now())) return;
    Navigator.pop(
      context,
      _LineResult({
        'assignmentLineId': widget.line['id'] ?? widget.line['Id'],
        'outcome': _outcome,
        if (_continueRaising) 'moltConfirmed': _molt,
        if (_harvest) 'moltConfirmed': true,
        if (_harvest) ...{
          'weightGram': _number(_weight.text),
          'sizeConfigVersion': widget.sizeConfig.version,
          'carapaceLengthMm': _number(_length.text),
          'carapaceWidthMm': _number(_width.text),
          'isSoftshell': true,
          'harvestedAt': _at.toUtc().toIso8601String(),
          'notes': _notes.text,
          'photoUrls': widget.line['pendingPhotoUrls'] ?? [],
        },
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
      }, _harvest ? List.of(_photos) : []),
    );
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
              for (final option in _outcomeOptions.entries)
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
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Xử lý ${widget.line['crabCode']}'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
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
                        Text(harvestSizeCode(_number(value.text), widget.sizeConfig.limits) ?? ''),
                      ],
                    ),
                  ),
                ),
                CheckboxListTile(
                  title: const Text('Cua đã lột'),
                  value: _soft,
                  onChanged: (v) => setState(() => _soft = v ?? false),
                ),
                TextButton.icon(
                  onPressed: _date,
                  icon: const Icon(Icons.schedule),
                  label: Text('Thời điểm: ${_at.toString().substring(0, 16)}'),
                ),
                TextFormField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                ),
                TextButton.icon(
                  onPressed: _photos.length >= 3 ? null : _pick,
                  icon: const Icon(Icons.photo_library),
                  label: Text('Thêm ảnh (${_photos.length}/3)'),
                ),
                for (final p in _photos.toList())
                  ListTile(
                    title: Text(p.name),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _photos.remove(p)),
                    ),
                  ),
                if (_photoError != null) Text(_photoError!),
              ] else if (_continueRaising)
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
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(onPressed: _save, child: const Text('Lưu kết quả')),
    ],
  );
}
