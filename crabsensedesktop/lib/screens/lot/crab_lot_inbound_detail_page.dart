import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/crab_lot_status.dart';
import '../../navigation/app_route.dart';
import '../../services/crab_lot_inbound_service.dart';
import '../../services/crab_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/crab/crab_bulk_add_dialog.dart';
import '../../widgets/dashboard/glass_card.dart';
import '../../widgets/lot/crab_lot_status_badge.dart';
import '../../widgets/lot/crab_lot_stocking_section.dart';

class CrabLotInboundDetailPage extends StatefulWidget {
  const CrabLotInboundDetailPage({
    super.key,
    required this.lotId,
    required this.service,
    required this.crabService,
    required this.onBack,
    this.onNavigate,
    this.onOpenCrab,
  });

  final String lotId;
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
  bool _writing = false;
  Timer? _lotRefreshTimer;
  bool _refreshingInBackground = false;
  Future<void> _finishLot({required bool deleting}) async {
    final svc = widget.service;
    final lot = svc.findById(widget.lotId);
    if (_writing ||
        lot == null ||
        !(deleting ? svc.canDeleteLot(lot) : svc.canCloseLot(lot))) return;
    final area = svc.areaId;
    final reason = TextEditingController();
    try {
      final accepted = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: Text(deleting
                    ? 'Xóa lô chưa sử dụng?'
                    : 'Kết thúc vòng đời lô?'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(deleting
                      ? 'Backend chỉ xóa lô chưa đóng, không có cua tham chiếu.'
                      : 'Backend chốt snapshot báo cáo, giữ toàn bộ lịch sử. Ghi phương án xử lý cua còn lại.'),
                  if (!deleting)
                    TextField(
                        controller: reason,
                        decoration:
                            const InputDecoration(labelText: 'Phương án xử lý'),
                        maxLines: 3),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Hủy')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Xác nhận'))
                ],
              ));
      if (!mounted || accepted != true || svc.areaId != area || _writing)
        return;
      setState(() => _writing = true);
      final ok = deleting
          ? await svc.deleteUnused(lot.id)
          : await svc.close(lot.id, reason.text) != null;
      if (!mounted || svc.areaId != area) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(ok ? 'Đã xử lý lô.' : svc.error ?? 'Thao tác thất bại.')));
      if (ok && deleting) widget.onBack();
    } finally {
      reason.dispose();
      if (mounted) setState(() => _writing = false);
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

  Future<void> _place() async {
    await showCrabBulkAddDialog(
      context,
      widget.crabService,
      initialLotId: widget.lotId,
    );
    await _refresh();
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
    final qty = lot.initialQuantity <= 0 ? 1 : lot.initialQuantity;
    final progress = (placed / qty).clamp(0.0, 1.0);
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
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(lot.id),
            primary: false,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                LayoutBuilder(
                  builder: (context, constraints) {
                    final workflow = <Widget>[
                      if (widget.service.canManageLot(lot)) ...[
                        if (lot.workflowStatus ==
                                CrabLotWorkflowStatus.allocating ||
                            lot.stockedAt != null) ...[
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
                          const SizedBox(height: 16),
                        ],
                      ],
                      GlassCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tiến độ phân hộp  $placed / ${lot.initialQuantity} con',
                              style: GoogleFonts.notoSans(
                                color: DashboardColors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 8,
                                backgroundColor: DashboardColors.cardBorder,
                                valueColor: AlwaysStoppedAnimation(lot.isClosed
                                    ? kLotSlate
                                    : lot.displayWorkflowStatus.color),
                              ),
                            ),
                          ],
                        ),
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
                                final width = (constraints.maxWidth -
                                        gap * (columns - 1)) /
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
                                        lot.supplierName?.trim().isNotEmpty ==
                                                true
                                            ? lot.supplierName!
                                            : '—'
                                      ),
                                      if (_transport(lot.notes) != null)
                                        (
                                          'Phương thức vận chuyển',
                                          _transport(lot.notes)!
                                        ),
                                      if (_userNotes(lot.notes) != null)
                                        ('Ghi chú', _userNotes(lot.notes)!),
                                    ]),
                                    _infoGroup(width, 'Số lượng',
                                        Icons.numbers_outlined, [
                                      (
                                        'Số lượng nhập',
                                        '${lot.initialQuantity} con'
                                      ),
                                      ('Đã phân hộp', '$placed con'),
                                      (
                                        'Cua chết khi nhập',
                                        '${lot.deadOnArrival} con'
                                      ),
                                    ]),
                                    _infoGroup(width, 'Khối lượng',
                                        Icons.scale_outlined, [
                                      (
                                        'Tổng trọng lượng',
                                        lot.totalWeightKg == null
                                            ? '—'
                                            : '${_grams(lot.totalWeightKg! * 1000)} g'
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
                      const SizedBox(height: 16),
                      GlassCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _section('Cua đã phân vào hộp'),
                            if (crabs.isEmpty)
                              Row(
                                children: [
                                  const Icon(Icons.inventory_2_outlined,
                                      color: DashboardColors.brand, size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Chưa có cua được phân vào hộp.',
                                      style: GoogleFonts.notoSans(
                                          color: DashboardColors.textMuted),
                                    ),
                                  ),
                                ],
                              )
                            else
                              ...crabs.map(
                                (c) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    c.code,
                                    style: GoogleFonts.notoSans(
                                      color: DashboardColors.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${c.areaName} · ${c.rowName} · ${c.boxName ?? 'Chưa có tên hộp'}',
                                    style: GoogleFonts.notoSans(
                                        color: DashboardColors.textMuted,
                                        fontSize: 12),
                                  ),
                                  trailing: Text(
                                    '${c.weightGram.toStringAsFixed(0)} g',
                                    style: GoogleFonts.notoSans(
                                        color: DashboardColors.textPrimary),
                                  ),
                                  onTap: widget.onOpenCrab == null
                                      ? null
                                      : () => widget.onOpenCrab!(c.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ];
                    if (constraints.maxWidth < 1000) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...workflow,
                          const SizedBox(height: 16),
                          ...details
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: details,
                          ),
                        ),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: 360,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: workflow,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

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

  String _grams(double value) =>
      value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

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
