import 'package:flutter/material.dart';
import '../utils/frozen_lot_name.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import 'harvest_feedback.dart';
import 'harvest_app_bar.dart';

class FrozenDispatchCard extends StatefulWidget {
  const FrozenDispatchCard({super.key, required this.areaId, this.targetId});
  final String areaId;
  final String? targetId;

  @override
  State<FrozenDispatchCard> createState() => _FrozenDispatchCardState();
}

class _FrozenDispatchCardState extends State<FrozenDispatchCard> {
  late Future<List> data = _load();

  Future<List> _load() async {
    final response = await sl<ApiClient>().get<dynamic>('/frozen-dispatches',
        queryParameters: {'farmingAreaId': widget.areaId});
    return (response.data as Map)['data'] as List;
  }

  void _reload() {
    final next = _load();
    setState(() { data = next; });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return TextButton(
              onPressed: _reload,
              child: const Text('Không tải được yêu cầu xuất. Thử lại'),
            );
          }
          final requests = snapshot.data!.whereType<Map>().where(
              (row) => widget.targetId == null || widget.targetId == row['id']);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Yêu cầu xuất kho được giao', style: Theme.of(context).textTheme.titleMedium),
              if (requests.isEmpty) const Text('Không có yêu cầu xuất kho.'),
              for (final row in requests)
                Card(child: ListTile(
                  title: Text(row['isSoftshell'] == true ? 'Xuất cua lột' : 'Xuất cua vỏ cứng'),
                  subtitle: Text(_dispatchStatusLabel(row['status'])),
                  onTap: () async {
                    final refresh = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(builder: (_) => _DispatchDetail(request: row)),
                    );
                    if (mounted && refresh == true) _reload();
                  },
                )),
            ],
          );
        },
      );
}

String _dispatchStatusLabel(Object? status) => switch (status) {
  'Completed' => 'Đã xuất kho',
  'Cancelled' => 'Đã hủy',
  'Rejected' => 'Đã từ chối',
  'Approved' => 'Chờ giao',
  _ => 'Chưa rõ trạng thái',
};

class _DispatchDetail extends StatefulWidget {
  const _DispatchDetail({required this.request});
  final Map request;

  @override
  State<_DispatchDetail> createState() => _DispatchDetailState();
}

class _DispatchDetailState extends State<_DispatchDetail> {
  final groups = <String>{};
  final scans = <String, Set<String>>{};
  bool busy = false;
  String? error;
  late final lines = (widget.request['lines'] as List).whereType<Map>().toList();

  Future<void> _scan(String id, Set<String> expected) async {
    var accepted = false;
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (context) => Scaffold(
        appBar: buildHarvestAppBar(context, title: 'Quét barcode cua'),
        body: MobileScanner(onDetect: (capture) {
          if (accepted) return;
          final value = capture.barcodes.firstOrNull?.rawValue?.trim();
          if (value == null || value.isEmpty) return;
          accepted = true;
          Navigator.pop(context, value);
        }),
      )),
    );
    if (!mounted || value == null) return;
    setState(() {
      final scanned = scans.putIfAbsent(id, () => <String>{});
      if (!expected.contains(value)) {
        error = 'Cua này không thuộc dòng xuất đang kiểm tra.';
      } else if (!scanned.add(value)) {
        error = 'Barcode này đã được quét.';
      } else {
        groups.remove(id);
        error = null;
      }
    });
  }

  Future<void> _confirm() async {
    setState(() { busy = true; error = null; });
    try {
      await sl<ApiClient>().post<dynamic>('/frozen-dispatches/${widget.request['id']}/confirm',
        data: {
          'lines': [
            for (final line in lines)
              {
                'transactionId': line['transactionId'],
                'groupChecked': groups.contains(line['transactionId']),
                'barcodes': (scans[line['transactionId']] ?? <String>{}).toList(),
              },
          ],
        });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        // Có thể chuyển sang quét từng con nếu tồn cùng loại đã thay đổi.
        groups.clear();
        error = harvestErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.request['status'] != 'Approved';
    final ready = lines.isNotEmpty && lines.every((line) =>
        groups.contains(line['transactionId']) ||
        scans[line['transactionId']]?.length == line['quantity']);
    return Scaffold(
      appBar: buildHarvestAppBar(context, title: widget.request['isSoftshell'] == true ? 'Xuất cua lột' : 'Xuất cua vỏ cứng'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.request['status'] == 'Cancelled') ...[
            const Text('Yêu cầu xuất kho đã bị hủy.'),
            if (widget.request['cancellationReason'] case final String reason)
              Text(reason),
          ],
          for (final line in lines) _line(line, done),
          if (error != null) HarvestFeedback(title: 'Không thể xác nhận', message: error!),
          if (!done)
            FilledButton(onPressed: ready && !busy ? _confirm : null,
                child: Text(busy ? 'Đang xác nhận…' : 'Xác nhận đã giao')),
        ],
      ),
    );
  }

  Widget _line(Map line, bool done) {
    final id = line['transactionId'] as String;
    final items = (line['items'] as List).whereType<Map>().toList();
    final expected = items.map((item) => item['barcode'] as String).toSet();
    final positions = <String, int>{};
    for (final item in items) {
      final location = item['storageLocation'] as String?;
      if (location != null && location.isNotEmpty) {
        positions.update(location, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final count = scans[id]?.length ?? 0;
    return Card(
      child: ExpansionTile(
        initiallyExpanded: !done,
        title: Text('${frozenLotDisplayName(Map<String, dynamic>.from(line))} · ${line['quantity']} con'),
        subtitle: Text('${line['weightKg']} kg${done ? '' : ' · Đã quét $count/${line['quantity']}'}'),
        children: [
          if (line['lotCode'] case final String code when code.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText('Mã lô: $code'),
            ),
          // Khi giao trọn nhóm, Staff đối chiếu số cua tại từng vị trí đã ghi khi nhập.
          for (final position in positions.entries)
            ListTile(
              dense: true,
              leading: const Icon(Icons.place_outlined),
              title: Text(position.key),
              trailing: Text('${position.value} con'),
            ),
          if (!done && line['wholeTypeGroup'] == true)
            CheckboxListTile(
              title: const Text('Đã lấy riêng đủ cua tại từng vị trí đã ghi'),
              value: groups.contains(id),
              onChanged: busy ? null : (checked) => setState(() {
                if (checked == true) {
                  groups.add(id);
                  scans.remove(id);
                } else {
                  groups.remove(id);
                }
              }),
            ),
          if (!done && !groups.contains(id))
            TextButton.icon(
              onPressed: busy ? null : () => _scan(id, expected),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Quét barcode từng con'),
            ),
          for (final item in items)
            ListTile(dense: true, title: Text('${item['crabCode']}'),
              trailing: scans[id]?.contains(item['barcode']) == true ? const Icon(Icons.check) : null),
        ],
      ),
    );
  }
}
