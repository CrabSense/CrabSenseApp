import 'package:flutter/material.dart';

import '../../models/harvest_assignment.dart';
import '../../services/harvest_sales_service.dart';

Future<bool?> showFrozenDispatches(
    BuildContext context, HarvestSalesService service) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _DispatchDialog(service: service),
  );
}

class _DispatchDialog extends StatefulWidget {
  const _DispatchDialog({required this.service});
  final HarvestSalesService service;

  @override
  State<_DispatchDialog> createState() => _DispatchDialogState();
}

class _DispatchDialogState extends State<_DispatchDialog> {
  late final String area = widget.service.areaId;
  late Future<List<Object>> data = _load();
  final quantities = <String, int>{};
  String? staff;
  bool softshell = true;
  bool saving = false;
  String? error;

  Future<List<Object>> _load() => Future.wait<Object>([
        widget.service.loadDispatchStaff(),
        widget.service.loadFrozenLots(),
      ]);

  Future<void> _submit() async {
    final lines = [
      for (final entry in quantities.entries)
        if (entry.value > 0)
          {'frozenLotId': entry.key, 'quantity': entry.value},
    ];
    if (staff == null || lines.isEmpty) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.service.assignDispatch(area, staff!, softshell, lines);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          saving = false;
          error = '$e';
        });
    }
  }

  String _lotLabel(Map<String, dynamic> lot, int index) {
    final date = DateTime.tryParse(
      HarvestSalesService.frozenText(lot, 'frozenDate'),
    );
    return date == null
        ? 'Lô ${index + 1}'
        : 'Lô ${index + 1} · ${date.month}/${date.year}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Tạo yêu cầu xuất'),
        content: SizedBox(
          width: 570,
          child: FutureBuilder(
            future: data,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () {
                    final next = _load();
                    setState(() {
                      data = next;
                    });
                  },
                  child: const Text('Không tải được yêu cầu. Thử lại'),
                );
              }
              final staffList =
                  (snapshot.data![0] as List<HarvestAssignmentStaff>)
                      .where((person) => person.id.isNotEmpty);
              final lots = (snapshot.data![1] as List<Map<String, dynamic>>)
                  .where((lot) =>
                      (HarvestSalesService.frozenNumber(lot, 'quantity') ?? 0) >
                          0 &&
                      HarvestSalesService.frozenText(lot, 'status')
                              .toLowerCase() ==
                          'available')
                  .toList();

              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      decoration:
                          const InputDecoration(labelText: 'Người xử lý'),
                      items: [
                        for (final person in staffList)
                          DropdownMenuItem<String>(
                              value: person.id, child: Text(person.fullName)),
                      ],
                      onChanged: saving
                          ? null
                          : (value) => setState(() => staff = value),
                    ),
                    DropdownButtonFormField<bool>(
                      initialValue: softshell,
                      decoration: const InputDecoration(labelText: 'Loại cua'),
                      items: const [
                        DropdownMenuItem(value: true, child: Text('Cua lột')),
                        DropdownMenuItem(
                            value: false, child: Text('Cua vỏ cứng')),
                      ],
                      onChanged: saving
                          ? null
                          : (value) => setState(() => softshell = value!),
                    ),
                    for (final (index, lot) in lots.indexed) ...[
                      if (lots.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            _lotLabel(lot, index),
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      TextFormField(
                        key: ValueKey(lot['id']),
                        enabled: !saving,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Số lượng cần xuất'),
                        onChanged: (value) => setState(() {
                          quantities[lot['id'] as String] =
                              int.tryParse(value.trim()) ?? 0;
                        }),
                      ),
                    ],
                    if (error != null)
                      Text(error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    if (lots.isEmpty) const Text('Chưa có lô sẵn sàng xuất.'),
                    if (lots.length > 1 &&
                        quantities.values.where((n) => n > 0).length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final (index, lot) in lots.indexed)
                              if ((quantities[lot['id']] ?? 0) > 0)
                                Chip(
                                    label: Text(
                                        '${_lotLabel(lot, index)} · ${quantities[lot['id']]} con')),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Đóng')),
          FilledButton(
            onPressed: !saving &&
                    staff != null &&
                    quantities.values.any((value) => value > 0)
                ? _submit
                : null,
            child: const Text('Giao yêu cầu xuất'),
          ),
        ],
      );
}
