// 2026-12-01 10:23 (+07): màn "Giao kiểm tra hộp": Quản lý giao nhân viên xem hộp, theo dõi,
// hủy hoặc ghi kết quả. Nhân viên chỉ xem được ảnh của hộp đang được giao.
import 'package:flutter/material.dart';

import '../../models/box_inspection.dart';
import '../../models/harvest_assignment.dart';
import '../../models/production_models.dart';
import '../../services/box_inspection_service.dart';
import '../../theme/dashboard_theme.dart';
import '../../widgets/shared/mgmt_ui.dart';

class BoxInspectionPage extends StatefulWidget {
  const BoxInspectionPage({
    super.key,
    required this.service,
    required this.areaId,
    required this.areaLabel,
    required this.isManager,
  });

  final BoxInspectionService service;
  final String areaId;
  final String areaLabel;
  final bool isManager;

  @override
  State<BoxInspectionPage> createState() => _BoxInspectionPageState();
}

class _BoxInspectionPageState extends State<BoxInspectionPage> {
  final _instructions = TextEditingController();

  List<BoxInspectionItem> _items = [];
  List<HarvestAssignmentStaff> _staff = [];
  List<BoxRecord> _boxes = [];
  String? _boxId;
  String? _staffId;
  DateTime? _dueAt;
  bool _showClosed = false;
  bool _loading = false;
  bool _sending = false;
  String? _error;
  int _version = 0;

  /// Tăng sau mỗi lần giao xong để làm trống hai ô chọn.
  int _formVersion = 0;

  @override
  void initState() {
    super.initState();
    if (widget.isManager && widget.areaId.isNotEmpty) _load();
  }

  @override
  void didUpdateWidget(covariant BoxInspectionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Đổi khu thì bỏ hết lựa chọn của khu cũ.
    if (oldWidget.areaId != widget.areaId && widget.isManager) {
      _items = [];
      _staff = [];
      _boxes = [];
      _boxId = null;
      _staffId = null;
      _dueAt = null;
      _sending = false;
      _instructions.clear();
      _load();
    }
  }

  @override
  void dispose() {
    _instructions.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final version = ++_version;
    final area = widget.areaId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final board = await widget.service.load(area);
      if (!mounted || version != _version) return;
      setState(() {
        _items = board.items;
        _staff = board.staff;
        _boxes = board.boxes;
        if (!_boxes.any((b) => b.id == _boxId)) _boxId = null;
        if (!_staff.any((s) => s.id == _staffId)) _staffId = null;
      });
    } catch (e) {
      if (mounted && version == _version) setState(() => _error = '$e');
    } finally {
      if (mounted && version == _version) setState(() => _loading = false);
    }
  }

  /// Gửi một lệnh, báo kết quả rồi tải lại danh sách.
  Future<bool> _send(Future<void> Function() call, String done) async {
    final area = widget.areaId;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await call();
    } catch (e) {
      if (mounted && area == widget.areaId) {
        setState(() {
          _sending = false;
          _error = '$e';
        });
      }
      return false;
    }
    if (!mounted || area != widget.areaId) return false;
    setState(() => _sending = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    await _load();
    return true;
  }

  Future<void> _assign() async {
    final boxId = _boxId;
    final staffId = _staffId;
    final dueAt = _dueAt;
    final text = _instructions.text.trim();
    if (boxId == null || staffId == null || dueAt == null || text.isEmpty) {
      setState(() =>
          _error = 'Chọn hộp, nhân viên, hạn hoàn thành và ghi hướng dẫn.');
      return;
    }
    if (!dueAt.isAfter(DateTime.now())) {
      setState(() => _error = 'Hạn hoàn thành phải sau thời điểm hiện tại.');
      return;
    }
    final area = widget.areaId;
    final sent = await _send(
      () => widget.service.assign(area,
          boxId: boxId, staffId: staffId, dueAt: dueAt, instructions: text),
      'Đã giao việc kiểm tra hộp.',
    );
    if (!sent || !mounted) return;
    setState(() {
      _boxId = null;
      _dueAt = null;
      _formVersion++;
      _instructions.clear();
    });
  }

  Future<void> _pickDueAt() async {
    final now = DateTime.now();
    final start = _dueAt ?? now.add(const Duration(hours: 2));
    final date = await showDatePicker(
      context: context,
      initialDate: start.isBefore(now) ? now : start,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
    );
    if (time == null || !mounted) return;
    setState(() => _dueAt =
        DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  /// Hỏi một đoạn ghi chú; trả về null khi đóng hộp thoại.
  Future<String?> _askNote(String title, String hint, String action) =>
      showDialog<String>(
        context: context,
        builder: (_) => _NoteDialog(title: title, hint: hint, action: action),
      );

  Future<void> _cancel(BoxInspectionItem item) async {
    final area = widget.areaId;
    final reason = await _askNote(
        'Hủy việc kiểm tra hộp ${item.boxCode}', 'Lý do hủy', 'Hủy việc');
    if (reason == null || !mounted) return;
    await _send(() => widget.service.cancel(area, item.id, reason),
        'Đã hủy việc kiểm tra hộp ${item.boxCode}.');
  }

  Future<void> _complete(BoxInspectionItem item) async {
    final area = widget.areaId;
    final note = await _askNote(
        'Kết quả hộp ${item.boxCode}', 'Kết quả kiểm tra', 'Ghi kết quả');
    if (note == null || !mounted) return;
    await _send(() => widget.service.complete(area, item.id, note),
        'Đã ghi kết quả hộp ${item.boxCode}.');
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isManager) {
      return Center(
        child: Text('Chỉ Quản lý trại được giao việc kiểm tra hộp.',
            style: bvText(color: DashboardColors.textMuted)),
      );
    }
    if (widget.areaId.isEmpty) {
      return const Center(child: Text('Chưa được phân công khu nuôi.'));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Row(
          children: [
            const Icon(Icons.fact_check_outlined,
                color: DashboardColors.brand, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Giao kiểm tra hộp',
                      style: bvText(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: DashboardColors.textPrimary)),
                  Text(widget.areaLabel,
                      style: bvText(color: DashboardColors.textMuted)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Tải lại',
              onPressed: _loading || _sending ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: bvText(color: Colors.red.shade700)),
        ],
        const SizedBox(height: 12),
        _form(),
        const SizedBox(height: 16),
        _list(),
      ],
    );
  }

  Widget _form() {
    String boxLabel(BoxRecord b) => (b.rowCode ?? '').isEmpty
        ? b.boxCode
        : '${b.boxCode} · dãy ${b.rowCode}';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: mgmtCardDeco(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Giao việc mới',
              style: bvText(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: DashboardColors.textPrimary)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownMenu<String>(
                key: ValueKey('box-${widget.areaId}-$_formVersion'),
                width: 260,
                menuHeight: 320,
                enableFilter: true,
                requestFocusOnTap: true,
                label: const Text('Hộp'),
                initialSelection: _boxId,
                onSelected: (value) => setState(() => _boxId = value),
                dropdownMenuEntries: [
                  for (final box in _boxes)
                    DropdownMenuEntry(value: box.id, label: boxLabel(box)),
                ],
              ),
              DropdownMenu<String>(
                key: ValueKey('staff-${widget.areaId}-$_formVersion'),
                width: 260,
                menuHeight: 320,
                label: const Text('Nhân viên'),
                initialSelection: _staffId,
                onSelected: (value) => setState(() => _staffId = value),
                dropdownMenuEntries: [
                  for (final staff in _staff)
                    DropdownMenuEntry(
                      value: staff.id,
                      label: (staff.userCode ?? '').isEmpty
                          ? staff.fullName
                          : '${staff.fullName} (${staff.userCode})',
                    ),
                ],
              ),
              MgmtOutlineButton(
                icon: Icons.schedule_rounded,
                label: _dueAt == null
                    ? 'Chọn hạn hoàn thành'
                    : 'Hạn: ${fmtDateTimeVn(_dueAt)}',
                height: 48,
                onTap: _sending ? null : _pickDueAt,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _instructions,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Hướng dẫn cho nhân viên',
              border: OutlineInputBorder(),
            ),
          ),
          if (!_loading && _staff.isEmpty)
            Text('Khu này chưa có nhân viên nào do bạn quản lý.',
                style: bvText(color: DashboardColors.textMuted)),
          Align(
            alignment: Alignment.centerRight,
            child: MgmtPrimaryButton(
              icon: Icons.send_rounded,
              label: _sending ? 'Đang gửi...' : 'Giao kiểm tra',
              onTap: _loading || _sending ? null : _assign,
            ),
          ),
        ],
      ),
    );
  }

  Widget _list() {
    final shown = _items.where((x) => x.isOpen != _showClosed).toList();
    final openCount = _items.where((x) => x.isOpen).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text('Đang chờ ($openCount)')),
              ButtonSegment(
                  value: true,
                  label: Text('Đã kết thúc (${_items.length - openCount})')),
            ],
            selected: {_showClosed},
            onSelectionChanged: (value) =>
                setState(() => _showClosed = value.first),
          ),
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty && !_loading)
          MgmtEmptyState(
            icon: Icons.fact_check_outlined,
            title: _showClosed
                ? 'Chưa có việc nào đã kết thúc'
                : 'Không có việc kiểm tra đang chờ',
            message: 'Chọn hộp và nhân viên ở trên để giao việc.',
          ),
        for (final item in shown) ...[
          _card(item),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _card(BoxInspectionItem item) {
    final label = item.statusLabel(DateTime.now());
    final color = switch (label) {
      'Quá hạn' => Colors.red.shade700,
      'Đã hủy' => DashboardColors.textMuted,
      'Chờ nhận' => kMgmtBlue,
      _ => DashboardColors.brand,
    };
    final by =
        item.completedByName.isEmpty ? '' : ' (${item.completedByName})';
    final details = [
      'Nhân viên: ${item.assignedToName}',
      if (item.rowCode.isNotEmpty) 'Dãy ${item.rowCode}',
      if (item.crabCodes.isNotEmpty) 'Cua: ${item.crabCodes.join(', ')}',
      'Hạn: ${fmtDateTimeVn(item.dueAt)}',
      if (item.acceptedAt != null) 'Nhận lúc ${fmtDateTimeVn(item.acceptedAt)}',
      if (item.completedAt != null)
        'Xong lúc ${fmtDateTimeVn(item.completedAt)}$by',
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: mgmtCardDeco(radius: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Hộp ${item.boxCode}',
                        style: bvText(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: DashboardColors.textPrimary)),
                    const SizedBox(width: 10),
                    Text(label,
                        style:
                            bvText(fontWeight: FontWeight.w700, color: color)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(details,
                    style: bvText(
                        fontSize: 12.5, color: DashboardColors.textMuted)),
                const SizedBox(height: 6),
                Text(item.instructions,
                    style: bvText(color: DashboardColors.textPrimary)),
                if (item.resultNote.isNotEmpty)
                  Text('Kết quả: ${item.resultNote}',
                      style: bvText(color: DashboardColors.textPrimary)),
                if (item.cancelReason.isNotEmpty)
                  Text('Lý do hủy: ${item.cancelReason}',
                      style: bvText(color: DashboardColors.textMuted)),
              ],
            ),
          ),
          if (item.isOpen) ...[
            const SizedBox(width: 12),
            MgmtOutlineButton(
              label: 'Ghi kết quả',
              onTap: _sending ? null : () => _complete(item),
            ),
            const SizedBox(width: 8),
            MgmtOutlineButton(
              label: 'Hủy',
              color: Colors.red.shade700,
              onTap: _sending ? null : () => _cancel(item),
            ),
          ],
        ],
      ),
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({
    required this.title,
    required this.hint,
    required this.action,
  });

  final String title;
  final String hint;
  final String action;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _text,
          autofocus: true,
          maxLength: 500,
          minLines: 3,
          maxLines: 6,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: widget.hint,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Đóng'),
        ),
        FilledButton(
          onPressed: _text.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_text.text.trim()),
          child: Text(widget.action),
        ),
      ],
    );
  }
}
