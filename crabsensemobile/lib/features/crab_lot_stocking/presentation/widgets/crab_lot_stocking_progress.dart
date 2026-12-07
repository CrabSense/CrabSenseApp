import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/selected_farm_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../home/presentation/providers/home_provider.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import 'crab_lot_stocking_tasks_section.dart';

class CrabLotStockingProgress extends ConsumerWidget {
  const CrabLotStockingProgress({
    super.key,
    required this.lotCode,
    required this.areaId,
    required this.status,
    required this.target,
    required this.registered,
    required this.remaining,
  });

  final String lotCode;
  final String areaId;
  final CrabLotStockingAssignmentStatus status;
  final int target;
  final int registered;
  final int remaining;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).textTheme;
    final selected = ref.watch(selectedFarmProvider);
    final farms = ref.watch(homeStateProvider).asData?.value.availableFarms;
    final areaName = farms
        ?.where((farm) => farm.id.toLowerCase() == areaId.toLowerCase())
        .firstOrNull
        ?.name;
    final selectedName = selected.id?.toLowerCase() == areaId.toLowerCase()
        ? selected.name
        : '';
    final name = areaName == null || areaName.trim().isEmpty
        ? selectedName
        : areaName;
    return Card(
      margin: EdgeInsets.zero,
      color: CrabSenseColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: CrabSenseColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lotCode,
              style: theme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (name.trim().isNotEmpty) name,
                stockingStatusLabel(status),
              ].join(' · '),
              style: const TextStyle(color: CrabSenseColors.textSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              'Đã nhập $registered/$target con',
              style: theme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Còn $remaining con',
              style: const TextStyle(color: CrabSenseColors.textSecondary),
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: target > 0 ? (registered / target).clamp(0.0, 1.0) : 0,
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
              color: CrabSenseColors.primary,
              backgroundColor: CrabSenseColors.secondaryLight,
              semanticsLabel: 'Tiến độ nhập cua',
            ),
          ],
        ),
      ),
    );
  }
}
