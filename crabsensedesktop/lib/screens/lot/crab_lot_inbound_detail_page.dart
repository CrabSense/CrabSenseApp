import '../../utils/vietnamese_weight_input_formatter.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/crab_lot_status.dart';
import '../../models/crab_lot_inspection_models.dart';
import '../../utils/stocking_area_decisions.dart';
import '../../widgets/lot/assigned_crabs_panel.dart';
import '../../navigation/app_route.dart';
import '../../services/crab_lot_inbound_service.dart';
import '../../services/crab_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/dashboard/glass_card.dart';
import '../../widgets/lot/crab_lot_status_badge.dart';
import '../../widgets/lot/crab_lot_stocking_section.dart';
import '../../widgets/lot/crab_lot_inspection_section.dart';
import '../../widgets/lot/crab_lot_detail_history.dart';
import '../../widgets/crab/crab_auth_image.dart';

class CrabLotInboundDetailPage extends StatefulWidget {
  const CrabLotInboundDetailPage({
    super.key,
    required this.lotId,
    this.initialTab = 0,
    required this.service,
    required this.crabService,
    required this.onBack,
    this.onNavigate,
    this.onOpenCrab,
  });

  final String lotId;
  final int initialTab;
  final CrabLotInboundService service;
  final CrabService crabService;
  final VoidCallback onBack;
  final void Function(AppRoute route)? onNavigate;
  final void Function(String crabId)? onOpenCrab;

  @override
  State<CrabLotInboundDetailPage> createState() =>
      _CrabLotInboundDetailPageState();
}

class _CrabLotInboundDetailPageState extends State<CrabLotInboundDetailPage> {
  var _loading = false;
  late int _selectedTab = widget.initialTab.clamp(0, 5).toInt();
  bool _writing = false;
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
    widget.service.addListener(_rebuild);
    widget.crabService.addListener(_rebuild);
    _refresh();
    _lotRefreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshLotInBackground(),
    );
  }

  @override
  void dispose() {
    _lotRefreshTimer?.cancel();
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

  @override
  Widget build(BuildContext context) {
    final lot = widget.service.findById(widget.lotId);
    if (lot == null) {
      return Center(
        child: _loading
            ? const CircularProgressIndicator()
            : Text('Không tìm thấy lô',
                style: GoogleFonts.notoSans(color: DashboardColors.textMuted)),
      );
    }

    final placed = lot.placedCount;
    final inspection = widget.service.inspectionStateFor(lot.id);
    final report = inspection.details?.latestReport ??
        inspection.confirmedStaffAssignment?.latestReport;
    int? received;
    int? eligible;
    final rows = _metricsScope == widget.service.inspectionScopeGeneration
        ? _areaRows
        : null;
    if (rows != null && rows.isNotEmpty) {
      final expected = lot.farmingAreaIds.map((id) => id.toLowerCase()).toSet();
      final byArea = <String, Map<String, dynamic>>{};
      var valid = expected.isNotEmpty;
      for (final row in rows) {
        final id = row['farmingAreaId'];
        if (id is! String ||
            !expected.contains(id.toLowerCase()) ||
            byArea.containsKey(id.toLowerCase())) {
          valid = false;
          break;
        }
        byArea[id.toLowerCase()] = row;
      }
      if (valid && byArea.length == expected.length) {
        final quantities = byArea.values.map((r) => r['actualQuantity']);
        if (quantities.every((n) => n is int && n >= 0)) {
          received = quantities.cast<int>().fold<int>(0, (a, b) => a + b);
        }
        try {
          final decisions = StockingAreaDecisions.fromRows(rows,
              expectedAreas: lot.farmingAreaIds);
          if (decisions.allDecided) {
            eligible = byArea.values.fold<int>(
                0, (sum, row) => sum + (row['acceptedLiveQuantity'] as int));
          }
        } on FormatException {
          // Keep the unverified total unavailable.
        }
      }
    } else if (rows != null && report != null) {
      received = report.actualQuantity;
      if (report.isAccepted) {
        eligible = report.result == CrabLotInspectionResult.good
            ? report.actualLiveQuantity
            : 0;
      }
    }
    final target = lot.registrationTargetQuantity ?? eligible;
    final progress = target != null && target > 0
        ? (placed / target).clamp(0.0, 1.0).toDouble()
        : null;
    final crabs =
        widget.crabService.crabsInLot(lotId: lot.id, lotCode: lot.batchCode);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                children: [
                  InkWell(
                    onTap: () => widget.onNavigate?.call(AppRoute.dashboard),
                    child: Text('Dashboard',
                        style: GoogleFonts.notoSans(
                            color: DashboardColors.oceanBlue, fontSize: 13)),
                  ),
                  Text('  >  ',
                      style: GoogleFonts.notoSans(
                          color: DashboardColors.textMuted, fontSize: 13)),
                  InkWell(
                    onTap: widget.onBack,
                    child: Text('Quản lý nhập hàng',
                        style: GoogleFonts.notoSans(
                            color: DashboardColors.oceanBlue, fontSize: 13)),
                  ),
                  Text('  >  ',
                      style: GoogleFonts.notoSans(
                          color: DashboardColors.textMuted, fontSize: 13)),
                  Text(lot.batchCode,
                      style: GoogleFonts.notoSans(
                          color: DashboardColors.textPrimary, fontSize: 13)),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  IconButton(
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lot.name?.trim().isNotEmpty == true
                              ? lot.name!
                              : lot.batchCode,
                          style: GoogleFonts.notoSans(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(lot.batchCode,
                            style: GoogleFonts.notoSans(
                                color: DashboardColors.textMuted,
                                fontSize: 14)),
                      ],
                    ),
                  ),
                  CrabLotStatusBadge(
                      status: lot.displayWorkflowStatus,
                      isClosed: lot.isClosed),
                  if (_loading) ...[
                    const SizedBox(width: 12),
                    const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              _summaryHeader(
                  lot.initialQuantity,
                  received,
                  eligible,
                  placed,
                  target,
                  progress,
                  _primaryAction(lot.displayWorkflowStatus,
                      canManage: widget.service.canManageLot(lot),
                      closed: lot.isClosed)),
              const SizedBox(height: 12),
              SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (index, label, icon) in const [
                        (0, 'Tổng quan', Icons.inventory_2_outlined),
                        (1, 'Kiểm tra đầu vào', Icons.fact_check_outlined),
                        (2, 'Phân công thả cua', Icons.assignment_outlined),
                        (3, 'Cua đã phân hộp', Icons.grid_view_outlined),
                        (4, 'Hình ảnh', Icons.photo_library_outlined),
                        (5, 'Lịch sử', Icons.timeline_rounded),
                      ])
                        Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              selected: _selectedTab == index,
                              avatar: Icon(icon, size: 18),
                              label: Text(label),
                              onSelected: (_) =>
                                  setState(() => _selectedTab = index),
                            )),
                    ],
                  )),
            ],
          ),
        ),
        Expanded(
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
              final details = <Widget>[
                GlassCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.inventory_2_outlined,
                              color: DashboardColors.brand, size: 22),
                          const SizedBox(width: 10),
                          _section('Thông tin lô'),
                        ],
                      ),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          const gap = 12.0;
                          final columns = constraints.maxWidth >= 660
                              ? 3
                              : constraints.maxWidth >= 420
                                  ? 2
                                  : 1;
                          final width =
                              (constraints.maxWidth - gap * (columns - 1)) /
                                  columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              _infoGroup(width, 'Thông tin nhập',
                                  Icons.local_shipping_outlined, [
                                ('Ngày nhập', _date(lot.startDate)),
                                (
                                  'Nhà cung cấp',
                                  lot.supplierName?.trim().isNotEmpty == true
                                      ? lot.supplierName!
                                      : '—'
                                ),
                                if (lot.transportationMethod != null ||
                                    _transport(lot.notes) != null)
                                  (
                                    'Phương thức vận chuyển',
                                    lot.transportationMethod == 'Khác'
                                        ? lot.otherTransportationMethod ??
                                            'Khác'
                                        : lot.transportationMethod ??
                                            _transport(lot.notes)!
                                  ),
                                if (_userNotes(lot.notes) != null)
                                  ('Ghi chú', _userNotes(lot.notes)!),
                              ]),
                              _infoGroup(
                                  width, 'Số lượng', Icons.numbers_outlined, [
                                (
                                  'Số lượng khai báo',
                                  '${lot.initialQuantity} con'
                                ),
                                ('Đã phân hộp', '$placed con'),
                                (
                                  'Cua chết khi nhập',
                                  '${lot.deadOnArrival} con'
                                ),
                              ]),
                              _infoGroup(
                                  width, 'Trọng lượng', Icons.scale_outlined, [
                                (
                                  'Tổng trọng lượng',
                                  lot.totalWeightKg == null
                                      ? '—'
                                      : '${VietnameseWeightInputFormatter.fromNumber(lot.totalWeightKg, decimals: 3)} kg'
                                ),
                                (
                                  'Trung bình / con',
                                  lot.averageWeightGram == null
                                      ? '—'
                                      : '${lot.averageWeightGram!.toStringAsFixed(0)} g'
                                ),
                                (
                                  'Khoảng trọng lượng',
                                  lot.weightMinGram == null &&
                                          lot.weightMaxGram == null
                                      ? '—'
                                      : '${lot.weightMinGram?.toStringAsFixed(0) ?? '—'} – ${lot.weightMaxGram?.toStringAsFixed(0) ?? '—'} g'
                                ),
                              ]),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ];
              Widget tabPage(String id, List<Widget> children) =>
                  SingleChildScrollView(
                    key: PageStorageKey('${lot.id}-$id'),
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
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
                  inspectionDetails:
                      inspection.details ?? inspection.confirmedStaffAssignment,
                  onAddPhotos: widget.service.canUploadLotPhotos(lot)
                      ? () => _addPhotos(lot.id)
                      : null,
                  onOpenImage: (url) =>
                      _showImage(lot.id, lot.imageUrls.indexOf(url), url));
              return IndexedStack(
                index: _selectedTab,
                children: [
                  tabPage('overview', [
                    if (lot.isPartialScope || lot.farmingAreaIds.length > 1)
                      const Text(
                          'Lô nhiều khu: chỉ số lô không phải tồn riêng của khu đang chọn.'),
                    if (lot.isClosed)
                      GlassCard(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Đã kết thúc: ${_date(lot.closedAt!)}'),
                                Text(
                                    'Phương án: ${lot.closeDisposition ?? "—"}'),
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
                          key: ValueKey((
                            widget.service.inspectionScopeGeneration,
                            lot.id
                          )),
                          service: widget.service,
                          crabService: widget.crabService,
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
                        crabs: crabs, onOpenCrab: widget.onOpenCrab),
                  ]),
                  tabPage('images', [history.gallery()]),
                  tabPage('timeline', [history.timeline()]),
                ],
              );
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
          'Xem kiểm tra đầu vào',
          1
        ),
      CrabLotWorkflowStatus.allocating ||
      CrabLotWorkflowStatus.pendingApproval =>
        (canManage ? 'Quản lý phân công' : 'Xem phân công', 2),
      CrabLotWorkflowStatus.completed => ('Xem cua đã phân hộp', 3),
      _ => null,
    };
  }

  Widget _summaryHeader(int declared, int? received, int? eligible, int placed,
      int? target, double? progress, (String, int)? action) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: DashboardColors.cardBorder),
          borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 24, runSpacing: 12, children: [
          for (final (label, value) in [
            ('Khai báo', declared),
            ('Thực nhận', received),
            ('Đủ điều kiện nuôi', eligible),
            ('Đã phân hộp', placed),
          ])
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: TextStyle(
                      color: DashboardColors.textMuted, fontSize: 13)),
              const SizedBox(height: 4),
              Text(value == null ? 'Chưa xác định' : '$value con',
                  style: TextStyle(
                      color: DashboardColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 17)),
            ]),
        ]),
        const SizedBox(height: 12),
        Text(
            target == null
                ? 'Tiến độ phân hộp · Chưa chốt chỉ tiêu'
                : 'Tiến độ phân hộp · $placed / $target con',
            style: TextStyle(
                fontSize: 13, color: DashboardColors.textMuted)),
        if (action != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
              onPressed: () => setState(() => _selectedTab = action.$2),
              child: Text(action.$1)),
        ],
        if (progress != null) ...[
          const SizedBox(height: 8),
          ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: DashboardColors.cardBorder,
                  valueColor: AlwaysStoppedAnimation(DashboardColors.brand))),
        ],
      ]),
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

  Future<void> _showImage(String lotId, int index, String url) =>
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
            backgroundColor: Colors.black,
            child: Stack(children: [
              InteractiveViewer(
                  child: Center(
                      child: CrabAuthImage(
                          crabId: '',
                          index: index < 0 ? 0 : index,
                          token: widget.crabService.token,
                          fallbackUrl: url,
                          proxyUrl: index < 0
                              ? null
                              : CrabAuthImage.lotProxyUrl(lotId, index),
                          fit: BoxFit.contain,
                          error: const Icon(Icons.broken_image_outlined,
                              color: Colors.white)))),
              Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Colors.white))),
            ])),
      );

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: GoogleFonts.notoSans(
          color: DashboardColors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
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

  Widget _infoGroup(double width, String title, IconData icon,
      List<(String, String)> fields) {
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: DashboardColors.cardBorder),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(icon, color: DashboardColors.brand, size: 19),
                const SizedBox(width: 8),
                Text(title,
                    style: GoogleFonts.notoSans(
                      color: DashboardColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    )),
              ]),
              const SizedBox(height: 12),
              for (final (label, value) in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: GoogleFonts.notoSans(
                              color: DashboardColors.textMuted, fontSize: 12)),
                      Text(value,
                          style: GoogleFonts.notoSans(
                              color: DashboardColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600)),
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
