import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_registration_models.dart';

class CrabLotRegistrationDialog extends StatefulWidget {
  const CrabLotRegistrationDialog({
    super.key,
    required this.details,
    required this.loadBoxes,
    required this.lockBoxes,
    required this.releaseBoxes,
    required this.areaName,
    required this.submit,
    required this.currentDetails,
    this.detailsUpdates,
    required this.submitError,
    required this.isUncertain,
    this.uploadPhotos,
    this.initialBoxId,
  });
  final CrabLotStockingDetails details;
  final Future<List<RegistrationBoxCandidate>> Function() loadBoxes;
  final Future<StockingBoxHold> Function(List<String>, String?) lockBoxes;
  final Future<void> Function(String) releaseBoxes;
  final String areaName;
  final Future<RegistrationResult?> Function(RegistrationRequest) submit;
  final CrabLotStockingDetails? Function() currentDetails;
  final Listenable? detailsUpdates;
  final String Function() submitError;
  final bool Function() isUncertain;
  final Future<List<String>> Function(List<XFile>)? uploadPhotos;
  final String? initialBoxId;
  @override
  State<CrabLotRegistrationDialog> createState() =>
      _CrabLotRegistrationDialogState();
}

class _Entry extends ChangeNotifier {
  final photos = <XFile>[];
  List<String>? uploaded;
  final weight = TextEditingController();
  final width = TextEditingController();
  final length = TextEditingController();
  final notes = TextEditingController();
  final crabType = TextEditingController();
  final condition = TextEditingController();
  String? box;
  String? rowId;
  String? pendingBoxCode;
  String? boxError;

  void refresh() => notifyListeners();

  @override
  void dispose() {
    weight.dispose();
    width.dispose();
    length.dispose();
    notes.dispose();
    crabType.dispose();
    condition.dispose();
    super.dispose();
  }
}

class _RegistrationPhotoPreview extends StatefulWidget {
  const _RegistrationPhotoPreview({
    super.key,
    required this.photo,
    this.expanded = false,
  });
  final XFile photo;
  final bool expanded;

  @override
  State<_RegistrationPhotoPreview> createState() =>
      _RegistrationPhotoPreviewState();
}

class _RegistrationPhotoPreviewState extends State<_RegistrationPhotoPreview> {
  late final Future<Uint8List> bytes = widget.photo.readAsBytes();

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Icon(Icons.broken_image_outlined);
      if (!snapshot.hasData)
        return const ColoredBox(
          color: CrabSenseColors.primaryLight,
          child: Center(child: Icon(Icons.image_outlined)),
        );
      return Image.memory(
        snapshot.data!,
        fit: widget.expanded ? BoxFit.contain : BoxFit.cover,
        cacheWidth: widget.expanded ? null : 152,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
      );
    },
  );
}

class _CrabLotRegistrationDialogState extends State<CrabLotRegistrationDialog> {
  final entries = <_Entry>[_Entry()];
  List<RegistrationBoxCandidate> boxes = const [];
  List<RegistrationBoxCandidate>? _boxCandidates;
  Future<List<RegistrationBoxCandidate>>? _boxRead;
  bool _loadingBoxes = false;
  StockingBoxHold? _boxSession;
  Timer? _renewal;
  Future<void>? _renewingSession;
  bool _updatingSession = false;
  bool loading = false;
  bool uploading = false;
  String? error;
  bool _showIntakeErrors = false;
  RegistrationRequest? preview;
  late CrabLotStockingDetails snapshot = widget.details;
  bool submissionLocked = false;
  bool get _selectingBox =>
      entries.any((entry) => entry.pendingBoxCode != null);
  bool get exceedsRemaining => entries.length > limit;
  int get limit =>
      snapshot.remainingQuantity < 80 ? snapshot.remainingQuantity : 80;

  @override
  void initState() {
    super.initState();
    widget.detailsUpdates?.addListener(_syncDetails);
    _renewal = Timer.periodic(const Duration(seconds: 20), (_) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == AppLifecycleState.paused ||
          lifecycle == AppLifecycleState.hidden ||
          lifecycle == AppLifecycleState.detached ||
          _boxSession == null ||
          _updatingSession ||
          _selectingBox ||
          loading ||
          submissionLocked)
        return;
      _renewingSession = _renewBoxSession().whenComplete(() {
        _renewingSession = null;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadManualBoxes(initialBoxId: widget.initialBoxId);
    });
  }

  @override
  void dispose() {
    widget.detailsUpdates?.removeListener(_syncDetails);
    _renewal?.cancel();
    final session = _boxSession;
    if (session != null && !_updatingSession)
      unawaited(_releaseBoxes(session.id));
    for (final e in entries) {
      e.dispose();
    }
    super.dispose();
  }

  void _syncDetails() {
    if (!mounted) return;
    final latest = widget.currentDetails();
    if (latest == null ||
        identical(latest, snapshot) ||
        latest.assignment.id != snapshot.assignment.id) {
      return;
    }
    setState(() {
      snapshot = latest;
      submissionLocked =
          !latest.assignment.isInProgress ||
          latest.closedAt != null ||
          latest.lotStatus != 'Allocating' ||
          latest.remainingQuantity == 0;
      if (submissionLocked) {
        for (final entry in entries) {
          entry.boxError = null;
        }
      }
      if (exceedsRemaining && !uploading) preview = null;
    });
  }

  Future<void> _releaseBoxes(String sessionId) async {
    try {
      await widget.releaseBoxes(sessionId);
    } catch (_) {
      // The abandoned-session lease also covers a failed release request.
    }
  }

  Future<bool> _replaceBoxSession(List<String> ids) async {
    if (_updatingSession) return false;
    _updatingSession = true;
    final previous = _boxSession;
    StockingBoxHold? next;
    try {
      if (ids.isEmpty) {
        if (previous != null) await widget.releaseBoxes(previous.id);
      } else {
        next = await widget.lockBoxes(ids, previous?.id);
      }
      if (!mounted) {
        if (next != null) await _releaseBoxes(next.id);
        return false;
      }
      _boxSession = next;
      return true;
    } catch (_) {
      if (!mounted && previous != null) await _releaseBoxes(previous.id);
      return false;
    } finally {
      _updatingSession = false;
    }
  }

  Future<void> _renewBoxSession() async {
    final previous = _boxSession;
    if (previous == null) return;
    final renewed = await _replaceBoxSession(
      previous.boxes.map((box) => box.id).toList(),
    );
    if (!mounted ||
        renewed ||
        submissionLocked ||
        uploading ||
        previous.expiresAt.isAfter(DateTime.now()))
      return;
    setState(() {
      _boxSession = null;
      for (final entry in entries) {
        entry.box = null;
      }
      preview = null;
      error = 'Đã mất kết nối giữ hộp. Vui lòng chọn lại hộp.';
    });
  }

  Future<void> _changeBox(
    _Entry entry,
    RegistrationBoxCandidate selected,
  ) async {
    if (loading || _selectingBox || submissionLocked) return;
    final renewal = _renewingSession;
    entry.pendingBoxCode = selected.code;
    entry.boxError = null;
    entry.refresh();
    if (renewal != null) await renewal;
    if (!mounted) return;
    final locked =
        !loading &&
        !submissionLocked &&
        await _replaceBoxSession([
          for (final other in entries)
            if (identical(other, entry))
              selected.id
            else if (other.box != null)
              other.box!,
        ]);
    if (!mounted) return;
    entry.pendingBoxCode = null;
    if (submissionLocked) {
      entry.refresh();
      return;
    }
    if (!locked) {
      entry.boxError =
          'Không thể chọn hộp này. Hãy chọn hộp khác hoặc thử lại.';
    } else {
      entry.box = selected.id;
      entry.rowId = selected.farmingRowId;
      boxes = [...boxes.where((box) => box.id != selected.id), selected];
    }
    entry.refresh();
  }

  Future<void> _removeEntry(_Entry entry) async {
    if (loading || _updatingSession || _selectingBox) return;
    setState(() => loading = true);
    final updated =
        entry.box == null ||
        await _replaceBoxSession([
          for (final other in entries)
            if (!identical(other, entry) && other.box != null) other.box!,
        ]);
    if (!mounted) return;
    setState(() {
      loading = false;
      if (!updated) {
        error = 'Không thể nhả hộp. Vui lòng thử lại.';
        return;
      }
      entries.remove(entry);
      entry.dispose();
      preview = null;
    });
  }

  Future<List<RegistrationBoxCandidate>> _readBoxes() async {
    final pending = _boxRead;
    if (pending != null) return pending;
    final read = Future.sync(widget.loadBoxes);
    _boxRead = read;
    try {
      final result = await read;
      if (mounted) {
        _boxCandidates = result;
        boxes = {
          for (final box in result) box.id: box,
          for (final box in _boxSession?.boxes ?? <RegistrationBoxCandidate>[])
            box.id: box,
        }.values.toList();
      }
      return result;
    } finally {
      _boxRead = null;
    }
  }

  Future<void> _loadManualBoxes({String? initialBoxId}) async {
    if (_loadingBoxes || uploading) return;
    setState(() {
      error = null;
      _loadingBoxes = true;
    });
    RegistrationBoxCandidate? initial;
    try {
      final result = await _readBoxes();
      if (!mounted) return;
      setState(() {
        if (initialBoxId != null) {
          for (final box in result) {
            if (!box.isProcessing && registrationSame(box.id, initialBoxId)) {
              initial = box;
              break;
            }
          }
          if (initial == null) {
            error = 'Hộp đã quét hiện không còn trống hoặc không đủ điều kiện.';
          }
        }
      });
    } catch (_) {
      if (mounted)
        setState(() => error = 'Không tải được danh sách hộp ứng viên.');
    } finally {
      if (mounted) setState(() => _loadingBoxes = false);
    }
    if (mounted && initial != null) await _changeBox(entries.first, initial!);
  }

  void review() {
    if (submissionLocked || _selectingBox) return;
    setState(() => _showIntakeErrors = true);
    if (entries.length > limit) {
      setState(
        () => error =
            'Khu chỉ còn $limit con có thể đăng ký. Hãy giảm số cua trong form.',
      );
      return;
    }
    if (entries.any((entry) => entry.condition.text.isEmpty)) {
      setState(() => error = 'Chọn tình trạng lúc thả cho từng con cua.');
      return;
    }
    if (entries.any(
      (entry) =>
          entry.condition.text == 'Bị thương' &&
          entry.notes.text.trim().isEmpty,
    )) {
      setState(() => error = 'Ghi rõ thương tích của cua trong ô Ghi chú.');
      return;
    }
    if (entries.any((e) => e.photos.isEmpty || e.photos.length > 5)) {
      setState(() => error = 'Mỗi cua cần từ 1 đến 5 ảnh.');
      return;
    }
    if (entries.any(
      (e) =>
          !_validMeasure(e.weight.text, 'Trọng lượng') ||
          !_validMeasure(e.width.text, 'Chiều rộng') ||
          !_validMeasure(e.length.text, 'Chiều dài'),
    )) {
      setState(() => error = 'Nhập số đo dương, tối đa 2 số thập phân.');
      return;
    }
    if (entries.any((entry) => entry.box == null)) {
      setState(() => error = 'Chọn một hộp trống cho mỗi con cua trong form.');
      return;
    }
    try {
      final d = snapshot;
      final r = RegistrationRequest(
        expectedLotVersion: d.lotConcurrencyVersion,
        expectedAssignmentVersion: d.assignment.concurrencyVersion,
        mode: RegistrationAllocationMode.manual,
        items: entries
            .map(
              (e) => RegistrationItem(
                boxId: e.box,
                weightGram: double.parse(_normalizeMeasure(e.weight.text)),
                imageUrls: e.photos.map((p) => p.path).toList(),
                carapaceWidthMm: double.parse(_normalizeMeasure(e.width.text)),
                carapaceLengthMm: double.parse(
                  _normalizeMeasure(e.length.text),
                ),
                crabType: e.crabType.text.trim().isEmpty
                    ? null
                    : e.crabType.text.trim(),
                initialCondition: e.condition.text.trim().isEmpty
                    ? null
                    : e.condition.text.trim(),
                notes: e.notes.text.trim().isEmpty ? null : e.notes.text.trim(),
              ),
            )
            .toList(),
      );
      r.validate(d);
      setState(() {
        preview = r;
        error = null;
      });
    } catch (_) {
      setState(
        () => error =
            'Kiểm tra số đo dương, tối đa 2 chữ số thập phân, số lượng và hộp không trùng.',
      );
    }
  }

  Widget field(
    TextEditingController c,
    String label, {
    bool numeric = true,
    int textLimit = 1000,
    String? errorText,
    VoidCallback? refresh,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      onChanged: refresh == null ? null : (_) => refresh(),
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : TextInputType.text,
      decoration: InputDecoration(
        label: label.endsWith('*')
            ? Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: label.substring(0, label.length - 1)),
                    const TextSpan(
                      text: '*',
                      style: TextStyle(color: Colors.red),
                    ),
                  ],
                ),
              )
            : Text(label),
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        errorText:
            errorText ??
            (numeric && c.text.trim().isNotEmpty
                ? _measureError(c.text, label)
                : null),
        errorMaxLines: 2,
      ),
      maxLength: numeric ? null : textLimit,
    ),
  );

  bool _validMeasure(String text, String label) =>
      _measureError(text, label) == null;

  String _normalizeMeasure(String text) => text.trim().replaceAll(',', '.');

  String? _measureError(String text, String label) {
    final isWeight = label.startsWith('Trọng lượng');
    final fieldName = isWeight
        ? 'Trọng lượng'
        : (label.startsWith('Chiều rộng') ? 'Chiều rộng mai' : 'Chiều dài mai');
    final value = _normalizeMeasure(text);
    final number = double.tryParse(value);
    if (number == null ||
        !number.isFinite ||
        !RegExp(r'^-?\d+(\.\d+)?$').hasMatch(value)) {
      return '$fieldName không hợp lệ.';
    }
    if (number <= 0) return '$fieldName phải lớn hơn 0.';
    final max = isWeight ? RegistrationItem.maxWeightGram : 500;
    if (number > max) {
      return '$fieldName không được vượt ${isWeight ? "1.000 g/con" : "500 mm"}.';
    }
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value)) {
      return '$fieldName chỉ hỗ trợ tối đa 2 chữ số thập phân.';
    }
    return null;
  }

  Widget _sectionLabel(IconData icon, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Icon(icon, size: 18, color: CrabSenseColors.primary),
        const SizedBox(width: 7),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (label.contains('*')) ...[
                  TextSpan(text: label.split('*').first),
                  const TextSpan(
                    text: '*',
                    style: TextStyle(color: Colors.red),
                  ),
                  TextSpan(text: label.split('*').last),
                ] else
                  TextSpan(text: label),
              ],
            ),
            style: const TextStyle(
              color: CrabSenseColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _photoTile(_Entry entry, int index) {
    final photo = entry.photos[index];
    return SizedBox(
      width: 76,
      height: 76,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: _RegistrationPhotoPreview(
              key: ObjectKey(photo),
              photo: photo,
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: IconButton.filled(
              tooltip: 'Xóa ảnh ${index + 1}',
              constraints: const BoxConstraints.tightFor(width: 24, height: 24),
              padding: EdgeInsets.zero,
              onPressed: () {
                entry.photos.removeAt(index);
                entry.uploaded = null;
                entry.refresh();
              },
              icon: const Icon(Icons.close, size: 15),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseBox(_Entry entry, String rowId) async {
    if (loading || _selectingBox || submissionLocked) return;
    final taken = {
      for (final other in entries)
        if (other != entry && other.box != null) other.box!.toLowerCase(),
    };
    List<RegistrationBoxCandidate> available(
      List<RegistrationBoxCandidate> boxes,
    ) => boxes
        .where(
          (box) =>
              box.farmingRowId == rowId &&
              !taken.contains(box.id.toLowerCase()),
        )
        .toList();
    final selected = await showDialog<RegistrationBoxCandidate>(
      context: context,
      builder: (_) => _ManualBoxPicker(
        initialBoxes: _boxCandidates == null
            ? null
            : available(_boxCandidates!),
        loadBoxes: () async => available(await _readBoxes()),
      ),
    );
    if (!mounted || selected == null || !entries.contains(entry)) return;
    await _changeBox(entry, selected);
  }

  Future<void> _chooseRow(_Entry entry, String rowId) async {
    if (loading || _selectingBox || submissionLocked) return;
    if (entry.box != null) {
      setState(() => loading = true);
      final renewal = _renewingSession;
      if (renewal != null) await renewal;
      if (!mounted) return;
      final released =
          !submissionLocked &&
          await _replaceBoxSession([
            for (final other in entries)
              if (other != entry && other.box != null) other.box!,
          ]);
      if (!mounted) return;
      setState(() => loading = false);
      if (!released) {
        entry.boxError = 'Không thể nhả hộp. Vui lòng thử lại.';
        entry.refresh();
        return;
      }
      entry.box = null;
    }
    entry.rowId = rowId;
    entry.boxError = null;
    entry.refresh();
  }

  Widget _entryCard(int index) {
    final entry = entries[index];
    return ListenableBuilder(
      key: ObjectKey(entry),
      listenable: entry,
      builder: (context, _) => _buildEntryCard(index, entry),
    );
  }

  Widget _buildEntryCard(int index, _Entry entry) {
    final rows = <String, String>{
      for (final box in boxes) box.farmingRowId: box.rowName?.trim() ?? '',
    };
    final rowIds = rows.keys.toList()
      ..sort((a, b) {
        final order = rows[a]!.compareTo(rows[b]!);
        return order == 0 ? a.compareTo(b) : order;
      });
    final rowId = rows.containsKey(entry.rowId)
        ? entry.rowId
        : rowIds.length == 1
        ? rowIds.single
        : null;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: CrabSenseColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: CrabSenseColors.primaryLight,
                  foregroundColor: CrabSenseColors.primary,
                  child: Text('${index + 1}'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Thông tin cua ${index + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (entries.length > 1)
                  IconButton(
                    tooltip: 'Xóa cua này',
                    onPressed: loading ? null : () => _removeEntry(entry),
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
            const Divider(height: 24),
            OutlinedButton.icon(
              key: const ValueKey('registration-row'),
              icon: const Icon(Icons.view_column_outlined),
              label: Text(
                _loadingBoxes
                    ? 'Đang tải dãy…'
                    : rowId == null
                    ? 'Chọn dãy'
                    : rows[rowId]!.isEmpty
                    ? 'Dãy ${rowIds.indexOf(rowId) + 1}'
                    : rows[rowId]!,
              ),
              onPressed:
                  loading || submissionLocked || _selectingBox || rowIds.isEmpty
                  ? null
                  : () async {
                      final id = await showDialog<String>(
                        context: context,
                        builder: (context) => AlertDialog(
                          insetPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 24,
                          ),
                          titlePadding: const EdgeInsets.fromLTRB(
                            20,
                            18,
                            20,
                            12,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          actionsPadding: const EdgeInsets.fromLTRB(
                            16,
                            8,
                            16,
                            12,
                          ),
                          title: const Row(
                            children: [
                              Icon(
                                Icons.view_column_outlined,
                                color: CrabSenseColors.primary,
                              ),
                              SizedBox(width: 10),
                              Expanded(child: Text('Chọn dãy')),
                            ],
                          ),
                          content: SizedBox(
                            width: 360,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight:
                                    (MediaQuery.sizeOf(context).height * 0.42)
                                        .clamp(0.0, 300.0)
                                        .toDouble(),
                              ),
                              child: Material(
                                type: MaterialType.transparency,
                                clipBehavior: Clip.hardEdge,
                                child: ScrollConfiguration(
                                  behavior: ScrollConfiguration.of(
                                    context,
                                  ).copyWith(scrollbars: false),
                                  child: ListView.separated(
                                    primary: false,
                                    padding: EdgeInsets.zero,
                                    shrinkWrap: true,
                                    itemCount: rowIds.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 6),
                                    itemBuilder: (context, index) {
                                      final id = rowIds[index];
                                      final name = rows[id]!;
                                      return _RegistrationPickerTile(
                                        label: name.isEmpty
                                            ? 'Dãy ${index + 1}'
                                            : name,
                                        selected: id == rowId,
                                        onTap: () => Navigator.pop(context, id),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Quay lại'),
                            ),
                          ],
                        ),
                      );
                      if (!mounted ||
                          id == null ||
                          id == rowId ||
                          !entries.contains(entry))
                        return;
                      await _chooseRow(entry, id);
                    },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed:
                  loading ||
                      submissionLocked ||
                      entry.pendingBoxCode != null ||
                      rowId == null
                  ? null
                  : () => _chooseBox(entry, rowId),
              icon: submissionLocked || entry.pendingBoxCode == null
                  ? const Icon(Icons.inbox_outlined)
                  : const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
              label: Text(
                (submissionLocked ? null : entry.pendingBoxCode) ??
                    (entry.box == null
                        ? 'Chọn hộp trống'
                        : _boxLabel(entry.box)),
              ),
            ),
            const SizedBox(height: 8),
            if (entry.boxError case final message?)
              Text(
                message,
                style: const TextStyle(color: CrabSenseColors.danger),
              ),
            _sectionLabel(Icons.straighten_rounded, 'Số đo'),
            field(entry.weight, 'Trọng lượng (g) *', refresh: entry.refresh),
            field(entry.width, 'Chiều rộng mai (mm) *', refresh: entry.refresh),
            field(entry.length, 'Chiều dài mai (mm) *', refresh: entry.refresh),
            const SizedBox(height: 4),
            _sectionLabel(Icons.description_outlined, 'Tình trạng lúc thả'),
            field(entry.crabType, 'Loại cua', numeric: false, textLimit: 100),
            DropdownButtonFormField<String>(
              initialValue: entry.condition.text.isEmpty
                  ? null
                  : entry.condition.text,
              isExpanded: true,
              dropdownColor: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(14),
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: CrabSenseColors.primary,
              ),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: CrabSenseColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                prefixIcon: const Icon(
                  Icons.monitor_heart_outlined,
                  color: CrabSenseColors.primary,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 16,
                ),
                label: const Text.rich(
                  TextSpan(
                    text: 'Chọn tình trạng ',
                    children: [
                      TextSpan(
                        text: '*',
                        style: TextStyle(color: Colors.red),
                      ),
                    ],
                  ),
                ),
                errorText: _showIntakeErrors && entry.condition.text.isEmpty
                    ? 'Chọn tình trạng lúc thả.'
                    : null,
              ),
              items: [
                for (final (condition, color) in const [
                  ('Khỏe', CrabSenseColors.success),
                  ('Yếu', CrabSenseColors.warning),
                  ('Bị thương', CrabSenseColors.danger),
                ])
                  DropdownMenuItem(
                    value: condition,
                    child: Row(
                      children: [
                        Icon(Icons.circle, size: 9, color: color),
                        const SizedBox(width: 8),
                        Flexible(child: Text(condition)),
                      ],
                    ),
                  ),
              ],
              onChanged: (value) {
                entry.condition.text = value ?? '';
                entry.refresh();
              },
            ),
            const SizedBox(height: 10),
            field(
              entry.notes,
              entry.condition.text == 'Bị thương'
                  ? 'Ghi chú thương tích *'
                  : 'Ghi chú',
              numeric: false,
              refresh: entry.refresh,
              errorText:
                  _showIntakeErrors &&
                      entry.condition.text == 'Bị thương' &&
                      entry.notes.text.trim().isEmpty
                  ? 'Ghi rõ thương tích của cua.'
                  : null,
            ),
            const Divider(height: 18),
            _sectionLabel(
              Icons.photo_library_outlined,
              'Ảnh cua * · ${entry.photos.length}/5',
            ),
            if (entry.photos.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < entry.photos.length; i++)
                    _photoTile(entry, i),
                ],
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              onPressed: entry.photos.length >= 5 || uploading
                  ? null
                  : () async {
                      try {
                        final remaining = 5 - entry.photos.length;
                        final picker = ImagePicker();
                        final files = remaining == 1
                            ? [
                                if (await picker.pickImage(
                                      source: ImageSource.gallery,
                                    )
                                    case final file?)
                                  file,
                              ]
                            : await picker.pickMultiImage(limit: remaining);
                        final accepted = <XFile>[];
                        var oversized = false;
                        var unsupported = false;
                        for (final file in files) {
                          if (!RegExp(
                            r'\.(jpe?g|png|webp)$',
                            caseSensitive: false,
                          ).hasMatch(file.name)) {
                            unsupported = true;
                          } else if (await file.length() > 10 * 1024 * 1024) {
                            oversized = true;
                          } else {
                            accepted.add(file);
                          }
                        }
                        if (!mounted || !entries.contains(entry)) return;
                        entry.photos.addAll(
                          accepted.take(5 - entry.photos.length),
                        );
                        entry.uploaded = null;
                        entry.refresh();
                        if (unsupported || oversized) {
                          setState(
                            () => error = unsupported
                                ? 'Chỉ hỗ trợ JPG, PNG hoặc WebP.'
                                : 'Mỗi ảnh tối đa 10 MB.',
                          );
                        }
                      } catch (_) {
                        if (mounted)
                          setState(() => error = 'Không chọn được ảnh cua.');
                      }
                    },
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Chọn ảnh cua'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> confirm() async {
    if (uploading ||
        _updatingSession ||
        preview == null ||
        submissionLocked ||
        exceedsRemaining)
      return;
    setState(() {
      uploading = true;
      error = null;
    });
    try {
      final items = <RegistrationItem>[];
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        entry.uploaded ??= await widget.uploadPhotos!(entry.photos);
        final item = preview!.items[i];
        items.add(
          RegistrationItem(
            boxId: item.boxId,
            weightGram: item.weightGram,
            carapaceWidthMm: item.carapaceWidthMm,
            carapaceLengthMm: item.carapaceLengthMm,
            gender: item.gender,
            crabType: item.crabType,
            initialCondition: item.initialCondition,
            notes: item.notes,
            imageUrls: entry.uploaded!,
          ),
        );
      }
      if (!mounted) return;
      final session = _boxSession;
      if (session == null || !session.expiresAt.isAfter(DateTime.now())) {
        setState(() {
          preview = null;
          error = 'Không còn khóa hộp. Vui lòng chọn lại hộp.';
        });
        return;
      }
      final request = RegistrationRequest(
        stockingHoldId: session.id,
        expectedLotVersion: preview!.expectedLotVersion,
        expectedAssignmentVersion: preview!.expectedAssignmentVersion,
        mode: RegistrationAllocationMode.manual,
        items: items,
      );
      final result = await widget.submit(request);
      if (!mounted) return;
      if (result != null || widget.isUncertain()) {
        Navigator.of(context).pop(result);
        return;
      }

      final message = widget.submitError();
      final latest = widget.currentDetails();
      setState(() {
        if (latest != null) snapshot = latest;
        submissionLocked =
            latest == null ||
            snapshot.remainingQuantity == 0 ||
            !snapshot.assignment.isInProgress;
        preview = null;
        error = latest != null && latest.remainingQuantity < entries.length
            ? 'Khu chỉ còn ${latest.remainingQuantity} con có thể đăng ký. Hãy giảm số cua trong form.'
            : message;
      });
    } on RegistrationPhotoUploadException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted)
        setState(() => error = 'Không tải được ảnh cua. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  String _boxLabel(String? id) {
    if (id == null) return 'Chưa chọn hộp';
    for (final box in boxes) {
      if (registrationSame(box.id, id)) return box.code;
    }
    return 'Hộp đã chọn';
  }

  void _showRegistrationPhoto(XFile photo, int number) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: 16),
                Expanded(child: Text('Ảnh $number')),
                IconButton(
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            SizedBox(
              height: MediaQuery.sizeOf(dialogContext).height * 0.55,
              width: double.infinity,
              child: InteractiveViewer(
                child: _RegistrationPhotoPreview(photo: photo, expanded: true),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _previewCrabCard(int index, RegistrationItem item) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: CrabSenseColors.surfaceAlt,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: CrabSenseColors.border),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: CrabSenseColors.primaryLight,
          foregroundColor: CrabSenseColors.primary,
          child: Text('${index + 1}'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cua ${index + 1}',
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text('${item.weightGram} g'),
              Text(
                'Kích thước mai: ${item.carapaceWidthMm} × ${item.carapaceLengthMm} mm',
              ),
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: CrabSenseColors.primaryLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _boxLabel(item.boxId),
                  style: const TextStyle(
                    color: CrabSenseColors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (item.crabType?.isNotEmpty == true)
                Text('Loại cua: ${item.crabType}'),
              if (item.initialCondition?.isNotEmpty == true)
                Text('Tình trạng: ${item.initialCondition}'),
              if (item.notes?.isNotEmpty == true)
                Text('Ghi chú: ${item.notes}'),
              if (entries[index].photos.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Ảnh cua (${entries[index].photos.length})',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < entries[index].photos.length; i++)
                      Semantics(
                        button: true,
                        label: 'Xem ảnh ${i + 1} của cua ${index + 1}',
                        child: InkWell(
                          onTap: () => _showRegistrationPhoto(
                            entries[index].photos[i],
                            i + 1,
                          ),
                          borderRadius: BorderRadius.circular(10),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox.square(
                              dimension: 64,
                              child: _RegistrationPhotoPreview(
                                key: ObjectKey(entries[index].photos[i]),
                                photo: entries[index].photos[i],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(
              preview == null
                  ? Icons.add_circle_outline
                  : Icons.fact_check_outlined,
              color: CrabSenseColors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(preview == null ? 'Đăng ký cua' : 'Xác nhận đăng ký'),
            ),
          ],
        ),
      ],
    ),
    content: SizedBox(
      width: 460,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          physics: const BouncingScrollPhysics(),
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: CrabSenseColors.primaryLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Lô ${widget.details.lotCode}',
                    style: const TextStyle(
                      color: CrabSenseColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text('Khu vực: ${widget.areaName}'),
                  Text(
                    'Còn ${snapshot.remainingQuantity} cua · Tối đa $limit cua mỗi lần',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (submissionLocked || exceedsRemaining)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  !snapshot.assignment.isInProgress
                      ? 'Nhiệm vụ đã kết thúc. Bạn có thể đóng form.'
                      : snapshot.remainingQuantity == 0
                      ? 'Khu đã đủ chỉ tiêu. Bạn có thể đóng form.'
                      : submissionLocked
                      ? 'Hiện chưa thể đăng ký thêm cua cho khu này.'
                      : 'Khu chỉ còn $limit con có thể đăng ký. Hãy giảm số cua trong form.',
                  style: const TextStyle(color: CrabSenseColors.danger),
                ),
              ),
            if (error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: CrabSenseColors.dangerLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: CrabSenseColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error!,
                        style: const TextStyle(color: CrabSenseColors.danger),
                      ),
                    ),
                  ],
                ),
              ),
            if (preview == null) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _loadingBoxes && _boxCandidates == null
                          ? 'Đang tải hộp trống…'
                          : error == 'Không tải được danh sách hộp ứng viên.'
                          ? 'Không tải được số hộp trống'
                          : 'Hộp trống: ${boxes.length}',
                      style: const TextStyle(
                        color: CrabSenseColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _loadingBoxes ? null : _loadManualBoxes,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Tải lại'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Thông tin cua',
                      style: TextStyle(
                        color: CrabSenseColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text('${entries.length}/$limit'),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < entries.length; i++) _entryCard(i),
              OutlinedButton.icon(
                onPressed: loading || entries.length >= limit
                    ? null
                    : () {
                        setState(() {
                          entries.add(_Entry());
                          preview = null;
                        });
                      },
                icon: const Icon(Icons.add),
                label: const Text('Thêm cua vào đợt đăng ký'),
              ),
            ] else ...[
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.checklist_rounded,
                            color: CrabSenseColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${preview!.items.length} cua trong đợt đăng ký',
                              style: const TextStyle(
                                color: CrabSenseColors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (
                        var index = 0;
                        index < preview!.items.length;
                        index++
                      )
                        _previewCrabCard(index, preview!.items[index]),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Kiểm tra lại thông tin trước khi xác nhận đăng ký.',
                  style: TextStyle(color: CrabSenseColors.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    actionsAlignment: MainAxisAlignment.end,
    actionsOverflowButtonSpacing: 6,
    buttonPadding: const EdgeInsets.symmetric(horizontal: 8),
    actions: [
      if (preview != null)
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: uploading
                    ? null
                    : () => setState(() => preview = null),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                child: const Text('Sửa'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed:
                    loading || uploading || submissionLocked || exceedsRemaining
                    ? null
                    : confirm,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Xác nhận'),
              ),
            ),
          ],
        ),
      TextButton(
        onPressed: loading || uploading
            ? null
            : () async {
                setState(() => loading = true);
                final session = _boxSession;
                if (session != null && !_updatingSession) {
                  _boxSession = null;
                  await _releaseBoxes(session.id);
                }
                if (context.mounted)
                  Navigator.of(context).pop<RegistrationResult>();
              },
        child: const Text('Hủy'),
      ),
      if (preview == null)
        FilledButton.icon(
          onPressed:
              loading || uploading || submissionLocked || exceedsRemaining
              ? null
              : review,
          icon: const Icon(Icons.preview_outlined),
          label: const Text('Xem lại'),
        ),
    ],
  );
}

class _ManualBoxPicker extends StatefulWidget {
  const _ManualBoxPicker({required this.loadBoxes, this.initialBoxes});

  final List<RegistrationBoxCandidate>? initialBoxes;

  final Future<List<RegistrationBoxCandidate>> Function() loadBoxes;

  @override
  State<_ManualBoxPicker> createState() => _ManualBoxPickerState();
}

class _ManualBoxPickerState extends State<_ManualBoxPicker> {
  Timer? _refreshTimer;
  late List<RegistrationBoxCandidate>? _boxes = widget.initialBoxes;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_refresh()),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final boxes = await widget.loadBoxes();
      if (!mounted) return;
      setState(() {
        _boxes = boxes;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = _boxes == null;
      });
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final boxes = _boxes;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      title: const Row(
        children: [
          Icon(Icons.inbox_outlined, color: CrabSenseColors.primary),
          SizedBox(width: 10),
          Expanded(child: Text('Chọn hộp trống')),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (boxes == null)
              Text(
                _failed ? 'Không tải được hộp trống.' : 'Đang tải hộp trống…',
              )
            else if (boxes.isEmpty)
              const Text('Hiện không còn hộp trống.')
            else
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: (MediaQuery.sizeOf(context).height * 0.42)
                        .clamp(0.0, 300.0)
                        .toDouble(),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    clipBehavior: Clip.hardEdge,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: ListView.separated(
                        primary: false,
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: boxes.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final box = boxes[index];
                          return _RegistrationPickerTile(
                            label: box.code,
                            processing: box.isProcessing,
                            onTap: box.isProcessing
                                ? null
                                : () => Navigator.pop(context, box),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Quay lại'),
        ),
      ],
    );
  }
}

class _RegistrationPickerTile extends StatelessWidget {
  const _RegistrationPickerTile({
    required this.label,
    required this.onTap,
    this.processing = false,
    this.selected = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool processing;
  final bool selected;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 48,
    enabled: !processing,
    selected: selected,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: const BorderSide(color: CrabSenseColors.border),
    ),
    tileColor: processing
        ? CrabSenseColors.background
        : CrabSenseColors.surfaceAlt,
    selectedTileColor: CrabSenseColors.primaryLight,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: processing ? const Text('Đang xử lý') : null,
    trailing: Icon(
      processing
          ? Icons.lock_outline
          : selected
          ? Icons.check
          : Icons.chevron_right,
      color: processing
          ? CrabSenseColors.textSecondary
          : CrabSenseColors.primary,
    ),
    onTap: onTap,
  );
}
