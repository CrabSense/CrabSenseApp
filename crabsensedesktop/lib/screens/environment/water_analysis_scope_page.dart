import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/auth_models.dart';
import '../../models/water_bench_monitor.dart';
import '../../services/water_bench_monitor_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

class WaterAnalysisScopePage extends StatelessWidget {
  const WaterAnalysisScopePage(
      {super.key,
      required this.session,
      required this.onScopeChanged,
      required this.singleArea});
  final AuthSession session;
  final ValueChanged<FarmSummary> onScopeChanged;
  final Widget singleArea;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Phạm vi khu', style: bvText(fontWeight: FontWeight.w700)),
                MgmtDropdown<FarmSummary>(
                    width: 260,
                    leading: Icons.location_on_outlined,
                    valueLabel: session.allAreasSelected
                        ? 'Tất cả khu được phân công'
                        : session.selectedFarm.name,
                    items: [
                      if (session.user.role == UserRoles.farmManager &&
                          session.farms.isNotEmpty)
                        (FarmSummary.allAssigned, 'Tất cả khu được phân công'),
                      for (final farm in session.farms) (farm, farm.name),
                    ],
                    onSelected: onScopeChanged),
              ])),
      Expanded(
          child: session.allAreasSelected
              ? _WaterOverview(
                  key: ValueKey([
                    session.user.id,
                    session.user.role,
                    session.token,
                    ...session.farms.map((f) => f.id)
                  ].join('|')),
                  session: session,
                  onSelect: onScopeChanged)
              : singleArea),
    ]);
  }
}

class _WaterOverview extends StatefulWidget {
  const _WaterOverview(
      {super.key, required this.session, required this.onSelect});
  final AuthSession session;
  final ValueChanged<FarmSummary> onSelect;
  @override
  State<_WaterOverview> createState() => _WaterOverviewState();
}

class _WaterOverviewState extends State<_WaterOverview>
    with WidgetsBindingObserver {
  final _service = WaterBenchMonitorService();
  final _data = <String, BenchOverview>{};
  final _errors = <String>{};
  final _updated = <String, DateTime>{};
  Timer? _timer;
  bool _loading = false;
  bool _active = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    _active = true;
    unawaited(_refresh());
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _active = false;
      ++_generation;
      _loading = false;
      _data.clear();
      _updated.clear();
      _errors.clear();
      _timer?.cancel();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    ++_generation;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _service.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !_active || !mounted) return;
    final generation = ++_generation;
    bool current() => mounted && _active && generation == _generation;
    setState(() => _loading = true);
    final farms = {
      for (final f in widget.session.farms)
        if (f.id.isNotEmpty) f.id: f
    }.values.toList();
    for (var i = 0; i < farms.length && current(); i += 3) {
      await Future.wait([
        for (final farm in farms.skip(i).take(3))
          () async {
            try {
              final data = await _service.overviewForArea(widget.session, farm);
              if (!current()) return;
              _data[farm.id] = data;
              _updated[farm.id] = DateTime.now();
              _errors.remove(farm.id);
            } catch (_) {
              if (!current()) return;
              _data.remove(farm.id);
              _updated.remove(farm.id);
              _errors.add(farm.id);
            }
          }(),
      ]);
      if (current()) setState(() {});
    }
    if (current()) setState(() => _loading = false);
  }

  bool _fresh(String id) =>
      _active &&
      _updated[id] != null &&
      DateTime.now().difference(_updated[id]!) < const Duration(seconds: 90);

  @override
  Widget build(BuildContext context) {
    final farms = widget.session.farms;
    final loaded = farms.where((f) => _fresh(f.id)).toList();
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(
            child: Text('Giám sát phân tích nước',
                style: bvText(fontSize: 26, fontWeight: FontWeight.w800))),
        IconButton(
            tooltip: 'Làm mới',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh)),
      ]),
      Text('WaterBench · Tổng quan chỉ đọc theo khu được phân công.',
          style: bvText(color: DashboardColors.textMuted)),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 8, children: [
        Chip(label: Text('Khu đã tải: ${loaded.length}/${farms.length}')),
        Chip(
            label: Text(
                'Khu có trạm: ${loaded.where((f) => _data[f.id]!.station != null).length}')),
        Chip(
            label: Text(
                'Phiên đã tải: ${loaded.fold<int>(0, (n, f) => n + _data[f.id]!.batches.length)}')),
      ]),
      const SizedBox(height: 12),
      if (farms.isEmpty) const Text('Chưa được phân công khu nuôi.'),
      for (final farm in farms)
        Card(
          child: ExpansionTile(
            leading: const Icon(Icons.location_on_outlined,
                color: DashboardColors.brand),
            title: Text(farm.name,
                style: bvText(fontSize: 16, fontWeight: FontWeight.w700)),
            subtitle: Text(_errors.contains(farm.id)
                ? 'Không tải được dữ liệu WaterBench'
                : _data.containsKey(farm.id) && !_fresh(farm.id)
                    ? 'Dữ liệu đã cũ'
                    : !_data.containsKey(farm.id)
                        ? 'Đang chờ dữ liệu…'
                        : _data[farm.id]!.station == null
                            ? 'Chưa đăng ký trạm WaterBench'
                            : 'Trạm WaterBench · ${_data[farm.id]!.batches.length} phiên đã tải'),
            children: [
              if (_fresh(farm.id) && _data[farm.id]?.station != null) ...[
                Text(
                    'Lịch: ${_data[farm.id]!.station!['enabled'] == true ? 'Có hiệu lực' : 'Chưa có hiệu lực'}'),
                Text(
                    'Hiệu chuẩn: ${_data[farm.id]!.station!['profilesReady'] == true ? 'Sẵn sàng' : 'Chưa sẵn sàng'}'),
              ],
              if (_fresh(farm.id))
                for (final batch in (_data[farm.id]!.batches.toList()
                      ..sort((a, b) => (b.createdAt ??
                              DateTime.fromMillisecondsSinceEpoch(0))
                          .compareTo(a.createdAt ??
                              DateTime.fromMillisecondsSinceEpoch(0))))
                    .take(5))
                  ListTile(
                      dense: true,
                      leading: const Icon(Icons.science_outlined),
                      title: Text('Phiên ${batch.batchId}'),
                      subtitle: Text(batch.createdAt == null
                          ? 'Chưa rõ thời gian'
                          : 'Tạo lúc: ${batch.createdAt!.toLocal().toString().split('.').first}')),
              TextButton.icon(
                  onPressed: () => widget.onSelect(farm),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Mở khu')),
            ],
          ),
        ),
    ]);
  }
}
