import 'package:flutter/material.dart';
import '../utils/frozen_lot_name.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import 'harvest_feedback.dart';
import 'harvest_app_bar.dart';
import 'frozen_outbound_card.dart';
import '../utils/harvest_time.dart';

class FrozenDispatchCard extends StatefulWidget {
  const FrozenDispatchCard({super.key, required this.areaId, this.targetId});
  final String areaId;
  final String? targetId;

  @override
  State<FrozenDispatchCard> createState() => _FrozenDispatchCardState();
}

class _FrozenDispatchCardState extends State<FrozenDispatchCard> {
  late Future<List<_OutboundEntry>> data = _load();
  bool history = false;
  String search = '';
  String? selectedStatus;
  DateTimeRange? dates;
  int limit = 20;

  List<Map<String, dynamic>> _rows(Object? value) => value is List
      ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : throw StateError('Phản hồi danh sách xuất kho không hợp lệ.');

  Future<List<Map<String, dynamic>>> _read(
    String path,
    Map<String, dynamic> query,
  ) async {
    final response = await sl<ApiClient>().get<dynamic>(
      path,
      queryParameters: query,
    );
    return _rows((response.data as Map)['data']);
  }

  Future<List<_OutboundEntry>> _load() async {
    final requests = await _read('/frozen-dispatches', {
      'farmingAreaId': widget.areaId,
    });
    final entries = [
      for (final row in requests)
        if (widget.targetId == null || widget.targetId == row['id'])
          _OutboundEntry(row, request: true),
    ];
    if (widget.targetId != null) return entries;
    final linkedIds = entries
        .expand((entry) => entry.lines)
        .map((line) => line['transactionId'])
        .toSet();
    final seen = <Object?>{};
    const pageSize = 100;
    for (var page = 1; ; page++) {
      final rows = await _read('/frozen-storage-transactions', {
        'farmingAreaId': widget.areaId,
        'type': 'Outbound',
        'page': page,
        'pageSize': pageSize,
      });
      final next = rows.where((row) => seen.add(row['id'])).toList();
      for (final row in next) {
        if (row['farmingAreaId'] == widget.areaId &&
            row['type'] == 'Outbound' &&
            row['dispatchRequestId'] == null &&
            !linkedIds.contains(row['id'])) {
          entries.add(_OutboundEntry(row, request: false));
        }
      }
      if (rows.length < pageSize || next.isEmpty || !mounted) break;
    }
    entries.sort(
      (a, b) => (b.time?.millisecondsSinceEpoch ?? 0).compareTo(
        a.time?.millisecondsSinceEpoch ?? 0,
      ),
    );
    return entries;
  }

  void _reload() {
    final next = _load();
    setState(() {
      data = next;
    });
  }

  Future<void> _open(_OutboundEntry entry) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => entry.request
            ? _DispatchDetail(request: entry.row)
            : Scaffold(
                appBar: buildHarvestAppBar(
                  context,
                  title: 'Chi tiết phiếu xuất kho',
                ),
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    FrozenOutboundCard(
                      areaId: widget.areaId,
                      initialTargetId: entry.row['id'] as String,
                      showLegacyCreation: false,
                    ),
                  ],
                ),
              ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _pickDates() async {
    final value = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: dates,
      helpText: 'Chọn khoảng ngày xuất kho',
    );
    if (value != null && mounted)
      setState(() {
        dates = value;
        limit = 20;
      });
  }

  bool _matches(_OutboundEntry entry) {
    if (entry.finished != history ||
        (selectedStatus != null && entry.status != selectedStatus) ||
        !entry.searchText.contains(search.trim().toLowerCase()))
      return false;
    final range = history ? dates : null;
    if (range == null) return true;
    final instant = entry.time;
    if (instant == null) return false;
    final local = harvestVietnamClock(instant);
    final day = DateTime(local.year, local.month, local.day);
    return !day.isBefore(range.start) && !day.isAfter(range.end);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<_OutboundEntry>>(
    future: data,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState != ConnectionState.done;
      final entries = (snapshot.data ?? [])
          .where((entry) => widget.targetId != null || _matches(entry))
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.targetId == null) ...[
            Wrap(
              spacing: 8,
              children: [
                for (final closed in [false, true])
                  ChoiceChip(
                    label: Text(closed ? 'Lịch sử' : 'Cần xử lý'),
                    selected: history == closed,
                    onSelected: (_) => setState(() {
                      history = closed;
                      selectedStatus = null;
                      limit = 20;
                    }),
                  ),
                IconButton(
                  onPressed: loading ? null : _reload,
                  tooltip: 'Tải lại',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Tìm theo mã phiếu xuất',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) => setState(() {
                search = value;
                limit = 20;
              }),
            ),
            if (history) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(selectedStatus),
                initialValue: selectedStatus ?? '',
                decoration: const InputDecoration(labelText: 'Trạng thái'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Tất cả trạng thái'),
                  ),
                  for (final status in ['Completed', 'Cancelled', 'Rejected'])
                    DropdownMenuItem(
                      value: status,
                      child: Text(_dispatchStatusLabel(status)),
                    ),
                ],
                onChanged: (value) => setState(() {
                  selectedStatus = value == '' ? null : value;
                  limit = 20;
                }),
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _pickDates,
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      dates == null
                          ? 'Lọc theo ngày'
                          : '${harvestCalendarDate(dates!.start)} – ${harvestCalendarDate(dates!.end)}',
                    ),
                  ),
                  if (dates != null)
                    TextButton(
                      onPressed: () => setState(() {
                        dates = null;
                        limit = 20;
                      }),
                      child: const Text('Xóa lọc ngày'),
                    ),
                ],
              ),
            ],
          ],
          if (loading) const LinearProgressIndicator(),
          if (snapshot.hasError)
            TextButton(
              onPressed: _reload,
              child: const Text('Không tải được yêu cầu xuất. Thử lại'),
            )
          else if (!loading && entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Không có phiếu xuất phù hợp.'),
            ),
          if (!snapshot.hasError)
            for (final entry in entries.take(limit))
              Card(
                child: ListTile(
                  title: Text(entry.title),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_dispatchStatusLabel(entry.status)),
                      Text(
                        entry.lines.any(_unknownBinWeight)
                            ? '${entry.quantity} cua · Chưa xác định khối lượng · ${entry.lotCount} lô'
                            : '${entry.quantity} cua · ${entry.weight.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '')} kg · ${entry.lotCount} lô',
                      ),
                      if (parseHarvestInstant(entry.row['scheduledAt'])
                          case final DateTime scheduled)
                        Text('Hẹn giao lúc: ${harvestTimeLabel(scheduled)}'),
                      if (entry.time != null)
                        Text(harvestTimeLabel(entry.time)),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: loading ? null : () => _open(entry),
                ),
              ),
          if (!snapshot.hasError && entries.length > limit)
            TextButton(
              onPressed: () => setState(() => limit += 20),
              child: const Text('Hiện thêm phiếu xuất'),
            ),
        ],
      );
    },
  );
}

// Không cộng thành tổng nếu vẫn còn ngăn chưa có khối lượng thực tế.
bool _unknownBinWeight(Map line) =>
    line['binId'] != null && (num.tryParse('${line['weightKg']}') ?? 0) <= 0;

class _OutboundEntry {
  const _OutboundEntry(this.row, {required this.request});
  final Map<String, dynamic> row;
  final bool request;

  Iterable<Map> get lines => (row['lines'] as List? ?? []).whereType<Map>();
  String get status => row['status']?.toString() ?? '';
  bool get finished => !const {'PendingApproval', 'Approved'}.contains(status);
  String get title => !request
      ? 'Phiếu xuất toàn lô'
      : row['mixedTypes'] == true
      ? 'Xuất nhiều loại cua'
      : (row['isSoftshell'] == true ? 'Xuất cua lột' : 'Xuất cua vỏ cứng');
  int get lotCount => request
      ? lines
            .map(
              (line) =>
                  line['lotId'] ?? line['lotCode'] ?? line['transactionId'],
            )
            .toSet()
            .length
      : 1;
  num _number(Object? value) => num.tryParse(value?.toString() ?? '') ?? 0;
  num get quantity => request
      ? lines.fold(0, (total, line) => total + _number(line['quantity']))
      : _number(
          row['actualQuantity'] ??
              row['approvedQuantity'] ??
              row['requestedQuantity'],
        );
  num get weight => request
      ? lines.fold(0, (total, line) => total + _number(line['weightKg']))
      : _number(
          row['actualWeightKg'] ??
              row['approvedWeightKg'] ??
              row['requestedWeightKg'],
        );
  DateTime? get time => parseHarvestInstant(
    row['deliveredAt'] ??
        row['performedAt'] ??
        row['cancelledAt'] ??
        row['createdAt'],
  );
  String get searchText => [
    row['id'],
    row['transactionCode'],
    for (final line in lines) line['transactionCode'],
  ].whereType<String>().join(' ').toLowerCase();
}

String _dispatchStatusLabel(Object? status) => switch (status) {
  'Completed' => 'Đã xuất kho',
  'Cancelled' => 'Đã hủy',
  'Rejected' => 'Đã từ chối',
  'Approved' => 'Chờ giao',
  'PendingApproval' => 'Chờ duyệt',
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
  late final lines = (widget.request['lines'] as List)
      .whereType<Map>()
      .toList();

  @override
  void initState() {
    super.initState();
    for (final line in lines.where((line) => line['binId'] != null)) {
      scans[line['transactionId'] as String] = (line['items'] as List)
          .whereType<Map>()
          .map((item) => item['barcode'] as String)
          .toSet();
    }
  }

  Future<void> _writeScan(
    String id,
    String barcode, {
    bool remove = false,
    String? crabCode,
  }) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await sl<ApiClient>().post<dynamic>(
        '/frozen-dispatches/${widget.request['id']}/scan',
        data: {
          'transactionId': id,
          'barcode': barcode,
          'remove': remove,
          if (crabCode != null) ...{
            'confirmationMethod': 'Manual',
            'crabCode': crabCode,
          },
        },
      );
      if (!mounted) return;
      setState(() {
        final values = scans.putIfAbsent(id, () => <String>{});
        if (remove) {
          values.remove(barcode);
        } else {
          values.add(barcode);
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = harvestErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _manual(String id) async {
    // Không điền sẵn mã cua, nhân viên phải đọc cả hai thông tin trên tem.
    var barcode = '';
    var code = '';
    final key = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nhập barcode thủ công'),
        content: SingleChildScrollView(
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Barcode'),
                  onChanged: (v) => barcode = v.trim().toUpperCase(),
                  validator: (_) => barcode.isEmpty
                      ? 'Vui lòng nhập barcode'
                      : scans.values.any((set) => set.contains(barcode))
                      ? 'Barcode đã được xác nhận'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Mã cua trên tem',
                  ),
                  onChanged: (v) => code = v.trim().toUpperCase(),
                  validator: (_) =>
                      code.isEmpty ? 'Vui lòng nhập mã cua' : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (mounted && accepted == true)
      await _writeScan(id, barcode, crabCode: code);
  }

  Future<void> _scan(
    String id,
    Set<String> expected, {
    required bool byBin,
  }) async {
    var accepted = false;
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: buildHarvestAppBar(context, title: 'Quét barcode cua'),
          body: MobileScanner(
            onDetect: (capture) {
              if (accepted) return;
              final value = capture.barcodes.firstOrNull?.rawValue?.trim();
              if (value == null || value.isEmpty) return;
              accepted = true;
              Navigator.pop(context, value);
            },
          ),
        ),
      ),
    );
    if (!mounted || value == null) return;
    if (byBin) {
      if (scans[id]?.contains(value) == true) {
        setState(() => error = 'Barcode này đã được quét.');
        return;
      }
      await _writeScan(id, value);
      return;
    }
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
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await sl<ApiClient>().post<dynamic>(
        '/frozen-dispatches/${widget.request['id']}/confirm',
        data: {
          'lines': [
            for (final line in lines)
              {
                'transactionId': line['transactionId'],
                'groupChecked': groups.contains(line['transactionId']),
                'barcodes': (scans[line['transactionId']] ?? <String>{})
                    .toList(),
              },
          ],
        },
      );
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
    final ready =
        lines.isNotEmpty &&
        lines.every(
          (line) =>
              groups.contains(line['transactionId']) ||
              scans[line['transactionId']]?.length == line['quantity'],
        );
    return Scaffold(
      appBar: buildHarvestAppBar(
        context,
        title: widget.request['mixedTypes'] == true
            ? 'Xuất nhiều loại cua'
            : widget.request['isSoftshell'] == true
            ? 'Xuất cua lột'
            : 'Xuất cua vỏ cứng',
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_dispatchStatusLabel(widget.request['status'])),
          if (parseHarvestInstant(widget.request['scheduledAt'])
              case final DateTime scheduled)
            Text('Hẹn giao lúc: ${harvestTimeLabel(scheduled)}'),
          if (_OutboundEntry(
                Map<String, dynamic>.from(widget.request),
                request: true,
              ).time
              case final time?)
            Text(harvestTimeLabel(time)),
          if (widget.request['status'] == 'Cancelled') ...[
            const Text('Yêu cầu xuất kho đã bị hủy.'),
            if (widget.request['cancellationReason'] case final String reason)
              Text(reason),
          ],
          for (final line in lines) _line(line, done),
          if (error != null)
            HarvestFeedback(title: 'Không thể xác nhận', message: error!),
          if (!done)
            FilledButton(
              style: FilledButton.styleFrom(foregroundColor: Colors.white),
              onPressed: ready && !busy ? _confirm : null,
              child: Text(busy ? 'Đang xác nhận…' : 'Xác nhận đã giao'),
            ),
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
        title: Text(
          '${frozenLotDisplayName(Map<String, dynamic>.from(line))} · ${line['quantity']} con',
        ),
        subtitle: Text(
          _unknownBinWeight(line)
              ? 'Chưa xác định khối lượng${done ? '' : ' · Đã quét $count/${line['quantity']}'}'
              : '${line['weightKg']} kg${done ? '' : ' · Đã quét $count/${line['quantity']}'}',
        ),
        children: [
          if (line['lotCode'] case final String code when code.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText('Mã lô: $code'),
            ),
          if (line['transactionCode'] case final String code
              when code.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SelectableText('Mã phiếu: $code'),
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
              onChanged: busy
                  ? null
                  : (checked) => setState(() {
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
              onPressed: busy
                  ? null
                  : () => _scan(id, expected, byBin: line['binId'] != null),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Quét barcode từng con'),
            ),
          if (line['binId'] != null && !done) ...[
            Text(
              '${line['binLabel']} · Size ${line['grade']} · ${line['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng'}',
            ),
            if (count < line['quantity'])
              TextButton.icon(
                onPressed: busy ? null : () => _manual(id),
                icon: const Icon(Icons.keyboard_outlined),
                label: const Text('Nhập mã thủ công'),
              ),
            for (final barcode in scans[id] ?? <String>{})
              ListTile(
                title: Text(barcode),
                trailing: IconButton(
                  tooltip: 'Bỏ barcode',
                  icon: const Icon(Icons.close),
                  onPressed: busy
                      ? null
                      : () => _writeScan(id, barcode, remove: true),
                ),
              ),
          ],
          for (final item in items)
            if (line['binId'] == null || done)
              ListTile(
                dense: true,
                title: Text('${item['crabCode']}'),
                trailing: scans[id]?.contains(item['barcode']) == true
                    ? const Icon(Icons.check)
                    : null,
              ),
        ],
      ),
    );
  }
}
