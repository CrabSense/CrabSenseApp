import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/production_models.dart';
import '../../services/crab_service.dart';
import '../../utils/crab_lot_creation_validator.dart';
import '../../theme/dashboard_theme.dart';

const _conditions = <(String, String, Color)>[
  ('Good', 'Tốt', DashboardColors.healthy),
  ('Average', 'Trung bình', DashboardColors.monitoring),
  ('Problem', 'Có vấn đề', DashboardColors.risk),
];

Future<FarmingBatchRecord?> showCrabLotImportDialog(
  BuildContext context,
  CrabService service,
) async {
  return showDialog<FarmingBatchRecord>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => _CrabLotImportDialog(service: service),
  );
}

class _CrabLotImportDialog extends StatefulWidget {
  const _CrabLotImportDialog({required this.service});

  final CrabService service;

  @override
  State<_CrabLotImportDialog> createState() => _CrabLotImportDialogState();
}

class _CrabLotImportDialogState extends State<_CrabLotImportDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _supplier = TextEditingController();
  final _quantity = TextEditingController();
  final _totalKg = TextEditingController();
  final _minG = TextEditingController(text: '100');
  final _maxG = TextEditingController(text: '150');
  final _price = TextEditingController();
  final _shipping = TextEditingController(text: '0');
  final _other = TextEditingController(text: '0');
  final _dead = TextEditingController(text: '0');
  final _notes = TextEditingController();
  // 2026-12-01 13:52 (+07): khu nhập chọn trong danh sách khu được phân công.
  late final String _boundAreaId;
  late final int _boundScopeGeneration;
  late final CrabService _boundService;
  AreaRecord? _currentArea;

  bool _loadingAreas = true;
  String? _areaLoadError;
  int _areaLoadRequest = 0;
  final _transport = TextEditingController();
  // 2026-12-03 16:20 (+07): nhà cung cấp chọn từ các lô đã nhập (hoặc "Khác" để gõ mới);
  // phương thức vận chuyển chọn từ danh sách cố định.
  static const _otherSupplier = '__other__';
  static const _transports = ['Xe lạnh', 'Xe thường', 'Xe bồn nước', 'Thuyền', 'Khác'];
  late final List<String> _suppliers;
  String? _supplierPick;
  String? _transportPick;

  DateTime _importDate = DateTime.now();
  TimeOfDay _importTime = TimeOfDay.now();
  String _lotCode = '\u0110ang t\u1EA3i...';
  int _lotCodeRequest = 0;
  String _condition = 'Good';
  var _loadingCode = true;
  var _saving = false;
  final _imagePaths = <String>[];

  @override
  void initState() {
    super.initState();
    for (final c in [_quantity, _totalKg, _price, _shipping, _other]) {
      c.addListener(() => setState(() {}));
    }
    _suppliers = {
      for (final l in widget.service.lots)
        if ((l.supplierName ?? '').trim().isNotEmpty) l.supplierName!.trim(),
    }.toList()
      ..sort();
    _boundService = widget.service;
    _boundAreaId = _boundService.farmId;
    _boundScopeGeneration = _boundService.scopeGeneration;
    _loadCurrentArea();
    _refreshCode();
  }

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
    _dead.dispose();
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
      _boundAreaId.trim().isNotEmpty &&
      _currentArea != null &&
      _currentArea!.id.toLowerCase() ==
          _boundAreaId.toLowerCase() &&
      _currentArea!.isEligibleForLotCreation;

  Future<void> _loadCurrentArea() async {
    if (!mounted || _saving) return;

    final request = ++_areaLoadRequest;

    setState(() {
      _loadingAreas = true;
      _areaLoadError = null;
      _currentArea = null;
    });

    try {
      if (!_areaScopeCurrent ||
          _boundAreaId.trim().isEmpty) {
        throw StateError('Dashboard area scope changed.');
      }

      final areas = await _boundService.fetchEligibleLotAreas();

      if (!mounted || request != _areaLoadRequest) return;

      if (!_areaScopeCurrent) {
        throw StateError('Dashboard area scope changed.');
      }

      AreaRecord? current;

      for (final area in areas) {
        if (area.id.toLowerCase() ==
            _boundAreaId.toLowerCase()) {
          current = area;
          break;
        }
      }

      setState(() {
        _currentArea = current;
        _loadingAreas = false;

        if (current == null) {
          _areaLoadError =
              'Khu nu\u00F4i hi\u1EC7n t\u1EA1i kh\u00F4ng \u0111\u1EE7 \u0111i\u1EC1u ki\u1EC7n nh\u1EADp l\u00F4.';
        }
      });
    } catch (_) {
      if (!mounted || request != _areaLoadRequest) return;

      setState(() {
        _loadingAreas = false;
        _currentArea = null;
        _areaLoadError =
            'Kh\u00F4ng x\u00E1c minh \u0111\u01B0\u1EE3c khu nu\u00F4i hi\u1EC7n t\u1EA1i.';
      });
    }
  }

  Widget _buildCurrentAreaField() {
    final scopeChanged = !_areaScopeCurrent;

    final areaName = _currentArea?.areaName ??
        '\u0110ang x\u00E1c minh...';

    final error = scopeChanged
        ? 'Khu nu\u00F4i \u0111\u00E3 thay \u0111\u1ED5i. Vui l\u00F2ng m\u1EDF l\u1EA1i h\u1ED9p tho\u1EA1i.'
        : _areaLoadError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InputDecorator(
          decoration: _dec(hint: ''),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  scopeChanged
                      ? 'Khu nu\u00F4i \u0111\u00E3 thay \u0111\u1ED5i'
                      : _loadingAreas
                          ? '\u0110ang x\u00E1c minh...'
                          : _currentArea == null
                              ? 'Kh\u00F4ng kh\u1EA3 d\u1EE5ng'
                              : areaName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.beVietnamPro(
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_loadingAreas)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                )
              else
                const Icon(
                  Icons.lock_outline,
                  size: 16,
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          error ??
              'Theo khu nu\u00F4i \u0111ang l\u00E0m vi\u1EC7c.',
          style: GoogleFonts.beVietnamPro(
            fontSize: 12,
            color: error == null
                ? DashboardColors.textMuted
                : DashboardColors.risk,
          ),
        ),
        if (!_loadingAreas &&
            error != null &&
            !scopeChanged)
          TextButton(
            onPressed: _saving ? null : _loadCurrentArea,
            child: const Text('Th\u1EED l\u1EA1i'),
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

  double? _parseNum(String raw) =>
      CrabLotCreationValidator.parseDecimal(raw);

  int? _parseInt(String raw) =>
      CrabLotCreationValidator.parseInteger(raw);

  int get _qty => _parseInt(_quantity.text) ?? 0;
  double? get _kg => _parseNum(_totalKg.text);
  double? get _unitPrice => _parseNum(_price.text);
  double get _ship => _parseNum(_shipping.text) ?? 0;
  double get _otherCost => _parseNum(_other.text) ?? 0;

  double? get _avgGram {
    final kg = _kg;
    if (kg == null || kg <= 0 || _qty <= 0) return null;
    final value = kg * 1000 / _qty;
    return value.isFinite ? value : null;
  }

  double? get _crabCost {
    final kg = _kg;
    final price = _unitPrice;
    if (kg == null || kg <= 0 || price == null || price < 0) {
      return null;
    }
    final value = price * kg;
    return value.isFinite ? value : null;
  }

  double? get _totalCost {
    final crab = _crabCost;
    if (crab == null && _ship == 0 && _otherCost == 0) return null;
    final value = (crab ?? 0) + _ship + _otherCost;
    return value.isFinite ? value : null;
  }

  String _vnd(double? v) {
    if (v == null || !v.isFinite) return '\u2014';
    final s = v.round().abs().toString();
    final buf = StringBuffer();
    if (v < 0) buf.write('-');
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return '$buf VNĐ';
  }

  InputDecoration _dec({required String hint, Widget? suffix, String? prefix}) =>
      InputDecoration(
        hintText: hint,
        prefixText: prefix,
        hintStyle: GoogleFonts.beVietnamPro(
          color: DashboardColors.textMuted.withValues(alpha: 0.7),
          fontSize: 14,
        ),
        filled: true,
        fillColor: DashboardColors.lightMint,
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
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
          borderSide: const BorderSide(color: DashboardColors.brand, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: DashboardColors.risk),
        ),
      );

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

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _importDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (!mounted || picked == null || _saving) return;
    setState(() {
      _importDate = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _importTime.hour,
        _importTime.minute,
      );
    });
    await _refreshCode();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _importTime,
    );
    if (!mounted || picked == null || _saving) return;
    setState(() {
      _importTime = picked;
      _importDate = DateTime(
        _importDate.year,
        _importDate.month,
        _importDate.day,
        picked.hour,
        picked.minute,
      );
    });
    _refreshCode();
  }

  Future<void> _save() async {
    if (_saving) return;

    if (!_canSubmitAreas) {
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

    final qty = _qty;
    final dead = _parseInt(_dead.text) ?? 0;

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
    final extra = <String>[
      if (_transport.text.trim().isNotEmpty)
        'Phương thức: ${_transport.text.trim()}',
    ];
    final noteParts = <String>[
      if (_notes.text.trim().isNotEmpty) _notes.text.trim(),
      ...extra,
    ];
    final lot = await widget.service.importLot(
      name: _name.text.trim(),
      importDate: _effectiveImportDate,
      quantity: qty,
      supplierName: _supplier.text.trim(),
      totalWeightKg: _kg,
      weightMinGram: _parseNum(_minG.text),
      weightMaxGram: _parseNum(_maxG.text),
      unitPriceVndPerKg: _unitPrice,
      shippingCostVnd: _parseNum(_shipping.text),
      otherCostVnd: _parseNum(_other.text),
      condition: _condition,
      deadOnArrival: dead,
      notes: noteParts.isEmpty ? null : noteParts.join('\n'),
      imagePaths: _imagePaths,
      farmingAreaId: _boundAreaId,
    );
    if (!mounted) return;
    if (lot == null) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.service.error ?? 'Không nhập được lô')),
      );
      return;
    }
    Navigator.pop(context, lot);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: DashboardColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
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
                          'Nhập lô cua mới',
                          style: GoogleFonts.beVietnamPro(
                            color: DashboardColors.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Khai báo thông tin nhập lô. Lô cua sẽ chờ kiểm tra chất lượng sau khi lưu.',
                          style: GoogleFonts.beVietnamPro(
                            color: DashboardColors.textMuted,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: Icon(Icons.close, color: DashboardColors.textMuted),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _label('M\u00E3 l\u00F4 d\u1EF1 ki\u1EBFn'),
                      InputDecorator(
                        decoration: _dec(
                          hint: 'T\u1EF1 c\u1EA5p khi l\u01B0u',
                          suffix: _loadingCode
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                )
                              : Icon(
                                  Icons.lock_outline,
                                  color: DashboardColors.textMuted.withValues(alpha: 0.6),
                                ),
                        ),
                        child: Text(
                          _lotCode,
                          style: GoogleFonts.beVietnamPro(
                            color: DashboardColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'M\u00E3 ch\u00EDnh th\u1EE9c s\u1EBD \u0111\u01B0\u1EE3c c\u1EA5p khi l\u01B0u l\u00F4.',
                        style: GoogleFonts.beVietnamPro(
                          color: DashboardColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _label('Tên lô', required: true),
                      TextFormField(
                        controller: _name,
                        decoration: _dec(hint: 'Lô cua tháng 9'),
                        validator: CrabLotCreationValidator.validateName,
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, c) {
                          final two = c.maxWidth > 420;
                          final date = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('Ngày nhập', required: true),
                              InkWell(
                                onTap: _saving ? null : _pickDate,
                                borderRadius: BorderRadius.circular(12),
                                child: InputDecorator(
                                  decoration: _dec(
                                    hint: _dateLabel(_importDate),
                                    suffix: Icon(
                                      Icons.calendar_today_outlined,
                                      color: DashboardColors.textMuted.withValues(alpha: 0.7),
                                      size: 18,
                                    ),
                                  ),
                                  child: Text(
                                    _dateLabel(_importDate),
                                    style: GoogleFonts.beVietnamPro(
                                      color: DashboardColors.textPrimary,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                          final supplier = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('Nhà cung cấp'),
                              DropdownButtonFormField<String>(
                                initialValue: _supplierPick,
                                isExpanded: true,
                                decoration: _dec(hint: 'Chọn nhà cung cấp'),
                                items: [
                                  for (final n in _suppliers) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis)),
                                  const DropdownMenuItem(value: _otherSupplier, child: Text('Khác (nhập mới)…')),
                                ],
                                onChanged: (v) => setState(() {
                                  _supplierPick = v;
                                  _supplier.text = v == _otherSupplier ? '' : (v ?? '');
                                }),
                              ),
                              if (_supplierPick == _otherSupplier) ...[
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _supplier,
                                  decoration: _dec(hint: 'Tên nhà cung cấp mới'),
                                ),
                              ],
                            ],
                          );
                          if (!two) {
                            return Column(
                              children: [date, const SizedBox(height: 16), supplier],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: date),
                              const SizedBox(width: 12),
                              Expanded(child: supplier),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, c) {
                          final time = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('Giờ nhập'),
                              InkWell(
                                onTap: _saving ? null : _pickTime,
                                borderRadius: BorderRadius.circular(12),
                                child: InputDecorator(
                                  decoration: _dec(
                                    hint: _importTime.format(context),
                                    suffix: Icon(
                                      Icons.schedule_outlined,
                                      color: DashboardColors.textMuted.withValues(alpha: 0.7),
                                      size: 18,
                                    ),
                                  ),
                                  child: Text(
                                    _importTime.format(context),
                                    style: GoogleFonts.beVietnamPro(
                                      color: DashboardColors.textPrimary,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                          final area = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('Khu vực nhập', required: true),
                              _buildCurrentAreaField(),
                            ],
                          );
                          if (c.maxWidth <= 420) {
                            return Column(children: [time, const SizedBox(height: 16), area]);
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: time),
                              const SizedBox(width: 12),
                              Expanded(child: area),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      _label('Phương thức vận chuyển'),
                      DropdownButtonFormField<String>(
                        initialValue: _transportPick,
                        isExpanded: true,
                        decoration: _dec(hint: 'Chọn phương thức'),
                        items: [for (final t in _transports) DropdownMenuItem(value: t, child: Text(t))],
                        onChanged: (v) => setState(() {
                          _transportPick = v;
                          _transport.text = v ?? '';
                        }),
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, c) {
                          final qty = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('Số lượng cua', required: true),
                              TextFormField(
                                controller: _quantity,
                                keyboardType: TextInputType.number,
                                decoration: _dec(hint: '100', suffix: _unit('con')),
                                validator:
                                    CrabLotCreationValidator.validateQuantity,
                              ),
                            ],
                          );
                          final kg = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('Tổng trọng lượng'),
                              TextFormField(
                                controller: _totalKg,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: _dec(hint: '12.5', suffix: _unit('kg')),
                                validator:
                                    CrabLotCreationValidator.validateTotalWeight,
                              ),
                            ],
                          );
                          if (c.maxWidth <= 420) {
                            return Column(children: [qty, const SizedBox(height: 16), kg]);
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
                      if (_avgGram != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Trọng lượng trung bình: ${_avgGram!.toStringAsFixed(0)} g/con',
                          style: GoogleFonts.beVietnamPro(
                            color: DashboardColors.cyan,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      _label('Khoảng trọng lượng'),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _minG,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _dec(hint: '100', suffix: _unit('g')),
                              validator: (v) =>
                                  CrabLotCreationValidator.validateIndividualWeight(
                                v,
                                fieldLabel: 'Trọng lượng tối thiểu',
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              '→',
                              style: GoogleFonts.beVietnamPro(
                                color: DashboardColors.textMuted,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextFormField(
                              controller: _maxG,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _dec(hint: '150', suffix: _unit('g')),
                              validator: (v) =>
                                  CrabLotCreationValidator.validateWeightRange(
                                _minG.text,
                                v,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Divider(color: DashboardColors.cardBorder),
                      const SizedBox(height: 16),
                      _label('Giá nhập'),
                      TextFormField(
                        controller: _price,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: _dec(hint: '180000', suffix: _unit('VNĐ/kg')),
                        validator: (v) => CrabLotCreationValidator.validateCost(
                          v,
                          fieldLabel: 'Giá nhập',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _label('Chi phí vận chuyển'),
                                TextFormField(
                                  controller: _shipping,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: _dec(hint: '100000', suffix: _unit('VNĐ')),
                                  validator: (v) =>
                                      CrabLotCreationValidator.validateCost(
                                    v,
                                    fieldLabel: 'Chi phí vận chuyển',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _label('Chi phí khác'),
                                TextFormField(
                                  controller: _other,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: _dec(hint: '0', suffix: _unit('VNĐ')),
                                  validator: (v) =>
                                      CrabLotCreationValidator.validateCost(
                                    v,
                                    fieldLabel: 'Chi phí khác',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (_totalCost != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: DashboardColors.darkNavy.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: DashboardColors.cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Tiền cua: ${_vnd(_crabCost)}',
                                style: GoogleFonts.beVietnamPro(
                                  color: DashboardColors.textMuted,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Tổng chi phí: ${_vnd(_totalCost)}',
                                style: GoogleFonts.beVietnamPro(
                                  color: DashboardColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Divider(color: DashboardColors.cardBorder),
                      const SizedBox(height: 16),
                      _label('Tình trạng khai báo ban đầu'),
                      DropdownButtonFormField<String>(
                        initialValue: _condition,
                        dropdownColor: DashboardColors.card,
                        decoration: _dec(hint: 'Tốt'),
                        items: [
                          for (final item in _conditions)
                            DropdownMenuItem(
                              value: item.$1,
                              child: Text(
                                item.$2,
                                style: GoogleFonts.beVietnamPro(color: item.$3),
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _condition = v);
                        },
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Thông tin khai báo, chưa phải kết quả kiểm tra chất lượng.',
                        style: GoogleFonts.beVietnamPro(
                          color: DashboardColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _label('Số cua chết khi nhập'),
                      TextFormField(
                        controller: _dead,
                        keyboardType: TextInputType.number,
                         validator: (v) =>
                             CrabLotCreationValidator.validateDeadOnArrival(
                           v,
                           _qty,
                         ),
                        decoration: _dec(hint: '0', suffix: _unit('con')),
                      ),
                      const SizedBox(height: 16),
                      _label('Ảnh lô nhập'),
                      _photoPicker(),
                      const SizedBox(height: 16),
                      _label('Ghi chú'),
                      TextFormField(
                        controller: _notes,
                        maxLines: 3,
                        decoration: _dec(hint: 'Một số cua bị yếu sau vận chuyển.'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed:
                          _saving || !_canSubmitAreas ? null : _save,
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
                          : const Text('Lưu lô nhập'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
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
                  Positioned(
                    top: -6,
                    right: -6,
                    child: InkWell(
                      onTap: _saving
                          ? null
                          : () => setState(() => _imagePaths.removeAt(i)),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Colors.black87,
                          shape: BoxShape.circle,
                        ),
                        padding: const EdgeInsets.all(2),
                        child: const Icon(Icons.close, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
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
                child: const Icon(Icons.add_a_photo_outlined, color: DashboardColors.brand),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Ảnh lưu Google Drive: CrabSense / CrabLots / mã đợt.',
          style: GoogleFonts.beVietnamPro(
            color: DashboardColors.textMuted,
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  Future<void> _pickImages() async {
    final remain = 10 - _imagePaths.length;
    if (remain <= 0) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif'],
      allowMultiple: true,
    );
    if (result == null) return;
    final added = <String>[];
    for (final f in result.files) {
      final path = f.path;
      if (path == null || path.isEmpty) continue;
      if (_imagePaths.contains(path) || added.contains(path)) continue;
      added.add(path);
      if (added.length >= remain) break;
    }
    if (added.isEmpty) return;
    setState(() => _imagePaths.addAll(added));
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
