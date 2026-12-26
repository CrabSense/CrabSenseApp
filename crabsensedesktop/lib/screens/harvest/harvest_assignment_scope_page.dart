import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/auth_models.dart';
import '../../services/harvest_assignment_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

class HarvestAssignmentScopePage extends StatelessWidget {
  const HarvestAssignmentScopePage(
      {super.key,
      required this.session,
      required this.service,
      required this.onScopeChanged,
      required this.singleArea});
  final AuthSession session;
  final HarvestAssignmentService service;
  final ValueChanged<FarmSummary> onScopeChanged;
  final Widget singleArea;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                  ? _AssignmentOverview(
                      key: ValueKey([
                        session.user.id,
                        session.user.role,
                        session.token,
                        ...session.farms.map((f) => f.id)
                      ].join('|')),
                      session: session,
                      service: service,
                      onSelect: onScopeChanged)
                  : singleArea),
        ],
      );
}

class _AssignmentOverview extends StatefulWidget {
  const _AssignmentOverview(
      {super.key,
      required this.session,
      required this.service,
      required this.onSelect});
  final AuthSession session;
  final HarvestAssignmentService service;
  final ValueChanged<FarmSummary> onSelect;
  @override
  State<_AssignmentOverview> createState() => _AssignmentOverviewState();
}

class _AssignmentOverviewState extends State<_AssignmentOverview>
    with WidgetsBindingObserver {
  final _rows = <String, List<Map<String, dynamic>>>{};
  final _updated = <String, DateTime>{};
  final _errors = <String>{};
  Timer? _timer;
  int _generation = 0;
  bool _loading = false, _active = true;
  String _query = '';
  String? _status;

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
      _rows.clear();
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
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !_active || !mounted) return;
    final generation = ++_generation;
    final scope = widget.service.scopeGeneration;
    bool current() =>
        mounted &&
        _active &&
        generation == _generation &&
        scope == widget.service.scopeGeneration;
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
              final rows =
                  await widget.service.loadAssignedAreaOverview(farm.id);
              if (!current()) return;
              _rows[farm.id] = rows;
              _updated[farm.id] = DateTime.now();
              _errors.remove(farm.id);
            } catch (_) {
              if (!current()) return;
              _rows.remove(farm.id);
              _updated.remove(farm.id);
              _errors.add(farm.id);
            }
          }(),
      ]);
      if (current()) setState(() {});
    }
    if (mounted && generation == _generation) setState(() => _loading = false);
  }

  bool _fresh(String id) =>
      _active &&
      _updated[id] != null &&
      DateTime.now().difference(_updated[id]!) < const Duration(seconds: 90);
  String _field(Map row, String key) =>
      (row[key] ?? row['${key[0].toUpperCase()}${key.substring(1)}'] ?? '')
          .toString();
  String _label(String status) => switch (status.toLowerCase()) {
        'assigned' => 'Chờ nhận',
        'inprogress' => 'Đang thực hiện',
        'pendingreview' => 'Chờ duyệt',
        'completed' => 'Hoàn tất',
        'cancelled' => 'Đã hủy',
        _ => 'Chưa rõ trạng thái',
      };

  @override
  Widget build(BuildContext context) {
    final farms = widget.session.farms;
    final loaded = farms.where((f) => _fresh(f.id)).toList();
    final all = [for (final f in loaded) ..._rows[f.id]!];
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(
            child: Text('Phân công thu hoạch',
                style: bvText(fontSize: 26, fontWeight: FontWeight.w800))),
        IconButton(
            tooltip: 'Làm mới',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh)),
      ]),
      Text(
          'Tổng quan nhiệm vụ các khu được phân công. Mở khu để giao hoặc xử lý nhiệm vụ.',
          style: bvText(color: DashboardColors.textMuted)),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 8, children: [
        Chip(label: Text('Khu đã tải: ${loaded.length}/${farms.length}')),
        Chip(label: Text('Nhiệm vụ: ${all.length}')),
        Chip(
            label: Text(
                'Chờ duyệt: ${all.where((r) => _field(r, 'status').toLowerCase() == 'pendingreview').length}')),
      ]),
      const SizedBox(height: 12),
      TextField(
          decoration: const InputDecoration(
              labelText: 'Tìm khu hoặc mã nhiệm vụ',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder()),
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase())),
      const SizedBox(height: 8),
      DropdownButton<String?>(
          value: _status,
          items: [
            const DropdownMenuItem<String?>(
                value: null, child: Text('Tất cả trạng thái')),
            for (final status in [
              'assigned',
              'inprogress',
              'pendingreview',
              'completed',
              'cancelled'
            ])
              DropdownMenuItem<String?>(
                  value: status, child: Text(_label(status))),
          ],
          onChanged: (v) => setState(() => _status = v)),
      if (farms.isEmpty) const Text('Chưa được phân công khu nuôi.'),
      for (final farm in farms)
        if (_matches(farm))
          Card(
              child: ExpansionTile(
            leading: const Icon(Icons.location_on_outlined,
                color: DashboardColors.brand),
            title: Text(farm.name,
                style: bvText(fontSize: 16, fontWeight: FontWeight.w700)),
            subtitle: Text(_errors.contains(farm.id)
                ? 'Không tải được nhiệm vụ'
                : _fresh(farm.id)
                    ? '${_rows[farm.id]!.length} nhiệm vụ'
                    : _updated.containsKey(farm.id)
                        ? 'Dữ liệu đã cũ'
                        : 'Đang chờ dữ liệu…'),
            children: [
              if (_fresh(farm.id))
                for (final row in _rows[farm.id]!)
                  if (_matchesRow(row, farm))
                    ListTile(
                        dense: true,
                        leading: const Icon(Icons.assignment_outlined),
                        title: Text(_field(row, 'displayName').isEmpty
                            ? 'Nhiệm vụ thu hoạch'
                            : _field(row, 'displayName')),
                        subtitle: Text(_label(_field(row, 'status')))),
              TextButton.icon(
                  onPressed: () => widget.onSelect(farm),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Mở khu')),
            ],
          )),
    ]);
  }

  bool _matchesRow(Map row, FarmSummary farm) =>
      (_status == null || _field(row, 'status').toLowerCase() == _status) &&
      (_query.isEmpty ||
          '${farm.name} ${farm.code} ${_field(row, 'displayName')} ${_field(row, 'assignmentCode')} ${_field(row, 'id')}'
              .toLowerCase()
              .contains(_query));
  bool _matches(FarmSummary farm) =>
      _query.isEmpty ||
      '${farm.name} ${farm.code}'.toLowerCase().contains(_query) ||
      (_fresh(farm.id) && _rows[farm.id]!.any((row) => _matchesRow(row, farm)));
}
