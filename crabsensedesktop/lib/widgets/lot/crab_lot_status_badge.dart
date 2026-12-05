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
      color: isClosed ? kLotSlate : status.color,
    );
  }
}
