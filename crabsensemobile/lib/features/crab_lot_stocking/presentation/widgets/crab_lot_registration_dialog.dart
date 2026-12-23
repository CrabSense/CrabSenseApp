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
    required this.areaName,
    required this.submit,
    required this.currentDetails,
    required this.submitError,
    required this.isUncertain,
    this.uploadPhotos,
    this.initialBoxId,
  });
  final CrabLotStockingDetails details;
  final Future<List<RegistrationBoxCandidate>> Function() loadBoxes;
  final String areaName;
  final Future<RegistrationResult?> Function(RegistrationRequest) submit;
  final CrabLotStockingDetails? Function() currentDetails;
  final String Function() submitError;
  final bool Function() isUncertain;
  final Future<List<String>> Function(List<XFile>)? uploadPhotos;
  final String? initialBoxId;
  @override
  State<CrabLotRegistrationDialog> createState() =>
      _CrabLotRegistrationDialogState();
}

class _Entry {
  final photos = <XFile>[];
  List<String>? uploaded;
  final weight = TextEditingController();
  final width = TextEditingController();
  final length = TextEditingController();
  final notes = TextEditingController();
  final crabType = TextEditingController();
  final condition = TextEditingController();
  String? box;
  void dispose() {
    weight.dispose();
    width.dispose();
    length.dispose();
    notes.dispose();
    crabType.dispose();
    condition.dispose();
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
  var mode = RegistrationAllocationMode.automatic;
  List<RegistrationBoxCandidate> boxes = const [];
  bool loading = false;
  bool uploading = false;
  String? error;
  RegistrationRequest? preview;
  late CrabLotStockingDetails snapshot = widget.details;
  bool submissionLocked = false;
  int get limit => snapshot.remainingQuantity < 80 ? snapshot.remainingQuantity : 80;

  @override
  void initState() {
    super.initState();
    if (widget.initialBoxId != null) {
      mode = RegistrationAllocationMode.manual;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) chooseMode(mode);
    });
  }

  @override
  void dispose() {
    for (final e in entries) {
      e.dispose();
    }
    super.dispose();
  }

  Future<void> chooseMode(RegistrationAllocationMode value) async {
    setState(() {
      mode = value;
      error = null;
      preview = null;
      boxes = const [];
      loading = true;
    });
    if (!loading) return;
    try {
      final result = await widget.loadBoxes();
      if (mounted)
        setState(() {
          boxes = result;
          for (final e in entries) {
            e.box = null;
          }
          final initialBox = widget.initialBoxId;
          if (initialBox != null && mode == RegistrationAllocationMode.manual) {
            for (final box in result) {
              if (registrationSame(box.id, initialBox)) {
                entries.first.box = box.id;
                break;
              }
            }
            if (entries.first.box == null) {
              error =
                  'Hộp đã chọn hiện không còn trống hoặc không đủ điều kiện.';
            }
          }
        });
    } catch (_) {
      if (mounted)
        setState(() => error = 'Không tải được danh sách hộp ứng viên.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void review() {
    if (submissionLocked) return;
    if (entries.length > limit) {
      setState(() => error = 'Khu chỉ còn $limit con có thể đăng ký. Hãy giảm số cua trong form.');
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
          !_validMeasure(e.weight.text, 'Khối lượng') ||
          !_validMeasure(e.width.text, 'Chiều rộng') ||
          !_validMeasure(e.length.text, 'Chiều dài'),
    )) {
      setState(() => error = 'Nhập số đo dương, tối đa 2 số thập phân.');
      return;
    }
    try {
      final d = snapshot;
      final r = RegistrationRequest(
        expectedLotVersion: d.lotConcurrencyVersion,
        expectedAssignmentVersion: d.assignment.concurrencyVersion,
        mode: mode,
        items: entries
            .map(
              (e) => RegistrationItem(
                boxId: mode == RegistrationAllocationMode.manual ? e.box : null,
                weightGram: double.parse(e.weight.text.trim()),
                imageUrls: e.photos.map((p) => p.path).toList(),
                carapaceWidthMm: double.parse(e.width.text.trim()),
                carapaceLengthMm: double.parse(e.length.text.trim()),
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
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      onChanged: numeric ? (_) => setState(() {}) : null,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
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
            numeric && c.text.trim().isNotEmpty && !_validMeasure(c.text, label)
            ? (label.startsWith('Khối lượng')
                  ? 'Nhập số > 0 đến 5.000 g.'
                  : 'Nhập số > 0 đến 500 mm.')
            : null,
      ),
      maxLength: numeric ? null : textLimit,
    ),
  );

  bool _validMeasure(String text, String label) {
    final value = text.trim();
    final max = label.startsWith('Khối lượng') ? 5000 : 500;
    final number = double.tryParse(value);
    return RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value) &&
        number != null &&
        number > 0 &&
        number <= max;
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
              onPressed: () => setState(() {
                entry.photos.removeAt(index);
                entry.uploaded = null;
              }),
              icon: const Icon(Icons.close, size: 15),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entryCard(int index) {
    final entry = entries[index];
    final takenBoxIds = <String>{
      for (var i = 0; i < entries.length; i++)
        if (i != index && entries[i].box != null) entries[i].box!.toLowerCase(),
    };
    final availableBoxes = boxes
        .where((box) => !takenBoxIds.contains(box.id.toLowerCase()))
        .toList();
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
                    onPressed: () => setState(() {
                      entries.removeAt(index).dispose();
                      preview = null;
                    }),
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
            const Divider(height: 24),
            _sectionLabel(Icons.straighten_rounded, 'Số đo'),
            field(entry.weight, 'Khối lượng (g, tối đa 5.000) *'),
            field(entry.width, 'Chiều rộng mai (mm) *'),
            field(entry.length, 'Chiều dài mai (mm) *'),
            const SizedBox(height: 2),
            _sectionLabel(Icons.description_outlined, 'Thông tin bổ sung'),
            field(entry.crabType, 'Loại cua', numeric: false, textLimit: 100),
            DropdownButtonFormField<String>(
              initialValue: entry.condition.text.isEmpty
                  ? null
                  : entry.condition.text,
              decoration: const InputDecoration(
                labelText: 'Tình trạng lúc thả *',
              ),
              items: [
                for (final condition in ['Khỏe', 'Yếu', 'Bị thương'])
                  DropdownMenuItem(value: condition, child: Text(condition)),
              ],
              onChanged: (value) => setState(() {
                entry.condition.text = value ?? '';
                preview = null;
              }),
            ),
            field(entry.notes, 'Ghi chú', numeric: false),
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
                        if (!mounted) return;
                        setState(() {
                          entry.photos.addAll(
                            accepted.take(5 - entry.photos.length),
                          );
                          entry.uploaded = null;
                          error = unsupported
                              ? 'Chỉ hỗ trợ JPG, PNG hoặc WebP.'
                              : oversized
                              ? 'Mỗi ảnh tối đa 10 MB.'
                              : null;
                        });
                      } catch (_) {
                        if (mounted)
                          setState(() => error = 'Không chọn được ảnh cua.');
                      }
                    },
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Chọn ảnh cua'),
            ),
            if (mode == RegistrationAllocationMode.manual)
              DropdownButtonFormField<String>(
                key: ValueKey((entry, entry.box)),
                initialValue: availableBoxes.any((box) => box.id == entry.box)
                    ? entry.box
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Chọn hộp trống',
                  prefixIcon: Icon(Icons.inbox_outlined),
                  filled: true,
                  fillColor: Colors.white,
                ),
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                menuMaxHeight: 260,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: CrabSenseColors.primary,
                ),
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                hint: Text(
                  availableBoxes.isEmpty
                      ? 'Không còn hộp để chọn'
                      : 'Chọn hộp trống',
                ),
                items: availableBoxes
                    .map(
                      (box) => DropdownMenuItem(
                        value: box.id,
                        child: Text(box.code, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: loading || availableBoxes.isEmpty
                    ? null
                    : (value) => setState(() {
                        entry.box = value;
                        preview = null;
                        error = null;
                      }),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> confirm() async {
    if (uploading || preview == null || submissionLocked) return;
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
      final request = RegistrationRequest(
        expectedLotVersion: preview!.expectedLotVersion,
        expectedAssignmentVersion: preview!.expectedAssignmentVersion,
        mode: mode,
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
        submissionLocked = latest == null || snapshot.remainingQuantity == 0 ||
            !snapshot.assignment.isInProgress;
        preview = null;
        error = latest != null && latest.remainingQuantity < entries.length
            ? 'Khu chỉ còn ${latest.remainingQuantity} con có thể đăng ký. Hãy giảm số cua trong form.'
            : message;
      });

      if (mode == RegistrationAllocationMode.manual && !submissionLocked) {
        try {
          final available = await widget.loadBoxes();
          if (!mounted) return;
          final ids = available.map((box) => box.id.toLowerCase()).toSet();
          setState(() {
            boxes = available;
            for (final entry in entries) {
              if (entry.box != null && !ids.contains(entry.box!.toLowerCase())) {
                entry.box = null;
              }
            }
          });
        } catch (_) {
          if (mounted) setState(() => error = '$message Chưa tải được danh sách hộp.');
        }
      }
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
    if (id == null) return 'Tự động phân bổ';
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
    title: Row(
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
              const Text(
                'Cách chọn hộp',
                style: TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              DropdownButtonFormField<RegistrationAllocationMode>(
                value: mode,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.inventory_2_outlined),
                  hintText: 'Chọn phương thức phân bổ',
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: CrabSenseColors.border),
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: CrabSenseColors.primary,
                      width: 1.6,
                    ),
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                ),
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                menuMaxHeight: 240,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: CrabSenseColors.primary,
                ),
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                onChanged: loading
                    ? null
                    : (v) {
                        if (v != null) chooseMode(v);
                      },
                items: const [
                  DropdownMenuItem(
                    value: RegistrationAllocationMode.automatic,
                    child: Text('Tự động chọn hộp'),
                  ),
                  DropdownMenuItem(
                    value: RegistrationAllocationMode.manual,
                    child: Text('Chọn hộp thủ công'),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      loading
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
                    onPressed: loading ? null : () => chooseMode(mode),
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
                onPressed: entries.length >= limit
                    ? null
                    : () => setState(() {
                        entries.add(_Entry());
                        preview = null;
                      }),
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
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: CrabSenseColors.primaryLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Phân bổ hộp: ${mode == RegistrationAllocationMode.automatic ? 'Tự động' : 'Thủ công'}',
                          style: const TextStyle(
                            color: CrabSenseColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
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
    actionsOverflowDirection: VerticalDirection.up,
    actionsOverflowButtonSpacing: 6,
    buttonPadding: const EdgeInsets.symmetric(horizontal: 8),
    actions: [
      TextButton(
        onPressed: uploading
            ? null
            : () => Navigator.of(context).pop<RegistrationResult>(),
        child: const Text('Hủy'),
      ),
      if (preview != null)
        OutlinedButton.icon(
          onPressed: uploading ? null : () => setState(() => preview = null),
          icon: const Icon(Icons.edit_outlined, size: 17),
          label: const Text('Sửa'),
        ),
      FilledButton.icon(
        onPressed: loading || uploading || submissionLocked
            ? null
            : preview == null
            ? review
            : confirm,
        icon: Icon(
          preview == null ? Icons.preview_outlined : Icons.check_circle_outline,
        ),
        label: Text(preview == null ? 'Xem lại' : 'Xác nhận'),
      ),
    ],
  );
}
