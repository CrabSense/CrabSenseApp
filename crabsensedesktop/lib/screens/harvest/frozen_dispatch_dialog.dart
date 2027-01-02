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

enum _DispatchCrabType {
  softshell('Cua lột'),
  hardShell('Cua thịt'),
  both('Cả hai loại');

  const _DispatchCrabType(this.label);

  final String label;

  bool matches(bool isSoftshell) =>
      this == both || isSoftshell == (this == softshell);
}

class _DispatchDialogState extends State<_DispatchDialog> {
  late final String area = widget.service.areaId;
  late Future<List<Object>> data = _load();
  final quantities = <String, int>{};
  Set<String>? selectedLotIds;
  final selectedBinIds = <String>{};
  _DispatchCrabType? selectedCrabType;
  String? staff;
  DateTime? scheduledAt;
  late final DateTime defaultTime =
      DateTime.now().add(const Duration(hours: 24));
  bool softshell = true;
  bool managed = false;
  bool hasCabinets = false;
  Set<String> legacyLots = {};
  final bins = <String, Map<String, dynamic>>{};
  bool saving = false;
  String? error;

  Future<List<Object>> _load() async {
    final data = await Future.wait<Object>([
      widget.service.loadDispatchStaff(),
      widget.service.loadFrozenLots(),
      widget.service.loadCabinets(),
    ]);
    final overview = data[2] as Map<String, dynamic>;
    hasCabinets = (overview['cabinets'] as List? ?? []).isNotEmpty;
    managed = hasCabinets;
    legacyLots =
        (overview['legacyLotIds'] as List? ?? []).whereType<String>().toSet();
    bins
      ..clear()
      ..addEntries((overview['stock'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((row) => (row['available'] as num? ?? 0) > 0)
          .map((row) => MapEntry(row['binId'].toString(), row)));
    return data;
  }

  Future<void> _submit() async {
    final lines = [
      for (final entry in quantities.entries)
        if (entry.value > 0)
          if (managed)
            {
              'frozenLotId': bins[entry.key]!['lotId'],
              'binId': entry.key,
              'isSoftshell': bins[entry.key]!['isSoftshell'],
              'grade': bins[entry.key]!['grade'],
              'quantity': entry.value,
            }
          else
            {'frozenLotId': entry.key, 'quantity': entry.value},
    ];
    if (staff == null || lines.isEmpty) return;
    if (managed &&
        lines.any((line) =>
            (line['quantity'] as int) >
            (bins[line['binId']]!['available'] as num))) {
      setState(() => error = 'Số lượng cần xuất vượt tồn khả dụng trong ngăn.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.service.assignDispatch(
          area, staff!, managed ? null : softshell, lines,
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

  String _binLabel(Map<String, dynamic> row) => [
        row['binLabel'],
        frozenLotDisplayName(row),
        row['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng',
        'Size ' + row['grade'].toString(),
      ].join(' · ');

  String _binStock(Map<String, dynamic> row) {
    final total = row['quantity'] as num?;
    final available = row['available'] as num;
    return [
      if (total != null) 'Trong ngăn: $total con',
      if (total != null && total > available) 'Đã giữ: ${total - available} con',
      'Có thể xuất: $available con',
    ].join(' · ');
  }

  String _binDates(Map<String, dynamic> row) {
    // Gộp các lần nhập cùng ngày theo giờ Việt Nam.
    final dates = [
      for (final key in ['firstStockedAt', 'lastStockedAt'])
        formatHarvestInstant(row[key]).split(',').first,
    ].where((date) => date.isNotEmpty).toSet();
    final harvest = formatHarvestInstant(row['oldestHarvest']);
    return [
      dates.isEmpty ? 'Chưa rõ ngày nhập kho' : 'Nhập kho: ${dates.join(' – ')}',
      if (harvest.isNotEmpty) 'Thu hoạch sớm nhất: $harvest',
    ].join(' · ');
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
                      (!hasCabinets || legacyLots.contains(lot['id'])) &&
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

              final eligibleBins = bins.entries.where((entry) =>
                  selectedCrabType?.matches(entry.value['isSoftshell'] == true) ??
                  false);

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
                    if (hasCabinets && legacyLots.isNotEmpty)
                      SwitchListTile(
                        title: const Text('Xuất hàng đang lưu theo ngăn'),
                        value: managed,
                        onChanged: saving
                            ? null
                            : (value) => setState(() {
                                  managed = value;
                                  selectedLotIds = null;
                                  selectedBinIds.clear();
                                  selectedCrabType = null;
                                  error = null;
                                  quantities.clear();
                                }),
                      ),
                    if (!managed)
                      DropdownButtonFormField<bool>(
                        initialValue: softshell,
                        decoration:
                            const InputDecoration(labelText: 'Loại cua'),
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
                    if (managed) ...[
                      DropdownButtonFormField<_DispatchCrabType>(
                        key: const ValueKey('dispatch-crab-type'),
                        initialValue: selectedCrabType,
                        decoration: const InputDecoration(labelText: 'Loại cua'),
                        items: [
                          for (final type in _DispatchCrabType.values)
                            DropdownMenuItem(value: type, child: Text(type.label)),
                        ],
                        onChanged: saving
                            ? null
                            : (type) => setState(() {
                                  selectedCrabType = type;
                                  selectedBinIds.removeWhere((id) =>
                                      !(type?.matches(bins[id]!['isSoftshell'] == true) ?? false));
                                  quantities.removeWhere((id, _) => !selectedBinIds.contains(id));
                                  error = null;
                                }),
                      ),
                      if (selectedCrabType != null && eligibleBins.isEmpty)
                        const Text('Không có ngăn còn cua khả dụng cho loại đã chọn.'),
                      if (eligibleBins.isNotEmpty)
                        ExpansionTile(
                          key: ValueKey(selectedCrabType),
                          enabled: !saving,
                          tilePadding: EdgeInsets.zero,
                          title: Text('Chọn ngăn xuất (${selectedBinIds.length})'),
                          children: [
                            for (final entry in eligibleBins)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(_binLabel(entry.value)),
                                value: selectedBinIds.contains(entry.key),
                                onChanged: saving
                                    ? null
                                    : (checked) => setState(() {
                                          if (checked == true) {
                                            selectedBinIds.add(entry.key);
                                          } else {
                                            selectedBinIds.remove(entry.key);
                                            quantities.remove(entry.key);
                                          }
                                          error = null;
                                        }),
                              ),
                          ],
                        ),
                      for (final entry in eligibleBins.where(
                        (entry) => selectedBinIds.contains(entry.key),
                      ))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(_binLabel(entry.value), style: const TextStyle(fontWeight: FontWeight.bold)),
                              Text(_binStock(entry.value)),
                              Text(_binDates(entry.value)),
                              TextFormField(
                                key: ValueKey(entry.key),
                                enabled: !saving,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: 'Số lượng cần xuất · tối đa ' +
                                      entry.value['available'].toString(),
                                ),
                                onChanged: (value) => setState(() {
                                  quantities[entry.key] =
                                      int.tryParse(value.trim()) ?? 0;
                                }),
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (!managed && lots.isNotEmpty)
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
                      if (!managed && selectedLots.contains(lot['id'])) ...[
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
                    if (!managed && lots.isEmpty)
                      const Text('Chưa có lô sẵn sàng xuất.'),
                    if (!managed &&
                        lots.length > 1 &&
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
