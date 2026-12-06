import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/crab_icon_kind.dart';

// 2026-12-06 15:10 (+07): bỏ icon vẽ tay (CustomPainter), dùng bộ Lucide giống web (lucide-react):
// cua = Shell, hộp = Boxes, nước = Droplets, điều khiển = SlidersHorizontal.
class CrabIcon extends StatelessWidget {
  const CrabIcon({
    super.key,
    required this.kind,
    this.size = 20,
    this.color,
  });

  final CrabIconKind kind;
  final double size;
  final Color? color;

  static IconData dataFor(CrabIconKind kind) => switch (kind) {
        CrabIconKind.dashboard => LucideIcons.layoutDashboard,
        CrabIconKind.farmMap => LucideIcons.mapPin,
        CrabIconKind.realtime => LucideIcons.activity,
        CrabIconKind.waterAnalysis => LucideIcons.droplets,
        CrabIconKind.warningSystem => Icons.warning_amber_rounded,
        CrabIconKind.crabWarning => Icons.warning_amber_rounded,
        CrabIconKind.rasControl => LucideIcons.slidersHorizontal,
        CrabIconKind.controller => LucideIcons.cpu,
        CrabIconKind.boxEmpty => LucideIcons.packageOpen,
        CrabIconKind.crabManagement => LucideIcons.boxes,
        CrabIconKind.crabNormal => LucideIcons.shell,
        CrabIconKind.crabMolting => LucideIcons.shell,
      };

  @override
  Widget build(BuildContext context) {
    final fg = color ?? IconTheme.of(context).color ?? const Color(0xFF153B56);
    return Icon(dataFor(kind), size: size, color: fg);
  }
}
