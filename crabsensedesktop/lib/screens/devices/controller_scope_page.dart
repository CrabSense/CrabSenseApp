import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/auth_models.dart';
import '../../models/iot_device.dart';
import '../../services/controller_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

class ControllerScopePage extends StatelessWidget {
  const ControllerScopePage(
      {super.key,
      required this.service,
      required this.onScopeChanged,
      required this.singleArea});
  final ControllerService service;
  final ValueChanged<FarmSummary> onScopeChanged;
  final Widget singleArea;

  @override
  Widget build(BuildContext context) {
    final session = service.session;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Phạm vi khu',
                  style: bvText(fontSize: 14, fontWeight: FontWeight.w700)),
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
                onSelected: onScopeChanged,
              ),
            ]),
      ),
      Expanded(
          child: session.allAreasSelected
              ? _ControllerOverview(service: service, onSelect: onScopeChanged)
              : singleArea),
    ]);
  }
}

class _ControllerOverview extends StatefulWidget {
  const _ControllerOverview({required this.service, required this.onSelect});
  final ControllerService service;
  final ValueChanged<FarmSummary> onSelect;

  @override
  State<_ControllerOverview> createState() => _ControllerOverviewState();
}

class _ControllerOverviewState extends State<_ControllerOverview> {
  Timer? _timer;
  bool _loading = false;
  String _query = '';
  final _devices = <String, List<IoTDevice>>{};
  final _errors = <String>{};
  final _updated = <String, DateTime>{};

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !mounted) return;
    setState(() => _loading = true);
    final farms = {
      for (final f in widget.service.session.farms)
        if (f.id.isNotEmpty) f.id: f
    }.values.toList();
    for (var i = 0; i < farms.length; i += 3) {
      await Future.wait([
        for (final farm in farms.skip(i).take(3))
          () async {
            try {
              final devices = await widget.service.readAreaControllers(farm.id);
              if (!mounted) return;
              _devices[farm.id] = devices;
              _errors.remove(farm.id);
              _updated[farm.id] = DateTime.now();
            } catch (_) {
              if (mounted) _errors.add(farm.id);
            }
          }(),
      ]);
      if (!mounted) return;
      setState(() {});
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final farms = widget.service.session.farms;
    final all = [for (final farm in farms) ...?_devices[farm.id]];
    final fresh = [
      for (final farm in farms)
        if (!_errors.contains(farm.id) &&
            _updated[farm.id] != null &&
            DateTime.now().difference(_updated[farm.id]!) <=
                const Duration(seconds: 60))
          ...?_devices[farm.id],
    ];
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(
            child: Text('Giám sát Controller',
                style: bvText(fontSize: 26, fontWeight: FontWeight.w800))),
        IconButton(
            tooltip: 'Tải lại',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh)),
      ]),
      Text(
          'Tổng quan các khu được phân công. Mở khu để xem chi tiết Controller.',
          style: bvText(fontSize: 13, color: DashboardColors.textMuted)),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 8, children: [
        Chip(label: Text('Tổng Controller: ${all.length}')),
        Chip(label: Text('Online: ${fresh.where((d) => d.isOnline).length}')),
        Chip(label: Text('Offline: ${fresh.where((d) => d.isOffline).length}')),
        Chip(
            label: Text(
                'Lỗi: ${fresh.where((d) => d.status.toLowerCase() == 'error').length}')),
      ]),
      const SizedBox(height: 12),
      TextField(
          decoration: const InputDecoration(
              labelText: 'Tìm khu hoặc Controller',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder()),
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase())),
      const SizedBox(height: 12),
      if (farms.isEmpty) const Text('Chưa được phân công khu nuôi.'),
      for (final farm in farms)
        if (_matches(farm))
          Card(
              child: ExpansionTile(
            title: Text(farm.name),
            subtitle: Text(_errors.contains(farm.id)
                ? 'Không tải được trạng thái'
                : !_devices.containsKey(farm.id)
                    ? 'Đang tải…'
                    : '${_devices[farm.id]!.length} Controller'),
            children: [
              if (_updated[farm.id] != null &&
                  (_errors.contains(farm.id) ||
                      DateTime.now().difference(_updated[farm.id]!) >
                          const Duration(seconds: 60)))
                const Text('Dữ liệu có thể đã cũ.',
                    style: TextStyle(color: Colors.orange)),
              Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                      onPressed: () => widget.onSelect(farm),
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Mở khu'))),
              for (final d in _devices[farm.id] ?? <IoTDevice>[])
                ListTile(
                    dense: true,
                    leading: const Icon(Icons.developer_board_outlined),
                    title: Text('${d.deviceCode} · ${d.deviceName ?? ''}'),
                    subtitle: Text(
                        '${d.status} · ${d.sensorCount} sensor · ${d.actuatorCount} đầu ra')),
            ],
          )),
    ]);
  }

  bool _matches(FarmSummary farm) =>
      _query.isEmpty ||
      '${farm.name} ${farm.code}'.toLowerCase().contains(_query) ||
      (_devices[farm.id] ?? <IoTDevice>[]).any((d) =>
          '${d.deviceCode} ${d.deviceName ?? ''} ${d.macAddress ?? ''} ${d.ipLan ?? ''}'
              .toLowerCase()
              .contains(_query));
}
