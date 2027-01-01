import '../../widgets/lot/inbound_lot_breadcrumb.dart';
import '../../models/crab_individual.dart';
import '../../theme/lot_detail_design.dart';
import '../../utils/vietnamese_weight_input_formatter.dart';
import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/crab_lot_status.dart';
import '../../models/production_models.dart';
import '../../utils/lot_inspection_statistics.dart';
import '../../widgets/lot/assigned_crabs_panel.dart';
import '../../navigation/app_route.dart';
import '../../services/crab_lot_inbound_service.dart';
import '../../services/crab_service.dart';
import '../../widgets/dashboard/glass_card.dart';
import '../../widgets/lot/crab_lot_status_badge.dart';
import '../../widgets/lot/crab_lot_stocking_section.dart';
import '../../widgets/lot/crab_lot_multi_area_section.dart' show ShortfallHistoryGroup, showShortfallHistoryDialog;
import '../../widgets/lot/crab_lot_inspection_section.dart';
import '../../widgets/lot/crab_lot_detail_history.dart';
import '../../widgets/lot/crab_lot_activity_history.dart';

class CrabLotInboundDetailPage extends StatefulWidget {
  const CrabLotInboundDetailPage({
    super.key,
    required this.lotId,
    this.initialTab = 0,
    required this.service,
    required this.crabService,
    required this.onBack,
    this.onNavigate,
  });

  final String lotId;
  final int initialTab;
  final CrabLotInboundService service;
  final CrabService crabService;
  final VoidCallback onBack;
  final void Function(AppRoute route)? onNavigate;

  @override
  State<CrabLotInboundDetailPage> createState() =>
      _CrabLotInboundDetailPageState();
}

class _CrabLotInboundDetailPageState extends State<CrabLotInboundDetailPage>
    with SingleTickerProviderStateMixin {
  var _loading = false;
  late int _selectedTab = widget.initialTab.clamp(0, 5).toInt();
  bool _writing = false;
  final ScrollController _scrollController = ScrollController();
  late final TabController _tabController;

  bool _headerAssignmentRequested = false;

  bool _takeHeaderAssignmentRequest() {
    final requested = _headerAssignmentRequested;
    _headerAssignmentRequested = false;
    return requested;
  }

  void _selectTab(int index) {
    if (index != 2) _headerAssignmentRequested = false;
    if (_selectedTab == index) return;
    // Keep the compact header visible when switching from a long tab.
    if (_scrollController.hasClients && _scrollController.offset > 192) {
      _scrollController.jumpTo(192);
    }
    setState(() => _selectedTab = index);
    unawaited(_loadAreaMetrics());
    if (_tabController.index != index) _tabController.animateTo(index);
    if (index == 3) unawaited(_loadPlacedCrabs());
  }

  Timer? _placedRefreshTimer;
  List<CrabIndividual> _placedCrabs = [];
  String? _placedError;
  int? _placedScope;
  int _placedRequest = 0;
  bool _placedLoading = false;
  bool _placedLoaded = false;

  Future<void> _loadPlacedCrabs() async {
    final scope = widget.crabService.scopeGeneration;
    if (_placedLoading && _placedScope == scope) return;
    final request = ++_placedRequest;
    bool current() =>
        mounted &&
        request == _placedRequest &&
        scope == widget.crabService.scopeGeneration;
    setState(() {
      if (_placedScope != scope) {
        _placedCrabs = [];
        _placedLoaded = false;
        _placedError = null;
      }
      _placedScope = scope;
      _placedLoading = true;
    });
    try {
      final rows = await widget.crabService.loadPlacedCrabsForLot(widget.lotId);
      if (current()) {
        setState(() {
          _placedCrabs = rows;
          _placedLoaded = true;
          _placedError = null;
        });
      }
    } catch (_) {
      if (current() && !_placedLoaded) {
        setState(() => _placedError = 'Không tải được cua đã phân hộp.');
      }
    } finally {
      if (current()) setState(() => _placedLoading = false);
    }
  }

  Timer? _lotRefreshTimer;
  bool _refreshingInBackground = false;
  List<Map<String, dynamic>>? _areaRows;
  int _metricsRequest = 0;
  int? _metricsScope;
  int? _shortfallScope;
  Map<String, ({int before, int after})>? _approvedShortfalls;

  Future<void> _loadApprovedShortfalls(int request, int scope) async {
    final lot = widget.service.findById(widget.lotId);
    if (lot == null ||
        !widget.service.canManageLot(lot) ||
        lot.stockingAreasTotal == 0 ||
        lot.registrationTargetQuantity == null) return;
    final service = widget.service.stockingService;
    bool current() => mounted && request == _metricsRequest &&
        scope == widget.service.inspectionScopeGeneration;
    try {
      final tasks = await service.loadAreaTasks(lot);
      if (!current()) return;
      final histories = await Future.wait(tasks.map(service.loadShortfallHistory));
      if (!current()) return;
      final adjustments = <String, ({int before, int after})>{};
      for (var i = 0; i < tasks.length; i++) {
        final history = histories[i];
        if (history.isEmpty) continue;
        final before = history.map((entry) => entry.before).reduce((a, b) => a > b ? a : b);
        adjustments[tasks[i].farmingAreaId.toLowerCase()] =
            (before: before, after: tasks[i].targetQuantity);
      }
      setState(() {
        _approvedShortfalls = adjustments;
        _shortfallScope = scope;
      });
    } catch (_) {
      if (current()) setState(() => _approvedShortfalls = null);
    }
  }

  Future<void> _loadAreaMetrics() async {
    final request = ++_metricsRequest;
    final scope = widget.service.inspectionScopeGeneration;
    if (_selectedTab == 0) unawaited(_loadApprovedShortfalls(request, scope));
    try {
      final rows = await widget.service.fetchAreaInspections(widget.lotId);
      if (!mounted ||
          request != _metricsRequest ||
          scope != widget.service.inspectionScopeGeneration) return;
      setState(() {
        _areaRows = rows;
        _metricsScope = scope;
      });
    } catch (_) {
      if (mounted && request == _metricsRequest) {
        setState(() => _areaRows = null);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController =
        TabController(length: 6, vsync: this, initialIndex: _selectedTab);
    widget.service.addListener(_rebuild);
    widget.crabService.addListener(_rebuild);
    _refresh();
    if (_selectedTab == 3) unawaited(_loadPlacedCrabs());
    _placedRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_selectedTab == 3 && !_isScrolling) unawaited(_loadPlacedCrabs());
    });
    _lotRefreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshLotInBackground(),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scrollController.dispose();
    _lotRefreshTimer?.cancel();
    _placedRefreshTimer?.cancel();
    widget.service.removeListener(_rebuild);
    widget.crabService.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() => setState(() {});

  bool get _isScrolling =>
      _scrollController.hasClients &&
      _scrollController.position.isScrollingNotifier.value;

  Future<void> _refreshLotInBackground() async {
    if (!mounted ||
        _loading ||
        _writing ||
        _refreshingInBackground ||
        _isScrolling) return;
    _refreshingInBackground = true;
    final previousCount = widget.service.findById(widget.lotId)?.placedCount;
    try {
      final lot = await widget.service.refreshOne(widget.lotId);
      if (mounted) await _loadAreaMetrics();
      if (mounted && lot != null && lot.placedCount != previousCount) {
        await widget.crabService.load();
      }
    } catch (error) {
      debugPrint('Không thể cập nhật thông tin lô: $error');
    } finally {
      _refreshingInBackground = false;
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    await widget.service.refreshOne(widget.lotId);
    await widget.service.loadInspectionDetails(widget.lotId);
    if (mounted) await _loadAreaMetrics();
    if (widget.crabService.crabs.isEmpty) {
      await widget.crabService.load();
    }
    if (mounted) setState(() => _loading = false);
  }

  String _date(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year}';
  }

  CrabIndividual? _stockingCrab;
  int? _stockingCrabScope;

  @override
  Widget build(BuildContext context) {
    final lot = widget.service.findById(widget.lotId);
    final crab = _stockingCrabScope == widget.crabService.scopeGeneration
        ? _stockingCrab
        : null;
    final showStockingDetails = lot != null && crab != null;
    void backToLot() => setState(() => _stockingCrab = null);
    return LotDetailDesign(
      child: IndexedStack(
        index: showStockingDetails ? 1 : 0,
        sizing: StackFit.expand,
        children: [
          TickerMode(
              enabled: !showStockingDetails, child: _buildContent(context)),
          if (showStockingDetails)
            CrabStockingDetailsPage(
              key: ValueKey(crab.id),
              crab: crab,
              loadProfile: widget.crabService.loadStockingProfile,
              photoToken: widget.crabService.token,
              onBack: backToLot,
              breadcrumb: InboundLotBreadcrumb(
                lotCode: lot.batchCode,
                detailLabel: 'Thông tin lúc thả',
                onLotDetail: backToLot,
                onInboundList: widget.onBack,
                onDashboard: widget.onNavigate == null
                    ? null
                    : () => widget.onNavigate!(AppRoute.dashboard),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final lot = widget.service.findById(widget.lotId);
    if (lot == null) {
      return Center(
        child: _loading
            ? const CircularProgressIndicator()
            : Text('Không tìm thấy lô',
                style: GoogleFonts.beVietnamPro(
                    color: LotDetailTokens.textSecondary)),
      );
    }

    final placed = lot.inboundStockedQuantity;
    final inspection = widget.service.inspectionStateFor(lot.id);
    final report = inspection.details?.latestReport ??
        inspection.confirmedStaffAssignment?.latestReport;
    final stats = LotInspectionStatistics.fromReports(
        rows: lot.isPartialScope
            ? null
            : (_metricsScope == widget.service.inspectionScopeGeneration
                ? _areaRows
                : null),
        areaIds: lot.farmingAreaIds,
        legacyReport: report);
    final target = lot.registrationTargetQuantity ?? stats.eligible;
    final progress = target != null && target > 0
        ? (placed / target).clamp(0.0, 1.0).toDouble()
        : null;
    final crabs =
        widget.crabService.crabsInLot(lotId: lot.id, lotCode: lot.batchCode);
    final canManage = widget.service.canManageLot(lot);
    final directAssignment = canManage && !lot.isClosed &&
        lot.farmingAreaIds.length == 1 &&
        (lot.inboundDisplayStatus == CrabLotWorkflowStatus.pendingStocking ||
            lot.inboundDisplayStatus == CrabLotWorkflowStatus.pendingAssignment);
    final action = directAssignment
        ? ('Phân công thả cua', 2)
        : _primaryAction(lot.inboundDisplayStatus,
            canManage: canManage, closed: lot.isClosed);
    void openAction(int tab) {
      if (directAssignment) setState(() => _headerAssignmentRequested = true);
      _selectTab(tab);
    }
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LotDetailFixedHeaderDelegate.pageInset,
              vertical: 8,
            ),
            child: InboundLotBreadcrumb(
              lotCode: lot.batchCode,
              onDashboard: widget.onNavigate == null
                  ? null
                  : () => widget.onNavigate!(AppRoute.dashboard),
              onInboundList: widget.onBack,
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: LotDetailFixedHeaderDelegate(
            horizontalInset: LotDetailFixedHeaderDelegate.pageInset,
            topCorners: true,
            child: LayoutBuilder(builder: (context, constraints) {
              final compact = constraints.maxWidth < 720;
              final name = lot.lotName == lot.batchCode
                  ? lot.batchCode
                  : '${lot.lotName} · ${lot.batchCode}';
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(children: [
                  IconButton(
                      tooltip: 'Về danh sách lô',
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back)),
                  Expanded(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.beVietnamPro(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: LotDetailTokens.textPrimary))),
                  const SizedBox(width: 8),
                  CrabLotStatusBadge(
                      status: lot.inboundDisplayStatus,
                      isClosed: lot.isClosed),
                  if (_loading && !compact) ...[
                    const SizedBox(width: 8),
                    const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                  ],
                  if (action != null)
                    if (compact)
                      if (directAssignment ||
                          ((action.$1 == 'Quản lý phân công' ||
                                  action.$1 == 'Phân bổ và phân công') &&
                              lot.workflowStatus ==
                                  CrabLotWorkflowStatus.allocating))
                        IconButton.filled(
                            tooltip: action.$1,
                            onPressed: () => openAction(action.$2),
                            icon: const Icon(Icons.assignment_outlined))
                      else
                        IconButton(
                            tooltip: action.$1,
                            onPressed: () => openAction(action.$2),
                            icon: const Icon(Icons.arrow_forward_rounded))
                    else ...[
                      const SizedBox(width: 8),
                      if (directAssignment ||
                          ((action.$1 == 'Quản lý phân công' ||
                                  action.$1 == 'Phân bổ và phân công') &&
                              lot.workflowStatus ==
                                  CrabLotWorkflowStatus.allocating))
                        FilledButton.icon(
                          onPressed: () => openAction(action.$2),
                          icon: const Icon(Icons.assignment_outlined, size: 18),
                          label: Text(action.$1),
                        )
                      else
                        TextButton(
                            onPressed: () => openAction(action.$2),
                            child: Text(action.$1))
                    ],
                ]),
              );
            }),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: LotDetailFixedHeaderDelegate.pageInset),
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _compactSummary(
                lot.isPartialScope ? null : lot.initialQuantity,
                stats,
                placed,
                target,
                progress,
                lot.inboundDisplayStatus,
                completedAreas: lot.stockingAreasCompleted,
                totalAreas: lot.stockingAreasTotal,
                approvedShortfall: lot.approvedStockingShortfallQuantity,
                onShortfallHistory: canManage ? () => _openShortfallHistory(lot) : null,
              ),
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: LotDetailFixedHeaderDelegate(
            horizontalInset: LotDetailFixedHeaderDelegate.pageInset,
            bottomCorners: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: UnderlineTabIndicator(
                    borderSide:
                        BorderSide(color: LotDetailTokens.primary, width: 3)),
                dividerColor: LotDetailTokens.border,
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.pressed) ||
                      (states.contains(WidgetState.focused) &&
                          FocusManager.instance.highlightMode ==
                              FocusHighlightMode.traditional)) {
                    return LotDetailTokens.primary.withValues(alpha: 0.10);
                  }
                  return Colors.transparent;
                }),
                labelColor: LotDetailTokens.primary,
                unselectedLabelColor: LotDetailTokens.textSecondary,
                labelStyle:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                unselectedLabelStyle:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                labelPadding: const EdgeInsets.symmetric(horizontal: 16),
                onTap: _selectTab,
                tabs: const [
                  Tab(child: _LotTabLabel('Tổng quan')),
                  Tab(child: _LotTabLabel('Kiểm tra tiếp nhận')),
                  Tab(child: _LotTabLabel('Thả cua theo khu')),
                  Tab(child: _LotTabLabel('Cua đã phân hộp')),
                  Tab(child: _LotTabLabel('Hình ảnh')),
                  Tab(child: _LotTabLabel('Lịch sử')),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final workflow = <Widget>[
                if (widget.service.canManageLot(lot) &&
                    (lot.workflowStatus == CrabLotWorkflowStatus.allocating ||
                        lot.stockedAt != null ||
                        lot.registrationTargetQuantity != null))
                  CrabLotStockingSection(
                    key: ValueKey((
                      widget.service,
                      widget.crabService,
                      widget.service.inspectionScopeGeneration,
                      widget.crabService.scopeGeneration,
                      lot.id
                    )),
                    inbound: widget.service,
                    crabs: widget.crabService,
                    lot: lot,
                    enabled: !_writing,
                    takeHeaderAssignmentRequest: _headerAssignmentRequested
                        ? _takeHeaderAssignmentRequest : null,
                  ),
              ];
              final details = <Widget>[_overviewSections(lot)];
              Widget tabPage(String id, List<Widget> children) => Padding(
                    key: ValueKey('${lot.id}-$id'),
                    padding: const EdgeInsets.fromLTRB(
                        LotDetailFixedHeaderDelegate.pageInset,
                        12,
                        LotDetailFixedHeaderDelegate.pageInset,
                        32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  );
              final imageUrls = lot.imageUrls.isNotEmpty
                  ? lot.imageUrls
                  : <String>{
                      for (final crab in crabs)
                        if (widget.crabService.profileOf(crab.id)
                            case final profile?) ...[
                          ...profile.imageUrls,
                          if (profile.avatarUrl != null) profile.avatarUrl!
                        ]
                    }.where((url) => url.trim().isNotEmpty).toList();
              final history = CrabLotDetailHistory(
                  lot: lot,
                  imageUrls: imageUrls,
                  token: widget.crabService.token,
                  onAddPhotos: widget.service.canUploadLotPhotos(lot)
                      ? () => _addPhotos(lot.id)
                      : null);
              final pages = <Widget>[
                tabPage('overview', [
                  if (lot.isPartialScope)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: LotDetailTokens.activeTab,
                        border: Border.all(color: LotDetailTokens.border),
                        borderRadius:
                            BorderRadius.circular(LotDetailTokens.inputRadius),
                      ),
                      child: const Row(children: [
                        Icon(Icons.info_outline,
                            size: 20, color: LotDetailTokens.primary),
                        SizedBox(width: 8),
                        Expanded(
                            child: Text(
                          'Đang xem các khu vực trong phạm vi quản lý của bạn.',
                          style: TextStyle(
                              color: LotDetailTokens.textPrimary, fontSize: 14),
                        )),
                      ]),
                    ),
                  if (!lot.isPartialScope)
                    _summaryCard(LotQuantityReconciliation(
                      declared: lot.initialQuantity,
                      received: stats.received ?? lot.actualReceivedQuantity,
                      accepted: stats.eligible,
                      dead: stats.dead ?? lot.inspectionDeadQuantity,
                      placed: placed,
                      target: target,
                      approvedShortfall: _visibleShortfalls?.values.fold<int>(
                        0, (total, area) => total + area.before - area.after,
                      ),
                    )),
                  if (lot.farmingAreaIds.isNotEmpty) _overviewAreas(lot),
                  if (lot.isClosed)
                    GlassCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Đã kết thúc: ${_date(lot.closedAt!)}'),
                              Text('Phương án: ${lot.closeDisposition ?? "—"}'),
                              for (final e in const {
                                'registeredCountAtClose': 'Đã đăng ký',
                                'aliveCountAtClose': 'Còn sống',
                                'unmoltedCountAtClose': 'Chưa lột',
                                'moltedCountAtClose': 'Đã lột',
                                'harvestedCountAtClose': 'Thu hoạch',
                                'deadCountAtClose': 'Chết',
                                'missingCountAtClose': 'Thất lạc',
                                'unstockedCountAtClose': 'Chưa thả'
                              }.entries)
                                Text(
                                    '${e.value}: ${lot.closeCounts[e.key] ?? "—"}'),
                            ])),
                  const SizedBox(height: 16),
                  ...details,
                ]),
                tabPage('inspection', [
                  if (widget.service.canManageLot(lot))
                    CrabLotInspectionSection(
                        key: ValueKey(
                            (widget.service.inspectionScopeGeneration, lot.id)),
                        service: widget.service,
                        crabService: widget.crabService,
                        compactTable: true,
                        onReportsChanged: _refreshLotInBackground,
                        lotId: lot.id)
                  else
                    const Text(
                        'Không có quyền quản lý kiểm tra trong phạm vi này.'),
                ]),
                tabPage('assignment', [
                  if (workflow.isNotEmpty)
                    ...workflow
                  else
                    const Text('Chưa có công việc thả cua khả dụng.'),
                ]),
                tabPage('crabs', [
                  AssignedCrabsPanel(
                    onOpenStockingDetails: (crab) => setState(() {
                      _stockingCrab = crab;
                      _stockingCrabScope = widget.crabService.scopeGeneration;
                    }),
                    crabs: _placedScope == widget.crabService.scopeGeneration
                        ? _placedCrabs
                        : const [],
                    loading: _placedScope == widget.crabService.scopeGeneration &&
                        _placedLoading &&
                        !_placedLoaded &&
                        _placedError == null,
                    error: _placedScope == widget.crabService.scopeGeneration
                        ? _placedError
                        : null,
                    onRetry: _loadPlacedCrabs,
                    onManageAssignment: widget.service.canManageLot(lot) &&
                            !lot.isClosed &&
                            lot.workflowStatus ==
                                CrabLotWorkflowStatus.allocating &&
                            (target ?? 0) > 0
                        ? () => _selectTab(2)
                        : null,
                  ),
                ]),
                tabPage('images', [
                  GlassCard(
                      padding:
                          const EdgeInsets.all(LotDetailTokens.cardPadding),
                      child: history.gallery()),
                ]),
                tabPage('timeline', [
                  if (widget.service.canManageLot(lot) && !lot.isPartialScope)
                    if (_selectedTab == 5)
                      GlassCard(
                        padding:
                            const EdgeInsets.all(LotDetailTokens.cardPadding),
                        child: CrabLotActivityHistory(
                          key: ValueKey((
                            lot.id,
                            widget.service.inspectionScopeGeneration
                          )),
                          load: (offset) => widget.service
                              .loadActivityHistory(lot.id, offset),
                        ),
                      )
                    else
                      const SizedBox.shrink()
                  else
                    const Text(
                        'Bạn cần quyền quản lý toàn bộ khu của lô để xem nhật ký.'),
                ]),
              ];
              return pages[_selectedTab];
            },
          ),
        ),
      ],
    );
  }

  (String, int)? _primaryAction(CrabLotWorkflowStatus status,
      {required bool canManage, required bool closed}) {
    if (closed ||
        status == CrabLotWorkflowStatus.cancelled ||
        status == CrabLotWorkflowStatus.rejected) {
      return ('Xem lịch sử', 5);
    }
    return switch (status) {
      CrabLotWorkflowStatus.pending || CrabLotWorkflowStatus.inspecting => (
          'Xem kiểm tra lô cua',
          1
        ),
      CrabLotWorkflowStatus.pendingStocking => (
          canManage ? 'Phân bổ và phân công' : 'Xem phân bổ',
          2
        ),
      CrabLotWorkflowStatus.pendingAssignment =>
        (canManage ? 'Phân công thả cua' : 'Xem phân công', 2),
      CrabLotWorkflowStatus.waitingStocking ||
      CrabLotWorkflowStatus.allocating ||
      CrabLotWorkflowStatus.pendingApproval =>
        (canManage ? 'Quản lý phân công' : 'Xem phân công', 2),
      CrabLotWorkflowStatus.completed => ('Xem cua đã phân hộp', 3),
      _ => null,
    };
  }

  Future<void> _openShortfallHistory(FarmingBatchRecord lot) {
    final scope = widget.service.inspectionScopeGeneration;
    final service = widget.service.stockingService;
    return showShortfallHistoryDialog(
      context,
      title: 'Lịch sử duyệt báo thiếu · ${lot.batchCode}',
      history: service.loadAreaTasks(lot).then((tasks) =>
          Future.wait<ShortfallHistoryGroup>(tasks.map((task) async => (
                area: widget.service.inspectionAreaName(task.farmingAreaId),
                entries: await service.loadShortfallHistory(task),
              )))),
      scopeCurrent: () =>
          mounted && scope == widget.service.inspectionScopeGeneration,
    );
  }

  Widget _compactSummary(int? declared, LotInspectionStatistics stats,
      int placed, int? target, double? progress, CrabLotWorkflowStatus status,
      {int? completedAreas, int? totalAreas, int? approvedShortfall, VoidCallback? onShortfallHistory}) {
    final steps = status.detailProgressSteps;
    final stage = steps.indexOf(status);
    final stopped = status == CrabLotWorkflowStatus.cancelled ||
        status == CrabLotWorkflowStatus.rejected;
    final labels = steps.map((step) => step.label).toList();
    final metrics = [
      ('Khai báo', declared),
      ('Thực nhận', stats.received),
      ('Cua được tiếp nhận', stats.eligible),
      ('Chết khi kiểm tra', stats.dead),
      ('Đã phân hộp', placed),
      (
        'Chưa phân hộp',
        target == null ? null : (target - placed).clamp(0, target)
      ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      const gap = 10.0;
      final columns = constraints.maxWidth >= 640 ? 3 : 2;
      final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
      final stepWidth = (constraints.maxWidth - 24) / labels.length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _summaryCard(ScrollConfiguration(
              behavior:
                  ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var index = 0; index < labels.length; index++)
                      SizedBox(
                        width: stepWidth < 100 ? 100 : stepWidth,
                        child: Column(
                          children: [
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                Row(children: [
                                  Expanded(
                                      child: Divider(
                                          thickness: 2,
                                          color: index == 0
                                              ? Colors.transparent
                                              : index <= stage
                                                  ? LotDetailTokens.primary
                                                  : LotDetailTokens.border)),
                                  Expanded(
                                      child: Divider(
                                          thickness: 2,
                                          color: index == labels.length - 1
                                              ? Colors.transparent
                                              : index < stage
                                                  ? LotDetailTokens.primary
                                                  : LotDetailTokens.border)),
                                ]),
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: index < stage
                                      ? LotDetailTokens.primary
                                      : index == stage
                                          ? (stopped
                                              ? LotDetailTokens.danger
                                              : kLotAmber)
                                          : LotDetailTokens.border,
                                  foregroundColor: index <= stage
                                      ? Colors.white
                                      : LotDetailTokens.textSecondary,
                                  child: index < stage
                                      ? const Icon(Icons.check, size: 15)
                                      : index == stage &&
                                              stopped
                                          ? const Icon(Icons.close, size: 15)
                                          : Text('${index + 1}'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(labels[index],
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                  ],
                ),
              ))),
          const SizedBox(height: gap),
          Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final (label, value) in metrics)
                SizedBox(
                  width: width,
                  child: _summaryCard(Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: const TextStyle(
                              color: LotDetailTokens.textSecondary)),
                      const SizedBox(height: 4),
                      Text(value == null ? '—' : '$value con',
                          style: TextStyle(
                              color: label == 'Chết khi kiểm tra' &&
                                      (value ?? 0) > 0
                                  ? LotDetailTokens.danger
                                  : LotDetailTokens.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w700)),
                    ],
                  )),
                ),
            ],
          ),
          const SizedBox(height: gap),
          _summaryCard(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 8,
                children: [
                  const Text('Tiến độ phân hộp',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        target == null ? 'Chưa chốt chỉ tiêu' : '$placed / $target con',
                        style: const TextStyle(
                          color: LotDetailTokens.primary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (totalAreas != null && totalAreas > 0 && completedAreas != null)
                        Text(
                          '$completedAreas / $totalAreas khu đã hoàn thành',
                          style: const TextStyle(color: LotDetailTokens.textSecondary),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress ?? 0,
                  minHeight: 7,
                  backgroundColor: LotDetailTokens.border,
                  color: LotDetailTokens.primary,
                ),
              ),
              if (((approvedShortfall ?? 0) > 0 ||
                      (target != null && stats.eligible != null && target < stats.eligible!)) &&
                  onShortfallHistory != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: onShortfallHistory,
                    icon: const Icon(Icons.history, size: 18),
                    label: const Text('Theo chỉ tiêu đã điều chỉnh'),
                  ),
                ),
              if (approvedShortfall != null && approvedShortfall > 0 && target != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Chỉ tiêu ${target + approvedShortfall} → $target con'
                  ' · Đã duyệt thiếu $approvedShortfall con',
                  style: const TextStyle(
                    color: LotDetailTokens.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ] else if (onShortfallHistory == null && stats.eligible != null && target != null && target < stats.eligible!) ...[
                const SizedBox(height: 10),
                const Text('Theo chỉ tiêu đã điều chỉnh',
                    style: TextStyle(color: LotDetailTokens.textSecondary)),
              ],
              if ((stats.liveNotAccepted ?? 0) > 0) ...[
                const SizedBox(height: 6),
                Text('Cua sống không tiếp nhận: ${stats.liveNotAccepted} con'),
              ],
            ],
          )),
          const SizedBox(height: gap),
        ],
      );
    });
  }

  Widget _summaryCard(Widget child) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: LotDetailTokens.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: LotDetailTokens.border),
        ),
        child: child,
      );
  Future<void> _addPhotos(String lotId) async {
    final area = widget.service.areaId;
    final picked = await FilePicker.platform
        .pickFiles(type: FileType.image, allowMultiple: true);
    if (!mounted || picked == null || widget.service.areaId != area) return;
    final paths = picked.paths.whereType<String>().toList();
    if (paths.isEmpty) return;
    final updated = await widget.service.uploadPhotos(lotId, paths);
    if (!mounted || widget.service.areaId != area) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(updated == null
            ? widget.service.error ?? 'Không tải được ảnh.'
            : 'Đã tải ảnh lên.')));
  }

  Widget _overviewSections(FarmingBatchRecord lot) {
    final transport = lot.transportationMethod == 'Khác'
        ? lot.otherTransportationMethod ?? 'Khác'
        : lot.transportationMethod ?? _transport(lot.notes);
    final weight = lot.totalWeightKg == null
        ? '—'
        : '${VietnameseWeightInputFormatter.fromNumber(lot.totalWeightKg, decimals: 3)} kg';
    final inbound =
        _infoGroup('Thông tin nhập lô', Icons.local_shipping_outlined, [
      (
        'Ngày giờ nhập',
        switch (lot.importTimeInVietnam) {
          final time? =>
            '${_date(time)} · ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
          null => _date(lot.startDate),
        },
      ),
      (
        'Nhà cung cấp',
        lot.supplierName?.trim().isNotEmpty == true ? lot.supplierName! : '—'
      ),
      (
        'Phương thức vận chuyển',
        transport?.trim().isNotEmpty == true ? transport! : 'Chưa ghi nhận'
      ),
      ('Ghi chú', _userNotes(lot.notes) ?? 'Không có ghi chú'),
    ]);
    final weights = _infoGroup('Trọng lượng khai báo', Icons.scale_outlined, [
      ('Tổng trọng lượng khai báo', weight),
      (
        'Trung bình theo khai báo',
        lot.averageWeightGram == null
            ? '—'
            : '${lot.averageWeightGram!.toStringAsFixed(0)} g/con'
      ),
      if (lot.weightMinGram != null || lot.weightMaxGram != null)
        (
          'Khoảng trọng lượng khai báo',
          '${lot.weightMinGram?.toStringAsFixed(0) ?? "—"} – ${lot.weightMaxGram?.toStringAsFixed(0) ?? "—"} g'
        ),
    ]);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 640) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              inbound,
              const SizedBox(height: 16),
              weights,
            ]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: inbound),
          const SizedBox(width: 16),
          Expanded(child: weights),
        ],
      );
    });
  }

  Map<String, ({int before, int after})>? get _visibleShortfalls =>
      _shortfallScope == widget.service.inspectionScopeGeneration
          ? _approvedShortfalls
          : null;

  Widget _overviewAreas(FarmingBatchRecord lot) {
    final plan = lot.plannedAreaQuantities;
    final hasAllocation = plan.values.any((quantity) => quantity > 0);
    return _summaryCard(Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Phân bổ theo khu vực',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            TextButton(
              onPressed: () => _selectTab(2),
              child: const Text('Xem thả cua theo khu'),
            ),
          ],
        ),
        for (final area in lot.farmingAreaIds) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                Expanded(child: Text(widget.service.inspectionAreaName(area))),
                Text(switch (_visibleShortfalls?[area.toLowerCase()]) {
                  final change? => '${change.before} → ${change.after} con',
                  null => switch (plan[area.toLowerCase()] ?? plan[area]) {
                    final quantity? when hasAllocation => '$quantity con ban đầu',
                    _ => '—',
                  },
                }),
              ],
            ),
          ),
        ],
      ],
    ));
  }

  static final _transportLine = RegExp(
    r'^\s*Phương thức(?: vận chuyển)?\s*:\s*(.*)$',
    caseSensitive: false,
  );

  String? _transport(String? notes) {
    for (final line in (notes ?? '').split(RegExp(r'\r?\n'))) {
      final value = _transportLine.firstMatch(line)?.group(1)?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  String? _userNotes(String? notes) {
    final value = (notes ?? '')
        .split(RegExp(r'\r?\n'))
        .where((line) => !_transportLine.hasMatch(line))
        .join('\n')
        .trim();
    return value.isEmpty ? null : value;
  }

  Widget _infoGroup(
      String title, IconData icon, List<(String, String)> fields) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: LotDetailTokens.surface,
          border: Border.all(color: LotDetailTokens.border),
          borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 20, color: LotDetailTokens.primary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(title,
                  style: GoogleFonts.beVietnamPro(
                      color: LotDetailTokens.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) {
          const gap = 16.0;
          final width = constraints.maxWidth >= 280
              ? (constraints.maxWidth - gap) / 2
              : constraints.maxWidth;
          return Wrap(
            spacing: gap,
            runSpacing: 12,
            children: [
              for (final (label, value) in fields)
                SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: const TextStyle(
                              color: LotDetailTokens.textSecondary,
                              fontSize: 13)),
                      const SizedBox(height: 3),
                      Text(value,
                          style: const TextStyle(
                              color: LotDetailTokens.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
            ],
          );
        }),
      ]),
    );
  }
}

/// Pins the identity or tabs while the naturally sized summary scrolls away.
class _LotTabLabel extends StatefulWidget {
  const _LotTabLabel(this.label);

  final String label;

  @override
  State<_LotTabLabel> createState() => _LotTabLabelState();
}

class _LotTabLabelState extends State<_LotTabLabel> {
  int? _pressedPointer;

  void _release(PointerEvent event) {
    if (_pressedPointer == event.pointer) {
      setState(() => _pressedPointer = null);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (event.buttons == kPrimaryButton && _pressedPointer == null) {
            setState(() => _pressedPointer = event.pointer);
          }
        },
        onPointerUp: _release,
        onPointerCancel: _release,
        child: AnimatedScale(
          scale: _pressedPointer == null ? 1 : 0.96,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Text(widget.label),
        ),
      );
}

class LotDetailFixedHeaderDelegate extends SliverPersistentHeaderDelegate {
  const LotDetailFixedHeaderDelegate({
    required this.child,
    this.horizontalInset = 0,
    this.topCorners = false,
    this.bottomCorners = false,
  });
  static const double pageInset = 16;
  final Widget child;
  final double horizontalInset;
  final bool topCorners;
  final bool bottomCorners;

  @override
  double get minExtent => 48;

  @override
  double get maxExtent => 48;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalInset),
        child: Material(
          color: LotDetailTokens.surface,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(topCorners ? LotDetailTokens.radius : 0),
            bottom: Radius.circular(bottomCorners ? LotDetailTokens.radius : 0),
          ),
          clipBehavior: Clip.antiAlias,
          elevation: overlapsContent ? 1 : 0,
          child: SizedBox.expand(child: child),
        ),
      );

  @override
  bool shouldRebuild(covariant LotDetailFixedHeaderDelegate oldDelegate) =>
      child != oldDelegate.child ||
      horizontalInset != oldDelegate.horizontalInset ||
      topCorners != oldDelegate.topCorners ||
      bottomCorners != oldDelegate.bottomCorners;
}


class LotQuantityReconciliation extends StatelessWidget {
  const LotQuantityReconciliation({
    super.key,
    required this.declared,
    required this.received,
    required this.accepted,
    required this.dead,
    required this.placed,
    required this.target,
    required this.approvedShortfall,
  });

  final int declared, placed;
  final int? received, accepted, dead, target, approvedShortfall;

  @override
  Widget build(BuildContext context) {
    final r = received;
    final a = accepted;
    final t = target;
    final shortfall = approvedShortfall;
    final intake = r == null
        ? 'Chưa có số thực nhận'
        : r < declared
            ? 'Thiếu khi nhận hàng: ${declared - r} con'
            : r > declared
                ? 'Nhận dư: ${r - declared} con'
                : 'Đủ số khai báo';
    final excluded = r != null && a != null && r >= a ? r - a : null;
    final remaining = t == null ? null : (t - placed).clamp(0, t);
    final theme = Theme.of(context);
    final stages = [
      (
        title: 'Khi nhận hàng',
        icon: Icons.local_shipping_outlined,
        quantity: 'Khai báo $declared con → Thực nhận ${r == null ? '—' : '$r con'}',
        details: [(intake, r != null && r < declared)],
      ),
      (
        title: 'Sau kiểm tra',
        icon: Icons.fact_check_outlined,
        quantity: 'Tiếp nhận ${a == null ? '—' : '$a con'}',
        details: [
          if (excluded == null)
            ('Chưa chốt tiếp nhận', false)
          else
            ('Không tiếp nhận: $excluded con', excluded > 0),
          if (dead != null) ('Chết khi kiểm tra: $dead con', dead! > 0),
        ],
      ),
      (
        title: 'Khi thả cua',
        icon: Icons.inventory_2_outlined,
        quantity: 'Đã phân hộp $placed${t == null ? '' : '/$t'} con',
        details: [
          if (shortfall != null && shortfall > 0)
            ('Thiếu khi thả đã duyệt: $shortfall con', true),
          (remaining == null ? 'Chưa chốt chỉ tiêu' : 'Còn phải thả: $remaining con', false),
        ],
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Đối chiếu số lượng',
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) {
          const gap = 12.0;
          final wide = constraints.maxWidth >= 840;
          final width = wide ? (constraints.maxWidth - 2 * gap) / 3 : constraints.maxWidth;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final stage in stages)
                Container(
                  width: width,
                  constraints: BoxConstraints(minHeight: wide ? 140 : 0),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: LotDetailTokens.activeTab.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: LotDetailTokens.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(stage.icon, size: 20, color: LotDetailTokens.primary),
                          const SizedBox(width: 8),
                          Expanded(child: Text(stage.title, style: theme.textTheme.titleSmall)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(stage.quantity, style: theme.textTheme.titleMedium?.copyWith(
                        color: LotDetailTokens.textPrimary,
                        fontWeight: FontWeight.w700,
                      )),
                      const SizedBox(height: 6),
                      for (final (label, highlighted) in stage.details)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(
                            color: highlighted ? LotDetailTokens.warning : LotDetailTokens.textSecondary,
                            fontWeight: highlighted ? FontWeight.w700 : null,
                          )),
                        ),
                    ],
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }
}
