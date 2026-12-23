import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../widgets/lot/soft_delete_lot_dialog.dart';

import '../../models/crab_lot_status.dart';
import '../../models/production_models.dart';
import '../../navigation/app_route.dart';
import '../../services/crab_lot_inbound_service.dart';
import '../../services/crab_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/app_formatters.dart';
import '../../widgets/crab/crab_auth_image.dart';
import '../../widgets/crab/crab_bulk_add_dialog.dart';
import '../../widgets/crab/crab_lot_import_dialog.dart';
import '../../widgets/lot/crab_lot_inbound_detail_panel.dart';
import '../../widgets/lot/crab_lot_inspection_section.dart';
import '../../widgets/lot/crab_lot_inbound_table.dart';
import '../../widgets/shared/mgmt_ui.dart';

class CrabLotInboundPage extends StatefulWidget {
  const CrabLotInboundPage({
    super.key,
    required this.service,
    required this.crabService,
    this.onNavigate,
    this.onOpenDetail,
    this.inspectionReviewLotId,
    this.inspectionReviewRequestId = 0,
    this.onInspectionReviewOpened,
  });

  final CrabLotInboundService service;
  final CrabService crabService;
  final void Function(AppRoute route)? onNavigate;
  final void Function(FarmingBatchRecord lot)? onOpenDetail;
  final String? inspectionReviewLotId;
  final int inspectionReviewRequestId;
  final ValueChanged<int>? onInspectionReviewOpened;

  @override
  State<CrabLotInboundPage> createState() => _CrabLotInboundPageState();
}

class _CrabLotInboundPageState extends State<CrabLotInboundPage> {
  final _pageContentKey = GlobalKey();
  final _searchCtrl = TextEditingController();
  final _supplierSearchCtrl = TextEditingController();
  final _checked = <String>{};
  final _inspectionKpiRequestedLotIds = <String>{};
  final _staffInspectionLotIds = <String>{};
  OverlayEntry? _detailPanelEntry;
  OverlayEntry? _supplierPanelEntry;
  Timer? _staffInspectionPollTimer;
  bool _detailPanelHiddenForDialog = false;
  bool _inspectionKpiReadsRunning = false;
  bool _staffInspectionPollRunning = false;
  int _inspectionKpiScopeGeneration = -1;
  String? _selectedId;
  bool _openingInspectionNotification = false;
  int _handledInspectionReviewRequestId = 0;

  CrabLotInboundService get _svc => widget.service;

  @override
  void initState() {
    super.initState();
    _svc.addListener(_onUpdate);
    widget.crabService.addListener(_onUpdate);
    _searchCtrl.text = _svc.search;
    _staffInspectionPollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refreshStaffInspectionUpdates(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_svc.lots.isEmpty && !_svc.loading) _svc.load();
      _tryOpenInspectionReviewNotification();
    });
  }

  @override
  void didUpdateWidget(covariant CrabLotInboundPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.inspectionReviewRequestId !=
        widget.inspectionReviewRequestId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tryOpenInspectionReviewNotification();
      });
    }
  }

  @override
  void dispose() {
    _detailPanelEntry?.remove();
    _detailPanelEntry = null;
    _supplierPanelEntry?.remove();
    _supplierPanelEntry = null;
    _staffInspectionPollTimer?.cancel();
    _staffInspectionPollTimer = null;
    _svc.removeListener(_onUpdate);
    widget.crabService.removeListener(_onUpdate);
    _searchCtrl.dispose();
    _supplierSearchCtrl.dispose();
    super.dispose();
  }

  void _onUpdate() {
    if (!mounted) return;
    if (_searchCtrl.text != _svc.search) _searchCtrl.text = _svc.search;
    _queueInspectionKpiReads();
    _trackStaffInspectionLots();
    _detailPanelEntry?.markNeedsBuild();
    _supplierPanelEntry?.markNeedsBuild();
    setState(() {});
    _tryOpenInspectionReviewNotification();
  }

  Future<void> _tryOpenInspectionReviewNotification() async {
    final requestId = widget.inspectionReviewRequestId;
    final lotId = widget.inspectionReviewLotId;
    if (lotId == null ||
        lotId.isEmpty ||
        requestId == 0 ||
        requestId == _handledInspectionReviewRequestId ||
        _openingInspectionNotification ||
        _svc.loading) {
      return;
    }

    _openingInspectionNotification = true;
    try {
      var lot = _svc.findById(lotId);
      lot ??= await _svc.refreshOne(lotId);
      if (!mounted) return;
      if (lot == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Không thể mở lô từ thông báo. Hãy chọn đúng khu nuôi rồi thử lại.',
            ),
          ),
        );
        _handledInspectionReviewRequestId = requestId;
        widget.onInspectionReviewOpened?.call(requestId);
        return;
      }

      await _svc.loadInspectionDetails(lot.id, force: true);
      if (!mounted) return;
      _handledInspectionReviewRequestId = requestId;
      _openDetailPanel(lot, initialTabIndex: 1);
      widget.onInspectionReviewOpened?.call(requestId);
    } finally {
      _openingInspectionNotification = false;
    }
  }

  void _trackStaffInspectionLots() {
    for (final lot in _svc.lots) {
      if (!_svc.canManageLot(lot) ||
          lot.workflowStatus != CrabLotWorkflowStatus.pending) {
        continue;
      }

      final state = _svc.inspectionStateFor(lot.id);
      final assignment = state.details?.assignment ??
          state.confirmedStaffAssignment?.assignment;

      if (assignment?.inspectionMode == 'StaffInspection' &&
          assignment?.status == 'Assigned') {
        _staffInspectionLotIds.add(lot.id);
      }
    }
  }

  Future<void> _refreshStaffInspectionUpdates() async {
    if (!mounted || _staffInspectionPollRunning || _svc.loading) return;

    _trackStaffInspectionLots();
    _staffInspectionLotIds.removeWhere((lotId) {
      final lot = _svc.findById(lotId);
      return lot == null ||
          !_svc.canManageLot(lot) ||
          lot.workflowStatus != CrabLotWorkflowStatus.pending;
    });

    if (_staffInspectionLotIds.isEmpty) return;

    _staffInspectionPollRunning = true;
    final generation = _svc.inspectionScopeGeneration;
    final lotIds = _staffInspectionLotIds.toList(growable: false);

    try {
      for (var offset = 0; offset < lotIds.length; offset += 4) {
        if (!mounted || !_svc.isInspectionScopeCurrent(generation)) break;

        final end = (offset + 4).clamp(0, lotIds.length).toInt();
        final group = lotIds.sublist(offset, end);
        final details = await Future.wait(
          group.map((lotId) => _svc.loadInspectionDetails(lotId, force: true)),
        );

        if (!mounted || !_svc.isInspectionScopeCurrent(generation)) break;

        for (var index = 0; index < group.length; index++) {
          if (details[index]?.latestReport?.isAccepted == true) {
            await _svc.refreshOne(group[index]);
            _staffInspectionLotIds.remove(group[index]);
          }
        }
      }
    } finally {
      _staffInspectionPollRunning = false;
    }
  }

  void _queueInspectionKpiReads() {
    final generation = _svc.inspectionScopeGeneration;
    if (_inspectionKpiScopeGeneration != generation) {
      _inspectionKpiScopeGeneration = generation;
      _inspectionKpiRequestedLotIds.clear();
    }
    if (_inspectionKpiReadsRunning) return;

    final lotsToRead = _svc.lots
        .where(_svc.canManageLot)
        .where((lot) =>
            !_inspectionKpiRequestedLotIds.contains(lot.id) &&
            _svc.inspectionStateFor(lot.id).status ==
                CrabLotInspectionLoadStatus.notLoaded)
        .toList();
    if (lotsToRead.isEmpty) return;

    _inspectionKpiRequestedLotIds.addAll(lotsToRead.map((lot) => lot.id));
    _inspectionKpiReadsRunning = true;
    () async {
      try {
        for (var offset = 0; offset < lotsToRead.length; offset += 4) {
          if (!mounted || !_svc.isInspectionScopeCurrent(generation)) break;
          final end = (offset + 4).clamp(0, lotsToRead.length).toInt();
          final group = lotsToRead.sublist(offset, end);
          await Future.wait(
            group.map((lot) => _svc.loadInspectionDetails(lot.id)),
          );
        }
      } finally {
        _inspectionKpiReadsRunning = false;
        if (mounted) {
          setState(() {});
          _queueInspectionKpiReads();
        }
      }
    }();
  }

  int get _actualLiveCrabTotal => _svc.lots.fold<int>(0, (total, lot) {
        if (!_svc.canManageLot(lot)) return total;
        return total +
            (_actualLiveQuantity(_svc.inspectionStateFor(lot.id)) ?? 0);
      });

  int? _actualLiveQuantity(CrabLotInspectionState state) =>
      state.details?.latestReport?.actualLiveQuantity ??
      state.confirmedStaffAssignment?.latestReport?.actualLiveQuantity ??
      state.confirmedResponse?.actualLiveQuantity;

  void _openDetailPanel(
    FarmingBatchRecord lot, {
    int initialTabIndex = 0,
  }) {
    _closeSupplierPanel();
    _detailPanelEntry?.remove();
    _detailPanelEntry = null;
    _detailPanelHiddenForDialog = false;
    setState(() => _selectedId = lot.id);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pageContentKey.currentContext == null) return;
      final overlay = Overlay.of(context, rootOverlay: true);
      _detailPanelEntry = OverlayEntry(
        builder: (overlayContext) {
          final screenSize = MediaQuery.sizeOf(overlayContext);
          final pageBox = _pageContentKey.currentContext?.findRenderObject();
          final overlayBox = overlay.context.findRenderObject();
          var right = 22.0;
          var panelWidth =
              (screenSize.width - 342).clamp(0.0, 620.0).toDouble();
          if (pageBox is RenderBox && overlayBox is RenderBox) {
            final pageOrigin = pageBox.localToGlobal(
              Offset.zero,
              ancestor: overlayBox,
            );
            right = overlayBox.size.width -
                (pageOrigin.dx + pageBox.size.width - 22);
            final contentWidth = pageBox.size.width - 44;
            panelWidth = contentWidth < 320
                ? contentWidth
                : (contentWidth * 0.48).clamp(320.0, 620.0).toDouble();
          }
          final currentLot = _svc.findById(lot.id) ?? lot;
          return Offstage(
            offstage: _detailPanelHiddenForDialog,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _closeDetailPanel,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.12),
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  right: right,
                  bottom: 12,
                  width: panelWidth,
                  child: Material(
                    color: Colors.transparent,
                    child: _detailPanel(
                      currentLot,
                      initialTabIndex: initialTabIndex,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
      overlay.insert(_detailPanelEntry!);
    });
  }

  void _closeDetailPanel() {
    _detailPanelEntry?.remove();
    _detailPanelEntry = null;
    _detailPanelHiddenForDialog = false;
    if (mounted && _selectedId != null) {
      setState(() => _selectedId = null);
    }
  }

  void _openSupplierPanel() {
    _closeDetailPanel();
    _supplierSearchCtrl.clear();
    _supplierPanelEntry?.remove();
    _supplierPanelEntry = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pageContentKey.currentContext == null) return;
      final overlay = Overlay.of(context, rootOverlay: true);
      _supplierPanelEntry = OverlayEntry(
        builder: (overlayContext) {
          final screenSize = MediaQuery.sizeOf(overlayContext);
          final pageBox = _pageContentKey.currentContext?.findRenderObject();
          final overlayBox = overlay.context.findRenderObject();
          var right = 22.0;
          var panelWidth =
              (screenSize.width - 342).clamp(0.0, 620.0).toDouble();
          if (pageBox is RenderBox && overlayBox is RenderBox) {
            final pageOrigin = pageBox.localToGlobal(
              Offset.zero,
              ancestor: overlayBox,
            );
            right = overlayBox.size.width -
                (pageOrigin.dx + pageBox.size.width - 22);
            final contentWidth = pageBox.size.width - 44;
            panelWidth = contentWidth < 320
                ? contentWidth
                : (contentWidth * 0.48).clamp(320.0, 620.0).toDouble();
          }
          final query = _supplierSearchCtrl.text.trim().toLowerCase();
          final suppliers = _svc.supplierOptions
              .where((name) => name.toLowerCase().contains(query))
              .toList();
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeSupplierPanel,
                  child:
                      ColoredBox(color: Colors.black.withValues(alpha: 0.12)),
                ),
              ),
              Positioned(
                top: 16,
                right: right,
                bottom: 12,
                width: panelWidth,
                child: Material(
                  color: Colors.transparent,
                  child: _supplierPanel(suppliers),
                ),
              ),
            ],
          );
        },
      );
      overlay.insert(_supplierPanelEntry!);
    });
  }

  void _closeSupplierPanel() {
    _supplierPanelEntry?.remove();
    _supplierPanelEntry = null;
  }

  Widget _supplierPanel(List<String> suppliers) {
    return Container(
      decoration: mgmtCardDeco(radius: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
            child: Row(
              children: [
                Text(
                  'NHÀ CUNG CẤP',
                  style: bvText(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: DashboardColors.textMuted,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Đóng',
                  onPressed: _closeSupplierPanel,
                  icon: Icon(Icons.close_rounded,
                      size: 18, color: DashboardColors.textMuted),
                  splashRadius: 16,
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: DashboardColors.mint),
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              controller: _supplierSearchCtrl,
              onChanged: (_) => _supplierPanelEntry?.markNeedsBuild(),
              decoration: InputDecoration(
                hintText: 'Tìm nhà cung cấp...',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                _supplierTile('Tất cả nhà cung cấp', null),
                if (suppliers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Không tìm thấy nhà cung cấp.',
                      textAlign: TextAlign.center,
                      style: bvText(color: DashboardColors.textMuted),
                    ),
                  ),
                for (final name in suppliers) _supplierTile(name, name),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _supplierTile(String title, String? supplier) {
    final isSelected = _svc.supplierFilter == (supplier ?? '');
    final count = supplier == null
        ? _svc.lots.length
        : _svc.lots.where((lot) => lot.supplierName?.trim() == supplier).length;
    return Material(
      color: Colors.transparent,
      child: ListTile(
        dense: true,
        selected: isSelected,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Text('$count lô'),
        onTap: () {
          _svc.setSupplierFilter(supplier ?? '');
          _closeSupplierPanel();
        },
      ),
    );
  }

  void _setDetailPanelHiddenForDialog(bool hidden) {
    if (hidden) {
      _detailPanelHiddenForDialog = true;
      _detailPanelEntry?.markNeedsBuild();
      return;
    }

    // Inspection dialog has finished: close the detail panel instead of
    // restoring it over the lot list.
    _closeDetailPanel();
  }

  Future<T?> _showDialogWithDetailPanelHidden<T>(
    Future<T?> Function() showDialog,
  ) async {
    final restoreDetailPanel =
        _detailPanelEntry != null && !_detailPanelHiddenForDialog;
    try {
      if (restoreDetailPanel) {
        _setDetailPanelHiddenForDialog(true);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return null;
      }
      return await showDialog();
    } finally {
      if (restoreDetailPanel && mounted) {
        _setDetailPanelHiddenForDialog(false);
      }
    }
  }

  List<FarmingBatchRecord> get _filtered {
    return _svc.filtered;
  }

  List<FarmingBatchRecord> get _paged {
    final list = _filtered;
    final start = _svc.currentPage * _svc.pageSize;
    if (start >= list.length) return const [];
    return list.sublist(
      start,
      (start + _svc.pageSize).clamp(0, list.length),
    );
  }

  FarmingBatchRecord? get _selected {
    final id = _selectedId;
    if (id == null) return null;
    for (final lot in _svc.lots) {
      if (lot.id == id) return lot;
    }
    return null;
  }

  Future<void> _import() async {
    final inbound = _svc;
    final crabService = widget.crabService;
    final generation = crabService.scopeGeneration;
    final area = inbound.areaId;

    bool currentScope() =>
        mounted &&
        identical(inbound, _svc) &&
        identical(crabService, widget.crabService) &&
        crabService.scopeGeneration == generation &&
        inbound.areaId == area &&
        crabService.farmId == area;

    if (area.isEmpty || !currentScope()) return;

    final lot = await _showDialogWithDetailPanelHidden(
      () => showCrabLotImportDialog(
        context,
        crabService,
      ),
    );

    if (lot == null || !currentScope()) return;

    // Capture the warning before any optional refresh operation.
    final warning = crabService.lotImportWarning;

    final messages = <String>[
      '\u0110\u00E3 nh\u1EADp l\u00F4 ${lot.displayLabel} th\u00E0nh c\u00F4ng.',
      if (warning != null && warning.isNotEmpty) warning,
    ];

    final belongsToCurrentArea = inbound.allAreasSelected
        ? lot.farmingAreaIds.any((id) => crabService.assignedFarms.any((farm) => farm.id == id))
        : lot.farmingAreaIds.contains(area);

    if (!belongsToCurrentArea) {
      messages.add(
        'L\u00F4 thu\u1ED9c khu nu\u00F4i kh\u00E1c. Ch\u1ECDn khu t\u01B0\u01A1ng \u1EE9ng \u0111\u1EC3 xem l\u00F4.',
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(messages.join('\n'))),
      );

      return;
    }

    // Keep the authoritative Create response in the inbound list.
    // Refresh failures must not turn a successful creation into
    // a failed operation or invite another Create request.
    var inboundUpdated = false;

    try {
      await inbound.upsert(lot);

      if (!currentScope()) return;

      inboundUpdated = inbound.findById(lot.id) != null;
    } catch (_) {
      if (!currentScope()) return;
    }

    if (inboundUpdated) {
      _closeDetailPanel();

      if (!_filtered.any((item) => item.id == lot.id)) {
        messages.add(
          'L\u00F4 m\u1EDBi \u0111ang n\u1EB1m ngo\u00E0i b\u1ED9 l\u1ECDc hi\u1EC7n t\u1EA1i.',
        );
      }
    } else {
      messages.add(
        'Ch\u01B0a c\u1EADp nh\u1EADt \u0111\u01B0\u1EE3c danh s\u00E1ch nh\u1EADp h\u00E0ng. Vui l\u00F2ng t\u1EA3i l\u1EA1i danh s\u00E1ch.',
      );
    }

    if (inbound.allAreasSelected) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(messages.join('\n'))),
      );
      return;
    }

    var refreshed = false;

    try {
      refreshed = await crabService.refreshLotsWithResult();
    } catch (_) {
      // The created lot remains available in the inbound list.
    }

    if (!currentScope()) return;

    if (!refreshed || !crabService.lots.any((item) => item.id == lot.id)) {
      messages.add(
        'Ch\u01B0a \u0111\u1ED3ng b\u1ED9 \u0111\u01B0\u1EE3c danh s\u00E1ch cua. L\u00F4 v\u1EABn \u0111\u00E3 \u0111\u01B0\u1EE3c t\u1EA1o.',
      );
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(messages.join('\n'))),
    );
  }

  Future<void> _place(FarmingBatchRecord lot) async {
    await _showDialogWithDetailPanelHidden(
      () => showCrabBulkAddDialog(
        context,
        widget.crabService,
        initialLotId: lot.id,
      ),
    );
    await _svc.load();
    await widget.crabService.load();
  }

  Future<void> _cancel(FarmingBatchRecord lot) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => SoftDeleteLotDialog(lotCode: lot.batchCode),
    );
    if (reason == null || !mounted) return;
    final ok = await _svc.deleteUnused(lot.id, reason);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'Đã xóa mềm lô.' : (_svc.error ?? 'Không thể xóa lô.')),
    ));
    if (ok) {
      setState(() {
        if (_selectedId == lot.id) _selectedId = null;
        _checked.remove(lot.id);
      });
    }
  }

  bool _isStructuredLotNote(String line) {
    final value = line.trim().toLowerCase();
    return const [
      'khu vực nhập',
      'khu nhập',
      'khu:',
      'phương thức',
      'vận chuyển',
      'người nhập',
      'người xác nhận',
      'lý do',
      'reason',
    ].any(value.startsWith);
  }

  Future<void> _edit(FarmingBatchRecord lot) async {
    var current = _svc.findById(lot.id);
    if (current == null || !_svc.canEditLot(current)) return;
    final area = _svc.areaId;
    final details = await _svc.loadInspectionDetails(lot.id, force: true);
    if (!mounted || _svc.areaId != area) return;
    current = _svc.findById(lot.id);
    final state = _svc.inspectionStateFor(lot.id);
    if (current == null ||
        !_svc.canEditLot(current) ||
        details == null ||
        !state.isVerifiedEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Lô đã được phân công hoặc kiểm tra; không thể chỉnh sửa.'),
        ),
      );
      return;
    }
    final editableLot = current;

    final rawNoteLines = (editableLot.notes ?? '').split(RegExp(r'\r?\n'));
    final preservedMetadata = <String>[];
    for (final line in rawNoteLines) {
      if (_isStructuredLotNote(line) &&
          !line.trim().toLowerCase().startsWith('phương thức') &&
          !line.trim().toLowerCase().startsWith('vận chuyển')) {
        preservedMetadata.add(line);
      }
    }

    var photoUploadFailed = false;
    final updatedLot = await _showDialogWithDetailPanelHidden(
      () => showCrabLotEditDialog(
        context,
        service: widget.crabService,
        lot: editableLot,
        onSave: (data) async {
          if (_svc.areaId != area) return null;
          final noteParts = <String>[
            if (data.notes.isNotEmpty) data.notes,
            ...preservedMetadata,
          ];
          final updated = await _svc.updateInfo(
            editableLot.id,
            name: data.name,
            supplierName: data.supplierName,
            notes: noteParts.join('\n'),
            transportationMethod: data.transport == null ? '' : (const ['Xe lạnh', 'Xe thường', 'Xe bồn nước', 'Thuyền'].contains(data.transport) ? data.transport : 'Khác'),
            otherTransportationMethod: data.transport == null ? '' : data.transport,
            quantity: data.quantity,
            totalWeightKg: data.totalWeightKg,
            weightMinGram: data.weightMinGram,
            weightMaxGram: data.weightMaxGram,
            unitPriceVndPerKg: editableLot.unitPriceVndPerKg,
            shippingCostVnd: editableLot.shippingCostVnd,
            otherCostVnd: editableLot.otherCostVnd,
            condition: data.condition,
            farmingAreaIds: data.farmingAreaIds,
          );
          if (updated == null || data.imagePaths.isEmpty) return updated;
          final withPhotos =
              await _svc.uploadPhotos(updated.id, data.imagePaths);
          if (withPhotos == null) {
            photoUploadFailed = true;
            return updated;
          }
          return withPhotos;
        },
      ),
    );
    if (updatedLot != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            photoUploadFailed
                ? 'Chỉnh sửa thông tin thành công, nhưng ảnh mới chưa tải lên được.'
                : 'Chỉnh sửa thành công.',
          ),
        ),
      );
    }
  }

  Future<void> _export(List<FarmingBatchRecord> lots) async {
    if (lots.isEmpty) return;
    final sb = StringBuffer()
      ..writeln(
          'Ma lo,Ten lo,Ngay nhap,Nha cung cap,So luong,Da phan hop,Ty le,Trang thai');
    String csv(String v) =>
        v.contains(',') || v.contains('"') || v.contains('\n')
            ? '"${v.replaceAll('"', '""')}"'
            : v;
    for (final l in lots) {
      sb.writeln([
        csv(l.batchCode),
        csv(l.lotName),
        csv(formatDate(l.startDate)),
        csv(l.supplierName ?? ''),
        l.initialQuantity,
        l.placedCount,
        '${l.allocationPercent}%',
        csv(l.isClosed ? 'Đã kết thúc' : l.displayWorkflowStatus.label),
      ].join(','));
    }
    final now = DateTime.now();
    final name =
        'crabsense_nhaphang_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.csv';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Xuất dữ liệu lô nhập',
      fileName: name,
      type: FileType.custom,
      allowedExtensions: const ['csv'],
    );
    if (path == null || !mounted) return;
    try {
      await File(path).writeAsString('\uFEFF$sb');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã xuất ${lots.length} lô: $path')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không ghi được file: $e')),
      );
    }
  }

  void _printSlips(List<FarmingBatchRecord> lots) {
    _showDialogWithDetailPanelHidden<void>(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            lots.length == 1
                ? 'Phiếu nhập ${lots.first.batchCode}'
                : 'In ${lots.length} phiếu nhập',
            style: bvText(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: DashboardColors.textPrimary,
            ),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final l in lots.take(8))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${l.batchCode} · ${l.lotName} · ${formatInt(l.initialQuantity)} con · ${dash(l.supplierName)}',
                      style: bvText(
                          fontSize: 13, color: DashboardColors.textPrimary),
                    ),
                  ),
                if (lots.length > 8)
                  Text(
                    '… và ${lots.length - 8} lô khác',
                    style: bvText(
                        fontSize: 12.5, color: DashboardColors.textMuted),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }

  void _onMenu(FarmingBatchRecord lot, CrabLotRowMenu action) {
    switch (action) {
      case CrabLotRowMenu.view:
        _openDetailPanel(lot);
      case CrabLotRowMenu.edit:
        _edit(lot);
      case CrabLotRowMenu.place:
        return;
      case CrabLotRowMenu.crabs:
      case CrabLotRowMenu.boxes:
        widget.onOpenDetail?.call(lot);
      case CrabLotRowMenu.printSlip:
        _printSlips([lot]);
      case CrabLotRowMenu.cancel:
        _cancel(lot);
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final initialStart = _svc.from ?? DateTime(now.year, now.month - 1, 1);
    final initialEnd = _svc.to ?? now;
    var start = initialStart.isAfter(now) ? now : initialStart;
    var end = initialEnd.isAfter(now) ? now : initialEnd;
    if (end.isBefore(start)) end = start;
    final picked = await _showDialogWithDetailPanelHidden(
      () => showDialog<DateTimeRange>(
        context: context,
        barrierColor: Colors.black54,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final availableWidth = MediaQuery.sizeOf(context).width - 48;
            final panelWidth = availableWidth.clamp(320.0, 720.0).toDouble();
            final calendars = [
              _VietnameseDateCalendar(
                title: 'Từ ngày',
                initialDate: start,
                minDate: DateTime(2020),
                maxDate: now,
                rangeStart: start,
                rangeEnd: end,
                selectedDate: start,
                onDateSelected: (value) => setDialogState(() {
                  start = DateTime(value.year, value.month, value.day);
                  if (end.isBefore(start)) end = start;
                }),
              ),
              _VietnameseDateCalendar(
                title: 'Đến ngày',
                initialDate: end,
                minDate: start,
                maxDate: now,
                rangeStart: start,
                rangeEnd: end,
                selectedDate: end,
                onDateSelected: (value) => setDialogState(() {
                  end = DateTime(value.year, value.month, value.day);
                }),
              ),
            ];
            return AlertDialog(
              backgroundColor: Colors.white,
              title: Text('Chọn khoảng thời gian',
                  style: bvText(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: DashboardColors.textPrimary,
                  )),
              content: SizedBox(
                width: panelWidth,
                child: SingleChildScrollView(
                  child: panelWidth >= 650
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: calendars[0]),
                            const SizedBox(width: 8),
                            Expanded(child: calendars[1]),
                          ],
                        )
                      : Column(children: calendars),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    _svc.setDateRange(null, null);
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Xóa khoảng ngày'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(
                    dialogContext,
                    DateTimeRange(start: start, end: end),
                  ),
                  child: const Text('Áp dụng'),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (picked == null) return;
    _svc.setDateRange(picked.start, picked.end);
  }

  void _selectStatus(String value) {
    if (value == 'all') {
      _svc.setStatusFilter(null);
      _svc.setSupplierFilter('');
      return;
    }
    for (final status in CrabLotWorkflowStatus.values) {
      if (status.isCanonical && status.name == value) {
        _svc.setStatusFilter(status);
        return;
      }
    }
  }

  void _clearFilters() {
    _searchCtrl.clear();
    _svc.clearFilters();
    setState(() {});
  }

  List<String> _lotImages(FarmingBatchRecord lot) {
    if (lot.imageUrls.isNotEmpty) {
      return lot.imageUrls.where((u) => u.trim().isNotEmpty).toList();
    }
    final crabs = widget.crabService.crabsInLot(
      lotId: lot.id,
      lotCode: lot.batchCode,
    );
    final urls = <String>[];
    for (final c in crabs) {
      final p = widget.crabService.profileOf(c.id);
      if (p == null) continue;
      for (final u in [...p.imageUrls, if (p.avatarUrl != null) p.avatarUrl!]) {
        if (u.trim().isEmpty) continue;
        if (!urls.contains(u)) urls.add(u);
      }
    }
    return urls;
  }

  void _openImage(FarmingBatchRecord lot, String url) {
    final urls = _lotImages(lot);
    final index = urls.indexOf(url);
    _showDialogWithDetailPanelHidden<void>(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              InteractiveViewer(
                child: Center(
                  child: CrabAuthImage(
                    crabId: '',
                    index: index < 0 ? 0 : index,
                    token: widget.crabService.token,
                    fallbackUrl: url,
                    proxyUrl: lot.imageUrls.isNotEmpty && index >= 0
                        ? CrabAuthImage.lotProxyUrl(lot.id, index)
                        : null,
                    fit: BoxFit.contain,
                    error: const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white,
                      size: 48,
                    ),
                  ),
                ),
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
      ),
    );
  }

  Future<void> _addLotPhotos(FarmingBatchRecord lot) async {
    final current = _svc.findById(lot.id);
    if (current == null || !_svc.canUploadLotPhotos(current)) return;

    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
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
    );
    if (picked == null) return;
    final paths = [
      for (final f in picked.files)
        if (f.path != null && f.path!.isNotEmpty) f.path!,
    ];
    if (paths.isEmpty) return;
    final updated = await _svc.uploadPhotos(lot.id, paths);
    if (!mounted) return;
    if (updated == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_svc.error ?? 'Không tải được ảnh lô')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedId != null && _detailPanelEntry == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _detailPanelEntry != null) return;
        final lot = _svc.findById(_selectedId!);
        if (lot != null) _openDetailPanel(lot);
      });
    }
    final lots = _paged;
    final filtered = _filtered;
    final k = _svc.kpis;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 820;
        final sectionGap = compact ? 7.0 : 12.0;
        final content = Padding(
          key: _pageContentKey,
          padding:
              EdgeInsets.fromLTRB(22, compact ? 2 : 6, 22, compact ? 6 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(),
              SizedBox(height: sectionGap),
              _kpis(k, compact: compact),
              if (_svc.error != null) ...[
                SizedBox(height: compact ? 4 : 8),
                Text(
                  _svc.error!,
                  style: bvText(color: DashboardColors.risk, fontSize: 12.5),
                ),
              ],
              SizedBox(height: sectionGap),
              _toolbar(compact: compact),
              SizedBox(height: sectionGap),
              Expanded(child: _listCard(lots, filtered, compact: compact)),
            ],
          ),
        );
        return MgmtScrollablePage(minimumHeight: 680, child: content);
      },
    );
  }

  Widget _detailPanel(
    FarmingBatchRecord lot, {
    int initialTabIndex = 0,
  }) {
    final inspectionState = _svc.inspectionStateFor(lot.id);

    return CrabLotInboundDetailPanel(
      lot: lot,
      initialTabIndex: initialTabIndex,
      inspectionDetails:
          inspectionState.details ?? inspectionState.confirmedStaffAssignment,
      inspectionSection: _svc.canManageLot(lot)
          ? CrabLotInspectionSection(
              key: ValueKey(
                '${_svc.inspectionScopeGeneration}:${lot.id}',
              ),
              service: _svc,
              crabService: widget.crabService,
              lotId: lot.id,
              onInspectionDialogVisibilityChanged:
                  _setDetailPanelHiddenForDialog,
            )
          : null,
      crabs: widget.crabService.crabsInLot(
        lotId: lot.id,
        lotCode: lot.batchCode,
      ),
      imageUrls: _lotImages(lot),
      token: widget.crabService.token,
      onClose: _closeDetailPanel,
      onPlace: null,
      onOpenFull: () => widget.onOpenDetail?.call(lot),
      onOpenImage: (url) => _openImage(lot, url),
      onAddPhotos: _svc.canUploadLotPhotos(lot) ? () => _edit(lot) : null,
    );
  }

  Widget _header() {
    return Align(
      alignment: Alignment.centerRight,
      child: MgmtPrimaryButton(
        icon: Icons.add_rounded,
        label: 'Nhập lô mới',
        height: 44,
        horizontalPadding: 20,
        iconSize: 20,
        fontSize: 14,
        radius: 12,
        iconGap: 8,
        onTap: _svc.loading ? null : _import,
      ),
    );
  }
  Widget _emptyLotList() {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 68, height: 68,
                      decoration: const BoxDecoration(
                        color: DashboardColors.mint, shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.inventory_2_outlined,
                        size: 32, color: DashboardColors.brand),
                    ),
                    const SizedBox(height: 16),
                    Text('Chưa có lô cua nhập', textAlign: TextAlign.center,
                      style: bvText(fontSize: 17, fontWeight: FontWeight.w700,
                        color: DashboardColors.textPrimary)),
                    const SizedBox(height: 6),
                    Text('Nhập lô mới để bắt đầu theo dõi thông tin và kiểm tra cua.',
                      textAlign: TextAlign.center,
                      style: bvText(fontSize: 13, color: DashboardColors.textMuted)),
                    const SizedBox(height: 18),
                    MgmtPrimaryButton(
                      icon: Icons.add_rounded, label: 'Nhập lô đầu tiên',
                      height: 42, horizontalPadding: 18,
                      onTap: _svc.loading ? null : _import,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _kpis(CrabLotInboundKpis k, {required bool compact}) {
    return LayoutBuilder(
      builder: (context, c) {
        final cancelledLots = _svc.lots
            .where((lot) =>
                lot.displayWorkflowStatus == CrabLotWorkflowStatus.cancelled)
            .length;
        // Keep the five summary cards together on a normal desktop viewport.
        // On medium screens use a centered 3+2 layout so the last row does not
        // leave a single card awkwardly aligned to the left.
        final cols = c.maxWidth >= 1180
            ? 5
            : c.maxWidth >= 640
                    ? 3
                    : 2;
        final gap = compact ? 7.0 : 10.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        final items = [
          _Kpi(
            icon: Icons.inventory_2_outlined,
            label: 'TỔNG LÔ ĐÃ KHAI BÁO',
            value: formatInt(k.totalLots),
            hint: '',
            color: DashboardColors.brand,
          ),
          _Kpi(
            icon: Icons.task_alt_rounded,
            label: 'LÔ ĐÃ ĐƯỢC DUYỆT',
            value: formatInt(k.approvedLots),
            hint: '',
            color: DashboardColors.brandGreen,
          ),
          _Kpi(
            icon: Icons.set_meal_outlined,
            label: 'TỔNG CUA NHẬP',
            value: formatInt(_actualLiveCrabTotal),
            hint: '',
            color: kLotCoral,
          ),
          _Kpi(
            icon: Icons.cancel_outlined,
            label: 'LÔ BỊ HỦY',
            value: formatInt(cancelledLots),
            hint: '',
            color: DashboardColors.risk,
          ),
          _Kpi(
            icon: Icons.groups_outlined,
            label: 'NHÀ CUNG CẤP',
            value: formatInt(k.supplierCount),
            hint: '',
            color: kLotTeal,
            onTap: _openSupplierPanel,
          ),
        ];
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items)
              SizedBox(
                width: w,
                child: _Kpi(
                  icon: item.icon,
                  label: item.label,
                  value: item.value,
                  hint: item.hint,
                  color: item.color,
                  onTap: item.onTap,
                  compact: compact,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _toolbar({required bool compact}) {
    final rangeLabel = _svc.from == null && _svc.to == null
        ? 'Chọn thời gian'
        : '${_svc.from == null ? '…' : formatDate(_svc.from!)} → ${_svc.to == null ? '…' : formatDate(_svc.to!)}';
    return Container(
      padding: EdgeInsets.fromLTRB(12, compact ? 7 : 10, 12, compact ? 7 : 10),
      decoration: mgmtCardDeco(radius: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final searchWidth = constraints.maxWidth >= 700
              ? constraints.maxWidth - 400
              : constraints.maxWidth;
          return Wrap(
            spacing: compact ? 8 : 10,
            runSpacing: compact ? 7 : 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: searchWidth,
                child: MgmtSearchField(
                  controller: _searchCtrl,
                  onChanged: _svc.setSearch,
                  hint: 'Tìm kiếm mã lô, tên lô, nhà cung cấp, khu vực...',
                ),
              ),
              MgmtDropdown<String>(
                width: 164,
                valueLabel: _svc.statusFilter?.label ?? 'Tất cả trạng thái',
                items: [
                  ('all', 'Tất cả trạng thái'),
                  for (final status in CrabLotWorkflowStatus.values)
                    if (status.isCanonical) (status.name, status.label),
                ],
                onSelected: _selectStatus,
              ),
              SizedBox(
                width: 210,
                child: InkWell(
                  onTap: _pickRange,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: DashboardColors.cardBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.calendar_today_outlined,
                            size: 16, color: DashboardColors.brand),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            rangeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: bvText(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: DashboardColors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(Icons.keyboard_arrow_down_rounded,
                            size: 20, color: DashboardColors.textMuted),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _listCard(
    List<FarmingBatchRecord> lots,
    List<FarmingBatchRecord> filtered, {
    required bool compact,
  }) {
    return Container(
      decoration: mgmtCardDeco(radius: 16),
      child: Column(
        children: [
          Padding(
            padding:
                EdgeInsets.fromLTRB(16, compact ? 7 : 12, 12, compact ? 5 : 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final title = Text(
                  'Danh sách lô nhập (${filtered.length})',
                  style: bvText(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: DashboardColors.textPrimary,
                  ),
                );
                final sort = MgmtInlineSort<CrabLotSort>(
                  value: _svc.sort,
                  items: [
                    for (final s in CrabLotSort.values) (s, s.label),
                  ],
                  onChanged: _svc.setSort,
                );
                final reload = IconButton(
                  tooltip: 'Tải lại',
                  onPressed: _svc.loading ? null : _svc.load,
                  iconSize: 18,
                  splashRadius: 16,
                  icon: Icon(Icons.refresh_rounded,
                      color: DashboardColors.textMuted),
                );
                if (constraints.maxWidth < 560) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [Expanded(child: title), reload]),
                      Align(alignment: Alignment.centerRight, child: sort),
                    ],
                  );
                }
                return Row(
                  children: [
                    title,
                    const Spacer(),
                    sort,
                    reload,
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1, color: DashboardColors.mint),
          Expanded(child: _body(lots, filtered)),
          _bottomBar(filtered, compact: compact),
        ],
      ),
    );
  }

  Widget _body(
      List<FarmingBatchRecord> lots, List<FarmingBatchRecord> filtered) {
    if (_svc.loading && _svc.lots.isEmpty) {
      return const Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      );
    }
    if (filtered.isEmpty) {
      if (_svc.lots.isEmpty) {
        return _emptyLotList();
      }
      return MgmtEmptyState(
        icon: Icons.search_rounded,
        title: 'Không tìm thấy lô nhập',
        message: 'Không có lô nào phù hợp với bộ lọc hiện tại.',
        action: MgmtOutlineButton(
          label: 'Xóa bộ lọc',
          onTap: _clearFilters,
        ),
      );
    }
    return CrabLotInboundTable(
      lots: lots,
      selectedId: _selected?.id,
      checkedIds: _checked,
      onToggle: (lot) {
        setState(() {
          if (_checked.contains(lot.id)) {
            _checked.remove(lot.id);
          } else {
            _checked.add(lot.id);
          }
        });
      },
      onToggleAll: () {
        setState(() {
          if (lots.every((l) => _checked.contains(l.id))) {
            for (final l in lots) {
              _checked.remove(l.id);
            }
          } else {
            for (final l in lots) {
              _checked.add(l.id);
            }
          }
        });
      },
      onSelectRow: _openDetailPanel,
      onOpenCode: _openDetailPanel,
      onView: _openDetailPanel,
      onMenu: _onMenu,
      canManageLot: _svc.canEditLot,
      canDeleteLot: _svc.canDeleteLot,
    );
  }

  Widget _bottomBar(List<FarmingBatchRecord> filtered,
      {required bool compact}) {
    final selectedLots =
        _svc.lots.where((l) => _checked.contains(l.id)).toList();
    final n = selectedLots.length;
    final pages = filtered.isEmpty
        ? 1
        : (filtered.length / _svc.pageSize).ceil().clamp(1, 99);
    final firstVisiblePage = (_svc.currentPage - 1).clamp(0, pages - 1).toInt();
    final lastVisiblePage = (_svc.currentPage + 1).clamp(0, pages - 1).toInt();
    return Container(
      padding: EdgeInsets.fromLTRB(14, compact ? 4 : 8, 14, compact ? 4 : 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: DashboardColors.mint)),
      ),
      child: Row(
        children: [
          Text(
            'Đã chọn $n lô',
            style: bvText(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: DashboardColors.textMuted,
            ),
          ),
          if (n > 0) ...[
            const SizedBox(width: 10),
            MgmtOutlineButton(
              label: 'Xuất dữ liệu',
              icon: Icons.download_outlined,
              onTap: () => _export(selectedLots),
              height: 34,
            ),
            const SizedBox(width: 8),
            MgmtOutlineButton(
              label: 'In phiếu',
              icon: Icons.print_outlined,
              onTap: () => _printSlips(selectedLots),
              height: 34,
            ),
          ],
          const Spacer(),
          MgmtPageBtn(
            icon: Icons.chevron_left_rounded,
            onTap: _svc.currentPage > 0
                ? () => _svc.goToPage(_svc.currentPage - 1)
                : null,
          ),
          const SizedBox(width: 6),
          for (var i = firstVisiblePage; i <= lastVisiblePage; i++) ...[
            if (i > firstVisiblePage) const SizedBox(width: 6),
            MgmtPageBtn(
              label: '${i + 1}',
              active: i == _svc.currentPage,
              onTap: () => _svc.goToPage(i),
            ),
          ],
          const SizedBox(width: 6),
          MgmtPageBtn(
            icon: Icons.chevron_right_rounded,
            onTap: _svc.currentPage < pages - 1
                ? () => _svc.goToPage(_svc.currentPage + 1)
                : null,
          ),
          SizedBox(width: compact ? 8 : 16),
          if (!compact) ...[
            Text('Hiển thị',
                style: bvText(fontSize: 12, color: DashboardColors.textMuted)),
            const SizedBox(width: 8),
          ],
          MgmtDropdown<int>(
            width: 126,
            valueLabel: '${_svc.pageSize} / trang',
            items: const [
              (10, '10 / trang'),
              (20, '20 / trang'),
              (50, '50 / trang'),
              (100, '100 / trang'),
            ],
            onSelected: _svc.setPageSize,
          ),
        ],
      ),
    );
  }
}

class _VietnameseDateCalendar extends StatefulWidget {
  const _VietnameseDateCalendar({
    super.key,
    required this.title,
    required this.initialDate,
    required this.minDate,
    required this.maxDate,
    required this.rangeStart,
    required this.rangeEnd,
    required this.selectedDate,
    required this.onDateSelected,
  });

  final String title;
  final DateTime initialDate;
  final DateTime minDate;
  final DateTime maxDate;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onDateSelected;

  @override
  State<_VietnameseDateCalendar> createState() =>
      _VietnameseDateCalendarState();
}

class _VietnameseDateCalendarState extends State<_VietnameseDateCalendar> {
  static const _monthNames = [
    'Tháng Một',
    'Tháng Hai',
    'Tháng Ba',
    'Tháng Tư',
    'Tháng Năm',
    'Tháng Sáu',
    'Tháng Bảy',
    'Tháng Tám',
    'Tháng Chín',
    'Tháng Mười',
    'Tháng Mười Một',
    'Tháng Mười Hai',
  ];

  static const _weekDays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialDate.year, widget.initialDate.month);
  }

  @override
  void didUpdateWidget(covariant _VietnameseDateCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialDate.year != widget.initialDate.year ||
        oldWidget.initialDate.month != widget.initialDate.month) {
      _month = DateTime(widget.initialDate.year, widget.initialDate.month);
    }
  }

  bool _sameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _moveMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    final nextLast = DateTime(next.year, next.month + 1, 0);
    if (nextLast.isBefore(widget.minDate) || next.isAfter(widget.maxDate)) {
      return;
    }
    setState(() => _month = next);
  }

  @override
  Widget build(BuildContext context) {
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday - 1;
    final dayCount = DateTime(_month.year, _month.month + 1, 0).day;
    final previousMonthEnabled =
        !DateTime(_month.year, _month.month, 0).isBefore(widget.minDate);
    final nextMonthEnabled = DateTime(_month.year, _month.month + 1)
        .isBefore(DateTime(widget.maxDate.year, widget.maxDate.month + 1));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.title,
          style: bvText(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: DashboardColors.textPrimary,
          ),
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Tháng trước',
              onPressed: previousMonthEnabled ? () => _moveMonth(-1) : null,
              icon: const Icon(Icons.chevron_left_rounded),
              visualDensity: VisualDensity.compact,
            ),
            Expanded(
              child: Text(
                '${_monthNames[_month.month - 1]} ${_month.year}',
                textAlign: TextAlign.center,
                style: bvText(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.textPrimary,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Tháng sau',
              onPressed: nextMonthEnabled ? () => _moveMonth(1) : null,
              icon: const Icon(Icons.chevron_right_rounded),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        Row(
          children: [
            for (final day in _weekDays)
              Expanded(
                child: Center(
                  child: Text(
                    day,
                    style: bvText(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: DashboardColors.textMuted,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 42,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 1.15,
          ),
          itemBuilder: (context, index) {
            final day = index - firstWeekday + 1;
            if (day < 1 || day > dayCount) return const SizedBox.shrink();
            final date = DateTime(_month.year, _month.month, day);
            final enabled =
                !date.isBefore(widget.minDate) && !date.isAfter(widget.maxDate);
            final selected = _sameDate(date, widget.selectedDate);
            final inRange = !date.isBefore(widget.rangeStart) &&
                !date.isAfter(widget.rangeEnd);
            return Padding(
              padding: const EdgeInsets.all(1),
              child: Material(
                color: selected
                    ? DashboardColors.brand
                    : inRange
                        ? DashboardColors.mint
                        : Colors.transparent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: enabled ? () => widget.onDateSelected(date) : null,
                  child: Center(
                    child: Text(
                      '$day',
                      style: bvText(
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: !enabled
                            ? DashboardColors.textMuted.withValues(alpha: 0.4)
                            : selected
                                ? Colors.white
                                : DashboardColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
    required this.color,
    this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final String hint;
  final Color color;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: compact ? 7 : 12,
          ),
          decoration: mgmtCardDeco(radius: 14),
          child: Row(
            children: [
              Container(
                width: compact ? 32 : 40,
                height: compact ? 32 : 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: compact ? 17 : 20, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bvText(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: DashboardColors.textMuted,
                      ),
                    ),
                    Text(
                      value,
                      style: bvText(
                        fontSize: compact ? 20 : 22,
                        fontWeight: FontWeight.w800,
                        color: DashboardColors.textPrimary,
                        height: 1.15,
                      ),
                    ),
                    if (hint.isNotEmpty)
                      Text(
                        hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: bvText(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
