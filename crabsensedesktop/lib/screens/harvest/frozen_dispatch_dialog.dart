import 'package:flutter/material.dart';
import 'frozen_dispatch_schedule.dart';

import '../../models/harvest_assignment.dart';
import '../../utils/frozen_lot_name.dart';
import '../../utils/harvest_time.dart';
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
  Set<String>? selectedLotIds;
  String? staff;
  DateTime? scheduledAt;
  late final DateTime defaultTime =
      DateTime.now().add(const Duration(hours: 24));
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
      await widget.service.assignDispatch(area, staff!, softshell, lines,
          scheduledAt: scheduledAt);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = '$e';
        });
      }
    }
  }

  String _lotLabel(Map<String, dynamic> lot, int index) {
    final name = frozenLotDisplayName(lot);
    return name == 'Lô cấp đông' ? '$name ${index + 1}' : name;
  }

  DateTime? _expiry(Map<String, dynamic> lot) {
    final raw = HarvestSalesService.frozenText(lot, 'expiryDate');
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
      return DateTime.tryParse('${raw}T00:00:00Z');
    }
    return parseHarvestInstant(raw);
  }

  String _lotOption(Map<String, dynamic> lot, int index) {
    final expiry = _expiry(lot);
    final name = _lotLabel(lot, index);
    if (expiry == null) return name;
    final date = DateUtils.dateOnly(expiry.toUtc());
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$name · Hạn $day/$month/${date.year}';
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
                  .toList()
                ..sort((a, b) {
                  final aExpiry = _expiry(a);
                  final bExpiry = _expiry(b);
                  if (aExpiry == null && bExpiry != null) return 1;
                  if (aExpiry != null && bExpiry == null) return -1;
                  final byExpiry =
                      aExpiry == null ? 0 : aExpiry.compareTo(bExpiry!);
                  if (byExpiry != 0) return byExpiry;
                  return HarvestSalesService.frozenText(a, 'id')
                      .compareTo(HarvestSalesService.frozenText(b, 'id'));
                });
              final firstId = lots.firstOrNull?['id'] as String?;
              final selectedLots =
                  selectedLotIds ?? {if (firstId != null) firstId};

              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      decoration:
                          const InputDecoration(labelText: 'Người xử lý'),
                      items: [
                        if (widget.service.dispatchActorId.isNotEmpty)
                          DropdownMenuItem(
                            value: widget.service.dispatchActorId,
                            child: const Text('Tự thực hiện'),
                          ),
                        for (final person in staffList)
                          if (person.id != widget.service.dispatchActorId)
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
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.schedule),
                      title: Text(scheduledAt == null
                          ? 'Hẹn giao lúc: Sau 24 giờ'
                          : frozenDispatchTimeLabel(scheduledAt)),
                      onTap: saving
                          ? null
                          : () async {
                              final selected = await pickFrozenDispatchTime(
                                context,
                                scheduledAt ?? defaultTime,
                              );
                              if (mounted && selected != null) {
                                setState(() => scheduledAt = selected);
                              }
                            },
                    ),
                    if (lots.isNotEmpty)
                      ExpansionTile(
                        enabled: !saving,
                        tilePadding: EdgeInsets.zero,
                        title: Text('Chọn lô xuất (${selectedLots.length})'),
                        children: [
                          for (final (index, lot) in lots.indexed)
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(_lotOption(lot, index)),
                              subtitle: index == 0 && _expiry(lot) != null
                                  ? const Text('Ưu tiên lô gần hết hạn nhất')
                                  : null,
                              value: selectedLots.contains(lot['id']),
                              onChanged: saving
                                  ? null
                                  : (checked) {
                                      final id = lot['id'] as String;
                                      setState(() {
                                        final selection = selectedLotIds ??= {
                                          ...selectedLots
                                        };
                                        if (checked == true) {
                                          selection.add(id);
                                        } else {
                                          selection.remove(id);
                                          quantities.remove(id);
                                        }
                                      });
                                    },
                            ),
                        ],
                      ),
                    for (final (index, lot) in lots.indexed)
                      if (selectedLots.contains(lot['id'])) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_lotOption(lot, index)),
                        ),
                        TextFormField(
                          key: ValueKey<String>(lot['id'] as String),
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
