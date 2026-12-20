// WF-01 STEP 06C.5: Manager stocking assignment dialog.
import 'package:flutter/material.dart';

import '../../models/crab_lot_stocking_models.dart';
import '../../models/harvest_assignment.dart';
import '../../models/production_models.dart';
import '../../services/crab_lot_stocking_service.dart';
import '../../utils/crab_lot_stocking_validator.dart';

class CrabLotStockingAssignmentDialog extends StatefulWidget {
  const CrabLotStockingAssignmentDialog({
    super.key,
    required this.service,
    required this.lot,
    required this.areaNames,
  });

  final CrabLotStockingService service;
  final FarmingBatchRecord lot;
  final Map<String, String> areaNames;

  @override
  State<CrabLotStockingAssignmentDialog> createState() =>
      _CrabLotStockingAssignmentDialogState();
}

class _CrabLotStockingAssignmentDialogState
    extends State<CrabLotStockingAssignmentDialog> {
  final _notes = TextEditingController();
  late final CrabLotStockingService _service;
  late final FarmingBatchRecord _lot;
  late final int _generation;
  late final CrabLotStockingState _snapshot;
  late String _area;
  String? _staff;
  List<HarvestAssignmentStaff> _candidates = const [];
  int _lookup = 0;
  bool _loading = true;
  bool _busy = false;
  bool _invalidated = false;
  String? _error;
  int? _capacity;

  @override
  void initState() {
    super.initState();
    _service = widget.service;
    _lot = widget.lot;
    _generation = _service.scopeGeneration;
    _snapshot = _service.stateFor(_lot.id);
    final areas = _lot.plannedAreaQuantities.isEmpty
        ? _lot.farmingAreaIds
        : _lot.farmingAreaIds.where((id) =>
            _lot.plannedAreaQuantities.containsKey(id.toLowerCase())).toList();
    _area = areas.firstWhere(
      (id) => id.toLowerCase() == _service.areaId.toLowerCase(),
      orElse: () => areas.first,
    );
    _invalidated = !_service.canAssignStocking(_lot);
    _service.addListener(_onServiceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _snapshotCurrent) _selectArea(_area);
    });
  }

  bool get _scopeCurrent =>
      mounted &&
      identical(widget.service, _service) &&
      widget.lot.id == _lot.id &&
      _service.isScopeCurrent(_generation);

  bool get _snapshotCurrent =>
      _scopeCurrent &&
      !_invalidated &&
      identical(_service.stateFor(_lot.id), _snapshot) &&
      _service.canAssignStocking(_lot);

  void _onServiceChanged() {
    if (!mounted) return;
    if (!_scopeCurrent || (!_busy && !_snapshotCurrent)) {
      ++_lookup;
      _service.invalidateStaffCandidates(_lot.id);
      setState(() {
        _invalidated = true;
        _loading = false;
        _staff = null;
        _candidates = const [];
      });
    }
  }

  @override
  void didUpdateWidget(covariant CrabLotStockingAssignmentDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    _onServiceChanged();
  }

  Future<void> _selectArea(String? area) async {
    if (_busy || !_snapshotCurrent) return;
    final lookup = ++_lookup;
    _service.invalidateStaffCandidates(_lot.id);
    setState(() {
      _staff = null;
      _candidates = const [];
      _error = null;
      _capacity = null;
      _loading = area != null;
    });
    if (area == null) return;
    try {
      final results = await Future.wait<dynamic>([
        _service.loadStaffCandidates(_lot, farmingAreaId: area,
            expectedScopeGeneration: _generation),
        _service.loadStockingCapacity(_lot, area, expectedScopeGeneration: _generation),
      ]);
      final candidates = results[0] as List<HarvestAssignmentStaff>;
      final capacity = results[1] as int;
      if (!_snapshotCurrent || lookup != _lookup || _area != area) return;
      setState(() {
        _candidates = candidates;
        _capacity = capacity;
        _loading = false;
      });
    } catch (_) {
      if (!_snapshotCurrent || lookup != _lookup || _area != area) return;
      setState(() {
        _loading = false;
        _error = 'Không thể tải nhân viên hoặc sức chứa. Vui lòng tải lại.';
      });
    }
  }

  bool get _canSubmit =>
      !_busy &&
      !_loading &&
      _snapshotCurrent &&
      _capacity != null &&
      _capacity! >= (_snapshot.targetQuantity ?? 0) &&
      _staff != null &&
      _candidates.any((item) => item.id == _staff) &&
      CrabLotStockingValidator.validateNotes(_notes.text) == null;

  Future<void> _submit() async {
    if (!_canSubmit) return;
    final inspection = _snapshot.inspection;
    final report = inspection?.latestReport;
    if (inspection == null || report == null) return;
    final request = AssignCrabLotStockingRequest(
      staffUserId: _staff!,
      farmingAreaId: _area,
      expectedLotVersion: inspection.crabLotConcurrencyVersion,
      notes: _notes.text,
    );
    if (CrabLotStockingValidator.validateAssignRequest(
          lotId: _lot.id,
          request: request,
        ) !=
        null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    CrabLotStockingExecutionResult result;
    try {
      result = await _service.assignStocking(
        _lot,
        request,
        expectedScopeGeneration: _generation,
        expectedInspectionReportId: report.id,
        expectedTargetQuantity: report.actualLiveQuantity,
      );
    } catch (_) {
      result = const CrabLotStockingExecutionResult(
        CrabLotStockingExecutionStatus.uncertain,
        message: 'Chưa xác định kết quả. Không gửi lại thao tác.',
      );
    }
    if (!mounted) return;
    if (!_scopeCurrent || _invalidated) {
      setState(() {
        _busy = false;
        _invalidated = true;
      });
      return;
    }
    // The caller owns authoritative cache synchronization and outcome messaging.
    // Never make a second mutation from this dialog after invocation.
    Navigator.of(context).pop(result);
  }

  List<String> get _executionAreas => _lot.plannedAreaQuantities.isEmpty
      ? _lot.farmingAreaIds
      : _lot.farmingAreaIds.where((id) =>
          _lot.plannedAreaQuantities.containsKey(id.toLowerCase())).toList();

  String _areaLabel(String id) =>
      widget.areaNames[id] ?? widget.areaNames[id.toLowerCase()] ?? id;

  String _staffInitials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
    final words = parts.toList(growable: false);
    if (words.isEmpty) return '?';
    String initial(String word) => word.substring(0, 1).toUpperCase();
    if (words.length == 1) return initial(words.first);
    return '${initial(words.first)}${initial(words.last)}';
  }

  @override
  Widget build(BuildContext context) {
    final report = _snapshot.inspection?.latestReport;
    final enabled = !_busy && _snapshotCurrent;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
        contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(Icons.sailing_rounded, color: colors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Phân công thả cua'),
                  const SizedBox(height: 3),
                  Text(
                    _lot.batchCode,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_invalidated || !_scopeCurrent)
                  const Text(
                    'Phiên làm việc hoặc dữ liệu đã thay đổi. Đóng cửa sổ và tải lại.',
                  )
                else ...[
                  if (report != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: .48),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _lotMetric(
                              context,
                              'Thực nhận',
                              '${report.actualQuantity} con',
                            ),
                          ),
                          Expanded(
                            child: _lotMetric(
                              context,
                              'Cua chết',
                              '${report.actualDeadOnArrival} con',
                            ),
                          ),
                          Expanded(
                            child: _lotMetric(
                              context,
                              'Cần thả',
                              '${report.actualLiveQuantity} con',
                              emphasize: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.location_on_outlined, color: colors.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Khu vực thực hiện',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 2),
                              if (_executionAreas.length == 1)
                                Text(_areaLabel(_area),
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ))
                              else
                                DropdownButton<String>(
                                  isExpanded: true,
                                  value: _area,
                                  items: [
                                    for (final id in _executionAreas)
                                      DropdownMenuItem(value: id, child: Text(_areaLabel(id))),
                                  ],
                                  onChanged: enabled && !_loading ? (id) {
                                    if (id == null || id == _area) return;
                                    setState(() => _area = id);
                                    _selectArea(id);
                                  } : null,
                                ),
                            ],
                          ),
                        ),
                        Icon(Icons.check_circle_rounded,
                            size: 18, color: colors.primary),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_capacity != null && report != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: (_capacity! < report.actualLiveQuantity
                            ? colors.errorContainer : colors.primaryContainer).withValues(alpha: .55),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text('Sức chứa khả dụng: ${_capacity!} hộp',
                                  style: theme.textTheme.titleSmall)),
                              IconButton(
                                tooltip: 'Cập nhật sức chứa',
                                onPressed: enabled && !_loading ? () => _selectArea(_area) : null,
                                icon: const Icon(Icons.refresh_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text('Cần thả: ${report.actualLiveQuantity} con'),
                          Text(_capacity! >= report.actualLiveQuantity
                              ? 'Dự kiến còn: ${_capacity! - report.actualLiveQuantity} hộp'
                              : 'Thiếu ${report.actualLiveQuantity - _capacity!} hộp',
                              style: TextStyle(color: _capacity! < report.actualLiveQuantity
                                  ? colors.error : colors.primary)),
                        ],
                      ),
                    ),
                  if (_loading) const LinearProgressIndicator(),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final canSelect =
                          enabled && !_loading && _candidates.isNotEmpty;
                      HarvestAssignmentStaff? selected;
                      for (final candidate in _candidates) {
                        if (candidate.id == _staff) selected = candidate;
                      }
                      return MenuAnchor(
                        crossAxisUnconstrained: false,
                        alignmentOffset: const Offset(0, 6),
                        style: MenuStyle(
                          minimumSize: WidgetStatePropertyAll(
                            Size(constraints.maxWidth, 0),
                          ),
                          maximumSize: WidgetStatePropertyAll(
                            Size(constraints.maxWidth, 320),
                          ),
                          backgroundColor:
                              WidgetStatePropertyAll(colors.surface),
                          shape: WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                        menuChildren: [
                          for (final item in _candidates)
                            MenuItemButton(
                              onPressed: canSelect
                                  ? () => setState(() {
                                        _staff = item.id;
                                        _error = null;
                                      })
                                  : null,
                              leadingIcon: CircleAvatar(
                                radius: 15,
                                backgroundColor: colors.primaryContainer,
                                child: Text(
                                  _staffInitials(item.fullName),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              child: Text(
                                item.fullName.isEmpty
                                    ? 'Nhân viên'
                                    : item.fullName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        builder: (context, controller, child) => InkWell(
                          borderRadius: BorderRadius.circular(13),
                          onTap: canSelect
                              ? () => controller.isOpen
                                  ? controller.close()
                                  : controller.open()
                              : null,
                          child: InputDecorator(
                            isFocused: controller.isOpen,
                            isEmpty: selected == null,
                            decoration: InputDecoration(
                              label: Text.rich(TextSpan(
                                text: 'Nhân viên phụ trách ',
                                children: [
                                  TextSpan(
                                      text: '*',
                                      style: TextStyle(color: colors.error))
                                ],
                              )),
                              prefixIcon: Icon(Icons.person_outline_rounded,
                                  color: colors.primary),
                              suffixIcon: _loading
                                  ? const Padding(
                                      padding: EdgeInsets.all(14),
                                      child: SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2)),
                                    )
                                  : AnimatedRotation(
                                      turns: controller.isOpen ? 0.5 : 0,
                                      duration:
                                          const Duration(milliseconds: 180),
                                      child: const Icon(
                                          Icons.keyboard_arrow_down_rounded),
                                    ),
                              hintText: _loading
                                  ? 'Đang tải danh sách nhân viên…'
                                  : 'Chọn nhân viên',
                              filled: true,
                              fillColor: colors.surfaceContainerLow,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(13)),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(13),
                                borderSide:
                                    BorderSide(color: colors.outlineVariant),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(13),
                                borderSide: BorderSide(
                                    color: colors.primary, width: 1.7),
                              ),
                            ),
                            child: selected == null
                                ? null
                                : Text(
                                    selected.fullName.isEmpty
                                        ? 'Nhân viên'
                                        : selected.fullName,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (!_loading && _candidates.isEmpty && _error == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 7, left: 4),
                      child: Text(
                        'Không có nhân viên trong khu vực hiện tại.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (_error != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 7, left: 4),
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: enabled && !_loading
                            ? () => _selectArea(_area)
                            : null,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Tải lại danh sách'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: _notes,
                    enabled: enabled,
                    maxLength: CrabLotStockingLimits.maxNotesLength,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Ghi chú',
                      alignLabelWithHint: true,
                      errorText: CrabLotStockingValidator.validateNotes(
                        _notes.text,
                      ),
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                  const Text('Đang xác minh và phân công...'),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: _canSubmit ? _submit : null,
            child: const Text('Xác nhận phân công'),
          ),
        ],
      ),
    );
  }

  Widget _lotMetric(
    BuildContext context,
    String label,
    String value, {
    bool emphasize = false,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            color: emphasize ? colors.primary : colors.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    ++_lookup;
    _service.removeListener(_onServiceChanged);
    if (_service.isScopeCurrent(_generation)) {
      _service.invalidateStaffCandidates(_lot.id);
    }
    _notes.dispose();
    super.dispose();
  }
}
