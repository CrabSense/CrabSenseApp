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
  late final List<String> _areas;
  String? _area;
  String? _staff;
  List<HarvestAssignmentStaff> _candidates = const [];
  int _lookup = 0;
  bool _loading = false;
  bool _busy = false;
  bool _invalidated = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = widget.service;
    _lot = widget.lot;
    _generation = _service.scopeGeneration;
    _snapshot = _service.stateFor(_lot.id);
    _areas = List<String>.unmodifiable(_lot.farmingAreaIds);
    _invalidated = !_service.canAssignStocking(_lot);
    _service.addListener(_onServiceChanged);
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
      _area = area;
      _staff = null;
      _candidates = const [];
      _error = null;
      _loading = area != null;
    });
    if (area == null) return;
    try {
      final candidates = await _service.loadStaffCandidates(
        _lot,
        farmingAreaId: area,
        expectedScopeGeneration: _generation,
      );
      if (!_snapshotCurrent || lookup != _lookup || _area != area) return;
      setState(() {
        _candidates = candidates;
        _loading = false;
      });
    } catch (_) {
      if (!_snapshotCurrent || lookup != _lookup || _area != area) return;
      setState(() {
        _loading = false;
        _error = 'Không thể tải danh sách nhân viên. Vui lòng tải lại.';
      });
    }
  }

  bool get _canSubmit =>
      !_busy &&
      !_loading &&
      _snapshotCurrent &&
      _area != null &&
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
      farmingAreaId: _area!,
      expectedLotVersion: inspection.crabLotConcurrencyVersion,
      notes: _notes.text,
    );
    if (CrabLotStockingValidator.validateAssignRequest(
          lotId: _lot.id,
          request: request,
        ) !=
        null)
      return;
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

  String _areaLabel(String id) =>
      widget.areaNames[id] ?? widget.areaNames[id.toLowerCase()] ?? id;

  @override
  Widget build(BuildContext context) {
    final report = _snapshot.inspection?.latestReport;
    final enabled = !_busy && _snapshotCurrent;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Phân công thả cua'),
        content: SizedBox(
          width: 480,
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
                  Text('Mã lô: ${_lot.batchCode}'),
                  if (report != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Thực nhận: ${report.actualQuantity} • Cua chết: ${report.actualDeadOnArrival}',
                    ),
                    Text(
                      'Số cua cần thả: ${report.actualLiveQuantity}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text('Khu vực thực hiện *'),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: _area,
                    hint: const Text('Chọn khu vực'),
                    items: _areas
                        .map(
                          (id) => DropdownMenuItem(
                            value: id,
                            child: Text(
                              _areaLabel(id),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: enabled ? _selectArea : null,
                  ),
                  const SizedBox(height: 12),
                  const Text('Nhân viên phụ trách *'),
                  if (_loading) const LinearProgressIndicator(),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: _staff,
                    hint: const Text('Chọn nhân viên'),
                    items: _candidates
                        .map(
                          (item) => DropdownMenuItem(
                            value: item.id,
                            child: Text(
                              item.fullName.isEmpty ? item.id : item.fullName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: enabled && !_loading && _candidates.isNotEmpty
                        ? (value) => setState(() => _staff = value)
                        : null,
                  ),
                  if (_area != null &&
                      !_loading &&
                      _candidates.isEmpty &&
                      _error == null)
                    const Text('Không có nhân viên trong khu vực đã chọn.'),
                  if (_error != null) ...[
                    Text(_error!, style: TextStyle(color: colors.error)),
                    TextButton(
                      onPressed: enabled && !_loading
                          ? () => _selectArea(_area)
                          : null,
                      child: const Text('Tải lại danh sách'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notes,
                    enabled: enabled,
                    maxLength: CrabLotStockingLimits.maxNotesLength,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Ghi chú (không bắt buộc)',
                      border: const OutlineInputBorder(),
                      errorText: CrabLotStockingValidator.validateNotes(
                        _notes.text,
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const Text(
                    'Hệ thống kiểm tra sức chứa khi xác nhận. Thao tác phân công không giữ chỗ hộp.',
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
