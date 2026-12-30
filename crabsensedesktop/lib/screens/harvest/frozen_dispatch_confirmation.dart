import 'package:flutter/material.dart';

import '../../services/harvest_sales_service.dart';
import '../../utils/frozen_lot_name.dart';

Future<bool?> showFrozenDispatchConfirmation(
  BuildContext context,
  HarvestSalesService service,
  String id,
  List<Map<String, dynamic>> lines,
) {
  final area = service.areaId;
  final serverScans = {
    for (final line in lines.where((row) => row['binId'] != null))
      line['transactionId'].toString(): (line['items'] as List? ?? [])
          .whereType<Map>()
          .map((item) => item['barcode'] as String)
          .toSet(),
  };
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _Confirmation(
      lines: lines,
      confirm: (checks) async {
        for (final line in lines.where((row) => row['binId'] != null)) {
          final key = line['transactionId'].toString();
          final barcodes = (checks.firstWhere((row) =>
                      row['transactionId'] == line['transactionId'])['barcodes']
                  as List)
              .cast<String>();
          final held = serverScans[key]!;
          for (final barcode in held.difference(barcodes.toSet())) {
            await service.scanDispatch(area, id, key, barcode, remove: true);
            held.remove(barcode);
          }
          for (final barcode
              in barcodes.where((value) => !held.contains(value))) {
            await service.scanDispatch(area, id, key, barcode);
            held.add(barcode);
          }
        }
        await service.confirmDispatch(area, id, checks);
      },
    ),
  );
}

class _Confirmation extends StatefulWidget {
  const _Confirmation({required this.lines, required this.confirm});

  final List<Map<String, dynamic>> lines;
  final Future<void> Function(List<Map<String, dynamic>>) confirm;

  @override
  State<_Confirmation> createState() => _ConfirmationState();
}

class _ConfirmationState extends State<_Confirmation> {
  final groups = <Object?>{};
  late final inputs = <Object?, String>{
    for (final line in widget.lines.where((row) => row['binId'] != null))
      line['transactionId']: (line['items'] as List? ?? [])
          .whereType<Map>()
          .map((item) => item['barcode'])
          .join('\n'),
  };
  bool saving = false;
  String? error;

  List<String> _barcodes(Map<String, dynamic> line) =>
      (inputs[line['transactionId']] ?? '')
          .split(RegExp(r'\s+'))
          .where((code) => code.isNotEmpty)
          .toList();

  Future<void> _submit() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.confirm([
        for (final line in widget.lines)
          {
            'transactionId': line['transactionId'],
            'groupChecked': groups.contains(line['transactionId']),
            'barcodes': groups.contains(line['transactionId'])
                ? <String>[]
                : _barcodes(line),
          },
      ]);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !saving,
        child: AlertDialog(
          title: const Text('Xác nhận đã giao'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final line in widget.lines) ...[
                    Text(frozenLotDisplayName(line)),
                    if (line['binId'] != null)
                      Text(
                          '${line['binLabel']} · Size ${line['grade']} · ${line['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng'}'),
                    if (line['wholeTypeGroup'] == true)
                      CheckboxListTile(
                        title: const Text('Đã kiểm tra cả nhóm cua'),
                        value: groups.contains(line['transactionId']),
                        onChanged: saving
                            ? null
                            : (checked) => setState(() {
                                  if (checked == true) {
                                    groups.add(line['transactionId']);
                                  } else {
                                    groups.remove(line['transactionId']);
                                  }
                                }),
                      ),
                    if (!groups.contains(line['transactionId']))
                      TextFormField(
                        enabled: !saving,
                        initialValue: inputs[line['transactionId']],
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'Quét từng barcode',
                          helperText:
                              'Mỗi dòng một mã · ${_barcodes(line).length}/${line['quantity']}',
                        ),
                        onChanged: (value) => setState(
                            () => inputs[line['transactionId']] = value),
                      ),
                    const Divider(),
                  ],
                  if (error != null)
                    Text(error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                child: const Text('Đóng')),
            FilledButton(
              onPressed: !saving &&
                      widget.lines.isNotEmpty &&
                      widget.lines.every((line) =>
                          groups.contains(line['transactionId']) ||
                          _barcodes(line).toSet().length == line['quantity'])
                  ? _submit
                  : null,
              child: const Text('Xác nhận đã giao'),
            ),
          ],
        ),
      );
}
