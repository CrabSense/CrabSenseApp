import 'package:flutter/material.dart';

import '../../services/harvest_sales_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/harvest/harvest_metric_grid.dart';
import '../../widgets/shared/mgmt_ui.dart';

bool frozenLotHasStock(Map<String, dynamic> lot) =>
    _stockNumber(lot, 'quantity') > 0;

num _stockNumber(Map<String, dynamic> lot, String field) =>
    num.tryParse(HarvestSalesService.frozenText(lot, field)) ?? 0;

class FrozenStockSummary extends StatelessWidget {
  const FrozenStockSummary({
    super.key,
    required this.lots,
    this.onShowStock,
    this.pendingDispatches,
    this.onShowDispatches,
  });

  final List<Map<String, dynamic>> lots;
  final VoidCallback? onShowStock, onShowDispatches;
  final Future<int?>? pendingDispatches;

  @override
  Widget build(BuildContext context) {
    final stocked = lots.where(frozenLotHasStock).toList();
    final crabCount = stocked.fold(
        0, (sum, lot) => sum + _stockNumber(lot, 'quantity').toInt());
    final grams = stocked.fold(
        0, (sum, lot) => sum + (_stockNumber(lot, 'weightKg') * 1000).round());
    final kg =
        (grams / 1000).toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

    return HarvestMetricGrid(children: [
      HarvestMetricAction(
        onTap: onShowStock,
        child: MgmtKpiCard(
            icon: Icons.inventory_2_outlined,
            label: 'Lô còn tồn',
            value: '${stocked.length}',
            suffix: 'lô',
            color: DashboardColors.brand),
      ),
      MgmtKpiCard(
          icon: Icons.set_meal_outlined,
          label: 'Cua còn tồn',
          value: '$crabCount',
          suffix: 'con',
          color: DashboardColors.brandGreen),
      MgmtKpiCard(
          icon: Icons.scale_outlined,
          label: 'Khối lượng còn tồn',
          value: kg,
          suffix: 'kg',
          color: DashboardColors.brand),
      if (pendingDispatches != null)
        FutureBuilder<int?>(
          future: pendingDispatches,
          builder: (_, snapshot) => HarvestMetricAction(
            onTap: onShowDispatches,
            child: MgmtKpiCard(
                icon: Icons.local_shipping_outlined,
                label: 'Yêu cầu xuất chờ giao',
                value: snapshot.connectionState == ConnectionState.done
                    ? snapshot.data?.toString() ?? '—'
                    : '—',
                suffix: 'yêu cầu',
                color: DashboardColors.warning),
          ),
        ),
    ]);
  }
}
