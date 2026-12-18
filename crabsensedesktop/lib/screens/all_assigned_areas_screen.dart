import 'package:flutter/material.dart';

import '../models/auth_models.dart';
import '../models/farm_dashboard_overview.dart';
import '../services/cloud_api_client.dart';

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
  });

  final List<FarmSummary> farms;
  final String token;
  final CloudApiClient api;
  final bool dashboard;
  final String section;
  final ValueChanged<FarmSummary> onSelect;
  final VoidCallback onDashboard;

  @override
  State<AllAssignedAreasScreen> createState() => _AllAssignedAreasScreenState();
}

class _AllAssignedAreasScreenState extends State<AllAssignedAreasScreen> {
  late Future<Map<String, FarmDashboardOverview?>> _overview;

  @override
  void initState() {
    super.initState();
    _overview = _load();
  }

  Future<Map<String, FarmDashboardOverview?>> _load() async {
    final entries = await Future.wait(widget.farms.map((farm) async {
      try {
        final result =
            await widget.api.fetchFarmDashboardOverview(widget.token, farm.id);
        return MapEntry(farm.id, result);
      } catch (_) {
        return MapEntry<String, FarmDashboardOverview?>(farm.id, null);
      }
    }));
    return Map.fromEntries(entries);
  }

  void _refresh() => setState(() => _overview = _load());

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
              ? '${widget.farms.length} khu được phân công'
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
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.data ?? {};
                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    for (final farm in widget.farms)
                      _areaCard(context, farm, data[farm.id],
                          showMetrics: true),
                  ],
                );
              },
            )
          else
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final farm in widget.farms)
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
