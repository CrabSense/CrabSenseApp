import 'package:flutter/material.dart';

import '../../../../shared/models/crab_icon_kind.dart';
import '../../../../shared/widgets/common/crab_icon.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/entities/box_enums.dart';
import '../../domain/entities/crab.dart';

class CrabAvatar extends StatelessWidget {
  const CrabAvatar({super.key, this.size = 46});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: CrabSenseColors.primaryMuted,
        shape: BoxShape.circle,
        border: Border.all(color: CrabSenseColors.primaryLight),
      ),
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.all(size * 0.14),
      // 2026-12-06 14:05 (+07): bỏ crab_icon.png (AI), dùng icon cua vẽ bằng code.
      child: CrabIcon(
        kind: CrabIconKind.crabNormal,
        size: size * 0.6,
        color: CrabSenseColors.primaryDark,
      ),
    );
  }
}

String crabDisplayTag(Crab crab) {
  final raw = crab.addedBy.trim();
  final lower = raw.toLowerCase();
  if (raw.isEmpty || lower == 'system' || lower == 'mobile') {
    final id = crab.id.replaceAll('-', '');
    if (id.length >= 6) return 'Cua ${id.substring(0, 6).toUpperCase()}';
    return 'Cua';
  }
  return raw;
}

String crabSpeciesVi(CrabSpecies value) => switch (value) {
      CrabSpecies.blueCrab => 'Cua xanh',
      CrabSpecies.mudCrab => 'Cua đất',
      CrabSpecies.softShell => 'Cua vỏ mềm',
    };

String crabSourceVi(CrabSource value) => switch (value) {
      CrabSource.farm => 'Trại nuôi',
      CrabSource.purchase => 'Mua về',
      CrabSource.transfer => 'Chuyển hộp',
    };
