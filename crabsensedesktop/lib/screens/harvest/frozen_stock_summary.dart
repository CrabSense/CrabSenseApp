import 'package:flutter/material.dart';

import '../../services/harvest_sales_service.dart';

bool frozenLotHasStock(Map<String, dynamic> lot) =>
    _stockNumber(lot, 'quantity') > 0;

num _stockNumber(Map<String, dynamic> lot, String field) =>
    num.tryParse(HarvestSalesService.frozenText(lot, field)) ?? 0;

class FrozenStockSummary extends StatelessWidget {
  const FrozenStockSummary({
    super.key,
    required this.lots,
    this.onShowStock,
  });

  final List<Map<String, dynamic>> lots;
  final VoidCallback? onShowStock;

  @override
  Widget build(BuildContext context) {
    final stocked = lots.where(frozenLotHasStock);
    // Dùng tồn hiện tại trên lô, kể cả hàng đã giữ xuất hoặc đã hết hạn.
    var lotCount = 0;
    var crabCount = 0;
    var grams = 0;
    for (final lot in stocked) {
      lotCount++;
      crabCount += _stockNumber(lot, 'quantity').toInt();
      grams += (_stockNumber(lot, 'weightKg') * 1000).round();
    }
    final kg =
        (grams / 1000).toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
    final metrics = [
      (
        label: 'Lô còn tồn',
        value: '$lotCount lô',
        icon: Icons.inventory_2_outlined,
        onTap: onShowStock
      ),
      (
        label: 'Cua còn tồn',
        value: '$crabCount con',
        icon: Icons.set_meal_outlined,
        onTap: null
      ),
      (
        label: 'Khối lượng còn tồn',
        value: '$kg kg',
        icon: Icons.scale_outlined,
        onTap: null
      ),
    ];
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 8.0;
      final columns = constraints.maxWidth >= 640 ? 3 : 1;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final metric in metrics)
            SizedBox(
              width: width,
              child: Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(metric.icon, color: theme.colorScheme.primary),
                  title: Text(metric.label),
                  subtitle:
                      Text(metric.value, style: theme.textTheme.titleLarge),
                  trailing: metric.onTap == null
                      ? null
                      : const Icon(Icons.chevron_right),
                  onTap: metric.onTap,
                ),
              ),
            ),
        ],
      );
    });
  }
}
