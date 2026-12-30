import '../../theme/lot_detail_design.dart';
import 'package:flutter/material.dart';

import '../../models/crab_lot_status.dart';
import '../shared/mgmt_ui.dart';

class CrabLotStatusBadge extends StatelessWidget {
  const CrabLotStatusBadge({super.key, required this.status, this.isClosed = false});

  final CrabLotWorkflowStatus status;
  final bool isClosed;

  @override
  Widget build(BuildContext context) {
    return MgmtStatusBadge(
      label: isClosed ? 'Đã kết thúc' : status.label,
      color: LotDetailDesignScope.contains(context)
          ? (isClosed ? LotDetailTokens.textSecondary : switch (status) {
              CrabLotWorkflowStatus.pending ||
              CrabLotWorkflowStatus.pendingStocking ||
              CrabLotWorkflowStatus.pendingAssignment ||
              CrabLotWorkflowStatus.waitingStocking => LotDetailTokens.warning,
              CrabLotWorkflowStatus.inspecting => LotDetailTokens.information,
              CrabLotWorkflowStatus.allocating => LotDetailTokens.information,
              CrabLotWorkflowStatus.pendingApproval => LotDetailTokens.warning,
              CrabLotWorkflowStatus.completed => LotDetailTokens.success,
              CrabLotWorkflowStatus.cancelled ||
              CrabLotWorkflowStatus.rejected => LotDetailTokens.danger,
              CrabLotWorkflowStatus.unknown => LotDetailTokens.textSecondary,
            })
          : isClosed ? kLotSlate : status.color,
    );
  }
}
