import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/production_models.dart';
import '../../services/crab_service.dart';
import '../../services/cloud_api_client.dart';
import '../../utils/crab_lot_creation_validator.dart';
import '../../utils/vietnamese_weight_input_formatter.dart';
import '../../theme/dashboard_theme.dart';
import 'crab_auth_image.dart';

Future<FarmingBatchRecord?> showCrabLotImportDialog(
  BuildContext context,
  CrabService service,
) async {
  bool pending;
  try {
    pending = await service.hasPendingLotCreate();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Không đọc được yêu cầu tạo lô đang chờ. Vui lòng kiểm tra hồ sơ Windows.'),
      ));
    }
    return null;
  }
  if (!context.mounted) return null;
  if (pending) {
    var busy = false;
    String? error;
    return showDialog<FarmingBatchRecord>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Khôi phục yêu cầu tạo lô'),
          content: Text(error ?? 'Yêu cầu trước chưa được xác nhận. Gửi lại cùng khóa để kiểm tra kết quả.'),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(dialogContext),
              child: const Text('Đóng')),
            FilledButton(
              onPressed: busy ? null : () async {
                setDialogState(() { busy = true; error = null; });
                try {
                  final lot = await service.resumePendingLotCreate();
                  if (dialogContext.mounted) Navigator.pop(dialogContext, lot);
                } catch (e) {
                  if (dialogContext.mounted) {
                    setDialogState(() { busy = false; error = 'Chưa xác định kết quả. $e'; });
                  }
                }
              },
              child: Text(busy ? 'Đang kiểm tra...' : 'Kiểm tra và gửi lại'),
            ),
          ],
        ),
      ),
    );
  }
  return showDialog<FarmingBatchRecord>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => _CrabLotImportDialog(service: service),
  );
}

class CrabLotEditFormData {
  const CrabLotEditFormData({
    required this.name,
    required this.quantity,
    required this.supplierName,
    required this.totalWeightKg,
    required this.weightMinGram,
    required this.weightMaxGram,
    required this.condition,
    required this.notes,
    required this.transport,
    required this.imagePaths,
    required this.farmingAreaIds,
  });

  final String name;
  final int quantity;
  final String supplierName;
  final double totalWeightKg;
  final double? weightMinGram;
  final double? weightMaxGram;
  final String condition;
  final String notes;
  final String? transport;
  final List<String> imagePaths;
  final List<String> farmingAreaIds;
}

Future<FarmingBatchRecord?> showCrabLotEditDialog(
  BuildContext context, {
  required CrabService service,
  required FarmingBatchRecord lot,
  required Future<FarmingBatchRecord?> Function(CrabLotEditFormData data)
      onSave,
}) {
  return showDialog<FarmingBatchRecord>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => _CrabLotImportDialog(
      service: service,
      editingLot: lot,
      onEditSave: onSave,
    ),
  );
}

class _CrabLotImportDialog extends StatefulWidget {
  const _CrabLotImportDialog({
    required this.service,
    this.editingLot,
    this.onEditSave,
  });

  final CrabService service;
  final FarmingBatchRecord? editingLot;
  final Future<FarmingBatchRecord?> Function(CrabLotEditFormData data)?
      onEditSave;

  @override
  State<_CrabLotImportDialog> createState() => _CrabLotImportDialogState();
}

class _CrabLotImportDialogState extends State<_CrabLotImportDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _supplier = TextEditingController();
  final _quantity = TextEditingController();
  final _totalKg = TextEditingController();
  final _minG = TextEditingController();
  final _maxG = TextEditingController();
  final _price = TextEditingController();
  final _shipping = TextEditingController(text: '0');
  final _other = TextEditingController(text: '0');
  final _notes = TextEditingController();
  // 2026-12-01 13:52 (+07): khu nhập chọn trong danh sách khu được phân công.
  late final String _boundAreaId;
  late final int _boundScopeGeneration;
  late final CrabService _boundService;
  List<AreaRecord> _eligibleAreas = const [];
  final Set<String> _selectedAreas = {};
  bool _areasInitialized = false;
  bool _areaExpanded = false;

  bool _loadingAreas = true;
  String? _areaLoadError;
  int _areaLoadRequest = 0;
  int _capacityRequest = 0;
  bool _loadingCapacity = false;
  String? _capacityError;
  Map<String, int> _capacity = const {};
  final Map<String, int> _manualPlan = {};
  String _planSignature = '';
  int _planRevision = 0;

  Map<String, int> get _areaPlan {
    if (!_hasCapacity || _qty <= 0 || _qty > _availableCapacity) return {};
    final ids = _capacity.keys.where((id) => _capacity[id]! > 0).toList()..sort();
    final plan = <String, int>{for (final id in _capacity.keys) id: 0};
    final rem = <String, int>{};
    for (final id in ids) {
      final n = _capacity[id]! * _qty;
      plan[id] = n ~/ _availableCapacity;
      rem[id] = n % _availableCapacity;
    }
    final order = [...ids]..sort((a, b) {
      final cmp = rem[b]!.compareTo(rem[a]!);
      return cmp == 0 ? a.compareTo(b) : cmp;
    });
    var left = _qty - plan.values.fold<int>(0, (a, b) => a + b);
    for (final id in order) {
      if (left-- <= 0) break;
      plan[id] = plan[id]! + 1;
    }
    // Every selected area must receive a positive quantity in the submitted plan.
    if (_qty >= _capacity.length && _capacity.values.every((n) => n > 0)) {
      for (final id in ids.where((id) => plan[id] == 0)) {
        final donors = ids.where((other) => plan[other]! > 1).toList()
          ..sort((a, b) {
            final byCount = plan[b]!.compareTo(plan[a]!);
            return byCount == 0 ? a.compareTo(b) : byCount;
          });
        if (donors.isNotEmpty) {
          plan[donors.first] = plan[donors.first]! - 1;
          plan[id] = 1;
        }
      }
    }
    return {...plan, ..._manualPlan};
  }

  bool get _validAreaPlan {
    final plan = _areaPlan;
    return plan.isNotEmpty && plan.entries.every(
      (e) => e.value > 0 && e.value <= (_capacity[e.key] ?? -1)) &&
      plan.values.fold<int>(0, (a, b) => a + b) == _qty;
  }

  void _resetPlanIfChanged() {
    final ids = _capacity.keys.toList()..sort();
    final signature = '$_qty:${ids.map((id) => "$id=${_capacity[id]}").join(",")}';
    if (_planSignature != signature) {
      _planSignature = signature;
      _manualPlan.clear();
      _planRevision++;
    }
  }
  final _transport = TextEditingController();
  // 2026-12-03 16:20 (+07): phương thức vận chuyển chọn từ danh sách cố định.
  static const _transports = [
    'Xe lạnh',
    'Xe thường',
    'Xe bồn nước',
    'Thuyền',
    'Khác'
  ];
  String? _transportPick;
  bool _transportExpanded = false;

  IconData _transportIcon(String value) => switch (value) {
        'Xe lạnh' => Icons.ac_unit_rounded,
        'Xe thường' => Icons.local_shipping_outlined,
        'Xe bồn nước' => Icons.water_drop_outlined,
        'Thuyền' => Icons.directions_boat_outlined,
        _ => Icons.more_horiz_rounded,
      };

  // Display Vietnam time independently of the device timezone.
  static DateTime _vietnamPreview() =>
      DateTime.now().toUtc().add(const Duration(hours: 7));
  DateTime _importDate = _vietnamPreview();
  TimeOfDay _importTime = TimeOfDay.fromDateTime(_vietnamPreview());
  String _lotCode = '\u0110ang t\u1EA3i...';
  int _lotCodeRequest = 0;
  String _condition = 'Good';
  var _loadingCode = true;
  var _saving = false;
  bool _outcomeUnknown = false;
  final String _createKey = _newCreateKey();

  static String _newCreateKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  final _imagePaths = <String>[];
  final _uploadingImages = <String>{};
  final _uploadedImages = <String>{};
  final _imageErrors = <String, String>{};

  Future<void> _uploadImage(String path) async {
    if (widget.editingLot != null || _uploadingImages.contains(path)) return;
    setState(() {
      _uploadingImages.add(path);
      _imageErrors.remove(path);
    });
    try {
      await widget.service.prepareLotImage(_createKey, path);
      if (mounted) setState(() => _uploadedImages.add(path));
    } catch (_) {
      if (mounted)
        setState(() => _imageErrors[path] = 'Tải ảnh thất bại. Hãy thử lại.');
    } finally {
      if (mounted) setState(() => _uploadingImages.remove(path));
    }
  }

  Future<void> _removeImage(String path) async {
    if (_uploadingImages.contains(path)) return;
    setState(() {
      _imagePaths.remove(path);
      _uploadedImages.remove(path);
      _imageErrors.remove(path);
      _imageLimitMessage = null;
    });
    if (widget.editingLot == null)
      await widget.service.discardLotImage(_createKey, path);
  }

  bool get _imagesReady =>
      widget.editingLot != null ||
      (_imagePaths.isEmpty || _imagePaths.every(_uploadedImages.contains));
  static const _maxLotImages = 10;
  int get _lotImageCount =>
      (widget.editingLot?.imageUrls.length ?? 0) + _imagePaths.length;
  String? _imageLimitMessage;
  late String _initialDraft;
  Set<String> _initialAreas = {};
  bool _confirmingClose = false;
  bool _showImageRequired = false;

  String get _draftSignature => jsonEncode([
        _name.text,
        _supplier.text,
        _quantity.text,
        _totalKg.text,
        _minG.text,
        _maxG.text,
        _notes.text,
        _transport.text,
        _transportPick,
        _condition,
        _price.text,
        _shipping.text,
        _other.text,
        _imagePaths,
      ]);

  Future<void> _requestClose() async {
    if (_saving || _confirmingClose || _uploadingImages.isNotEmpty || _outcomeUnknown) return;
    final areasChanged = _selectedAreas.length != _initialAreas.length ||
        !_selectedAreas.every(_initialAreas.contains);
    if (_draftSignature != _initialDraft || areasChanged) {
      _confirmingClose = true;
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Đóng biểu mẫu?'),
          content:
              const Text('Thông tin chưa lưu sẽ bị mất. Bạn có muốn đóng?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Tiếp tục nhập')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Đóng')),
          ],
        ),
      );
      _confirmingClose = false;
      if (!mounted || discard != true) return;
    }
    if (widget.editingLot == null) {
      for (final path in List<String>.of(_imagePaths)) {
        await widget.service.discardLotImage(_createKey, path);
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  bool get _hasLotImage =>
      _imagePaths.isNotEmpty ||
      (widget.editingLot?.imageUrls.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    for (final c in [
      _name,
      _supplier,
      _quantity,
      _totalKg,
      _minG,
      _maxG,
      _price,
      _shipping,
      _other,
      _transport,
    ]) {
      c.addListener(() => setState(() {}));
    }
    _boundService = widget.service;
    _boundAreaId = _boundService.farmId;
    _boundScopeGeneration = _boundService.scopeGeneration;
    _loadCurrentArea();
    final lot = widget.editingLot;
    if (lot != null) {
      _name.text = lot.name ?? '';
      _supplier.text = lot.supplierName ?? '';
      _quantity.text = '${lot.initialQuantity}';
      _totalKg.text = VietnameseWeightInputFormatter.fromNumber(
        lot.totalWeightKg,
        decimals: 3,
      );
      _minG.text = VietnameseWeightInputFormatter.fromNumber(lot.weightMinGram);
      _maxG.text = VietnameseWeightInputFormatter.fromNumber(lot.weightMaxGram);
      _price.text = _number(lot.unitPriceVndPerKg);
      _shipping.text = _number(lot.shippingCostVnd).isEmpty
          ? '0'
          : _number(lot.shippingCostVnd);
      _other.text =
          _number(lot.otherCostVnd).isEmpty ? '0' : _number(lot.otherCostVnd);
      _condition = lot.condition;
      final transport = lot.transportationMethod == 'Khác'
          ? lot.otherTransportationMethod
          : lot.transportationMethod ?? _transportValue(lot.notes);
      _transportPick = transport == null || transport.isEmpty
          ? null
          : _transports.contains(transport)
              ? transport
              : 'Khác';
      _transport.text = transport ?? '';
      _notes.text = _editableNotes(lot.notes);
      _importDate = lot.startDate.toLocal();
      _importTime = TimeOfDay.fromDateTime(_importDate);
    } else {
      _refreshCode();
    }
    _initialDraft = _draftSignature;
  }

  String _number(num? value) => value == null ? '' : value.toString();

  String? _transportValue(String? notes) {
    for (final line in (notes ?? '').split(RegExp(r'\r?\n'))) {
      final match = RegExp(
        r'^(?:Phương thức|Vận chuyển)\s*:\s*(.*)$',
        caseSensitive: false,
      ).firstMatch(line.trim());
      if (match != null) return match.group(1)?.trim();
    }
    return null;
  }

  String _editableNotes(String? notes) => (notes ?? '')
      .split(RegExp(r'\r?\n'))
      .where(
        (line) => !RegExp(
          r'^(?:Phương thức|Vận chuyển|Khu vực nhập|Khu nhập|Khu:|Người nhập|Người xác nhận|Lý do|Reason)\s*:',
          caseSensitive: false,
        ).hasMatch(line.trim()),
      )
      .join('\n')
      .trim();

  @override
  void dispose() {
    _name.dispose();
    _supplier.dispose();
    _quantity.dispose();
    _totalKg.dispose();
    _minG.dispose();
    _maxG.dispose();
    _price.dispose();
    _shipping.dispose();
    _other.dispose();
    _notes.dispose();
    _transport.dispose();
    super.dispose();
  }

  bool get _areaScopeCurrent =>
      identical(widget.service, _boundService) &&
      widget.service.scopeGeneration == _boundScopeGeneration &&
      widget.service.farmId == _boundAreaId;

  bool get _canSubmitAreas =>
      !_loadingAreas &&
      _areaLoadError == null &&
      _areaScopeCurrent &&
      _selectedAreas.isNotEmpty &&
      _selectedAreas.every(
          (id) => _eligibleAreas.any((area) => area.id.toLowerCase() == id));

  Future<void> _loadCurrentArea() async {
    if (!mounted || _saving) return;

    final request = ++_areaLoadRequest;

    setState(() {
      _loadingAreas = true;
      _areaLoadError = null;
    });

    try {
      if (!_areaScopeCurrent) {
        throw StateError('Dashboard area scope changed.');
      }

      final areas = await _boundService.fetchEligibleLotAreas();

      if (!mounted || request != _areaLoadRequest) return;

      if (!_areaScopeCurrent) {
        throw StateError('Dashboard area scope changed.');
      }

      setState(() {
        _eligibleAreas = areas;
        if (!_areasInitialized) {
          final initialIds = widget.editingLot?.farmingAreaIds ??
              (widget.service.allAreasSelected ? <String>[] : [_boundAreaId]);
          _selectedAreas.addAll(initialIds
              .map((id) => id.toLowerCase())
              .where((id) => areas.any((area) => area.id.toLowerCase() == id)));
          _initialAreas = Set<String>.of(_selectedAreas);
          _areasInitialized = true;
        }
        _loadingAreas = false;

        if (areas.isEmpty) {
          _areaLoadError =
              'Khu nu\u00F4i hi\u1EC7n t\u1EA1i kh\u00F4ng \u0111\u1EE7 \u0111i\u1EC1u ki\u1EC7n nh\u1EADp l\u00F4.';
        }
      });
      await _loadCapacity();
    } catch (_) {
      if (!mounted || request != _areaLoadRequest) return;

      setState(() {
        _loadingAreas = false;
        _areaLoadError =
            'Kh\u00F4ng x\u00E1c minh \u0111\u01B0\u1EE3c khu nu\u00F4i hi\u1EC7n t\u1EA1i.';
      });
    }
  }

  Future<void> _loadCapacity() async {
    final request = ++_capacityRequest;
    final selected = Set<String>.of(_selectedAreas);
    if (!mounted) return;
    setState(() {
      _capacity = const {};
      _capacityError = null;
      _loadingCapacity = selected.isNotEmpty;
    });
    if (selected.isEmpty) return;
    try {
      final result = await _boundService.api.fetchImportCapacity(
          _boundService.token, selected,
          lotId: widget.editingLot?.id);
      if (!mounted || request != _capacityRequest || !_areaScopeCurrent) return;
      setState(() {
        _capacity = result;
        _loadingCapacity = false;
      });
    } catch (_) {
      if (!mounted || request != _capacityRequest) return;
      setState(() {
        _loadingCapacity = false;
        _capacityError = 'Không tải được sức chứa. Vui lòng thử lại.';
      });
    }
  }

  int get _availableCapacity => _capacity.values.fold(0, (a, b) => a + b);
  bool get _hasCapacity =>
      !_loadingCapacity &&
      _capacityError == null &&
      _selectedAreas.isNotEmpty &&
      _capacity.length == _selectedAreas.length;

  Widget _capacityPanel() {
    if (_selectedAreas.isEmpty) return const SizedBox.shrink();
    if (_loadingCapacity) return const LinearProgressIndicator();
    if (_capacityError != null) {
      return Row(children: [
        Expanded(child: Text(_capacityError!,
          style: TextStyle(color: DashboardColors.risk))),
        TextButton(onPressed: _loadCapacity, child: const Text('Tải lại')),
      ]);
    }
    if (!_hasCapacity) return const SizedBox.shrink();
    _resetPlanIfChanged();
    final remaining = _availableCapacity - _qty;
    final plan = _areaPlan;
    final invalid = _qty > 0 && !_validAreaPlan;
    final areas = _eligibleAreas.where(
      (a) => _selectedAreas.contains(a.id.toLowerCase()),
    ).toList();
    final allocated = plan.values.fold<int>(0, (a, b) => a + b);
    final message = _availableCapacity == 0
        ? 'Các khu đã chọn không còn hộp khả dụng.'
        : remaining < 0
            ? 'Thiếu ${-remaining} hộp. Hãy chọn thêm khu hoặc giảm số cua.'
            : _qty > 0 && _qty < areas.length
                ? 'Số cua phải đủ để phân ít nhất 1 con cho mỗi khu đã chọn.'
                : invalid
                    ? 'Mỗi khu cần ít nhất 1 con, không vượt sức chứa và tổng phải bằng số cua nhập.'
                    : null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DashboardColors.lightMint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.grid_view_rounded, size: 20, color: DashboardColors.brand),
          const SizedBox(width: 8),
          Expanded(child: Text('Sức chứa từng khu', style: GoogleFonts.beVietnamPro(
            fontSize: 15, fontWeight: FontWeight.w700, color: DashboardColors.textPrimary,
          ))),
          IconButton(
            tooltip: 'Tải lại sức chứa', onPressed: _loadCapacity,
            icon: const Icon(Icons.refresh_rounded, size: 19),
            visualDensity: VisualDensity.compact,
          ),
        ]),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth >= 480 ? 3 : 1;
          final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final item in [
              ('Khả dụng', '$_availableCapacity hộp'),
              ('Số cua nhập', '$_qty con'),
              ('Dự kiến còn', '${remaining < 0 ? 0 : remaining} hộp'),
            ])
              SizedBox(width: width, child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(10),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.$1, style: TextStyle(fontSize: 12, color: DashboardColors.textMuted)),
                  const SizedBox(height: 3),
                  Text(item.$2, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
                    color: DashboardColors.textPrimary)),
                ]),
              )),
          ]);
        }),
        if (message != null) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.warning_amber_rounded, color: DashboardColors.risk, size: 18),
            const SizedBox(width: 6),
            Expanded(child: Text(message, style: TextStyle(
              color: DashboardColors.risk, fontSize: 12))),
          ]),
        ],
        const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1)),
        Row(children: [
          Expanded(child: Text('Phân bổ dự kiến theo khu',
            style: TextStyle(fontWeight: FontWeight.w700, color: DashboardColors.textPrimary))),
          if (widget.editingLot == null && plan.isNotEmpty)
            TextButton(
              onPressed: _manualPlan.isEmpty ? null : () => setState(() {
                _manualPlan.clear();
                _planRevision++;
              }),
              child: const Text('Tự phân bổ'),
            ),
        ]),
        for (final area in areas)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(area.areaName, style: TextStyle(
                  fontWeight: FontWeight.w600, color: DashboardColors.textPrimary)),
                Text('${_capacity[area.id.toLowerCase()] ?? 0} hộp khả dụng',
                  style: TextStyle(fontSize: 12, color: DashboardColors.textMuted)),
              ])),
              if (plan.isNotEmpty && widget.editingLot == null)
                SizedBox(width: 88, child: TextFormField(
                  key: ValueKey('$_planSignature:$_planRevision:${area.id}'),
                  initialValue: '${plan[area.id.toLowerCase()] ?? 0}',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.end,
                  decoration: InputDecoration(
                    suffixText: 'con', isDense: true,
                    border: const OutlineInputBorder(),
                    errorText: (plan[area.id.toLowerCase()] ?? 0) >
                        (_capacity[area.id.toLowerCase()] ?? 0) ? 'Vượt số hộp' : null,
                  ),
                  onChanged: (value) => setState(() {
                    _manualPlan[area.id.toLowerCase()] = int.tryParse(value) ?? -1;
                  }),
                )),
            ]),
          ),
        if (plan.isNotEmpty && widget.editingLot == null) ...[
          const SizedBox(height: 10),
          Text('Đã phân bổ $allocated / $_qty con',
            style: TextStyle(fontWeight: FontWeight.w600,
              color: invalid ? DashboardColors.risk : DashboardColors.brand)),
        ],
      ]),
    );
  }

  Widget _buildCurrentAreaField() {
    final error = !_areaScopeCurrent
        ? 'Khu nuôi đã thay đổi. Vui lòng mở lại hộp thoại.'
        : _areaLoadError;
    final availableIds =
        _eligibleAreas.map((area) => area.id.toLowerCase()).toSet();
    final unavailable =
        _selectedAreas.where((id) => !availableIds.contains(id)).toList();
    if (_loadingAreas) return const LinearProgressIndicator();
    if (error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(error, style: const TextStyle(color: DashboardColors.risk)),
          if (_areaScopeCurrent)
            TextButton(
              onPressed: _saving ? null : _loadCurrentArea,
              child: const Text('Thử lại'),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _saving
              ? null
              : () => setState(() {
                    _areaExpanded = !_areaExpanded;
                    if (_areaExpanded) _transportExpanded = false;
                  }),
          child: InputDecorator(
            decoration: _dec(
              hint: 'Chọn khu vực nhập',
              suffix: Icon(
                _areaExpanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                color: DashboardColors.brand,
              ),
            ).copyWith(
              prefixIcon: const Icon(Icons.location_on_outlined,
                  color: DashboardColors.brand),
            ),
            child: Text(
              _selectedAreas.isEmpty
                  ? 'Chọn khu vực nhập'
                  : 'Đã chọn ${_selectedAreas.length} khu vực',
              style: GoogleFonts.beVietnamPro(
                fontSize: 14,
                color: _selectedAreas.isEmpty
                    ? DashboardColors.textMuted
                    : DashboardColors.textPrimary,
              ),
            ),
          ),
        ),
        if (_areaExpanded)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: DashboardColors.cardBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: _AreaSelectionMenu(
                areas: _eligibleAreas,
                selected: Set<String>.of(_selectedAreas),
                unavailable: unavailable,
                enabled: !_saving,
                onChange: (selection) {
                  setState(() {
                    _selectedAreas
                      ..clear()
                      ..addAll(selection);
                  });
                  _loadCapacity();
                },
              ),
            ),
          ),
      ],
    );
  }

  DateTime get _effectiveImportDate => DateTime(
        _importDate.year,
        _importDate.month,
        _importDate.day,
        _importTime.hour,
        _importTime.minute,
      );

  Future<void> _refreshCode() async {
    if (!mounted) return;

    final request = ++_lotCodeRequest;
    final generation = widget.service.scopeGeneration;
    final service = widget.service;
    final importDate = _effectiveImportDate;

    setState(() {
      _loadingCode = true;
      _lotCode = '\u0110ang t\u1EA3i...';
    });

    bool currentRequest() =>
        mounted &&
        request == _lotCodeRequest &&
        identical(service, widget.service);

    try {
      final code = await service.peekNextLotCode(
        importDate: importDate,
      );

      if (!currentRequest()) return;

      setState(() {
        _lotCode = generation == service.scopeGeneration
            ? code
            : 'T\u1EF1 c\u1EA5p khi l\u01B0u';
      });
    } catch (_) {
      if (!currentRequest()) return;

      setState(() {
        _lotCode = 'T\u1EF1 c\u1EA5p khi l\u01B0u';
      });
    } finally {
      if (currentRequest()) {
        setState(() => _loadingCode = false);
      }
    }
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String _dateLabel(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

  double? _parseNum(String raw) => CrabLotCreationValidator.parseDecimal(raw);

  int? _parseInt(String raw) => CrabLotCreationValidator.parseInteger(raw);

  int get _qty => _parseInt(_quantity.text) ?? 0;
  String get _totalGramsText =>
      CrabLotCreationValidator.kilogramsToGramsText(_totalKg.text) ?? 'invalid';

  double? get _kg {
    final grams = CrabLotCreationValidator.parseWeightDecimal(_totalGramsText);
    return grams == null ? null : grams / 1000;
  }

  double? get _unitPrice => _parseNum(_price.text);
  double get _ship => _parseNum(_shipping.text) ?? 0;
  double get _otherCost => _parseNum(_other.text) ?? 0;

  double? get _averageGram {
    if (CrabLotCreationValidator.validateQuantity(_quantity.text) != null ||
        CrabLotCreationValidator.validateTotalKilograms(_totalKg.text) != null)
      return null;
    if (_totalForQuantityError != null) return null;
    final grams = CrabLotCreationValidator.parseWeightDecimal(_totalGramsText);
    return grams == null ? null : grams / _qty;
  }

  String? get _declaredRangeWarning {
    if (CrabLotCreationValidator.validateWeightRange(_minG.text, _maxG.text) !=
        null) {
      return null;
    }
    final min = CrabLotCreationValidator.parseWeightDecimal(_minG.text);
    final max = CrabLotCreationValidator.parseWeightDecimal(_maxG.text);
    if ((min != null && (min < 150 || min > 200)) ||
        (max != null && (max < 150 || max > 200))) {
      return 'Khoảng trọng lượng khai báo nằm ngoài khoảng tham khảo 150–200 g/con.';
    }
    return null;
  }

  LotWeightReference? get _weightReference =>
      CrabLotCreationValidator.squareApronReference(_qty, _totalKg.text);

  String get _weightReferenceMessage {
    final direction =
        _weightReference == LotWeightReference.below ? 'thấp hơn' : 'cao hơn';
    final minimum =
        VietnameseWeightInputFormatter.fromNumber(_qty * 0.15, decimals: 3);
    final maximum =
        VietnameseWeightInputFormatter.fromNumber(_qty * 0.2, decimals: 3);
    return 'Tổng trọng lượng $direction khoảng tham khảo $minimum–$maximum kg cho $_qty con cua yếm vuông. Vui lòng kiểm tra lại số cân.';
  }

  String? get _totalForQuantityError {
    final error = CrabLotCreationValidator.validateTotalForQuantity(
        _qty, _totalGramsText);
    if (error == null) return null;
    final maxKg =
        _qty * CrabLotCreationValidator.maxIndividualWeightGram / 1000;
    return 'Với $_qty con, tổng trọng lượng tối đa là ${VietnameseWeightInputFormatter.fromNumber(maxKg, decimals: 3)} kg.';
  }

  String? get _weightError =>
      CrabLotCreationValidator.validateWeightRange(_minG.text, _maxG.text) ??
      CrabLotCreationValidator.validateWeightConsistency(
          _qty, _totalGramsText, _minG.text, _maxG.text);

  String? get _weightRelationError {
    if (CrabLotCreationValidator.validateIndividualWeight(_minG.text) != null ||
        CrabLotCreationValidator.validateIndividualWeight(_maxG.text) != null) {
      return null;
    }
    return _weightError;
  }

  bool get _validWeights =>
      CrabLotCreationValidator.validateQuantity(_quantity.text) == null &&
      CrabLotCreationValidator.validateTotalKilograms(_totalKg.text) == null &&
      _totalForQuantityError == null &&
      _weightError == null;

  bool get _canSubmitForm =>
      _canSubmitAreas && _hasCapacity && (_qty <= 0 || _validAreaPlan);

  bool get _canSave =>
      !_saving &&
      _canSubmitForm &&
      _validAreaPlan &&
      _validWeights &&
      CrabLotCreationValidator.validateName(_name.text) == null &&
      CrabLotCreationValidator.validateSupplier(_supplier.text) == null &&
      CrabLotCreationValidator.validateIndividualWeight(_minG.text) == null &&
      CrabLotCreationValidator.validateIndividualWeight(_maxG.text) == null &&
      CrabLotCreationValidator.validateCondition(_condition) == null &&
      (_transportPick != 'Khác' || _transport.text.trim().isNotEmpty) &&
      _hasLotImage &&
      _imagesReady &&
      _uploadingImages.isEmpty;

  InputDecoration _dec(
          {required String hint, Widget? suffix, String? prefix}) =>
      InputDecoration(
        hintText: hint,
        errorMaxLines: 3,
        prefixText: prefix,
        hintStyle: GoogleFonts.beVietnamPro(
          color: DashboardColors.textMuted.withValues(alpha: 0.7),
          fontSize: 14,
        ),
        filled: true,
        fillColor: DashboardColors.lightMint,
        suffixIcon: suffix,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: DashboardColors.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: DashboardColors.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
              const BorderSide(color: DashboardColors.brand, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: DashboardColors.risk),
        ),
      );

  Widget _weightBoundInput(TextEditingController controller, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label,
            style: GoogleFonts.beVietnamPro(
              color: DashboardColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            )),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          inputFormatters: const [VietnameseWeightInputFormatter()],
          autovalidateMode: AutovalidateMode.onUserInteraction,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _dec(hint: '0', suffix: _unit('g')),
          validator: (v) => CrabLotCreationValidator.validateIndividualWeight(
            v,
            fieldLabel: label,
          ),
        ),
      ],
    );
  }

  Widget _label(String text, {bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          text: text.toUpperCase(),
          style: GoogleFonts.beVietnamPro(
            color: DashboardColors.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
          children: [
            if (required)
              const TextSpan(
                text: ' *',
                style: TextStyle(color: DashboardColors.risk),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;

    if (!_hasLotImage) setState(() => _showImageRequired = true);

    if (!_canSubmitForm) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Khu nu\u00F4i hi\u1EC7n t\u1EA1i kh\u00F4ng \u0111\u1EE7 \u0111i\u1EC1u ki\u1EC7n.',
          ),
        ),
      );
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (!_validWeights) return;

    if (!_hasLotImage) return;

    final qty = _qty;
    final weightError = CrabLotCreationValidator.validateWeightRange(
      _minG.text,
      _maxG.text,
    );

    final conditionError =
        CrabLotCreationValidator.validateCondition(_condition);

    final validationError = weightError ?? conditionError;

    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(validationError)),
      );
      return;
    }

    setState(() => _saving = true);
    final editingLot = widget.editingLot;
    if (editingLot != null) {
      final updated = await widget.onEditSave!(CrabLotEditFormData(
        name: _name.text.trim(),
        quantity: qty,
        supplierName: _supplier.text.trim(),
        totalWeightKg: _kg!,
        weightMinGram: CrabLotCreationValidator.parseWeightDecimal(_minG.text),
        weightMaxGram: CrabLotCreationValidator.parseWeightDecimal(_maxG.text),
        condition: _condition,
        notes: _notes.text.trim(),
        transport:
            _transport.text.trim().isEmpty ? null : _transport.text.trim(),
        imagePaths: List.unmodifiable(_imagePaths),
        farmingAreaIds: _selectedAreas.toList(growable: false),
      ));
      if (!mounted) return;
      if (updated == null) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(widget.service.error ?? 'Không cập nhật được lô')),
        );
        return;
      }
      Navigator.pop(context, updated);
      return;
    }
    final lot = await widget.service.importLot(
      idempotencyKey: _createKey,
      name: _name.text.trim(),
      importDate: _effectiveImportDate,
      quantity: qty,
      supplierName: _supplier.text.trim(),
      totalWeightKg: _kg,
      unitPriceVndPerKg: _unitPrice,
      shippingCostVnd: _parseNum(_shipping.text),
      otherCostVnd: _parseNum(_other.text),
      condition: _condition,
      deadOnArrival: 0,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      transportationMethod: _transportPick,
      otherTransportationMethod:
          _transportPick == 'Khác' ? _transport.text.trim() : null,
      imagePaths: _imagePaths,
      farmingAreaIds: _selectedAreas.toList(growable: false),
      areaPlan: {for (final e in _areaPlan.entries) if (e.value > 0) e.key: e.value},
    );
    if (!mounted) return;
    if (lot == null) {
      setState(() { _saving = false; _outcomeUnknown = _outcomeUnknown || widget.service.lastCreateOutcomeUnknown; });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_outcomeUnknown ? 'Chưa xác định kết quả. Hãy lưu lại để kiểm tra cùng yêu cầu.' : widget.service.error ?? 'Không nhập được lô')),
      );
      return;
    }
    Navigator.pop(context, lot);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _requestClose();
        },
        child: Dialog(
          backgroundColor: DashboardColors.card,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 820),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.editingLot == null
                                  ? 'Nhập thông tin lô cua mới'
                                  : 'Chỉnh sửa thông tin lô nhập',
                              style: GoogleFonts.beVietnamPro(
                                color: DashboardColors.textPrimary,
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _saving || _outcomeUnknown ? null : _requestClose,
                        icon:
                            Icon(Icons.close, color: DashboardColors.textMuted),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: IgnorePointer(ignoring: _outcomeUnknown, child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _formSection(
                            title: 'Thông tin lô',
                            icon: Icons.inventory_2_outlined,
                            children: [
                              _label('Mã lô'),
                              InputDecorator(
                                decoration: _dec(
                                  hint: 'T\u1EF1 c\u1EA5p khi l\u01B0u',
                                  suffix: _loadingCode
                                      ? const Padding(
                                          padding: EdgeInsets.all(12),
                                          child: SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          ),
                                        )
                                      : Icon(
                                          Icons.lock_outline,
                                          color: DashboardColors.textMuted
                                              .withValues(alpha: 0.6),
                                        ),
                                ),
                                child: Text(
                                  widget.editingLot?.batchCode ?? _lotCode,
                                  style: GoogleFonts.beVietnamPro(
                                    color: DashboardColors.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              const SizedBox(height: 16),
                              _label('Tên lô', required: true),
                              TextFormField(
                                controller: _name,
                                autovalidateMode:
                                    AutovalidateMode.onUserInteraction,
                                decoration: _dec(hint: ''),
                                validator: CrabLotCreationValidator.validateName,
                              ),
                              const SizedBox(height: 16),
                              LayoutBuilder(
                                builder: (context, c) {
                                  final two = c.maxWidth > 420;
                                  final date = Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _label('Ngày nhập dự kiến', required: true),
                                      InputDecorator(
                                        decoration: _dec(
                                          hint: _dateLabel(_importDate),
                                          suffix: Icon(Icons.lock_outline,
                                              color: DashboardColors.textMuted
                                                  .withValues(alpha: 0.7),
                                              size: 18),
                                        ),
                                        child: Text(
                                          _dateLabel(_importDate),
                                          style: GoogleFonts.beVietnamPro(
                                              color: DashboardColors.textPrimary,
                                              fontSize: 14),
                                        ),
                                      ),
                                    ],
                                  );
                                  final time = Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _label('Giờ nhập dự kiến', required: true),
                                      InputDecorator(
                                        decoration: _dec(
                                          hint: _importTime.format(context),
                                          suffix: Icon(Icons.lock_outline,
                                              color: DashboardColors.textMuted
                                                  .withValues(alpha: 0.7),
                                              size: 18),
                                        ),
                                        child: Text(_importTime.format(context),
                                            style: GoogleFonts.beVietnamPro(
                                                color: DashboardColors.textPrimary,
                                                fontSize: 14)),
                                      ),
                                    ],
                                  );
                                  if (!two) {
                                    return Column(children: [
                                      date,
                                      const SizedBox(height: 16),
                                      time
                                    ]);
                                  }
                                  return Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: date),
                                      const SizedBox(width: 12),
                                      Expanded(child: time),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          _formSection(
                            title: 'Giao nhận',
                            icon: Icons.local_shipping_outlined,
                            children: [
                              _label('Nhà cung cấp', required: true),
                              TextFormField(
                                controller: _supplier,
                                autovalidateMode:
                                    AutovalidateMode.onUserInteraction,
                                decoration: _dec(hint: ''),
                                validator:
                                    CrabLotCreationValidator.validateSupplier,
                              ),
                              const SizedBox(height: 16),
                              _label('Khu vực nhập', required: true),
                              _buildCurrentAreaField(),
                              const SizedBox(height: 16),
                              _label('Phương thức vận chuyển'),
                              Material(
                                color: DashboardColors.lightMint,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setState(
                                    () => _transportExpanded = !_transportExpanded,
                                  ),
                                  child: InputDecorator(
                                    decoration: _dec(
                                      hint: 'Chọn phương thức vận chuyển',
                                      suffix: Icon(
                                        _transportExpanded
                                            ? Icons.expand_less_rounded
                                            : Icons.expand_more_rounded,
                                        color: DashboardColors.brand,
                                      ),
                                    ).copyWith(
                                      prefixIcon: const Icon(
                                        Icons.local_shipping_outlined,
                                        color: DashboardColors.brand,
                                      ),
                                    ),
                                    child: Text(
                                      _transportPick ??
                                          'Chọn phương thức vận chuyển',
                                      style: GoogleFonts.beVietnamPro(
                                        color: _transportPick == null
                                            ? DashboardColors.textMuted
                                            : DashboardColors.textPrimary,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (_transportExpanded)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Material(
                                    color: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      side: BorderSide(
                                          color: DashboardColors.cardBorder),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(
                                      children: [
                                        for (final option in _transports)
                                          ListTile(
                                            dense: true,
                                            leading: Icon(
                                              _transportIcon(option),
                                              color: DashboardColors.brand,
                                            ),
                                            title: Text(option),
                                            selected: option == _transportPick,
                                            selectedTileColor: DashboardColors.mint,
                                            trailing: option == _transportPick
                                                ? const Icon(Icons.check_rounded,
                                                    color: DashboardColors.brand)
                                                : null,
                                            onTap: () => setState(() {
                                              if (_transportPick != option) {
                                                _transport.text =
                                                    option == 'Khác' ? '' : option;
                                              }
                                              _transportPick = option;
                                              _transportExpanded = false;
                                            }),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (_transportPick == 'Khác') ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _transport,
                                  decoration:
                                      _dec(hint: 'Nhập phương thức vận chuyển'),
                                  maxLength: 128,
                                  validator: (value) => (value ?? '').trim().isEmpty
                                      ? 'Vui lòng nhập phương thức vận chuyển'
                                      : null,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 14),
                          _formSection(
                            title: 'Số lượng và trọng lượng',
                            icon: Icons.scale_outlined,
                            children: [
                              LayoutBuilder(
                                builder: (context, c) {
                                  final qty = Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _label('Số lượng cua', required: true),
                                      TextFormField(
                                        controller: _quantity,
                                        autovalidateMode:
                                            AutovalidateMode.onUserInteraction,
                                        keyboardType: TextInputType.number,
                                        decoration:
                                            _dec(hint: '0', suffix: _unit('con')),
                                        validator: (value) =>
                                            (value ?? '').trim().isEmpty
                                                ? null
                                                : CrabLotCreationValidator
                                                    .validateQuantity(value),
                                      ),
                                    ],
                                  );
                                  final kg = Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _label('Tổng trọng lượng', required: true),
                                      TextFormField(
                                        controller: _totalKg,
                                        inputFormatters: const [
                                          VietnameseWeightInputFormatter()
                                        ],
                                        autovalidateMode:
                                            AutovalidateMode.onUserInteraction,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                                decimal: true),
                                        decoration:
                                            _dec(hint: '0', suffix: _unit('kg')),
                                        validator: (value) {
                                          if (value == null || value.trim().isEmpty)
                                            return null;
                                          return CrabLotCreationValidator
                                              .validateTotalKilograms(value);
                                        },
                                      ),
                                    ],
                                  );
                                  if (c.maxWidth <= 420) {
                                    return Column(children: [
                                      qty,
                                      const SizedBox(height: 16),
                                      kg
                                    ]);
                                  }
                                  return Row(
                                    children: [
                                      Expanded(child: qty),
                                      const SizedBox(width: 12),
                                      Expanded(child: kg),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 12),
                              _capacityPanel(),
                              if (_averageGram != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                    'Trọng lượng trung bình: ${VietnameseWeightInputFormatter.fromNumber(_averageGram)} g/con',
                                    style: GoogleFonts.beVietnamPro(
                                        color: DashboardColors.brand,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13)),
                              ],
                              if (_weightReference == LotWeightReference.below ||
                                  _weightReference == LotWeightReference.above) ...[
                                const SizedBox(height: 8),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.warning_amber_rounded,
                                        color: Colors.orange, size: 18),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        _weightReferenceMessage +
                                            (_totalForQuantityError == null
                                                ? ''
                                                : '\nKhông thể lưu. $_totalForQuantityError'),
                                        style: GoogleFonts.beVietnamPro(
                                          color: Colors.orange.shade800,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (widget.editingLot != null) ...[
                                const SizedBox(height: 16),
                                _label('Khoảng trọng lượng mỗi con'),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final min = _weightBoundInput(_minG, 'Tối thiểu');
                                    final max = _weightBoundInput(_maxG, 'Tối đa');
                                    if (constraints.maxWidth < 360) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          min,
                                          const SizedBox(height: 12),
                                          max
                                        ],
                                      );
                                    }
                                    return Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(child: min),
                                        const SizedBox(width: 12),
                                        Expanded(child: max),
                                      ],
                                    );
                                  },
                                ),
                                if (_declaredRangeWarning != null) ...[
                                  const SizedBox(height: 8),
                                  Text(_declaredRangeWarning!,
                                      style: TextStyle(
                                          color: Colors.orange.shade800,
                                          fontSize: 12)),
                                ],
                                if (_weightRelationError != null) ...[
                                  const SizedBox(height: 8),
                                  Text(_weightRelationError!,
                                      style: const TextStyle(
                                          color: DashboardColors.risk, fontSize: 12)),
                                ],
                              ],
                            ],
                          ),
                          const SizedBox(height: 14),
                          _formSection(
                            title: 'Ảnh và ghi chú',
                            icon: Icons.photo_library_outlined,
                            children: [
                              if (widget.editingLot != null) ...[
                                _label('Ảnh lô nhập hiện có'),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (var i = 0;
                                        i < widget.editingLot!.imageUrls.length;
                                        i++)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: CrabAuthImage(
                                          crabId: widget.editingLot!.id,
                                          index: i,
                                          token: widget.service.token,
                                          fallbackUrl:
                                              widget.editingLot!.imageUrls[i],
                                          proxyUrl: CrabAuthImage.lotProxyUrl(
                                            widget.editingLot!.id,
                                            i,
                                          ),
                                          width: 72,
                                          height: 72,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                              ],
                              _label('Ảnh lô nhập', required: true),
                              _photoPicker(),
                              Text(
                                '$_lotImageCount/$_maxLotImages ảnh',
                                style: TextStyle(
                                    color: DashboardColors.textMuted, fontSize: 12),
                              ),
                              if (_imageLimitMessage != null)
                                Text(_imageLimitMessage!,
                                    style: const TextStyle(
                                        color: DashboardColors.risk, fontSize: 12)),
                              if (_showImageRequired && !_hasLotImage)
                                const Text(
                                  'Vui lòng thêm ít nhất một ảnh lô nhập.',
                                  style: TextStyle(
                                      color: DashboardColors.risk, fontSize: 12),
                                ),
                              const SizedBox(height: 16),
                              _label('Ghi chú'),
                              TextFormField(
                                controller: _notes,
                                maxLines: 3,
                                autovalidateMode:
                                    AutovalidateMode.onUserInteraction,
                                validator: (value) =>
                                    (value ?? '').trim().length > 1000
                                        ? 'Ghi chú không được vượt quá 1.000 ký tự.'
                                        : null,
                                decoration: _dec(hint: '').copyWith(
                                  counterText: '${_notes.text.length}/1000',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _saving || _outcomeUnknown ? null : _requestClose,
                          child: const Text('Hủy'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _canSave ? _save : null,
                          style: FilledButton.styleFrom(
                            backgroundColor: DashboardColors.brand,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(widget.editingLot == null
                                  ? 'Lưu lô nhập'
                                  : 'Lưu thay đổi'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ));
  }

  Widget _formSection({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(icon, size: 20, color: DashboardColors.brand),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: GoogleFonts.beVietnamPro(
              fontSize: 15, fontWeight: FontWeight.w700,
              color: DashboardColors.textPrimary,
            ))),
          ]),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _photoPicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _imagePaths.length; i++)
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(_imagePaths[i]),
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                    ),
                  ),
                  if (widget.editingLot == null)
                    Positioned(
                      bottom: 2,
                      left: 2,
                      child: _uploadingImages.contains(_imagePaths[i])
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : _imageErrors.containsKey(_imagePaths[i])
                              ? InkWell(
                                  onTap: () => _uploadImage(_imagePaths[i]),
                                  child: const Icon(Icons.refresh,
                                      color: Colors.red),
                                )
                              : _uploadedImages.contains(_imagePaths[i])
                                  ? const Icon(Icons.check_circle,
                                      color: Colors.green)
                                  : const SizedBox.shrink(),
                    ),
                  Positioned(
                    top: -6,
                    right: -6,
                    child: InkWell(
                      onTap:
                          _saving || _uploadingImages.contains(_imagePaths[i])
                              ? null
                              : () => _removeImage(_imagePaths[i]),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Colors.black87,
                          shape: BoxShape.circle,
                        ),
                        padding: const EdgeInsets.all(2),
                        child: const Icon(Icons.close,
                            size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            if (_lotImageCount < _maxLotImages)
              InkWell(
                onTap: _saving ? null : _pickImages,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: DashboardColors.lightMint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: DashboardColors.cardBorder),
                  ),
                  child: const Icon(Icons.add_a_photo_outlined,
                      color: DashboardColors.brand),
                ),
              ),
          ],
        ),
        for (final error in _imageErrors.entries)
          Text(
              error.key.split(Platform.pathSeparator).last + ": " + error.value,
              style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 6),
      ],
    );
  }

  Future<void> _pickImages() async {
    final remain = _maxLotImages - _lotImageCount;
    if (remain <= 0) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'jpg',
        'jpeg',
        'png',
        'webp',
        'gif',
        'heic',
        'heif'
      ],
      allowMultiple: true,
    );
    if (result == null) return;
    final added = <String>[];
    String? fileError;
    for (final f in result.files) {
      final path = f.path;
      if (path == null || path.isEmpty) continue;
      if (_imagePaths.contains(path) || added.contains(path)) continue;
      try {
        final size = await File(path).length();
        if (size == 0 || size > 10 * 1024 * 1024) {
          fileError = 'Ảnh ${f.name} phải có dữ liệu và không vượt 10 MB.';
          continue;
        }
      } catch (_) {
        fileError = 'Không đọc được ảnh ${f.name}.';
        continue;
      }
      added.add(path);
      if (added.length >= remain) break;
    }
    if (!mounted) return;
    setState(() {
      _imagePaths.addAll(added);
      if (_hasLotImage) _showImageRequired = false;
      _imageLimitMessage = fileError ??
          (result.files.length > remain
              ? 'Mỗi lô chỉ được chọn tối đa $_maxLotImages ảnh.'
              : null);
    });
    if (widget.editingLot == null) {
      for (final path in added) {
        if (!mounted) break;
        await _uploadImage(path);
      }
    }
  }

  Widget _unit(String text) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Align(
          alignment: Alignment.center,
          widthFactor: 1,
          child: Text(
            text,
            style: GoogleFonts.beVietnamPro(
              color: DashboardColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
}

class _AreaSelectionMenu extends StatefulWidget {
  const _AreaSelectionMenu({
    required this.areas,
    required this.selected,
    required this.unavailable,
    required this.enabled,
    required this.onChange,
  });

  final List<AreaRecord> areas;
  final Set<String> selected;
  final List<String> unavailable;
  final bool enabled;
  final ValueChanged<Set<String>> onChange;

  @override
  State<_AreaSelectionMenu> createState() => _AreaSelectionMenuState();
}

class _AreaSelectionMenuState extends State<_AreaSelectionMenu> {
  String _query = '';

  void _toggle(String id, bool selected) {
    final next = Set<String>.of(widget.selected);
    if (selected) {
      next.add(id);
    } else {
      next.remove(id);
    }
    widget.onChange(next);
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.areas
        .where((area) => area.areaName.toLowerCase().contains(_query))
        .toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        children: [
          TextField(
            enabled: widget.enabled,
            decoration: const InputDecoration(
              hintText: 'Tìm khu vực',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
          ),
          Row(
            children: [
              TextButton(
                onPressed: widget.enabled && widget.areas.isNotEmpty
                    ? () => widget.onChange({
                          ...widget.selected,
                          for (final area in widget.areas)
                            area.id.toLowerCase(),
                        })
                    : null,
                child: const Text('Chọn tất cả'),
              ),
              TextButton(
                onPressed: widget.enabled && widget.selected.isNotEmpty
                    ? () => widget.onChange(<String>{})
                    : null,
                child: const Text('Bỏ chọn tất cả'),
              ),
            ],
          ),
          const Divider(height: 1),
          SizedBox(
            height: 240,
            child: ListView(
              children: [
                for (final area in visible)
                  SizedBox(
                    height: 48,
                    child: CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      value: widget.selected.contains(area.id.toLowerCase()),
                      title: Text(area.areaName),
                      onChanged: widget.enabled
                          ? (value) =>
                              _toggle(area.id.toLowerCase(), value == true)
                          : null,
                    ),
                  ),
                for (final id in widget.unavailable)
                  SizedBox(
                    height: 48,
                    child: CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: Text('Khu không khả dụng: $id'),
                      onChanged:
                          widget.enabled ? (_) => _toggle(id, false) : null,
                    ),
                  ),
                if (visible.isEmpty && widget.unavailable.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Không tìm thấy khu vực'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
