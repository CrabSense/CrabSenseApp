import 'package:flutter/material.dart';
import '../../utils/frozen_lot_name.dart';

import '../../models/auth_models.dart';
import '../../services/harvest_sales_service.dart';
import 'frozen_stock_summary.dart';

class FrozenAllAreasView extends StatefulWidget {
  const FrozenAllAreasView({super.key, required this.service, this.onSelect,
    this.refreshRevision = 0});
  final int refreshRevision;
  final HarvestSalesService service;
  final ValueChanged<FarmSummary>? onSelect;

  @override
  State<FrozenAllAreasView> createState() => _FrozenAllAreasViewState();
}

class _FrozenAllAreasViewState extends State<FrozenAllAreasView> {
  late Future<List<({FarmSummary farm, List<Map<String, dynamic>> lots,
    List<Map<String, dynamic>> transactions, List<Map<String, dynamic>> balances})>> _data;

  @override
  void initState() {
    super.initState();
    _data = widget.service.loadAssignedFrozenOverview();
  }

  @override
  void didUpdateWidget(covariant FrozenAllAreasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshRevision != widget.refreshRevision) {
      _data = widget.service.loadAssignedFrozenOverview();
    }
  }

  String _text(Map<String, dynamic> row, String key) =>
      HarvestSalesService.frozenText(row, key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Kho đông lạnh · Tất cả khu được phân công',
            style: Theme.of(context).textTheme.titleLarge)),
          IconButton(tooltip: 'Tải lại', icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _data = widget.service.loadAssignedFrozenOverview())),
        ]),
        const Text('Chọn một khu để xem chi tiết và thực hiện thao tác.'),
        const SizedBox(height: 12),
        Expanded(child: FutureBuilder(future: _data, builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Không tải được kho đông lạnh.'),
              TextButton(onPressed: () => setState(() =>
                _data = widget.service.loadAssignedFrozenOverview()), child: const Text('Thử lại')),
            ]));
          }
          final areas = snapshot.data ?? [];
          if (areas.isEmpty) return const Center(child: Text('Chưa được phân công khu.'));
          return ListView(children: [
            for (final entry in areas)
              Card(
                child: ExpansionTile(
                  title: Text(entry.farm.name),
                  subtitle: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: FrozenStockSummary(lots: entry.lots),
                  ),
                  children: [
                    if (widget.onSelect != null)
                      Align(alignment: Alignment.centerRight, child: TextButton.icon(
                        onPressed: () => widget.onSelect!(entry.farm),
                        icon: const Icon(Icons.arrow_forward), label: const Text('Mở khu'))),
                    for (final lot in entry.lots)
                      ListTile(dense: true, leading: const Icon(Icons.inventory_2_outlined),
                        title: Text(frozenLotDisplayName(lot)),
                        subtitle: Text('Số lượng: ${_text(lot, 'quantity')} · ${_text(lot, 'weightKg')} kg')),
                    for (final tx in entry.transactions)
                      ListTile(dense: true, leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(_text(tx, 'transactionCode').isEmpty ? _text(tx, 'id') : _text(tx, 'transactionCode')),
                        subtitle: Text(_text(tx, 'status'))),
                    for (final balance in entry.balances)
                      ListTile(dense: true, leading: const Icon(Icons.fact_check_outlined),
                        title: const Text('Số dư đầu kỳ'),
                        subtitle: Text(_text(balance, 'verificationStatus'))),
                  ],
                ),
              ),
          ]);
        })),
      ]),
    );
  }
}
