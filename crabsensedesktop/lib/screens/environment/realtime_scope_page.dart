import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/auth_models.dart';
import '../../services/realtime_area_snapshot.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

class RealtimeScopePage extends StatelessWidget {
  const RealtimeScopePage(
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
              ? _RealtimeOverview(
                  key: ValueKey([
                    session.user.id,
                    session.token,
                    ...session.farms.map((f) => f.id)
                  ].join('|')),
                  session: session,
                  onSelect: onScopeChanged)
              : singleArea),
    ]);
  }
}

class _RealtimeOverview extends StatefulWidget {
  const _RealtimeOverview(
      {super.key, required this.session, required this.onSelect});
  final AuthSession session;
  final ValueChanged<FarmSummary> onSelect;

  @override
  State<_RealtimeOverview> createState() => _RealtimeOverviewState();
}

class _RealtimeOverviewState extends State<_RealtimeOverview>
    with WidgetsBindingObserver {
  final _reader = RealtimeAreaReader();
  final _snapshots = <String, RealtimeAreaSnapshot>{};
  final _errors = <String>{};
  Timer? _timer;
  bool _loading = false;
  bool _active = true;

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
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _active = false;
      _timer?.cancel();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _active = false;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !_active || !mounted) return;
    setState(() => _loading = true);
    final farms = {
      for (final f in widget.session.farms)
        if (f.id.isNotEmpty) f.id: f
    }.values.toList();
    for (var i = 0; i < farms.length && _active && mounted; i += 3) {
      await Future.wait([
        for (final farm in farms.skip(i).take(3))
          () async {
            try {
              final snapshot = await _reader.read(widget.session, farm.id);
              if (!mounted) return;
              _snapshots[farm.id] = snapshot;
              _errors.remove(farm.id);
            } catch (_) {
              if (mounted) _errors.add(farm.id);
            }
          }(),
      ]);
      if (mounted) setState(() {});
    }
    if (mounted) {
      setState(() => _loading = false);
      if (_active && (_timer == null || !_timer!.isActive)) _start();
    }
  }

  bool _fresh(String id) {
    final s = _snapshots[id];
    return _active &&
        !_errors.contains(id) &&
        s != null &&
        DateTime.now().toUtc().difference(s.receivedAt) <=
            const Duration(seconds: 60);
  }

  @override
  Widget build(BuildContext context) {
    final farms = widget.session.farms;
    final fresh = [
      for (final f in farms)
        if (_fresh(f.id)) _snapshots[f.id]!
    ];
    int sum(int Function(RealtimeAreaSnapshot) pick) =>
        fresh.fold(0, (a, b) => a + pick(b));
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(
            child: Text('Giám sát thời gian thực',
                style: bvText(fontSize: 26, fontWeight: FontWeight.w800))),
        IconButton(
            tooltip: 'Làm mới',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh)),
      ]),
      Text(
          'Tổng quan các khu được phân công. Mở khu để xem biểu đồ và lịch sử.',
          style: bvText(color: DashboardColors.textMuted)),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 8, children: [
        Chip(label: Text('Khu đã xác minh: ${fresh.length}/${farms.length}')),
        Chip(label: Text('Sensor có mẫu: ${sum((s) => s.sensorCount)}')),
        Chip(label: Text('Sensor mới: ${sum((s) => s.liveCount)}')),
        Chip(
            label: Text(
                'Controller online: ${sum((s) => s.onlineCount)}/${sum((s) => s.controllerCount)}')),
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
            subtitle: Text(_fresh(farm.id)
                ? 'Sensor mới: ${_snapshots[farm.id]!.liveCount}/${_snapshots[farm.id]!.sensorCount} · Controller online: ${_snapshots[farm.id]!.onlineCount}/${_snapshots[farm.id]!.controllerCount}'
                : _errors.contains(farm.id)
                    ? 'Không thể xác minh dữ liệu'
                    : _snapshots.containsKey(farm.id)
                        ? 'Dữ liệu đã cũ'
                        : 'Đang chờ dữ liệu…'),
            children: [
              if (_fresh(farm.id))
                for (final r in _snapshots[farm.id]!.readings)
                  ListTile(
                    dense: true,
                    leading: Icon(r.type.icon, color: DashboardColors.brand),
                    title: Text('${r.type.label} · ${r.sensorCode}'),
                    subtitle: Text(
                        '${r.location ?? 'Chưa có vị trí'} · Đo: ${fmtDateTimeVn(r.measuredAt)}'),
                    trailing: Text(r.displayValue,
                        style: bvText(fontWeight: FontWeight.w700)),
                  ),
              if (_fresh(farm.id) && _snapshots[farm.id]!.readings.isEmpty)
                const Text('Chưa có phép đo hợp lệ.'),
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
