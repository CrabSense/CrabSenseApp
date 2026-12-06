import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/crab_icon_kind.dart';

// The crab SVG is from Lucide Lab; its ISC license is included with the asset.
class CrabIcon extends StatelessWidget {
  const CrabIcon({super.key, required this.kind, this.size = 20, this.color});

  final CrabIconKind kind;
  final double size;
  final Color? color;

  static IconData _iconDataFor(CrabIconKind kind) => switch (kind) {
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
    CrabIconKind.crabNormal || CrabIconKind.crabMolting =>
      throw ArgumentError.value(kind, 'kind', 'Rendered from the crab SVG.'),
  };

  @override
  Widget build(BuildContext context) {
    final fg = color ?? IconTheme.of(context).color ?? const Color(0xFF153B56);
    if (kind == CrabIconKind.crabNormal || kind == CrabIconKind.crabMolting) {
      return SvgPicture.asset(
        'assets/icons/crab.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(fg, BlendMode.srcIn),
        semanticsLabel: 'Crab',
      );
    }
    return Icon(_iconDataFor(kind), size: size, color: fg);
  }
}
