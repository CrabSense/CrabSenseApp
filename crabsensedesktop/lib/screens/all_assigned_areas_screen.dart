import 'dart:async';

import 'package:flutter/material.dart';

import '../models/auth_models.dart';
import '../models/farm_dashboard_overview.dart';
import '../services/cloud_api_client.dart';
import '../widgets/dashboard/owner_dashboard_sections.dart';
import '../theme/dashboard_theme.dart';

/// Read-only overview of the areas returned by the authorized farms endpoint.
/// Operational pages require a concrete area.
class AllAssignedAreasScreen extends StatefulWidget {
  const AllAssignedAreasScreen({
    super.key,
    required this.farms,
    required this.token,
    required this.api,
    required this.dashboard,
    required this.section,
    required this.onSelect,
    required this.onDashboard,
    this.displayName = 'Manager',
  });

  final List<FarmSummary> farms;
  final String token;
  final CloudApiClient api;
  final bool dashboard;
  final String section;
  final ValueChanged<FarmSummary> onSelect;
  final VoidCallback onDashboard;
  final String displayName;

  @override
  State<AllAssignedAreasScreen> createState() => _AllAssignedAreasScreenState();
}

class _AllAssignedAreasScreenState extends State<AllAssignedAreasScreen> {
  late Future<Map<String, FarmDashboardOverview?>> _overview;
  Timer? _refreshTimer;
  bool _loading = false;

  List<FarmSummary> get _farms => {
        for (final farm in widget.farms)
          if (farm.id.isNotEmpty && !farm.isAllAssigned && !farm.isUnassigned)
            farm.id.toLowerCase(): farm,
      }.values.toList(growable: false);

  @override
  void initState() {
    super.initState();
    _overview = _load();
    _startTimer();
  }

  void _startTimer() {
    _refreshTimer?.cancel();
    if (widget.dashboard) {
      _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted && !_loading) _refresh();
      });
    }
  }

  @override
  void didUpdateWidget(covariant AllAssignedAreasScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token ||
        oldWidget.api != widget.api ||
        oldWidget.dashboard != widget.dashboard ||
        oldWidget.farms.map((f) => f.id).join(',') !=
            widget.farms.map((f) => f.id).join(',')) {
      _overview = _load();
      _startTimer();
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<Map<String, FarmDashboardOverview?>> _load() async {
    _loading = true;
    final entries = await Future.wait(_farms.map((farm) async {
      try {
        final result = await widget.api
            .fetchFarmDashboardOverview(widget.token, farm.id)
            .timeout(const Duration(seconds: 12));
        return MapEntry(farm.id, result);
      } catch (_) {
        return MapEntry<String, FarmDashboardOverview?>(farm.id, null);
      }
    }));
    _loading = false;
    return Map.fromEntries(entries);
  }

  void _refresh() {
    if (_loading || !mounted) return;
    final nextOverview = _load();
    setState(() {
      _overview = nextOverview;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.dashboard) ...[
            OwnerWelcome(
              userName: widget.displayName,
              stable: false,
              statusMessage: 'Theo dõi tổng hợp các khu được phân công.',
            ),
            const SizedBox(height: 16),
          ],
          Row(children: [
            Expanded(
                child: Text(
              widget.dashboard ? 'Tổng quan tất cả khu' : widget.section,
              style: Theme.of(context).textTheme.headlineSmall,
            )),
            if (widget.dashboard)
              IconButton(
                  tooltip: 'Tải lại',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh_rounded)),
          ]),
          Text(widget.dashboard
              ? '${_farms.length} khu được phân công'
              : 'Chọn khu nuôi để mở và thao tác trong khu đó.'),
          if (!widget.dashboard)
            TextButton.icon(
                onPressed: widget.onDashboard,
                icon: const Icon(Icons.dashboard_outlined),
                label: const Text('Về tổng quan tất cả khu')),
          const SizedBox(height: 16),
          if (widget.dashboard)
            FutureBuilder<Map<String, FarmDashboardOverview?>>(
              future: _overview,
              builder: (context, snapshot) {
                if (!snapshot.hasData &&
                    snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.data ?? {};
                final totals = DashboardAreaTotals.fromOverviews(
                    _farms.map((farm) => data[farm.id]));
                String count(int? n) => n?.toString() ?? '—';
                final items = [
                  OwnerKpiItem(
                      label: 'Tổng hộp',
                      value: count(totals.boxes),
                      caption: 'Tất cả khu',
                      color: DashboardColors.brand,
                      icon: Icons.grid_view_outlined),
                  OwnerKpiItem(
                      label: 'Tổng cua',
                      value: count(totals.crabs),
                      caption: 'Tất cả khu',
                      color: DashboardColors.blue,
                      icon: Icons.set_meal_outlined),
                  OwnerKpiItem(
                      label: 'Hộp đang nuôi',
                      value: count(totals.activeBoxes),
                      caption: 'Tất cả khu',
                      color: DashboardColors.healthy,
                      icon: Icons.check_circle_outline),
                  OwnerKpiItem(
                      label: 'Cảnh báo mở',
                      value: count(totals.openAlerts),
                      caption: 'Tất cả khu',
                      color: DashboardColors.risk,
                      icon: Icons.notifications_outlined),
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(builder: (context, constraints) {
                      if (constraints.maxWidth >= 650)
                        return OwnerKpiStrip(items: items);
                      return Column(children: [
                        OwnerKpiStrip(items: items.take(2).toList()),
                        const SizedBox(height: 10),
                        OwnerKpiStrip(items: items.skip(2).toList()),
                      ]);
                    }),
                    if (_farms.any((farm) => data[farm.id] == null)) ...[
                      const SizedBox(height: 8),
                      const Text(
                          'Một số khu chưa tải được dữ liệu. Vui lòng tải lại.'),
                    ],
                    const SizedBox(height: 20),
                    Text('Theo từng khu vực',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        for (final farm in _farms)
                          _areaCard(context, farm, data[farm.id],
                              showMetrics: true),
                      ],
                    ),
                  ],
                );
              },
            )
          else
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final farm in _farms)
                  _areaCard(context, farm, null, showMetrics: false),
              ],
            ),
          Divider(color: colors.outlineVariant),
        ],
      ),
    );
  }

  Widget _areaCard(
      BuildContext context, FarmSummary farm, FarmDashboardOverview? overview,
      {required bool showMetrics}) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.home_work_outlined),
                const SizedBox(width: 10),
                Flexible(
                    child: Text(farm.name,
                        style: Theme.of(context).textTheme.titleMedium)),
              ]),
              if (farm.code.isNotEmpty) Text(farm.code),
              if (showMetrics) ...[
                const Divider(),
                if (overview == null)
                  const Text('Không tải được tổng quan khu.')
                else
                  for (final kpi in overview.summaryKpis)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(child: Text(kpi.label)),
                        Text(kpi.value,
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                      ]),
                    ),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => widget.onSelect(farm),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Vào khu'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
