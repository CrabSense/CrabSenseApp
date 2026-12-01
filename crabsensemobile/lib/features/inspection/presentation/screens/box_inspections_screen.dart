// 2026-12-01 10:18 (+07): "Việc kiểm tra được giao" của nhân viên trại: nhận việc, xem ảnh hộp,
// ghi kết quả và xem lại việc đã xong. Không hiện báo cáo AI.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/app_back.dart';
import '../../../box/data/models/rail_photo.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../../data/box_inspection_api.dart';
import '../../data/models/box_inspection.dart';

class BoxInspectionsScreen extends StatefulWidget {
  const BoxInspectionsScreen({this.api, super.key});

  final BoxInspectionApi? api;

  @override
  State<BoxInspectionsScreen> createState() => _BoxInspectionsScreenState();
}

class _BoxInspectionsScreenState extends State<BoxInspectionsScreen> {
  late final BoxInspectionApi _api =
      widget.api ?? BoxInspectionApi(sl<ApiClient>());

  List<BoxInspection> _items = const [];
  bool _loading = true;
  String? _error;

  /// Mã việc đang gửi lên máy chủ.
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _api.list();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on BoxInspectionError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _send(
    BoxInspection item,
    Future<void> Function() call,
    String done,
  ) async {
    setState(() => _busy = item.id);
    var message = done;
    try {
      await call();
    } on BoxInspectionError catch (e) {
      message = e.message;
    }
    if (!mounted) return;
    setState(() => _busy = null);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    await _load();
  }

  Future<void> _record(BoxInspection item) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _ResultDialog(boxCode: item.boxCode),
    );
    if (note == null || !mounted) return;
    await _send(
      item,
      () => _api.complete(item.id, note),
      'Đã ghi kết quả hộp ${item.boxCode}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = _items.where((x) => x.isOpen).toList();
    final closed = _items.where((x) => !x.isOpen).toList();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: kHomeBg,
        appBar: AppBar(
          title: const Text(
            'VIỆC KIỂM TRA HỘP',
            style: TextStyle(
              color: kHomePrimaryDark,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          backgroundColor: kHomeBg,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => appBack(context),
          ),
          actions: [
            IconButton(
              tooltip: 'Tải lại',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: TabBar(
            labelColor: kHomePrimaryDark,
            unselectedLabelColor: kHomeTextSub,
            indicatorColor: kHomePrimaryDark,
            tabs: [
              Tab(text: 'Đang chờ (${open.length})'),
              Tab(text: 'Đã kết thúc (${closed.length})'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _list(open, 'Bạn không có việc kiểm tra nào đang chờ.'),
            _list(closed, 'Chưa có việc kiểm tra nào đã kết thúc.'),
          ],
        ),
      ),
    );
  }

  Widget _list(List<BoxInspection> items, String empty) {
    if (_loading && _items.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: kHomePrimary),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: kHomePrimary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(
                color: kHomeDangerBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(color: kHomeTextMain),
                    ),
                  ),
                  TextButton(onPressed: _load, child: const Text('Thử lại')),
                ],
              ),
            ),
          if (items.isEmpty && _error == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Text(
                empty,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kHomeTextSub),
              ),
            ),
          for (final item in items) ...[
            _card(item),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _card(BoxInspection item) {
    final now = DateTime.now();
    final (String label, Color color, Color background) = switch (item.status) {
      'Completed' => ('Đã xong', kHomePrimaryDark, kHomePrimaryBg),
      'Cancelled' => ('Đã hủy', kHomeTextSub, kHomeBg),
      _ when item.isOverdue(now) => ('Quá hạn', kHomeDanger, kHomeDangerBg),
      _ when item.isDueSoon(now) => (
        'Sắp đến hạn',
        kHomeWarning,
        kHomeWarningBg,
      ),
      _ when item.isAccepted => ('Đã nhận', kHomePrimaryDark, kHomePrimaryBg),
      _ => ('Mới giao', kHomeInfo, kHomeInfoBg),
    };
    final busy = _busy == item.id;
    final place = [
      if (item.rowCode.isNotEmpty) 'Dãy ${item.rowCode}',
      if (item.areaName.isNotEmpty) item.areaName,
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: homeCardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Hộp ${item.boxCode}',
                  style: const TextStyle(
                    color: kHomeTextMain,
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          if (place.isNotEmpty) _line(place),
          _line(
            item.crabCodes.isEmpty
                ? 'Chưa có cua trong hộp'
                : 'Cua: ${item.crabCodes.join(', ')}',
          ),
          _line('Hạn: ${railPhotoTime(item.dueAt)}'),
          if (item.assignedByName.isNotEmpty)
            _line('Người giao: ${item.assignedByName}'),
          const SizedBox(height: 8),
          Text(item.instructions, style: const TextStyle(color: kHomeTextMain)),
          if (item.resultNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            _line('Kết quả: ${item.resultNote}'),
          ],
          if (item.completedAt != null)
            _line('Xong lúc ${railPhotoTime(item.completedAt!)}'),
          if (item.cancelReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            _line('Lý do hủy: ${item.cancelReason}'),
          ],
          if (item.isOpen) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    await context.push(RoutePaths.boxCamera(item.boxId));
                    if (mounted) await _load();
                  },
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Xem ảnh hộp'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kHomePrimaryDark,
                  ),
                ),
                FilledButton(
                  onPressed: _busy != null
                      ? null
                      : item.isAccepted
                      ? () => _record(item)
                      : () => _send(
                          item,
                          () => _api.accept(item.id),
                          'Đã nhận việc hộp ${item.boxCode}.',
                        ),
                  style: FilledButton.styleFrom(
                    backgroundColor: kHomePrimaryDark,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    busy
                        ? 'Đang gửi...'
                        : item.isAccepted
                        ? 'Ghi kết quả'
                        : 'Nhận việc',
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _line(String text) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      text,
      style: const TextStyle(color: kHomeTextSub, fontSize: 13),
    ),
  );
}

class _ResultDialog extends StatefulWidget {
  const _ResultDialog({required this.boxCode});

  final String boxCode;

  @override
  State<_ResultDialog> createState() => _ResultDialogState();
}

class _ResultDialogState extends State<_ResultDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Kết quả hộp ${widget.boxCode}'),
      content: TextField(
        controller: _note,
        autofocus: true,
        maxLength: 500,
        minLines: 3,
        maxLines: 6,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          hintText: 'Ghi điều bạn thấy khi kiểm tra tại chỗ',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Đóng'),
        ),
        FilledButton(
          onPressed: _note.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_note.text.trim()),
          child: const Text('Lưu kết quả'),
        ),
      ],
    );
  }
}
