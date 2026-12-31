import 'package:flutter/material.dart';
import '../../utils/frozen_lot_name.dart';

import '../../services/harvest_sales_service.dart';
import '../../utils/harvest_time.dart';
import 'frozen_dispatch_dialog.dart';
import 'frozen_dispatch_change_dialog.dart';
import 'frozen_dispatch_receipt.dart';
import 'frozen_dispatch_schedule.dart';
import 'frozen_dispatch_confirmation.dart';

class FrozenDispatchTracking extends StatefulWidget {
  const FrozenDispatchTracking({
    super.key,
    required this.service,
    this.initialTargetId,
    this.onChanged,
    this.refreshRevision = 0,
  });

  final HarvestSalesService service;
  final String? initialTargetId;
  final VoidCallback? onChanged;
  final int refreshRevision;

  @override
  State<FrozenDispatchTracking> createState() => _FrozenDispatchTrackingState();
}

class _FrozenDispatchTrackingState extends State<FrozenDispatchTracking> {
  late Future<List<Map<String, dynamic>>> _requests;
  String? _selectedId;
  bool _showFinished = false;

  @override
  void initState() {
    super.initState();
    _load(target: widget.initialTargetId);
  }

  @override
  void didUpdateWidget(covariant FrozenDispatchTracking oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTargetId != oldWidget.initialTargetId) {
      _load(target: widget.initialTargetId);
    } else if (widget.refreshRevision != oldWidget.refreshRevision) {
      _load();
    }
  }

  void _load({String? target}) {
    _requests = widget.service.loadDispatches().then((rows) {
      if (mounted && target != null && target == widget.initialTargetId) {
        final row = rows.where((row) => row['id'] == target).firstOrNull;
        if (row != null) {
          _showFinished = _finished(row);
          _selectedId = target;
        }
      }
      return rows;
    });
  }

  bool _finished(Map<String, dynamic> row) =>
      const {'completed', 'cancelled', 'rejected'}.contains(_status(row));

  String _status(Map<String, dynamic> row) =>
      row['status']?.toString().toLowerCase() ?? '';

  String _statusLabel(Map<String, dynamic> row) => switch (_status(row)) {
        'completed' => 'Đã xuất kho',
        'cancelled' => 'Đã hủy',
        'rejected' => 'Đã từ chối',
        'approved' || 'assigned' => 'Chờ giao',
        'pendingapproval' => 'Chờ duyệt',
        _ => 'Chưa rõ trạng thái',
      };

  String _time(Map<String, dynamic> row) =>
      parseHarvestInstant(row['createdAt']) == null
          ? ''
          : formatHarvestInstant(row['createdAt']);

  String _type(Map<String, dynamic> row) => row['mixedTypes'] == true
      ? 'Nhiều loại cua'
      : (row['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng');

  String _staff(Map<String, dynamic> row) =>
      row['staffName']?.toString().trim().isNotEmpty == true
          ? row['staffName'].toString()
          : 'Chưa có tên người xử lý';

  List<Map<String, dynamic>> _rows(Object? value) => value is List
      ? value.whereType<Map<String, dynamic>>().toList()
      : const [];

  int _quantity(Map<String, dynamic> row) => _rows(row['lines']).fold(
      0, (total, line) => total + ((line['quantity'] as num?)?.toInt() ?? 0));

  void _filter(bool finished) => setState(() {
        _showFinished = finished;
        _selectedId = null;
      });

  Future<void> _create() async {
    final saved = await showFrozenDispatches(context, widget.service);
    if (!mounted || saved != true) return;
    widget.onChanged?.call();
    setState(() {
      _showFinished = false;
      _selectedId = null;
      _load();
    });
  }

  Future<void> _change(Map<String, dynamic> row, {required bool cancel}) async {
    final result = await showFrozenDispatchChange(
      context,
      service: widget.service,
      dispatchId: row['id'].toString(),
      staffId: row['staffId'].toString(),
      staffName: _staff(row),
      cancel: cancel,
    );
    if (!mounted || result == null) return;
    widget.onChanged?.call();
    setState(() {
      if (cancel && result == DispatchChangeResult.saved) _showFinished = true;
      if (result == DispatchChangeResult.stale) _selectedId = null;
      _load();
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(result == DispatchChangeResult.stale
          ? 'Yêu cầu đã thay đổi. Danh sách đã được tải lại.'
          : cancel
              ? 'Đã hủy yêu cầu xuất.'
              : 'Đã giao yêu cầu cho nhân viên mới.'),
    ));
  }

  Future<void> _reschedule(Map<String, dynamic> row) async {
    final previous = row['scheduledAt'];
    final area = widget.service.areaId;
    final time = await pickFrozenDispatchTime(
      context,
      parseHarvestInstant(previous) ??
          DateTime.now().add(const Duration(days: 1)),
    );
    if (!mounted || time == null || widget.service.areaId != area) return;
    try {
      await widget.service.rescheduleDispatch(
        row['id'].toString(),
        row['staffId'].toString(),
        previous,
        time,
      );
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã đổi giờ hẹn giao.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _confirm(Map<String, dynamic> row) async {
    final saved = await showFrozenDispatchConfirmation(
      context,
      widget.service,
      row['id'].toString(),
      _rows(row['lines']),
    );
    if (!mounted || saved != true) return;
    widget.onChanged?.call();
    setState(() {
      _showFinished = true;
      _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _requests,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final rows = snapshot.data ?? const [];
        final finishedCount = rows.where(_finished).length;
        final visible =
            rows.where((row) => _finished(row) == _showFinished).toList();
        final selected =
            visible.where((row) => row['id'] == _selectedId).firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: Text('Chờ giao (${rows.length - finishedCount})'),
                  selected: !_showFinished,
                  onSelected: (_) => _filter(false),
                ),
                ChoiceChip(
                  label: Text('Đã kết thúc ($finishedCount)'),
                  selected: _showFinished,
                  onSelected: (_) => _filter(true),
                ),
                FilledButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('Tạo yêu cầu xuất'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : snapshot.hasError
                      ? Center(
                          child: TextButton(
                          onPressed: () => setState(
                              () => _load(target: widget.initialTargetId)),
                          child: const Text(
                              'Không tải được yêu cầu xuất. Thử lại'),
                        ))
                      : LayoutBuilder(builder: (context, constraints) {
                          if (constraints.maxWidth < 680 && selected != null) {
                            return _detail(context, selected);
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: _list(visible)),
                              if (selected != null) ...[
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: (constraints.maxWidth * .43)
                                      .clamp(340.0, 580.0)
                                      .toDouble(),
                                  child: _detail(context, selected),
                                ),
                              ],
                            ],
                          );
                        }),
            ),
          ],
        );
      },
    );
  }

  Widget _list(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) {
      return Center(
          child: Text(_showFinished
              ? 'Chưa có yêu cầu đã kết thúc.'
              : 'Không có yêu cầu chờ giao.'));
    }
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        final time = _time(row);
        return Card(
          child: ListTile(
            selected: row['id'] == _selectedId,
            title: Text('${_type(row)} · ${_quantity(row)} con'),
            subtitle: Text([
              _staff(row),
              if (time.isNotEmpty) time,
              _statusLabel(row),
            ].join(' · ')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _selectedId = row['id']?.toString()),
          ),
        );
      },
    );
  }

  Widget _detail(BuildContext context, Map<String, dynamic> row) {
    final theme = Theme.of(context);
    final time = _time(row);
    return Card(
      key: const ValueKey('frozen-dispatch-detail'),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
                child: Text('Chi tiết yêu cầu xuất',
                    style: theme.textTheme.titleMedium)),
            IconButton(
              tooltip: 'Đóng chi tiết',
              onPressed: () => setState(() => _selectedId = null),
              icon: const Icon(Icons.close),
            ),
          ]),
          Text('${_type(row)} · ${_quantity(row)} con · ${_statusLabel(row)}'),
          Text('Người xử lý: ${_staff(row)}'),
          if (time.isNotEmpty) Text('Giao lúc: $time'),
          if (parseHarvestInstant(row['scheduledAt']) != null)
            Text(frozenDispatchTimeLabel(row['scheduledAt'])),
          if (_rows(row['scheduleHistory']).isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Lịch sử đổi giờ hẹn'),
              children: [
                for (final change in _rows(row['scheduleHistory']).reversed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${formatHarvestInstant(change['previousAt']).isEmpty ? 'Chưa hẹn' : formatHarvestInstant(change['previousAt'])}'
                      ' → ${formatHarvestInstant(change['scheduledAt'])}',
                    ),
                    subtitle: Text([
                      formatHarvestInstant(change['changedAt']),
                      change['changedByName'],
                    ].whereType<String>().join(' · ')),
                  ),
              ],
            ),
          if (_status(row) == 'completed')
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => showFrozenDispatchReceipt(context, row),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Xem phiếu xuất kho'),
              ),
            ),
          if (_status(row) == 'approved' && row['staffId'] != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (row['staffId'] == widget.service.dispatchActorId)
                  FilledButton(
                    onPressed: () => _confirm(row),
                    child: const Text('Xác nhận đã giao'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _reschedule(row),
                  icon: const Icon(Icons.schedule),
                  label: const Text('Đổi giờ hẹn'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _change(row, cancel: false),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Giao lại'),
                ),
                TextButton.icon(
                  onPressed: () => _change(row, cancel: true),
                  style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Hủy yêu cầu'),
                ),
              ],
            ),
          ],
          if (row['cancellationReason'] case final String reason
              when reason.isNotEmpty)
            Text('Lý do hủy: $reason'),
          for (final line in _rows(row['lines'])) ...[
            const Divider(height: 24),
            Text(
              frozenLotDisplayName(line),
              style: theme.textTheme.titleSmall,
            ),
            if (line['lotCode'] case final String code when code.isNotEmpty)
              SelectableText('Mã lô: $code'),
            if (line['binId'] != null)
              Text(
                  '${line['binLabel']} · Size ${line['grade']} · ${line['isSoftshell'] == true ? 'Cua lột' : 'Cua vỏ cứng'}'),
            // Xuất theo ngăn chỉ có cân nặng thực tế sau khi xác nhận giao.
            if (line['binId'] != null && (num.tryParse('${line['weightKg']}') ?? 0) <= 0)
              Text('${line['quantity']} con · Chưa xác định khối lượng')
            else
              Text('${line['quantity']} con · ${line['weightKg']} kg'),
            if (!_finished(row))
              Text(line['wholeTypeGroup'] == true
                  ? 'Có thể xác nhận cả nhóm'
                  : 'Quét barcode từng con'),
            for (final item in _rows(line['items']))
              Text([
                item['crabCode'],
                item['storageLocation'],
                switch (item['confirmationMethod']) {
                  'Manual' => 'Nhập thủ công',
                  'Scan' => 'Quét barcode',
                  'Group' => 'Xác nhận cả nhóm',
                  _ => null,
                },
              ]
                  .where((value) =>
                      value != null && value.toString().trim().isNotEmpty)
                  .join(' · ')),
          ],
        ],
      ),
    );
  }
}
