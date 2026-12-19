import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../utils/harvest_time.dart';

import '../../models/harvest_sales.dart';
import '../../services/harvest_sales_service.dart';
import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';

part 'harvest_details.dart';

const _kAmber = Color(0xFFF5B700);
const _kRed = Color(0xFFEF4444);

String harvestStatusFilterLabel(HarvestUiStatus? s) =>
    s == null ? 'Tất cả' : harvestUiStatusLabel(s);

String harvestProductFilterLabel(HarvestProductType t) => switch (t) {
      HarvestProductType.all => 'Tất cả',
      HarvestProductType.meat => 'Cua thịt',
      HarvestProductType.softshell => 'Cua lột',
      HarvestProductType.other => 'Khác',
    };

String harvestTimeLabel(HarvestTimeRange t) => switch (t) {
      HarvestTimeRange.today => 'Hôm nay',
      HarvestTimeRange.d7 => '7 ngày qua',
      HarvestTimeRange.d30 => '30 ngày qua',
      HarvestTimeRange.all => 'Tất cả',
    };

String harvestSortLabel(HarvestSlipSort s) => switch (s) {
      HarvestSlipSort.newest => 'Mới nhất trước',
      HarvestSlipSort.oldest => 'Cũ nhất trước',
      HarvestSlipSort.mostCrabs => 'Nhiều cua nhất',
      HarvestSlipSort.mostWeight => 'Nặng nhất',
    };

String harvestEligibilityLabel(HarvestEligibility e) => switch (e) {
      HarvestEligibility.eligible => 'Đạt điều kiện',
      HarvestEligibility.monitoring => 'Cần xem xét',
      HarvestEligibility.notEligible => 'Không đủ điều kiện',
    };

Color harvestEligibilityColor(HarvestEligibility e) => switch (e) {
      HarvestEligibility.eligible => DashboardColors.brand,
      HarvestEligibility.monitoring => _kAmber,
      HarvestEligibility.notEligible => _kRed,
    };

class HarvestKpiRow extends StatelessWidget {
  const HarvestKpiRow({
    super.key,
    required this.kpi,
    required this.loading,
    required this.onTap,
  });

  final HarvestKpi kpi;
  final bool loading;
  final ValueChanged<HarvestKpiFocus> onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _KpiTap(
            onTap: () => onTap(HarvestKpiFocus.harvestedToday),
            child: loading
                ? const _KpiSkeleton()
                : MgmtKpiCard(
                    icon: Icons.event_available_outlined,
                    label: 'Đã thu hoạch hôm nay',
                    value: kpi.harvestedToday.toString(),
                    suffix: 'con',
                    color: DashboardColors.brandGreen,
                  ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _KpiTap(
            onTap: () => onTap(HarvestKpiFocus.harvestedToday),
            child: loading
                ? const _KpiSkeleton()
                : MgmtKpiCard(
                    icon: Icons.monitor_weight_outlined,
                    label: 'Tổng trọng lượng đã thu hoạch hôm nay',
                    value: kpi.totalWeightKg.toStringAsFixed(2),
                    suffix: 'kg',
                    color: DashboardColors.brand,
                  ),
          ),
        ),
      ],
    );
  }
}

class _KpiTap extends StatelessWidget {
  const _KpiTap({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: child,
      ),
    );
  }
}

class _KpiSkeleton extends StatelessWidget {
  const _KpiSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 78,
      decoration: mgmtCardDeco(),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: DashboardColors.mint,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(height: 10, width: 90, color: DashboardColors.mint),
                const SizedBox(height: 8),
                Container(
                    height: 16, width: 48, color: DashboardColors.lightMint),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HarvestFilterToolbar extends StatelessWidget {
  const HarvestFilterToolbar({
    super.key,
    required this.search,
    required this.service,
    required this.onCreate,
    required this.onClearSearch,
    this.onExport,
  });

  final TextEditingController search;
  final HarvestSalesService service;
  final VoidCallback onCreate;
  final VoidCallback onClearSearch;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: mgmtCardDeco(radius: 16),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 280,
            child: MgmtSearchField(
              controller: search,
              onChanged: (_) {},
              hint: 'Tìm mã phiếu, mã cua...',
            ),
          ),
          MgmtDropdown<String?>(
            width: 200,
            valueLabel: service.areaFilterId == null
                ? service.areaName
                : (service.areaOptions
                        .where((a) => a.id == service.areaFilterId)
                        .map((a) => a.label)
                        .firstOrNull ??
                    service.areaName),
            items: [
              (null, service.areaName),
              for (final a in service.areaOptions) (a.id, a.label),
            ],
            onSelected: service.setAreaFilter,
          ),
          MgmtDropdown<HarvestUiStatus?>(
            width: 180,
            valueLabel: harvestStatusFilterLabel(service.statusFilter),
            items: [
              (null, 'Tất cả'),
              (HarvestUiStatus.draft, 'Nháp'),
              (HarvestUiStatus.pending, 'Chờ thực hiện'),
              (HarvestUiStatus.inProgress, 'Đang thực hiện'),
              (HarvestUiStatus.completed, 'Hoàn thành'),
              (HarvestUiStatus.waitingInbound, 'Chờ nhập kho'),
              (HarvestUiStatus.transferred, 'Đã chuyển bán hàng'),
              (HarvestUiStatus.cancelled, 'Đã hủy'),
            ],
            onSelected: service.setStatusFilter,
          ),
          MgmtDropdown<HarvestProductType>(
            width: 160,
            valueLabel: harvestProductFilterLabel(service.productFilter),
            items: [
              (HarvestProductType.all, 'Tất cả'),
              (HarvestProductType.meat, 'Cua thịt'),
              (HarvestProductType.softshell, 'Cua lột'),
              (HarvestProductType.other, 'Khác'),
            ],
            onSelected: service.setProductFilter,
          ),
          MgmtDropdown<HarvestTimeRange>(
            width: 160,
            leading: Icons.calendar_today_outlined,
            valueLabel: harvestTimeLabel(service.timeRange),
            items: [
              (HarvestTimeRange.today, 'Hôm nay'),
              (HarvestTimeRange.d7, '7 ngày qua'),
              (HarvestTimeRange.d30, '30 ngày qua'),
              (HarvestTimeRange.all, 'Tất cả'),
            ],
            onSelected: service.setTimeRange,
          ),
          MgmtOutlineButton(
            label: 'Xóa lọc',
            icon: Icons.filter_alt_off_outlined,
            onTap: () {
              search.clear();
              onClearSearch();
              service.clearFilters();
            },
          ),
          // Tạm ẩn Xuất dữ liệu và Tạo phiếu thu hoạch trên thanh bộ lọc.
          // if (onExport != null)
          //   MgmtOutlineButton(
          //     label: 'Xuất dữ liệu',
          //     icon: Icons.download_outlined,
          //     onTap: onExport,
          //   ),
          // MgmtPrimaryButton(
          //   icon: Icons.add_rounded,
          //   label: 'Tạo phiếu thu hoạch',
          //   onTap: onCreate,
          // ),
        ],
      ),
    );
  }
}

class ReadyToHarvestSection extends StatelessWidget {
  const ReadyToHarvestSection({
    super.key,
    required this.service,
    required this.selected,
    required this.showAll,
    required this.onToggleShowAll,
    required this.onToggle,
    required this.onViewCrab,
  });

  final HarvestSalesService service;
  final Set<String> selected;
  final bool showAll;
  final VoidCallback onToggleShowAll;
  final void Function(HarvestableCrab crab, bool value) onToggle;
  final ValueChanged<HarvestableCrab>? onViewCrab;

  @override
  Widget build(BuildContext context) {
    final count = service.harvestKpi.harvestable;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: mgmtCardDeco(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Cua sẵn sàng thu hoạch ($count)',
                style: bvText(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: DashboardColors.textPrimary,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: onToggleShowAll,
                child: Text(
                  showAll ? 'Thu gọn' : 'Xem tất cả →',
                  style: bvText(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: DashboardColors.brand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (service.readyError != null)
            _SectionError(
              message: 'Không thể tải danh sách cua sẵn sàng thu hoạch.',
              onRetry: service.reloadReady,
            )
          else if (service.readyLoading)
            const _ReadySkeleton()
          else if (service.readyCrabs.isEmpty)
            MgmtEmptyState(
              icon: Icons.set_meal_outlined,
              title: 'Chưa có cua sẵn sàng thu hoạch',
              message: 'Các cua đạt điều kiện sẽ xuất hiện tại đây.',
            )
          else
            _ReadyGrid(
              crabs: showAll
                  ? service.readyCrabs
                  : service.readyCrabs.take(8).toList(),
              selected: selected,
              onToggle: onToggle,
              onViewCrab: onViewCrab,
            ),
        ],
      ),
    );
  }
}

class _ReadyGrid extends StatelessWidget {
  const _ReadyGrid({
    required this.crabs,
    required this.selected,
    required this.onToggle,
    required this.onViewCrab,
  });

  final List<HarvestableCrab> crabs;
  final Set<String> selected;
  final void Function(HarvestableCrab crab, bool value) onToggle;
  final ValueChanged<HarvestableCrab>? onViewCrab;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 1100
            ? 4
            : c.maxWidth >= 720
                ? 2
                : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: crabs.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: cols == 1 ? 2.4 : 1.85,
          ),
          itemBuilder: (_, i) => HarvestReadyCrabCard(
            crab: crabs[i],
            selected: selected.contains(crabs[i].id),
            onToggle: onToggle,
            onView: onViewCrab,
          ),
        );
      },
    );
  }
}

class HarvestReadyCrabCard extends StatelessWidget {
  const HarvestReadyCrabCard({
    super.key,
    required this.crab,
    required this.selected,
    required this.onToggle,
    this.onView,
  });

  final HarvestableCrab crab;
  final bool selected;
  final void Function(HarvestableCrab crab, bool value) onToggle;
  final ValueChanged<HarvestableCrab>? onView;

  @override
  Widget build(BuildContext context) {
    final healthColor = crab.eligibility == HarvestEligibility.monitoring
        ? _kAmber
        : crab.eligibility == HarvestEligibility.notEligible
            ? _kRed
            : DashboardColors.brand;
    final size = crab.widthMm != null && crab.lengthMm != null
        ? '${crab.widthMm!.round()} × ${crab.lengthMm!.round()} mm'
        : null;
    final card = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: selected ? DashboardColors.lightMint : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected
              ? DashboardColors.brand.withValues(alpha: 0.35)
              : DashboardColors.cardBorder,
        ),
      ),
      child: Row(
        children: [
          Tooltip(
            message: crab.canSelect ? 'Chọn để tạo phiếu' : crab.disableReason,
            child: Checkbox(
              value: selected,
              onChanged:
                  crab.canSelect ? (v) => onToggle(crab, v == true) : null,
              activeColor: DashboardColors.brand,
              visualDensity: VisualDensity.compact,
            ),
          ),
          _CrabThumb(url: crab.imageUrl),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  crab.code,
                  style: bvText(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: DashboardColors.textPrimary,
                  ),
                ),
                Text(
                  '${crab.boxCode.isEmpty ? '—' : crab.boxCode} • ${crab.weightG} g',
                  style: bvText(fontSize: 12, color: DashboardColors.textMuted),
                ),
                if (size != null)
                  Text(size,
                      style: bvText(
                          fontSize: 12, color: DashboardColors.textMuted)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                          color: healthColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        crab.condition,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: bvText(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: healthColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _EligibilityBadge(eligibility: crab.eligibility),
              ],
            ),
          ),
        ],
      ),
    );
    if (onView == null) return card;
    return InkWell(
      onTap: () => onView!(crab),
      borderRadius: BorderRadius.circular(14),
      child: card,
    );
  }
}

class _EligibilityBadge extends StatelessWidget {
  const _EligibilityBadge({required this.eligibility});
  final HarvestEligibility eligibility;

  @override
  Widget build(BuildContext context) {
    final color = harvestEligibilityColor(eligibility);
    final icon = switch (eligibility) {
      HarvestEligibility.eligible => Icons.check_rounded,
      HarvestEligibility.monitoring => Icons.warning_amber_rounded,
      HarvestEligibility.notEligible => Icons.close_rounded,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 3),
          Text(
            harvestEligibilityLabel(eligibility),
            style:
                bvText(fontSize: 11, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _CrabThumb extends StatelessWidget {
  const _CrabThumb({this.url, this.size = 52});
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: size,
        height: size,
        color: DashboardColors.lightMint,
        child: url == null || url!.isEmpty
            ? Icon(Icons.set_meal_outlined,
                color: DashboardColors.brandGreen, size: size * 0.45)
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => Icon(
                  Icons.set_meal_outlined,
                  color: DashboardColors.brandGreen,
                  size: size * 0.45,
                ),
              ),
      ),
    );
  }
}

class HarvestSelectionBar extends StatelessWidget {
  const HarvestSelectionBar({
    super.key,
    required this.crabs,
    required this.onCreate,
    required this.onClear,
  });

  final List<HarvestableCrab> crabs;
  final VoidCallback onCreate;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final grams = crabs.fold<int>(0, (s, c) => s + c.weightG);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: DashboardColors.mint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DashboardColors.brand.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle, color: DashboardColors.brand, size: 20),
          const SizedBox(width: 8),
          Text(
            'Đã chọn ${crabs.length} cua',
            style: bvText(
                fontWeight: FontWeight.w800,
                color: DashboardColors.textPrimary),
          ),
          const SizedBox(width: 16),
          Text(
            'Tổng trọng lượng dự kiến: $grams g',
            style: bvText(color: DashboardColors.textMuted),
          ),
          const Spacer(),
          TextButton(onPressed: onClear, child: const Text('Bỏ chọn')),
          const SizedBox(width: 8),
          MgmtPrimaryButton(
            icon: Icons.add_rounded,
            label: 'Tạo phiếu thu hoạch từ ${crabs.length} cua',
            onTap: onCreate,
          ),
        ],
      ),
    );
  }
}

class HarvestSlipTable extends StatefulWidget {
  const HarvestSlipTable({
    super.key,
    required this.service,
    required this.selectedId,
    required this.onSelect,
    required this.onAction,
  });

  final HarvestSalesService service;
  final String? selectedId;
  final ValueChanged<HarvestSlipDetail> onSelect;
  final void Function(HarvestSlipDetail slip, HarvestRowAction action) onAction;

  @override
  State<HarvestSlipTable> createState() => _HarvestSlipTableState();
}

class _HarvestSlipTableState extends State<HarvestSlipTable> {
  static const _rowHeight = 58.0;
  static const _actionWidth = 88.0;
  static const _minDataWidth = 880.0;
  final _horizontal = ScrollController();
  final _vertical = ScrollController();

  HarvestSalesService get service => widget.service;

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = service.pagedHarvests;
    return Container(
      decoration: mgmtCardDeco(radius: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Text(
                  'Danh sách phiếu thu hoạch (${service.filteredHarvestCount})',
                  style: bvText(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: DashboardColors.textPrimary,
                  ),
                ),
                const Spacer(),
                MgmtInlineSort<HarvestSlipSort>(
                  value: service.sort,
                  items: [
                    (HarvestSlipSort.newest, 'Mới nhất trước'),
                    (HarvestSlipSort.oldest, 'Cũ nhất trước'),
                    (HarvestSlipSort.mostCrabs, 'Nhiều cua nhất'),
                    (HarvestSlipSort.mostWeight, 'Nặng nhất'),
                  ],
                  onChanged: service.setSort,
                ),
              ],
            ),
          ),
          Expanded(
            child: service.harvestsError != null
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: _SectionError(
                      message: 'Không thể tải danh sách phiếu.',
                      onRetry: service.reloadHarvests,
                    ),
                  )
                : service.harvestsLoading
                    ? const SingleChildScrollView(child: _TableSkeleton())
                    : rows.isEmpty
                        ? const SingleChildScrollView(
                            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: MgmtEmptyState(
                              icon: Icons.assignment_outlined,
                              title: 'Chưa có phiếu thu hoạch',
                              message:
                                  'Tạo phiếu đầu tiên khi có cua đạt điều kiện.',
                            ),
                          )
                        : _table(rows),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: MgmtPagination(
                    page: service.page,
                    totalPages: service.totalPages,
                    start: service.filteredHarvestCount == 0
                        ? 0
                        : service.page * service.pageSize + 1,
                    end: ((service.page + 1) * service.pageSize).clamp(
                      0,
                      service.filteredHarvestCount,
                    ),
                    total: service.filteredHarvestCount,
                    onPage: service.setPage,
                    itemLabel: 'phiếu',
                  ),
                ),
                MgmtDropdown<int>(
                  width: 120,
                  valueLabel: '${service.pageSize} / trang',
                  items: const [
                    (10, '10 / trang'),
                    (20, '20 / trang'),
                    (50, '50 / trang'),
                  ],
                  onSelected: service.setPageSize,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _table(List<HarvestSlipDetail> rows) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dataWidth = (constraints.maxWidth - _actionWidth).clamp(
          _minDataWidth,
          double.infinity,
        );
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Column(
            children: [
              SizedBox(
                height: 42,
                child: Row(
                  children: [
                    Expanded(
                      child: ClipRect(
                        child: ListenableBuilder(
                          listenable: _horizontal,
                          child: SizedBox(width: dataWidth, child: _header()),
                          builder: (context, child) => OverflowBox(
                            alignment: Alignment.centerLeft,
                            minWidth: dataWidth,
                            maxWidth: dataWidth,
                            child: Transform.translate(
                              offset: Offset(
                                _horizontal.hasClients
                                    ? -_horizontal.offset
                                    : 0,
                                0,
                              ),
                              child: child,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _actionCell(child: _heading('THAO TÁC')),
                  ],
                ),
              ),
              Expanded(
                child: RawScrollbar(
                  controller: _horizontal,
                  thumbVisibility: true,
                  thumbColor: DashboardColors.textMuted.withValues(alpha: 0.55),
                  radius: const Radius.circular(4),
                  thickness: 6,
                  scrollbarOrientation: ScrollbarOrientation.bottom,
                  padding: const EdgeInsets.only(right: _actionWidth),
                  notificationPredicate: (notification) =>
                      notification.metrics.axis == Axis.horizontal,
                  child: Scrollbar(
                    controller: _vertical,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _vertical,
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              controller: _horizontal,
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                width: dataWidth,
                                child: Column(
                                  children: rows.map(_dataRow).toList(),
                                ),
                              ),
                            ),
                          ),
                          Column(children: rows.map(_rowActions).toList()),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _heading(String text) => Text(
        text,
        style: bvText(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: DashboardColors.textMuted,
        ),
      );

  Widget _header() => SizedBox(
        height: 42,
        child: _cells([
          _heading('MÃ PHIẾU'),
          _heading('THỜI GIAN'),
          _heading('KHU VỰC'),
          _heading('SỐ CUA'),
          _heading('TỔNG KL'),
          _heading('LOẠI SẢN PHẨM'),
          _heading('NGƯỜI THỰC HIỆN'),
          _heading('TRẠNG THÁI'),
        ]),
      );

  Widget _cells(List<Widget> cells) {
    const widths = [11, 13, 20, 7, 8, 13, 13, 15];
    return Row(
      children: [
        for (var index = 0; index < cells.length; index++)
          Expanded(
            flex: widths[index],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: cells[index],
            ),
          ),
      ],
    );
  }

  Color? _selectedColor(HarvestSlipDetail slip) => widget.selectedId == slip.id
      ? DashboardColors.mint.withValues(alpha: 0.55)
      : null;

  Widget _dataRow(HarvestSlipDetail slip) {
    final areaCode = slip.areaCode.ifEmpty(slip.farmingAreaId ?? slip.area);
    return Material(
      color: _selectedColor(slip) ?? Colors.transparent,
      child: InkWell(
        onTap: () => widget.onSelect(slip),
        hoverColor: DashboardColors.lightMint,
        child: SizedBox(
          height: _rowHeight,
          child: _cells([
            Text(
              slip.code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: bvText(fontWeight: FontWeight.w800),
            ),
            Text(
              slip.harvestedAt == null
                  ? slip.harvestDate
                  : formatHarvestInstant(slip.harvestedAt, relative: true),
            ),
            Tooltip(
              message: areaCode,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    areaCode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bvText(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                  if (slip.area.isNotEmpty)
                    Text(
                      slip.area,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bvText(
                        fontSize: 11,
                        color: DashboardColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            Text('${slip.quantity} con'),
            Text('${slip.totalWeightKg.toStringAsFixed(2)} kg'),
            Text(slip.productTypeLabel),
            Text(
              slip.performedBy.ifEmpty('—'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: MgmtStatusBadge(
                label: slip.statusLabel,
                color: harvestUiStatusColor(slip.uiStatus),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _actionCell({
    required Widget child,
    Color? color,
    double height = 42,
  }) =>
      Container(
        width: _actionWidth,
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          border: Border(left: BorderSide(color: DashboardColors.lightMint)),
        ),
        child: child,
      );

  Widget _rowActions(HarvestSlipDetail slip) => _actionCell(
        color: _selectedColor(slip),
        height: _rowHeight,
        child: PopupMenuButton<HarvestRowAction>(
          tooltip: 'Thao tác ${slip.code}',
          icon: const Icon(Icons.more_vert_rounded, size: 18),
          onSelected: (action) => widget.onAction(slip, action),
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: HarvestRowAction.detail,
              child: Text('Xem chi tiết'),
            ),
            if (service.canDecide(slip)) ...[
              const PopupMenuItem(
                value: HarvestRowAction.edit,
                child: Text('Duyệt phiếu'),
              ),
              const PopupMenuItem(
                value: HarvestRowAction.cancel,
                child: Text('Từ chối phiếu'),
              ),
            ],
            if (service.canAdjustHarvest(slip))
              const PopupMenuItem(
                value: HarvestRowAction.adjust,
                child: Text('Yêu cầu điều chỉnh'),
              ),
            if (service.canDeleteHarvest(slip))
              const PopupMenuItem(
                value: HarvestRowAction.delete,
                child: Text('Xóa phiếu chưa thực hiện'),
              ),
            if (service.canConfirm(slip))
              const PopupMenuItem(
                value: HarvestRowAction.complete,
                child: Text('Xác nhận kết quả'),
              ),
          ],
        ),
      );
}

enum HarvestRowAction { detail, print, pdf, edit, cancel, sale, complete, delete, adjust }
