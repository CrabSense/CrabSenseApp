import 'package:flutter/material.dart';

class CrabLotActivityHistory extends StatefulWidget {
  const CrabLotActivityHistory({super.key, required this.load});
  final Future<Map<String, dynamic>> Function(int offset) load;

  @override
  State<CrabLotActivityHistory> createState() => _CrabLotActivityHistoryState();
}

class _CrabLotActivityHistoryState extends State<CrabLotActivityHistory> {
  late Future<Map<String, dynamic>> _history = widget.load(0);

  static const labels = <String, String>{
    'REGISTER_STOCKING_CRABS': 'Đăng ký cua vào hộp',
    'GENERATE_STOCKING_SUMMARY': 'Tạo tổng kết thả cua',
    'REGENERATE_STOCKING_SUMMARY': 'Cập nhật tổng kết thả cua',
    'SUBMIT_STOCKING_SUMMARY': 'Gửi tổng kết thả cua',
    'Area:Assigned': 'Phân công kiểm tra khu',
    'Area:Reassigned': 'Đổi người kiểm tra khu',
    'Area:Submitted': 'Gửi báo cáo kiểm tra khu',
    'Area:ManagerConfirmed': 'Quản lý kiểm tra trực tiếp khu',
    'Area:Accepted': 'Duyệt báo cáo khu',
    'Area:ChangesRequested': 'Từ chối duyệt báo cáo khu',
    'Area:Disposition:Accepted': 'Tiếp nhận cua khu',
    'Area:Disposition:Accept': 'Tiếp nhận cua khu',
    'Area:Disposition:Partial': 'Tiếp nhận một phần khu',
    'Area:Disposition:RejectArea': 'Không tiếp nhận cua ở khu này',
    'Area:Disposition:RejectLot': 'Từ chối toàn lô',
    'CreateCrabLot': 'Tạo lô cua',
    'UpdateCrabLot': 'Cập nhật lô cua',
    'SoftDeleteCrabLot': 'Xóa lô',
    'CloseCrabLot': 'Đóng lô cua',
    'AssignCrabLotInspection': 'Phân công kiểm tra',
    'ReassignCrabLotInspection': 'Đổi nhân viên kiểm tra',
    'SubmitCrabLotInspectionReport': 'Gửi báo cáo kiểm tra',
    'AcceptCrabLotInspectionReport': 'Duyệt báo cáo kiểm tra',
    'RejectCrabLotInspectionReport': 'Từ chối báo cáo kiểm tra',
    'AcceptDirectCrabLotInspection': 'Quản lý kiểm tra trực tiếp',
    'AdjustCrabLotAreaPlan': 'Điều chỉnh phân bổ cua theo khu',
    'StockingShortfallReported': 'Báo thiếu khi thả',
    'StockingShortfallApproved': 'Duyệt báo thiếu khi thả',
    'AssignCrabLotStocking': 'Phân công thả cua',
    'ReassignCrabLotStocking': 'Đổi phân công thả cua',
    'UpdateCrabLotStockingTeam': 'Cập nhật nhân viên thả cua',
    'StartCrabLotStocking': 'Bắt đầu thả cua',
    'ConfirmStockingAreaCompletion': 'Xác nhận hoàn thành thả cua theo khu',
  };

  void reload() {
    final future = widget.load(0);
    setState(() {
      _history = future;
    });
  }

  void more(Map<String, dynamic> current) {
    final prior = current['events'] as List;
    final future = widget
        .load(prior.length)
        .then((page) => {
              ...page,
              'events': [...prior, ...?page['events'] as List?],
            })
        .catchError((Object _) => {...current, 'moreError': true});
    setState(() {
      _history = future;
    });
  }

  DateTime? _date(dynamic raw) =>
      raw is String ? DateTime.tryParse(raw)?.toLocal() : null;

  String _day(DateTime? date) => date == null
      ? 'Chưa có ngày'
      : 'Ngày ${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _clock(DateTime? date) => date == null
      ? '—'
      : '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

  IconData _icon(String action) {
    if (action.contains('Assigned') ||
        action.contains('Reassigned') ||
        action.contains('Assign') ||
        action.contains('Team')) return Icons.people_outline;
    if (action.contains('ChangesRequested') || action.contains('Reject'))
      return Icons.cancel_outlined;
    if (action.contains('Submitted') || action.contains('Submit'))
      return Icons.send_outlined;
    if (action.contains('Accepted') ||
        action.contains('Accept') ||
        action.contains('Confirmed')) return Icons.fact_check_outlined;
    if (action.contains('Stocking') || action.contains('STOCKING'))
      return Icons.inventory_2_outlined;
    if (action == 'CreateCrabLot') return Icons.add_box_outlined;
    if (action.contains('Update')) return Icons.edit_outlined;
    if (action.contains('Delete') || action.contains('Close'))
      return Icons.archive_outlined;
    return Icons.history;
  }

  // Manager confirmation writes Submitted and ManagerConfirmed consecutively
  // to the same area history. Keep both records visible in the grouped item.
  bool _sameManagerAction(Map a, Map b) {
    final confirmed = a['action'] == 'Area:ManagerConfirmed' ? a : b;
    final submitted = identical(confirmed, a) ? b : a;
    if (confirmed['action'] != 'Area:ManagerConfirmed' ||
        submitted['action'] != 'Area:Submitted' ||
        confirmed['userId'] == null ||
        confirmed['userId'] != submitted['userId']) return false;
    final c = (confirmed['id'] ?? '').toString().split(':');
    final s = (submitted['id'] ?? '').toString().split(':');
    if (c.length != 3 ||
        s.length != 3 ||
        c[0] != 'area' ||
        s[0] != 'area' ||
        c[1] != s[1]) return false;
    final ci = int.tryParse(c[2]), si = int.tryParse(s[2]);
    final ct = _date(confirmed['createdAt']),
        st = _date(submitted['createdAt']);
    return ci != null &&
        si != null &&
        ci == si + 1 &&
        ct != null &&
        st != null &&
        ct.difference(st).abs() <= const Duration(seconds: 2);
  }

  Widget _event(BuildContext context, Map event,
      {required bool last, Map? related}) {
    final action = event['action']?.toString() ?? '';
    final name = (event['userName'] as String?)?.trim().isNotEmpty == true
        ? event['userName'].toString()
        : event['userId']?.toString() ?? 'Không xác định người thực hiện';
    final area = event['areaName']?.toString();
    final theme = Theme.of(context);
    final details = event['details']?.toString();
    return Stack(children: [
      if (!last)
        Positioned(
            left: 15,
            top: 32,
            bottom: 0,
            child:
                Container(width: 2, color: theme.colorScheme.outlineVariant)),
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                shape: BoxShape.circle),
            child:
                Icon(_icon(action), size: 18, color: theme.colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                      child: Text(
                          labels[action] ??
                              (action.isEmpty ? 'Hoạt động' : action),
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700))),
                  const SizedBox(width: 8),
                  Text(_clock(_date(event['createdAt'])),
                      style: theme.textTheme.bodySmall),
                ]),
                const SizedBox(height: 4),
                Text(
                    [
                      name,
                      if (area != null && area.isNotEmpty) 'Khu vực: $area'
                    ].join(' · '),
                    style: theme.textTheme.bodyMedium),
                if (related != null) ...[
                  const SizedBox(height: 4),
                  Text(
                      '${labels[related['action']] ?? related['action']} · ${_clock(_date(related['createdAt']))}',
                      style: theme.textTheme.bodySmall),
                ],
                if (event['actualQuantity'] is int ||
                    event['result'] is String) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 12, runSpacing: 4, children: [
                    if (event['actualQuantity'] is int)
                      Text('Thực nhận: ${event['actualQuantity']} con'),
                    if (event['deadQuantity'] is int)
                      Text('Chết: ${event['deadQuantity']} con'),
                    if (event['result'] is String)
                      Text('Kết quả: ${switch (event['result']) {
                        'Good' => 'Đạt',
                        'Bad' => 'Không đạt',
                        _ => event['result'].toString(),
                      }}'),
                  ]),
                ],
                if (details != null && details.isNotEmpty ||
                    related != null && related['details'] != null)
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Chi tiết ghi nhận'),
                      children: [
                        if (details != null && details.isNotEmpty)
                          Align(
                              alignment: Alignment.centerLeft,
                              child: SelectableText(details)),
                        if (related?['details'] != null &&
                            related!['details'].toString().isNotEmpty)
                          Align(
                              alignment: Alignment.centerLeft,
                              child: SelectableText(
                                  related['details'].toString())),
                      ]),
              ])),
        ]),
      ),
    ]);
  }

  Widget _timeline(BuildContext context, List<Map> source) {
    final events = [...source]..sort((a, b) {
        final ad = _date(a['createdAt']), bd = _date(b['createdAt']);
        if (ad == null) return bd == null ? 0 : 1;
        if (bd == null) return -1;
        return bd.compareTo(ad);
      });
    final groups = <String, List<(Map, Map?)>>{};
    for (var i = 0; i < events.length; i++) {
      var event = events[i];
      Map? related;
      if (i + 1 < events.length && _sameManagerAction(event, events[i + 1])) {
        related = events[++i];
        if (related['action'] == 'Area:ManagerConfirmed') {
          final submitted = event;
          event = related;
          related = submitted;
        }
      }
      groups
          .putIfAbsent(_day(_date(event['createdAt'])), () => [])
          .add((event, related));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final group in groups.entries) ...[
        Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 12),
            child: Text(group.key,
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700))),
        for (var i = 0; i < group.value.length; i++)
          _event(context, group.value[i].$1,
              related: group.value[i].$2, last: i == group.value.length - 1),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Expanded(
                child: Text('Lịch sử hoạt động',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            IconButton(
                tooltip: 'Tải lại lịch sử',
                onPressed: reload,
                icon: const Icon(Icons.refresh, size: 20)),
          ]),
          FutureBuilder<Map<String, dynamic>>(
            future: _history,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()));
              }
              if (snapshot.hasError || snapshot.data?['events'] is! List) {
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Không tải được lịch sử hoạt động.'),
                      TextButton(
                          onPressed: reload, child: const Text('Thử lại')),
                    ]);
              }
              final events =
                  (snapshot.data!['events'] as List).whereType<Map>().toList();
              if (events.isEmpty)
                return Text(snapshot.data!['incomplete'] == true
                    ? 'Không đọc được nhật ký theo khu.'
                    : 'Chưa có nhật ký hoạt động được ghi nhận cho lô này.');
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _timeline(context, events),
                    if (snapshot.data!['incomplete'] == true)
                      const Text('Một phần nhật ký theo khu không đọc được.'),
                    if (snapshot.data!['hasMore'] == true)
                      TextButton(
                          onPressed: () => more(snapshot.data!),
                          child: Text(snapshot.data!['moreError'] == true
                              ? 'Thử tải thêm'
                              : 'Tải thêm hoạt động')),
                  ]);
            },
          ),
        ],
      );
}
