import 'package:flutter/material.dart';

import '../../models/auth_models.dart';
import '../../widgets/shared/mgmt_ui.dart';

class FarmLogScopePage extends StatelessWidget {
  const FarmLogScopePage(
      {super.key,
      required this.session,
      required this.onScopeChanged,
      required this.child});
  final AuthSession session;
  final ValueChanged<FarmSummary> onScopeChanged;
  final Widget child;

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
        Expanded(child: child),
      ]);
}
