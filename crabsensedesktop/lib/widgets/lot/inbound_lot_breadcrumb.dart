import 'package:flutter/material.dart';

import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';

class InboundLotBreadcrumb extends StatelessWidget {
  const InboundLotBreadcrumb({
    super.key,
    this.onDashboard,
    this.onInboundList,
    this.lotCode,
    this.onLotDetail,
    this.detailLabel,
  });

  final VoidCallback? onDashboard;
  final VoidCallback? onInboundList;
  final String? lotCode;
  final VoidCallback? onLotDetail;
  final String? detailLabel;

  @override
  Widget build(BuildContext context) {
    Widget crumb(String text, VoidCallback? onTap) {
      final label = Text(text,
          style: bvText(
            fontSize: 12.5,
            fontWeight: onTap == null ? FontWeight.w700 : FontWeight.w600,
            color: onTap == null
                ? DashboardColors.textPrimary
                : DashboardColors.brand,
          ));
      return onTap == null ? label : InkWell(onTap: onTap, child: label);
    }

    final separator = Text('  >  ',
        style: bvText(
          fontSize: 12.5,
          color: DashboardColors.textMuted,
        ));
    final code = lotCode;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (onDashboard != null) ...[
          crumb('Dashboard', onDashboard),
          separator
        ],
        crumb('Quản lý nhập hàng', code == null ? null : onInboundList),
        if (code != null) ...[separator, crumb(code, onLotDetail)],
        if (detailLabel case final label?) ...[separator, crumb(label, null)],
      ],
    );
  }
}
