import 'inline_inspection_host.dart';
import '../../utils/vietnamese_weight_input_formatter.dart';
import 'package:flutter/material.dart';

import '../../models/crab_individual.dart';
import '../../models/crab_lot_inspection_models.dart';
import '../../models/crab_lot_status.dart';
import '../../models/production_models.dart';
import '../../theme/dashboard_theme.dart';
import '../../utils/app_formatters.dart';
import '../crab/crab_auth_image.dart';
import '../shared/mgmt_ui.dart';
import 'crab_lot_inbound_table.dart';
import 'crab_lot_status_badge.dart';

String dash(String? v) {
  final t = v?.trim();
  if (t == null || t.isEmpty) return '—';
  return t;
}

String? noteValue(FarmingBatchRecord lot, List<String> prefixes) {
  final raw = lot.notes;
  if (raw == null || raw.trim().isEmpty) return null;
  for (final line in raw.split(RegExp(r'\r?\n'))) {
    final t = line.trim();
    for (final p in prefixes) {
      if (t.toLowerCase().startsWith(p.toLowerCase())) {
        var rest = t.substring(p.length).trim();
        if (rest.startsWith(':')) rest = rest.substring(1).trim();
        if (rest.isNotEmpty) return rest;
      }
    }
  }
  return null;
}

class CrabLotInboundDetailPanel extends StatelessWidget {
  const CrabLotInboundDetailPanel({
    super.key,
    required this.lot,
    required this.crabs,
    required this.imageUrls,
    this.initialTabIndex = 0,
    this.inspectionDetails,
    this.token = '',
    this.onClose,
    this.onPlace,
    this.onOpenFull,
    this.onOpenImage,
    this.onAddPhotos,
    this.inspectionSection,
  });

  final FarmingBatchRecord lot;
  final List<CrabIndividual> crabs;
  final List<String> imageUrls;
  final int initialTabIndex;
  final CrabLotInspectionDetails? inspectionDetails;
  final String token;
  final VoidCallback? onClose;
  final VoidCallback? onPlace;
  final VoidCallback? onOpenFull;
  final ValueChanged<String>? onOpenImage;
  final VoidCallback? onAddPhotos;
  final Widget? inspectionSection;

  @override
  Widget build(BuildContext context) =>
      InlineInspectionHost(child: _buildDetail(context));

  Widget _buildDetail(BuildContext context) {
    final status = lot.workflowStatus;
    return Container(
      decoration: mgmtCardDeco(radius: 16),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Text(
                  'CHI TIẾT LÔ NHẬP',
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
                  onPressed: onClose,
                  icon: Icon(Icons.close_rounded,
                      size: 18, color: DashboardColors.textMuted),
                  splashRadius: 16,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: DashboardColors.mint),
          Expanded(
            child: DefaultTabController(
              length: 4,
              initialIndex: initialTabIndex.clamp(0, 3).toInt(),
              child: Column(
                children: [
                  _pinnedSummary(),
                  TabBar(
                    labelColor: DashboardColors.brand,
                    unselectedLabelColor: DashboardColors.textMuted,
                    indicatorColor: DashboardColors.brand,
                    labelStyle:
                        bvText(fontSize: 10.5, fontWeight: FontWeight.w700),
                    tabs: const [
                      Tab(
                          icon: Icon(Icons.summarize_outlined),
                          text: 'Tổng quan'),
                      Tab(
                          icon: Icon(Icons.fact_check_outlined),
                          text: 'Kiểm tra'),
                      Tab(
                          icon: Icon(Icons.photo_library_outlined),
                          text: 'Hình ảnh'),
                      Tab(
                          icon: Icon(Icons.timeline_rounded),
                          text: 'Tiến trình'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        ListView(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                          children: [
                            if (status == CrabLotWorkflowStatus.allocating) ...[
                              _progressBlock(lot),
                              const SizedBox(height: 12),
                              if (onPlace != null)
                                MgmtPrimaryButton(
                                  label: 'Tiếp tục phân hộp',
                                  trailing: Icons.arrow_forward_rounded,
                                  onTap: onPlace,
                                ),
                              const SizedBox(height: 16),
                            ],
                            if (status == CrabLotWorkflowStatus.pending ||
                                status == CrabLotWorkflowStatus.inspecting) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: kLotAmber.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: kLotAmber.withValues(alpha: 0.35)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.warning_amber_rounded,
                                        size: 18, color: kLotAmber),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Lô này đang chờ kiểm tra và phê duyệt chất lượng.',
                                        style: bvText(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: DashboardColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              _kv('Số cua chờ',
                                  '${formatInt(lot.remainingCount)} con'),
                              const SizedBox(height: 10),
                              if (onPlace != null)
                                MgmtPrimaryButton(
                                  label: status == CrabLotWorkflowStatus.pending
                                      ? 'Bắt đầu xử lý'
                                      : 'Tiếp tục phân hộp',
                                  onTap: onPlace,
                                ),
                              const SizedBox(height: 16),
                            ],
                            if (!lot.isClosed &&
                                status ==
                                    CrabLotWorkflowStatus.pendingApproval) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: kLotTeal.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: kLotTeal.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.hourglass_top_rounded,
                                      size: 18,
                                      color: kLotTeal,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Báo cáo phân hộp đã được gửi, đang chờ phê duyệt.',
                                        style: bvText(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: DashboardColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (status == CrabLotWorkflowStatus.cancelled) ...[
                              CrabLotStatusBadge(status: status),
                              const SizedBox(height: 10),
                              _kvIf(
                                'Lý do',
                                noteValue(lot, const ['Lý do', 'Reason']),
                              ),
                              _kvIf(
                                'Người xác nhận',
                                noteValue(lot,
                                    const ['Người xác nhận', 'Người nhập']),
                              ),
                              const SizedBox(height: 16),
                            ],
                            _overviewCard(
                              'Thông tin lô',
                              Icons.inventory_2_outlined,
                              [
                                _kvIf('Mã hộp', lot.boxCode),
                                _kvIf('Nhà cung cấp', lot.supplierName),
                                _kv('Số lượng nhập',
                                    '${formatInt(lot.initialQuantity)} con'),
                                _kvIf(
                                  'Mục tiêu ghi nhận',
                                  lot.registrationTargetQuantity == null
                                      ? null
                                      : '${formatInt(lot.registrationTargetQuantity!)} con',
                                ),
                                _kvIf(
                                  'Đã ghi nhận',
                                  lot.registeredQuantity == null
                                      ? null
                                      : '${formatInt(lot.registeredQuantity!)} con',
                                ),
                                _kvIf(
                                  'Còn cần ghi nhận',
                                  lot.remainingQuantity == null
                                      ? null
                                      : '${formatInt(lot.remainingQuantity!)} con',
                                ),
                                _kv('Cua chết khi nhập',
                                    '${formatInt(lot.deadOnArrival)} con'),
                                _kv(
                                  'Đã phân hộp',
                                  '${formatInt(lot.placedCount)} con (${lot.allocationPercent}%)',
                                ),
                                _kv(
                                  'Còn chờ',
                                  lot.remainingCount == 0 &&
                                          lot.workflowStatus ==
                                              CrabLotWorkflowStatus.completed
                                      ? '0 con'
                                      : lot.workflowStatus ==
                                              CrabLotWorkflowStatus.cancelled
                                          ? '—'
                                          : '${formatInt(lot.remainingCount)} con',
                                ),
                                _kv(
                                  'Cua bị hủy',
                                  lot.rejectedCount == 0
                                      ? '0 con'
                                      : '${formatInt(lot.rejectedCount)} con',
                                ),
                                _kvIf('Khu vực nhập', _areaLabel()),
                                _kvIf(
                                  'Người nhập',
                                  noteValue(lot,
                                      const ['Người nhập', 'Người xác nhận']),
                                ),
                                _kvIf(
                                  'Phương thức vận chuyển',
                                  lot.transportationMethod == 'Khác'
                                      ? lot.otherTransportationMethod
                                      : lot.transportationMethod ??
                                          noteValue(lot, const [
                                            'Phương thức',
                                            'Vận chuyển'
                                          ]),
                                ),
                              ],
                            ),
                            if (lot.totalWeightKg != null ||
                                lot.weightMinGram != null ||
                                lot.weightMaxGram != null ||
                                lot.averageWeightGram != null)
                              _overviewCard(
                                'Khối lượng',
                                Icons.scale_outlined,
                                [
                                  _kvIf(
                                    'Tổng khối lượng',
                                    lot.totalWeightKg == null
                                        ? null
                                        : '${VietnameseWeightInputFormatter.fromNumber(lot.totalWeightKg, decimals: 3)} kg',
                                  ),
                                  _kvIf(
                                    'Khoảng trọng lượng',
                                    lot.weightMinGram == null &&
                                            lot.weightMaxGram == null
                                        ? null
                                        : '${lot.weightMinGram == null ? '—' : _num(lot.weightMinGram!)} – '
                                            '${lot.weightMaxGram == null ? '—' : _num(lot.weightMaxGram!)} g',
                                  ),
                                  _kvIf(
                                    'Khối lượng trung bình',
                                    lot.averageWeightGram == null
                                        ? null
                                        : '${lot.averageWeightGram!.toStringAsFixed(0)} g/con',
                                  ),
                                ],
                              ),
                            if (lot.expectedHarvestDate != null ||
                                lot.actualHarvestDate != null)
                              _overviewCard(
                                'Thu hoạch',
                                Icons.agriculture_outlined,
                                [
                                  _kvIf(
                                    'Ngày thu hoạch dự kiến',
                                    lot.expectedHarvestDate == null
                                        ? null
                                        : formatDate(lot.expectedHarvestDate!),
                                  ),
                                  _kvIf(
                                    'Ngày thu hoạch thực tế',
                                    lot.actualHarvestDate == null
                                        ? null
                                        : formatDate(lot.actualHarvestDate!),
                                  ),
                                ],
                              ),
                            if (lot.isClosed)
                              _overviewCard(
                                'Kết thúc vòng đời',
                                Icons.task_alt_rounded,
                                [
                                  _kv(
                                      'Ngày kết thúc',
                                      lot.closedAt == null
                                          ? '—'
                                          : _importStamp(lot.closedAt!)),
                                  _kvIf(
                                      'Kết quả kết thúc', lot.closeDisposition),
                                ],
                              ),
                            if (_plainNotes() case final notes?)
                              _overviewCard(
                                'Ghi chú',
                                Icons.notes_rounded,
                                [
                                  SelectableText(
                                    notes,
                                    style: bvText(
                                      fontSize: 12.5,
                                      color: DashboardColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                          children: [
                            if (inspectionSection != null)
                              inspectionSection!
                            else
                              _emptyTab(
                                  'Chưa có thông tin kiểm tra cho lô này.'),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                          children: [_gallery()],
                        ),
                        ListView(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                          children: [_timeline()],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pinnedSummary() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.set_meal_rounded,
                  size: 20, color: DashboardColors.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  lot.batchCode.isEmpty ? '—' : lot.batchCode,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bvText(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: DashboardColors.textPrimary,
                  ),
                ),
              ),
              CrabLotStatusBadge(
                status: lot.displayWorkflowStatus,
                isClosed: lot.isClosed,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Text(
              '${lot.lotName} · ${_importStamp(lot.startDate)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onOpenFull,
              icon: const Icon(Icons.open_in_new_rounded, size: 14),
              label: const Text('Mở trang chi tiết'),
              style: TextButton.styleFrom(
                foregroundColor: DashboardColors.brand,
                textStyle: bvText(fontSize: 11.5, fontWeight: FontWeight.w700),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _summaryMetric('Nhập', '${formatInt(lot.initialQuantity)} con'),
              const SizedBox(width: 8),
              _summaryMetric(
                  'Đã phân hộp', '${formatInt(lot.placedCount)} con'),
              const SizedBox(width: 8),
              _summaryMetric('Còn chờ', '${formatInt(lot.remainingCount)} con'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryMetric(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: DashboardColors.lightMint,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: bvText(fontSize: 10, color: DashboardColors.textMuted)),
            const SizedBox(height: 2),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: bvText(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: DashboardColors.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _emptyTab(String message) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: DashboardColors.lightMint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.fact_check_outlined, color: DashboardColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style:
                    bvText(fontSize: 12.5, color: DashboardColors.textMuted)),
          ),
        ],
      ),
    );
  }

  String _areaLabel() {
    final fromNote = noteValue(lot, const ['Khu vực nhập', 'Khu nhập', 'Khu']);
    if (fromNote != null) return fromNote;
    if (crabs.isEmpty) return '';
    final names =
        crabs.map((c) => c.areaName.trim()).where((s) => s.isNotEmpty).toSet();
    if (names.isEmpty) return '';
    return names.join(', ');
  }

  String? _plainNotes() {
    final raw = lot.notes?.trim();
    if (raw == null || raw.isEmpty) return null;
    final skip = [
      'khu vực nhập',
      'khu nhập',
      'khu:',
      'phương thức',
      'vận chuyển',
      'người nhập',
      'người xác nhận',
      'lý do',
    ];
    final lines = raw.split(RegExp(r'\r?\n')).where((line) {
      final t = line.trim().toLowerCase();
      if (t.isEmpty) return false;
      return !skip.any(t.startsWith);
    }).toList();
    if (lines.isEmpty) return null;
    return lines.join('\n');
  }

  Widget _progressBlock(FarmingBatchRecord lot) {
    final pct = lot.allocationPercent;
    final color = lotProgressColor(lot);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DashboardColors.lightMint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tiến độ phân hộp',
            style: bvText(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: DashboardColors.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${formatInt(lot.placedCount)} / ${formatInt(lot.initialQuantity)} con',
            style: bvText(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: DashboardColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$pct%',
            style:
                bvText(fontSize: 13, fontWeight: FontWeight.w700, color: color),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: pct / 100,
              minHeight: 6,
              backgroundColor: Colors.white,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Còn lại: ${formatInt(lot.remainingCount)} con',
            style: bvText(fontSize: 12, color: DashboardColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _gallery() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _imageGroup(
          title: 'Hình ảnh lô nhập',
          urls: imageUrls.where((url) => url.trim().isNotEmpty).toList(),
          onAdd: onAddPhotos,
          emptyMessage: 'Chưa có ảnh lô nhập.',
        ),
      ],
    );
  }

  Widget _imageGroup({
    required String title,
    required List<String> urls,
    required String emptyMessage,
    VoidCallback? onAdd,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: bvText(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: DashboardColors.textPrimary,
                ),
              ),
            ),
            if (urls.isNotEmpty)
              Text(
                '${urls.length} ảnh',
                style: bvText(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: DashboardColors.textMuted,
                ),
              ),
            if (onAdd != null)
              TextButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Chỉnh sửa thông tin'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (urls.isEmpty)
          Container(
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: DashboardColors.lightMint,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DashboardColors.cardBorder),
            ),
            child: Text(
              emptyMessage,
              style: bvText(fontSize: 12.5, color: DashboardColors.textMuted),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var i = 0; i < urls.length; i++)
                    _imageTile(urls[i], tileWidth, i),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _imageTile(String url, double width, int displayIndex) {
    final originalIndex = lot.imageUrls.indexOf(url);
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: () => onOpenImage?.call(url),
        borderRadius: BorderRadius.circular(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 116,
                width: double.infinity,
                child: originalIndex >= 0
                    ? _lotThumb(url, originalIndex)
                    : CrabAuthImage(
                        crabId: '',
                        index: displayIndex,
                        token: token,
                        fallbackUrl: url,
                        fit: BoxFit.cover,
                        error: _imgFallback(),
                      ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Ảnh ${displayIndex + 1}',
              style: bvText(fontSize: 11.5, color: DashboardColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _thumbs() {
    final main = imageUrls.first;
    final rest = imageUrls.skip(1).toList();
    final shown = rest.take(3).toList();
    final extra = rest.length - shown.length;
    return Column(
      children: [
        GestureDetector(
          onTap: () => onOpenImage?.call(main),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: _lotThumb(main, 0),
            ),
          ),
        ),
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: () => onOpenImage?.call(shown[i]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: _lotThumb(shown[i], i + 1),
                      ),
                    ),
                  ),
                ),
              ],
              if (extra > 0) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: () => onOpenImage?.call(rest[shown.length]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ColoredBox(
                          color:
                              const Color(0xFF12332D).withValues(alpha: 0.55),
                          child: Center(
                            child: Text(
                              '+$extra',
                              style: bvText(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _lotThumb(String url, int index) {
    final useLotProxy = lot.imageUrls.isNotEmpty;
    return CrabAuthImage(
      crabId: '',
      index: index,
      token: token,
      fallbackUrl: url,
      proxyUrl: useLotProxy ? CrabAuthImage.lotProxyUrl(lot.id, index) : null,
      fit: BoxFit.cover,
      error: _imgFallback(),
    );
  }

  Widget _imgFallback() {
    return const ColoredBox(
      color: DashboardColors.mint,
      child: Center(
        child: Icon(Icons.image_outlined, color: DashboardColors.brand),
      ),
    );
  }

  Widget _timeline() {
    final events = _events();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tiến trình xử lý',
          style: bvText(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: DashboardColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < events.length; i++)
          _tlRow(events[i], last: i == events.length - 1),
      ],
    );
  }

  List<({String time, String title, bool done, bool rejected})> _events() {
    const unavailable = '—';
    final status = lot.workflowStatus;
    final assignment = inspectionDetails?.assignment;
    final report = inspectionDetails?.latestReport;
    final isManagerDirectInspection =
        assignment?.inspectionMode == 'SelfInspection';
    final historicalStaffReports = <CrabLotInspectionReport>[];
    if (isManagerDirectInspection) {
      historicalStaffReports.addAll(
        (inspectionDetails?.reports ?? const <CrabLotInspectionReport>[]).where(
            (item) => item.inspectorUserId != assignment!.inspectorUserId),
      );
      historicalStaffReports.sort(
        (a, b) => a.revisionNumber.compareTo(b.revisionNumber),
      );
    }
    final hasHistoricalStaffInspection = historicalStaffReports.isNotEmpty;
    final staffReportRejected =
        report?.status == 'ChangesRequested' && !isManagerDirectInspection;

    final list = <({String time, String title, bool done, bool rejected})>[
      (
        time: _importStamp(lot.startDate),
        title: 'Nhập kho',
        done: true,
        rejected: false,
      ),
    ];

    if (assignment != null &&
        (!isManagerDirectInspection || hasHistoricalStaffInspection)) {
      list.add((
        time: _importStamp(isManagerDirectInspection
            ? assignment.createdAt
            : assignment.assignedAt),
        title: 'Đã phân công nhân viên kiểm tra',
        done: true,
        rejected: false,
      ));
    }

    for (final historicalReport in historicalStaffReports) {
      list.add((
        time: _importStamp(historicalReport.submittedAt),
        title: historicalReport.revisionNumber == 1
            ? 'Nhân viên đã gửi báo cáo kiểm tra'
            : 'Nhân viên đã gửi lại báo cáo kiểm tra lần ${historicalReport.revisionNumber}',
        done: true,
        rejected: false,
      ));
      if (historicalReport.status == 'ChangesRequested') {
        list.add((
          time: historicalReport.reviewedAt == null
              ? unavailable
              : _importStamp(historicalReport.reviewedAt!),
          title: 'Quản lý đã từ chối báo cáo kiểm tra của nhân viên',
          done: false,
          rejected: true,
        ));
      }
    }

    void addCompletedInspectionEvent() {
      if (isManagerDirectInspection) {
        list.add((
          time: _importStamp(report?.inspectedAt ?? assignment!.assignedAt),
          title: 'Quản lý đã kiểm tra trực tiếp',
          done: true,
          rejected: false,
        ));
        return;
      }

      if (staffReportRejected) {
        list.add((
          time: report?.reviewedAt == null
              ? unavailable
              : _importStamp(report!.reviewedAt!),
          title: 'Quản lý đã kiểm tra trực tiếp',
          done: true,
          rejected: false,
        ));
        return;
      }

      list.add((
        time: report?.reviewedAt == null
            ? unavailable
            : _importStamp(report!.reviewedAt!),
        title: 'Đã kiểm tra và phê duyệt chất lượng',
        done: true,
        rejected: false,
      ));
    }

    // Scoped display information cannot establish full-lot milestones.
    if (lot.isPartialScope) {
      list.add((
        time: unavailable,
        title:
            'Trạng thái trong phạm vi được xem: ${lot.displayWorkflowStatus.label}',
        done: false,
        rejected: false,
      ));
    } else {
      switch (status) {
        case CrabLotWorkflowStatus.pending:
          if (staffReportRejected) {
            list.add((
              time: report?.submittedAt == null
                  ? unavailable
                  : _importStamp(report!.submittedAt),
              title: 'Nhân viên đã gửi báo cáo kiểm tra',
              done: true,
              rejected: false,
            ));
            list.add((
              time: report?.reviewedAt == null
                  ? unavailable
                  : _importStamp(report!.reviewedAt!),
              title: 'Quản lý đã từ chối báo cáo kiểm tra của nhân viên',
              done: false,
              rejected: true,
            ));
            list.add((
              time: unavailable,
              title: 'Chờ quản lý kiểm tra trực tiếp',
              done: false,
              rejected: false,
            ));
          } else {
            list.add((
              time: unavailable,
              title: 'Chờ kiểm tra và phê duyệt chất lượng',
              done: false,
              rejected: false,
            ));
          }
          break;

        case CrabLotWorkflowStatus.allocating:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Đang trong giai đoạn phân hộp',
            done: false,
            rejected: false,
          ));
          if (lot.stockedAt != null) {
            list.add((
              time: _importStamp(lot.stockedAt!),
              title: 'Đã bắt đầu phân hộp',
              done: true,
              rejected: false,
            ));
          }
          break;

        case CrabLotWorkflowStatus.pendingApproval:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Đã gửi báo cáo phân hộp',
            done: true,
            rejected: false,
          ));
          list.add((
            time: unavailable,
            title: 'Chờ phê duyệt báo cáo',
            done: false,
            rejected: false,
          ));
          break;

        case CrabLotWorkflowStatus.completed:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Hoàn tất phân hộp',
            done: true,
            rejected: false,
          ));
          break;

        case CrabLotWorkflowStatus.cancelled:
          addCompletedInspectionEvent();
          list.add((
            time: unavailable,
            title: 'Đã hủy lô',
            done: true,
            rejected: false,
          ));
          break;

        case CrabLotWorkflowStatus.inspecting:
        case CrabLotWorkflowStatus.unknown:
          list.add((
            time: unavailable,
            title: 'Không xác định trạng thái xử lý',
            done: false,
            rejected: false,
          ));
          break;
      }
    }

    // Farming lifecycle is independent of stocking completion.
    if (lot.isClosed) {
      list.add((
        time: lot.closedAt == null ? unavailable : _importStamp(lot.closedAt!),
        title: 'Đã kết thúc vòng đời nuôi',
        done: true,
        rejected: false,
      ));
    }

    return list;
  }

  Widget _tlRow(({String time, String title, bool done, bool rejected}) e,
      {required bool last}) {
    final color = e.rejected
        ? DashboardColors.danger
        : e.done
            ? DashboardColors.brandGreen
            : kLotSlate;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 22,
          child: Column(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: e.done || e.rejected ? color : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.6),
                ),
                child: e.rejected
                    ? const Icon(Icons.close, size: 11, color: Colors.white)
                    : e.done
                        ? const Icon(Icons.check, size: 11, color: Colors.white)
                        : null,
              ),
              if (!last)
                Container(
                  width: 2,
                  height: 28,
                  margin: const EdgeInsets.symmetric(vertical: 2),
                  color: DashboardColors.mint,
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.time,
                  style:
                      bvText(fontSize: 11.5, color: DashboardColors.textMuted),
                ),
                Text(
                  e.title,
                  style: bvText(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DashboardColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _overviewCard(String title, IconData icon, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DashboardColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DashboardColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: DashboardColors.mint,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: DashboardColors.brand),
              ),
              const SizedBox(width: 9),
              Text(
                title,
                style: bvText(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: DashboardColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(k,
                style:
                    bvText(fontSize: 12.5, color: DashboardColors.textMuted)),
          ),
          Expanded(
            child: Text(
              v,
              style: bvText(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: DashboardColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kvIf(String k, String? value) {
    final text = value?.trim();
    if (text == null || text.isEmpty || text == '—') {
      return const SizedBox.shrink();
    }
    return _kv(k, text);
  }

  String _importStamp(DateTime d) {
    final local = d.isUtc ? d.toLocal() : d;
    if (local.hour == 0 && local.minute == 0) return formatDate(local);
    return fmtDateTimeVn(local);
  }

  String _num(double v) =>
      v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}
