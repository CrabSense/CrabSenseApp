import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/harvest_sales.dart';
import '../../services/cloud_api_client.dart';
import '../../services/harvest_sales_service.dart';
import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';
import 'harvest_tab_widgets.dart';

part 'select_harvest_crabs.dart';
part 'harvest_crab_fields.dart';

const _kOverlay = Color.fromRGBO(15, 35, 30, 0.45);
const _kAmber = Color(0xFFF5B700);
const _kRed = Color(0xFFEF4444);
const _kBlue = Color(0xFF2495E8);
const _kMaxPhotos = 5;
const _kMaxPhotoBytes = 5 * 1024 * 1024;
const _kNoteMax = 500;
const _kDeltaWarnRatio = 0.25;

const _grades = <(String, String)>[
  ('A', 'Loại 1'),
  ('B', 'Loại 2'),
  ('C', 'Loại 3'),
];

String _gradeLabel(String code) {
  for (final (v, label) in _grades) {
    if (v == code) return label;
  }
  return code;
}

String _productLabel(HarvestProductType t) => switch (t) {
      HarvestProductType.softshell => 'Cua lột',
      HarvestProductType.other => 'Khác',
      _ => 'Cua thịt',
    };

HarvestProductType _productOf(bool softshell, HarvestProductType fallback) =>
    softshell ? HarvestProductType.softshell : fallback;

class _EscIntent extends Intent {
  const _EscIntent();
}

class _HarvestPhoto {
  const _HarvestPhoto({required this.name, this.path});
  final String name;
  final String? path;
  bool get hasPreview => path != null && path!.isNotEmpty;
}

Future<void> showCreateHarvestModal(
  BuildContext context,
  HarvestSalesService service, {
  bool softshellMode = false,
  List<HarvestableCrab>? initialCrabs,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: _kOverlay,
    builder: (_) => CreateHarvestModal(
      service: service,
      softshellMode: softshellMode,
      initialCrabs: initialCrabs ?? const [],
    ),
  );
}

class CreateHarvestModal extends StatefulWidget {
  const CreateHarvestModal({
    super.key,
    required this.service,
    this.softshellMode = false,
    this.initialCrabs = const [],
  });

  final HarvestSalesService service;
  final bool softshellMode;
  final List<HarvestableCrab> initialCrabs;

  @override
  State<CreateHarvestModal> createState() => _CreateHarvestModalState();
}

class _CreateHarvestModalState extends State<CreateHarvestModal> {
  void _refreshUi(VoidCallback update) => setState(update);
  late DateTime _when;
  late final TextEditingController _note;
  late final TextEditingController _otherProduct;
  final _selected = <HarvestableCrab>[];
  final _gradesById = <String, String>{};
  final _productById = <String, HarvestProductType>{};
  final _weights = <String, TextEditingController>{};
  final _photos = <_HarvestPhoto>[];
  var _saving = false;
  var _submittingCreate = false;
  String? _error;

  HarvestProductType _product = HarvestProductType.meat;
  String _gradeAll = 'A';

  HarvestSalesService get _svc => widget.service;

  @override
  void initState() {
    super.initState();
    _openedGeneration = _svc.scopeGeneration;
    _when = DateTime.now();
    _note = TextEditingController();
    _otherProduct = TextEditingController();
    _product = widget.softshellMode
        ? HarvestProductType.softshell
        : HarvestProductType.meat;
    for (final c in widget.initialCrabs.where((e) => e.canSelect)) {
      _addCrab(c);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    _otherProduct.dispose();
    for (final c in _weights.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _addCrab(HarvestableCrab c) {
    if (_selected.any((e) => e.id == c.id)) return;
    _selected.add(c);
    _gradesById.putIfAbsent(c.id, () => _gradeAll);
    _productById.putIfAbsent(
      c.id,
      () => _product == HarvestProductType.other
          ? HarvestProductType.meat
          : _product,
    );
    _weights.putIfAbsent(c.id, () => TextEditingController());
  }

  void _removeCrab(String id) {
    _selected.removeWhere((e) => e.id == id);
    _gradesById.remove(id);
    _productById.remove(id);
    _weights.remove(id)?.dispose();
  }

  int? _actualOf(HarvestableCrab c) {
    final raw = _weights[c.id]?.text.trim() ?? '';
    if (raw.isEmpty) return null;
    return int.tryParse(raw);
  }

  int? _deltaOf(HarvestableCrab c) {
    final actual = _actualOf(c);
    if (actual == null) return null;
    return actual - c.weightG;
  }

  bool _deltaWarn(HarvestableCrab c) {
    final d = _deltaOf(c);
    if (d == null || c.weightG <= 0) return false;
    return d.abs() / c.weightG > _kDeltaWarnRatio;
  }

  int get _missingActual =>
      _selected.where((c) => (_actualOf(c) ?? 0) <= 0).length;

  int get _expectedG => _selected.fold<int>(0, (s, c) => s + c.weightG);

  int get _actualG => _selected.fold<int>(0, (s, c) => s + (_actualOf(c) ?? 0));

  bool get _actualComplete =>
      _selected.isNotEmpty && _missingActual == 0;

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _when.isAfter(now) ? now : _when,
      firstDate: DateTime(2024),
      lastDate: now,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (!mounted) return;
    var next = DateTime(
      d.year,
      d.month,
      d.day,
      t?.hour ?? _when.hour,
      t?.minute ?? _when.minute,
    );
    if (next.isAfter(DateTime.now())) next = DateTime.now();
    setState(() => _when = next);
  }

  Future<void> _pickCrabs() async {
    final chosen = await showDialog<Set<String>>(
      context: context,
      barrierColor: _kOverlay,
      builder: (_) => SelectHarvestCrabsDialog(
        crabs: _svc.harvestableCrabs,
        already: _selected.map((c) => c.id).toSet(),
        softshellOnly: widget.softshellMode,
      ),
    );
    if (chosen == null) return;
    setState(() {
      for (final c in _svc.harvestableCrabs) {
        if (chosen.contains(c.id)) _addCrab(c);
      }
      final drop = _selected.where((c) => !chosen.contains(c.id)).toList();
      for (final c in drop) {
        _removeCrab(c.id);
      }
    });
  }

  Future<void> _pickPhotos() async {
    if (_photos.length >= _kMaxPhotos) {
      setState(() => _error = 'Tối đa $_kMaxPhotos ảnh thu hoạch.');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png'],
    );
    if (picked == null) return;
    setState(() => _error = null);
    for (final f in picked.files) {
      if (_photos.length >= _kMaxPhotos) break;
      if (f.size > _kMaxPhotoBytes) {
        setState(() => _error = '${f.name} vượt 5MB / ảnh.');
        continue;
      }
      final ext = (f.extension ?? '').toLowerCase();
      if (ext != 'jpg' && ext != 'jpeg' && ext != 'png') {
        setState(() => _error = 'Chỉ nhận JPG hoặc PNG.');
        continue;
      }
      _photos.add(_HarvestPhoto(name: f.name, path: f.path));
    }
    if (mounted) setState(() {});
  }

  Future<void> _openPhoto(_HarvestPhoto p) async {
    await showDialog<void>(
      context: context,
      barrierColor: _kOverlay,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(24),
        child: Stack(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920, maxHeight: 720),
              child: _photoImage(p, fit: BoxFit.contain),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photoImage(_HarvestPhoto p, {BoxFit fit = BoxFit.cover}) {
    if (p.path != null && p.path!.isNotEmpty) {
      return Image.file(
        File(p.path!),
        fit: fit,
        errorBuilder: (_, error, stackTrace) => _photoFallback(),
      );
    }
    return _photoFallback();
  }

  Widget _photoFallback() => const ColoredBox(
        color: DashboardColors.lightMint,
        child: Icon(Icons.image_outlined, color: DashboardColors.brand),
      );

  String? _validateDraft() {
    if (_svc.areaId.isEmpty) return 'Thiếu khu vực.';
    if (_svc.performerName.trim().isEmpty) return 'Thiếu người thực hiện.';
    if (_product == HarvestProductType.other &&
        _otherProduct.text.trim().isEmpty) {
      return 'Nhập mô tả loại sản phẩm khác.';
    }
    return null;
  }

  String? _validateCreate() {
    final draft = _validateDraft();
    if (draft != null) return draft;
    if (_selected.isEmpty) return 'Chọn ít nhất một con cua.';
    if (_selected.any((c) => !c.canSelect)) {
      final bad = _selected.firstWhere((c) => !c.canSelect);
      return bad.disableReason;
    }
    if (_missingActual > 0) {
      return 'Còn $_missingActual cua chưa nhập trọng lượng thực tế.';
    }
    for (final c in _selected) {
      if ((_gradesById[c.id] ?? '').isEmpty) {
        return '${c.code} chưa có phân loại.';
      }
    }
    return null;
  }

  String _composedNote() {
    final extra = _product == HarvestProductType.other
        ? _otherProduct.text.trim()
        : '';
    final note = _note.text.trim();
    if (extra.isEmpty) return note;
    if (note.isEmpty) return 'Loại khác: $extra';
    return 'Loại khác: $extra\n$note';
  }

  late final int _openedGeneration;

  Future<void> _submit({required bool draft}) async {
    if (_openedGeneration != _svc.scopeGeneration) { setState(()=>_error='Khu nuôi đã thay đổi. Đóng và mở lại phiếu.'); return; }
    if (_saving) return;
    final err = draft ? _validateDraft() : _validateCreate();
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _saving = true;
      _submittingCreate = !draft;
      _error = null;
    });
    try {
      final created = await _svc.createHarvestFromCrabs(
        harvestDate: _when,
        performedBy: _svc.performerName,
        note: _composedNote().isEmpty ? null : _composedNote(),
        crabs: _selected,
        grades: _gradesById,
        conditions: {for (final c in _selected) c.id: c.condition},
        weights: {
          for (final c in _selected) c.id: _actualOf(c) ?? 0,
        },
        results: {
          for (final c in _selected)
            c.id: c.eligibility == HarvestEligibility.eligible
                ? 'passed'
                : 'review',
        },
        softshell: {
          for (final c in _selected)
            c.id: (_productById[c.id] ?? _product) ==
                HarvestProductType.softshell,
        },
        status: 'PendingApproval',
      );

      if (!mounted) return;
      if (_openedGeneration != _svc.scopeGeneration) { Navigator.pop(context); return; }
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text('Đã gửi phiếu ${created.code} chờ Manager khác duyệt.')));
    } on CloudApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submittingCreate = false;
        _error = _mapCreateError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submittingCreate = false;
        _error = '⚠ Không thể tạo phiếu thu hoạch.\n$e';
      });
    }
  }

  String _mapCreateError(CloudApiException e) {
    final msg = e.message;
    final occupied = msg.contains('another harvest') ||
        msg.contains('already been recorded') ||
        msg.contains('phiếu thu hoạch khác');
    if (e.statusCode == 409 || occupied) {
      final match = RegExp(r"Crab '([^']+)'").firstMatch(msg);
      final id = match?.group(1);
      final crab = id == null
          ? null
          : _selected.cast<HarvestableCrab?>().firstWhere(
                (c) => c!.id == id || c.code == id,
                orElse: () => null,
              );
      final label = crab?.code ?? id ?? 'Cua đã chọn';
      return '⚠ $label vừa được thêm vào phiếu thu hoạch khác.\nVui lòng làm mới danh sách.';
    }
    return '⚠ Không thể tạo phiếu thu hoạch.\n$msg';
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 860;
    final width = size.width < 1100 ? size.width - 24 : 1220.0;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 20,
        vertical: compact ? 8 : 16,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width.clamp(320, 1250),
          maxHeight: size.height * 0.92,
        ),
        child: Shortcuts(
          shortcuts: {
            LogicalKeySet(LogicalKeyboardKey.escape): const _EscIntent(),
          },
          child: Actions(
            actions: {
              _EscIntent: CallbackAction<_EscIntent>(onInvoke: (_) {
                if (!_saving) Navigator.pop(context);
                return null;
              }),
            },
            child: Focus(
              autofocus: true,
              child: Column(
                children: [
                  _header(),
                  const Divider(height: 1, color: DashboardColors.mint),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 14 : 22,
                        16,
                        compact ? 14 : 22,
                        18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null) ...[
                            _errorBanner(_error!),
                            const SizedBox(height: 14),
                          ],
                          _basicInfo(compact),
                          const SizedBox(height: 22),
                          _crabSection(compact),
                          const SizedBox(height: 16),
                          _summary(),
                          const SizedBox(height: 22),
                          _photosSection(),
                          const SizedBox(height: 18),
                          _noteSection(),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: DashboardColors.mint),
                  _footer(compact),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: DashboardColors.lightMint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              color: DashboardColors.brand,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.softshellMode
                      ? 'Xuất cua lột'
                      : 'Tạo phiếu thu hoạch',
                  style: bvText(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: DashboardColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ghi nhận số liệu thực tế khi thu hoạch cua.',
                  style: bvText(
                    fontSize: 12,
                    color: DashboardColors.textMuted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Mã phiếu',
                style: bvText(fontSize: 11, color: DashboardColors.textMuted),
              ),
              Text(
                _svc.nextVoucherPreview,
                style: bvText(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: DashboardColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(width: 10),
          const MgmtStatusBadge(label: 'Nháp', color: _kAmber),
          IconButton(
            tooltip: 'Đóng',
            onPressed: _saving ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _basicInfo(bool compact) {
    final fields = <Widget>[
      _labeled(
        'Khu vực *',
        _readonlyField(
          _svc.areaLabel.isEmpty ? '—' : _svc.areaLabel,
          Icons.home_outlined,
        ),
        helper: 'Theo khu đang chọn trên thanh trên.',
      ),
      _labeled(
        'Ngày giờ thu hoạch *',
        _tapField(
          formatHarvestDateTime(_when),
          Icons.calendar_today_outlined,
          _saving ? null : _pickWhen,
        ),
      ),
      _labeled(
        'Người thực hiện *',
        _readonlyField(
          _svc.performerName.isEmpty ? '—' : _svc.performerName,
          Icons.person_outline_rounded,
        ),
      ),
      _labeled(
        'Loại sản phẩm *',
        MgmtDropdown<HarvestProductType>(
          valueLabel: _productLabel(_product),
          leading: Icons.set_meal_outlined,
          items: const [
            (HarvestProductType.meat, 'Cua thịt'),
            (HarvestProductType.softshell, 'Cua lột'),
            (HarvestProductType.other, 'Khác'),
          ],
          onSelected: (v) => setState(() {
            _product = v;
            for (final c in _selected) {
              _productById[c.id] = v == HarvestProductType.other
                  ? HarvestProductType.meat
                  : v;
            }
          }),
        ),
      ),
      _labeled(
        'Phân loại mặc định *',
        MgmtDropdown<String>(
          valueLabel: _gradeLabel(_gradeAll),
          leading: Icons.sell_outlined,
          items: _grades,
          onSelected: (v) => setState(() => _gradeAll = v),
        ),
      ),
    ];

    if (compact) {
      return Column(
        children: [
          for (final f in fields) ...[
            f,
            const SizedBox(height: 10),
          ],
          if (_product == HarvestProductType.other) _otherProductField(),
        ],
      );
    }

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: fields[0]),
            const SizedBox(width: 14),
            Expanded(child: fields[1]),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: fields[2]),
            const SizedBox(width: 14),
            Expanded(child: fields[3]),
            const SizedBox(width: 14),
            Expanded(child: fields[4]),
          ],
        ),
        if (_product == HarvestProductType.other) ...[
          const SizedBox(height: 12),
          _otherProductField(),
        ],
      ],
    );
  }

  Widget _otherProductField() {
    return _labeled(
      'Mô tả loại khác *',
      TextField(
        controller: _otherProduct,
        onChanged: (_) => setState(() {}),
        style: bvText(fontSize: 13.5, color: DashboardColors.textPrimary),
        decoration: _inputDeco('Nhập mô tả loại sản phẩm...'),
      ),
    );
  }

  Widget _crabSection(bool compact) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Danh sách cua',
              style: bvText(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: DashboardColors.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            _countChip('${_selected.length}'),
            const Spacer(),
            MgmtOutlineButton(
              onTap: _saving ? null : _pickCrabs,
              icon: Icons.add_rounded,
              label: 'Chọn cua',
            ),
            const SizedBox(width: 8),
            MgmtOutlineButton(
              onTap: _saving || _selected.isEmpty
                  ? null
                  : () => setState(() {
                        for (final c in _selected) {
                          _gradesById[c.id] = _gradeAll;
                        }
                      }),
              icon: Icons.done_all_rounded,
              label: 'Áp dụng mặc định cho tất cả',
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Chọn nhiều cua cùng lúc. Mỗi con lưu trọng lượng thực tế và phân loại riêng.',
          style: bvText(fontSize: 12, color: DashboardColors.textMuted),
        ),
        const SizedBox(height: 12),
        if (_selected.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            decoration: BoxDecoration(
              color: DashboardColors.lightMint,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DashboardColors.cardBorder),
            ),
            child: Text(
              'Chưa chọn cua. Bấm “Chọn cua” để thêm vào phiếu.',
              textAlign: TextAlign.center,
              style: bvText(color: DashboardColors.textMuted),
            ),
          )
        else if (compact)
          Column(
            children: [
              for (var i = 0; i < _selected.length; i++)
                _crabCard(i, _selected[i]),
            ],
          )
        else
          _crabTable(),
      ],
    );
  }

}
