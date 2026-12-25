import '../../widgets/lot/inbound_lot_breadcrumb.dart';
import '../../models/crab_individual.dart';
import '../../theme/lot_detail_design.dart';
import '../../utils/vietnamese_weight_input_formatter.dart';
import 'dart:async';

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

  void _selectTab(int index) {
    if (_selectedTab == index) return;
    _loadAreaMetrics();
    // Keep the compact header visible when switching from a long tab.
    if (_scrollController.hasClients && _scrollController.offset > 192) {
      _scrollController.jumpTo(192);
    }
    setState(() => _selectedTab = index);
    if (_tabController.index != index) _tabController.animateTo(index);
    if (index == 3) unawaited(_loadPlacedCrabs());
  }

  Timer? _placedRefreshTimer;
  List<CrabIndividual> _placedCrabs = [];
  String? _placedError;
  int? _placedScope;
  int _placedRequest = 0;
  bool _placedLoading = false;

  Future<void> _loadPlacedCrabs() async {
    final scope = widget.crabService.scopeGeneration;
    if (_placedLoading && _placedScope == scope) return;
    final request = ++_placedRequest;
    bool current() => mounted && request == _placedRequest &&
        scope == widget.crabService.scopeGeneration;
    setState(() {
      if (_placedScope != scope) _placedCrabs = [];
      _placedScope = scope;
      _placedLoading = true;
      _placedError = null;
    });
    try {
      final rows = await widget.crabService.loadPlacedCrabsForLot(widget.lotId);
      if (current()) setState(() => _placedCrabs = rows);
    } catch (_) {
      if (current()) setState(() => _placedError = 'Không tải được cua đã phân hộp.');
    } finally {
      if (current()) setState(() => _placedLoading = false);
    }
  }

  Timer? _lotRefreshTimer;
  bool _refreshingInBackground = false;
  List<Map<String, dynamic>>? _areaRows;
  int _metricsRequest = 0;
  int? _metricsScope;

  Future<void> _loadAreaMetrics() async {
    final request = ++_metricsRequest;
    final scope = widget.service.inspectionScopeGeneration;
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
      if (_selectedTab == 3) unawaited(_loadPlacedCrabs());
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

  Future<void> _refreshLotInBackground() async {
    if (!mounted || _loading || _writing || _refreshingInBackground) return;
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
        ? _stockingCrab : null;
    final showStockingDetails = lot != null && crab != null;
    void backToLot() => setState(() => _stockingCrab = null);
    return LotDetailDesign(
      child: IndexedStack(
        index: showStockingDetails ? 1 : 0,
        sizing: StackFit.expand,
        children: [
          TickerMode(enabled: !showStockingDetails, child: _buildContent(context)),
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
                    ? null : () => widget.onNavigate!(AppRoute.dashboard),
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
                style: GoogleFonts.beVietnamPro(color: LotDetailTokens.textSecondary)),
      );
    }

    final placed = lot.placedCount;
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
    final action = _primaryAction(lot.displayWorkflowStatus,
        canManage: widget.service.canManageLot(lot), closed: lot.isClosed);
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LotDetailFixedHeaderDelegate.pageInset, vertical: 12,
            ),
            child: InboundLotBreadcrumb(
              lotCode: lot.batchCode,
              onDashboard: widget.onNavigate == null
                  ? null : () => widget.onNavigate!(AppRoute.dashboard),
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
                    status: lot.displayWorkflowStatus, isClosed: lot.isClosed),
                if (_loading && !compact) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                ],
                if (action != null)
                  if (compact)
                    if (action.$1 == 'Quản lý phân công' &&
                        lot.workflowStatus == CrabLotWorkflowStatus.allocating)
                      IconButton.filled(
                          tooltip: action.$1,
                          onPressed: () => _selectTab(action.$2),
                          icon: const Icon(Icons.assignment_outlined))
                    else
                      IconButton(
                          tooltip: action.$1,
                          onPressed: () => _selectTab(action.$2),
                          icon: const Icon(Icons.arrow_forward_rounded))
                  else ...[
                    const SizedBox(width: 8),
                    if (action.$1 == 'Quản lý phân công' &&
                        lot.workflowStatus == CrabLotWorkflowStatus.allocating)
                      FilledButton.icon(
                        onPressed: () => _selectTab(action.$2),
                        icon: const Icon(Icons.assignment_outlined, size: 18),
                        label: Text(action.$1),
                      )
                    else
                      TextButton(
                          onPressed: () => _selectTab(action.$2),
                          child: Text(action.$1))
                  ],
              ]),
              );
            }),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: LotDetailFixedHeaderDelegate.pageInset),
            child: Material(
              color: LotDetailTokens.surface,
              child: _compactSummary(
                lot.isPartialScope ? null : lot.initialQuantity,
                stats, placed, target, progress,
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
              overlayColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.focused) &&
                      FocusManager.instance.highlightMode == FocusHighlightMode.traditional
                      ? LotDetailTokens.primary.withValues(alpha: 0.10)
                      : Colors.transparent),
              labelColor: LotDetailTokens.primary,
              unselectedLabelColor: LotDetailTokens.textSecondary,
              labelStyle:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              unselectedLabelStyle:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              labelPadding: const EdgeInsets.symmetric(horizontal: 16),
              onTap: _selectTab,
              tabs: const [
                Tab(text: 'Tổng quan'),
                Tab(text: 'Kiểm tra lô cua'),
                Tab(text: 'Thả cua theo khu'),
                Tab(text: 'Cua đã phân hộp'),
                Tab(text: 'Hình ảnh'),
                Tab(text: 'Lịch sử'),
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
                  ),
              ];
              final details = <Widget>[_overviewSections(lot)];
              Widget tabPage(String id, List<Widget> children) => Padding(
                    key: ValueKey('${lot.id}-$id'),
                    padding: const EdgeInsets.fromLTRB(LotDetailFixedHeaderDelegate.pageInset, LotDetailTokens.pagePadding, LotDetailFixedHeaderDelegate.pageInset, 32),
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
                  if (lot.isPartialScope || lot.farmingAreaIds.length > 1)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: LotDetailTokens.activeTab,
                        border: Border.all(color: LotDetailTokens.border),
                        borderRadius: BorderRadius.circular(LotDetailTokens.inputRadius),
                      ),
                      child: const Row(children: [
                        Icon(Icons.info_outline, size: 20, color: LotDetailTokens.primary),
                        SizedBox(width: 8),
                        Expanded(child: Text(
                          'Các số liệu trên được tổng hợp từ toàn bộ khu vực thuộc lô cua.',
                          style: TextStyle(color: LotDetailTokens.textPrimary, fontSize: 14),
                        )),
                      ]),
                    ),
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
                        onReportsChanged: _loadAreaMetrics,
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
                        ? _placedCrabs : const [],
                    loading: _placedLoading && _placedCrabs.isEmpty,
                    error: _placedScope == widget.crabService.scopeGeneration ? _placedError : null,
                    onRetry: _loadPlacedCrabs,
                    onManageAssignment: widget.service.canManageLot(lot) &&
                            !lot.isClosed &&
                            lot.workflowStatus == CrabLotWorkflowStatus.allocating &&
                            (target ?? 0) > 0
                        ? () => _selectTab(2)
                        : null,
                  ),
                ]),
                tabPage('images', [
                  GlassCard(padding: const EdgeInsets.all(LotDetailTokens.cardPadding), child: history.gallery()),
                ]),
                tabPage('timeline', [
                  if (widget.service.canManageLot(lot) && !lot.isPartialScope)
                    if (_selectedTab == 5)
                      GlassCard(
                        padding: const EdgeInsets.all(LotDetailTokens.cardPadding),
                        child: CrabLotActivityHistory(
                          key: ValueKey((lot.id, widget.service.inspectionScopeGeneration)),
                          load: (offset) => widget.service.loadActivityHistory(lot.id, offset),
                        ),
                      )
                    else const SizedBox.shrink()
                  else
                    const Text('Bạn cần quyền quản lý toàn bộ khu của lô để xem nhật ký.'),
                ]),
              ];
              // Offstage children retain form state without contributing to page height.
              return Stack(children: [
                for (var i = 0; i < pages.length; i++)
                  Offstage(
                      offstage: i != _selectedTab,
                      child: TickerMode(
                          enabled: i == _selectedTab, child: pages[i])),
              ]);
            },
          ),
        ),
      ],
    );
  }

  (String, int)? _primaryAction(CrabLotWorkflowStatus status,
      {required bool canManage, required bool closed}) {
    if (closed || status == CrabLotWorkflowStatus.cancelled) {
      return ('Xem lịch sử', 5);
    }
    return switch (status) {
      CrabLotWorkflowStatus.pending || CrabLotWorkflowStatus.inspecting => (
          'Xem kiểm tra lô cua',
          1
        ),
      CrabLotWorkflowStatus.allocating ||
      CrabLotWorkflowStatus.pendingApproval =>
        (canManage ? 'Quản lý phân công' : 'Xem phân công', 2),
      CrabLotWorkflowStatus.completed => ('Xem cua đã phân hộp', 3),
      _ => null,
    };
  }

  Widget _compactSummary(int? declared, LotInspectionStatistics stats,
      int placed, int? target, double? progress) {
    String count(int? n) => n == null ? 'Chưa xác định' : '$n con';
    final difference = declared != null && stats.received != null
        ? stats.received! - declared
        : null;
    final eligible = stats.eligible;
    final isAdjusted = eligible != null && target != null && target < eligible;
    final dead = stats.dead ?? 0;
    final notAccepted = stats.liveNotAccepted ?? 0;
    const labelStyle =
        TextStyle(color: LotDetailTokens.textSecondary, fontSize: 13);
    const valueStyle = TextStyle(
      color: LotDetailTokens.textPrimary,
      fontSize: 17,
      fontWeight: FontWeight.w700,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, value, showsProgress) in [
                ('Khai báo', count(declared), false),
                ('Thực nhận', count(stats.received), false),
                ('Đủ điều kiện nuôi', count(eligible), false),
                ('Phân hộp', target == null ? count(placed) : '$placed / $target con', true),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: labelStyle),
                        const SizedBox(height: 2),
                        Text(value, style: valueStyle),
                        if (showsProgress) ...[
                          if (isAdjusted || target == null)
                            Text(
                              isAdjusted ? 'Chỉ tiêu đã điều chỉnh' : 'Chưa chốt chỉ tiêu',
                              style: labelStyle,
                            ),
                          if (progress != null) ...[
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: progress,
                              minHeight: 4,
                              backgroundColor: LotDetailTokens.border,
                              valueColor: AlwaysStoppedAnimation(LotDetailTokens.primary),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (dead > 0 || notAccepted > 0 || (difference ?? 0) != 0) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (dead > 0)
                  Text(
                    'Chết khi kiểm tra: $dead con',
                    style: labelStyle.copyWith(
                      color: LotDetailTokens.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (notAccepted > 0)
                  TextButton(
                    onPressed: () => _selectTab(1),
                    child: Text('Cua sống không tiếp nhận: $notAccepted con'),
                  ),
                if (difference != null && difference != 0)
                  Text(
                    'So với khai báo: ${difference > 0 ? '+' : ''}$difference con',
                    style: labelStyle,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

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
        _infoGroup('Thông tin nhập', Icons.local_shipping_outlined, [
      ('Ngày nhập', _date(lot.startDate)),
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
      return IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: inbound),
        const SizedBox(width: 16),
        Expanded(child: weights),
      ]));
    });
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
      padding: const EdgeInsets.all(20),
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
        const SizedBox(height: 16),
        for (final (label, value) in fields)
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: GoogleFonts.beVietnamPro(
                            color: LotDetailTokens.textSecondary, fontSize: 13)),
                    const SizedBox(height: 3),
                    Text(value,
                        style: GoogleFonts.beVietnamPro(
                            color: LotDetailTokens.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
                  ])),
      ]),
    );
  }
}

/// Pins the identity or tabs while the naturally sized summary scrolls away.
class LotDetailFixedHeaderDelegate extends SliverPersistentHeaderDelegate {
  const LotDetailFixedHeaderDelegate({
    required this.child,
    this.horizontalInset = 0,
    this.topCorners = false,
    this.bottomCorners = false,
  });
  static const double pageInset = 22;
  final Widget child;
  final double horizontalInset;
  final bool topCorners;
  final bool bottomCorners;

  @override
  double get minExtent => 48;

  @override
  double get maxExtent => 48;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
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
      child != oldDelegate.child || horizontalInset != oldDelegate.horizontalInset ||
      topCorners != oldDelegate.topCorners || bottomCorners != oldDelegate.bottomCorners;
}
