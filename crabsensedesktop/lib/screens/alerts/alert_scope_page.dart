import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/auth_models.dart';
import '../../models/farm_alert.dart';
import '../../services/alert_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

class AlertScopePage extends StatelessWidget {
  const AlertScopePage(
      {super.key,
      required this.session,
      required this.onScopeChanged,
      required this.singleArea});
  final AuthSession session;
  final ValueChanged<FarmSummary> onScopeChanged;
  final Widget singleArea;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Phạm vi khu',
                      style: bvText(fontWeight: FontWeight.w700)),
                  MgmtDropdown<FarmSummary>(
                      width: 260,
                      leading: Icons.location_on_outlined,
                      valueLabel: session.allAreasSelected
                          ? 'Tất cả khu được phân công'
                          : session.selectedFarm.name,
                      items: [
                        if (session.user.role == UserRoles.farmManager &&
                            session.farms.isNotEmpty)
                          (
                            FarmSummary.allAssigned,
                            'Tất cả khu được phân công'
                          ),
                        for (final farm in session.farms) (farm, farm.name),
                      ],
                      onSelected: onScopeChanged),
                ])),
        Expanded(
            child: session.allAreasSelected
                ? _AlertOverview(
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

class _AlertOverview extends StatefulWidget {
  const _AlertOverview(
      {super.key, required this.session, required this.onSelect});
  final AuthSession session;
  final ValueChanged<FarmSummary> onSelect;
  @override
  State<_AlertOverview> createState() => _AlertOverviewState();
}

class _AlertOverviewState extends State<_AlertOverview>
    with WidgetsBindingObserver {
  final _services = <String, AlertService>{};
  final _updated = <String, DateTime>{};
  Timer? _timer;
  bool _loading = false;
  bool _active = true;
  int _generation = 0;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (UserRoles.canUseDesktop(widget.session.user.role)) {
      for (final farm in widget.session.farms) {
        if (farm.id.isEmpty || _services.containsKey(farm.id)) continue;
        _services[farm.id] = AlertService(
            strictArea: true,
            session: widget.session
                .copyWith(selectedFarm: farm, allAreasSelected: false));
      }
    }
    _start();
  }

  void _start() {
    _active = true;
    unawaited(_refresh());
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _active = false;
      ++_generation;
      _loading = false;
      _updated.clear();
      _timer?.cancel();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    ++_generation;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final service in _services.values) {
      service.dispose();
    }
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !_active || !mounted) return;
    final generation = ++_generation;
    bool current() => mounted && _active && generation == _generation;
    setState(() => _loading = true);
    final entries = _services.entries.toList();
    for (var i = 0; i < entries.length && current(); i += 3) {
      await Future.wait([
        for (final entry in entries.skip(i).take(3))
          () async {
            try {
              await entry.value.load().timeout(const Duration(seconds: 20));
              if (!current()) return;
              if (entry.value.error == null &&
                  entry.value.lastUpdated != null) {
                _updated[entry.key] = DateTime.now();
              } else {
                _updated.remove(entry.key);
              }
            } catch (_) {
              if (current()) _updated.remove(entry.key);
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
      DateTime.now().difference(_updated[id]!) < const Duration(seconds: 60);

  @override
  Widget build(BuildContext context) {
    final farms = widget.session.farms;
    final fresh = [
      for (final f in farms)
        if (_fresh(f.id)) _services[f.id]!
    ];
    final alerts = [for (final s in fresh) ...s.alerts];
    final open = alerts.where((a) => a.isOpen);
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(
            child: Text('Hệ thống cảnh báo',
                style: bvText(fontSize: 26, fontWeight: FontWeight.w800))),
        IconButton(
            tooltip: 'Làm mới',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh)),
      ]),
      Text('Tổng quan các khu được phân công. Mở khu để xử lý cảnh báo.',
          style: bvText(color: DashboardColors.textMuted)),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 8, children: [
        Chip(label: Text('Khu đã cập nhật: ${fresh.length}/${farms.length}')),
        Chip(label: Text('Đang mở: ${open.length}')),
        Chip(
            label: Text(
                'Nghiêm trọng: ${open.where((a) => a.level == AlertLevel.critical).length}')),
        Chip(
            label: Text(
                'Cảnh báo: ${open.where((a) => a.level == AlertLevel.warning).length}')),
      ]),
      const SizedBox(height: 12),
      TextField(
          decoration: const InputDecoration(
              labelText: 'Tìm khu hoặc cảnh báo',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder()),
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase())),
      const SizedBox(height: 12),
      if (farms.isEmpty) const Text('Chưa được phân công khu nuôi.'),
      for (final farm in farms)
        if (_matches(farm))
          Card(
              child: ExpansionTile(
            leading: const Icon(Icons.location_on_outlined,
                color: DashboardColors.brand),
            title: Text(farm.name,
                style: bvText(fontSize: 16, fontWeight: FontWeight.w700)),
            subtitle: Text(_fresh(farm.id)
                ? 'Đang mở: ${_services[farm.id]!.kpi.active} · Nghiêm trọng: ${_services[farm.id]!.kpi.critical}'
                : _services[farm.id]?.error != null
                    ? 'Không tải được cảnh báo'
                    : _updated.containsKey(farm.id)
                        ? 'Dữ liệu đã cũ'
                        : 'Đang chờ dữ liệu…'),
            children: [
              if (_fresh(farm.id))
                for (final alert in (_services[farm.id]!
                        .filteredAlerts
                        .where((a) => a.isOpen)
                        .toList()
                      ..sort((a, b) => b.level.index.compareTo(a.level.index)))
                    .take(10))
                  ListTile(
                      dense: true,
                      leading: Icon(Icons.notifications_active_outlined,
                          color: alert.level.color),
                      title: Text(alert.title),
                      subtitle:
                          Text('${alert.device} · ${alert.status.label}')),
              if (_fresh(farm.id) && _services[farm.id]!.kpi.active == 0)
                const Text('Không có cảnh báo đang mở.'),
              TextButton.icon(
                  onPressed: () => widget.onSelect(farm),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Mở khu')),
            ],
          )),
    ]);
  }

  bool _matches(FarmSummary farm) =>
      _query.isEmpty ||
      '${farm.name} ${farm.code}'.toLowerCase().contains(_query) ||
      (_fresh(farm.id) &&
          _services[farm.id]!.alerts.any((a) =>
              '${a.title} ${a.device} ${a.description}'
                  .toLowerCase()
                  .contains(_query)));
}
