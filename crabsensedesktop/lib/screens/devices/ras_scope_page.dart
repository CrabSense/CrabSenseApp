import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/auth_models.dart';
import '../../models/ras_flow.dart';
import '../../services/ras_flow_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

class RasScopePage extends StatelessWidget {
  const RasScopePage({super.key, required this.service,
    required this.onScopeChanged, required this.singleArea});

  final RasFlowService service;
  final ValueChanged<FarmSummary> onScopeChanged;
  final Widget singleArea;

  @override
  Widget build(BuildContext context) {
    final session = service.session;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Phạm vi khu', style: bvText(fontSize: 14, fontWeight: FontWeight.w700)),
            MgmtDropdown<FarmSummary>(
              width: 260, leading: Icons.location_on_outlined,
              valueLabel: session.allAreasSelected ? 'Tất cả khu được phân công' : session.selectedFarm.name,
              items: [
                if (session.user.role == UserRoles.farmManager && session.farms.isNotEmpty)
                  (FarmSummary.allAssigned, 'Tất cả khu được phân công'),
                for (final farm in session.farms) (farm, farm.name),
              ],
              onSelected: onScopeChanged,
            ),
          ]),
      ),
      Expanded(child: session.allAreasSelected
          ? _RasAllAreas(service: service, onSelect: onScopeChanged)
          : singleArea),
    ]);
  }
}

class _RasAllAreas extends StatefulWidget {
  const _RasAllAreas({required this.service, required this.onSelect});
  final RasFlowService service;
  final ValueChanged<FarmSummary> onSelect;

  @override
  State<_RasAllAreas> createState() => _RasAllAreasState();
}

class _RasAllAreasState extends State<_RasAllAreas> {
  Timer? _timer;
  bool _loading = false;
  final _diagrams = <String, RasFlowDiagram>{};
  final _errors = <String>{};
  final _updated = <String, DateTime>{};

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading || !mounted) return;
    setState(() => _loading = true);
    final farms = {for (final f in widget.service.session.farms)
      if (f.id.isNotEmpty) f.id: f}.values.toList();
    for (var i = 0; i < farms.length; i += 3) {
      await Future.wait([
        for (final farm in farms.skip(i).take(3))
          () async {
            try {
              final diagram = await widget.service.readAreaDiagram(farm.id);
              if (!mounted) return;
              _diagrams[farm.id] = diagram;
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
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(child: Text('Điều khiển RAS', style: bvText(fontSize: 26, fontWeight: FontWeight.w800))),
        IconButton(tooltip: 'Tải lại', onPressed: _loading ? null : _refresh,
          icon: const Icon(Icons.refresh)),
      ]),
      Text('Tổng quan trạng thái. Chọn một khu để điều khiển thiết bị.',
        style: bvText(fontSize: 13, color: DashboardColors.textMuted)),
      const SizedBox(height: 16),
      if (farms.isEmpty) const Text('Chưa được phân công khu nuôi.'),
      for (final farm in farms) ...[
        _areaCard(farm),
        const SizedBox(height: 12),
      ],
    ]);
  }

  Widget _areaCard(FarmSummary farm) {
    final diagram = _diagrams[farm.id];
    final updated = _updated[farm.id];
    final stale = _errors.contains(farm.id) || updated == null ||
        DateTime.now().difference(updated) > const Duration(seconds: 30);
    return Card(
      child: Padding(padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.location_on_outlined, color: DashboardColors.brand),
            const SizedBox(width: 8),
            Expanded(child: Text(farm.name, style: bvText(fontSize: 17, fontWeight: FontWeight.w700))),
            TextButton.icon(onPressed: () => widget.onSelect(farm),
              icon: const Icon(Icons.arrow_forward), label: const Text('Mở khu')),
          ]),
          if (diagram == null)
            Text(_errors.contains(farm.id) ? 'Không tải được trạng thái RAS.' : 'Đang tải trạng thái RAS…')
          else ...[
            Text('${diagram.runningCount} đang chạy · ${diagram.onlineCount} trực tuyến · ${diagram.faultCount} cảnh báo'),
            Text('Tổng công suất: ${diagram.totalPowerW.toStringAsFixed(1)} W'),
            if (stale) const Text('Dữ liệu có thể đã cũ.', style: TextStyle(color: Colors.orange)),
            if (diagram.hardwareControlDisabled)
              const Text('Điều khiển phần cứng chưa được xác minh hoặc đang tắt.'),
          ],
        ]),
      ),
    );
  }
}
