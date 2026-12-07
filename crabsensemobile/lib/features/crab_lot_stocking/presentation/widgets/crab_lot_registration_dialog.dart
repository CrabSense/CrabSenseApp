import 'package:flutter/material.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_registration_models.dart';

class CrabLotRegistrationDialog extends StatefulWidget {
  const CrabLotRegistrationDialog({
    super.key,
    required this.details,
    required this.loadBoxes,
    this.initialBoxId,
  });
  final CrabLotStockingDetails details;
  final Future<List<RegistrationBoxCandidate>> Function() loadBoxes;
  final String? initialBoxId;
  @override
  State<CrabLotRegistrationDialog> createState() =>
      _CrabLotRegistrationDialogState();
}

class _Entry {
  final weight = TextEditingController();
  final width = TextEditingController();
  final length = TextEditingController();
  final notes = TextEditingController();
  final crabType = TextEditingController();
  final condition = TextEditingController();
  String? box;
  void dispose() {
    weight.dispose();
    width.dispose();
    length.dispose();
    notes.dispose();
    crabType.dispose();
    condition.dispose();
  }
}

class _CrabLotRegistrationDialogState extends State<CrabLotRegistrationDialog> {
  final entries = <_Entry>[_Entry()];
  var mode = RegistrationAllocationMode.automatic;
  List<RegistrationBoxCandidate> boxes = const [];
  bool loading = false;
  String? rowId;
  String? error;
  RegistrationRequest? preview;
  int get limit => widget.details.remainingQuantity < 80
      ? widget.details.remainingQuantity
      : 80;

  @override
  void initState() {
    super.initState();
    if (widget.initialBoxId != null) {
      chooseMode(RegistrationAllocationMode.manual);
    }
  }
  @override
  void dispose() {
    for (final e in entries) {
      e.dispose();
    }
    super.dispose();
  }

  Future<void> chooseMode(RegistrationAllocationMode value) async {
    setState(() {
      mode = value;
      error = null;
      preview = null;
      rowId = null;
      boxes = const [];
      loading = true;
    });
    if (!loading) return;
    try {
      final result = await widget.loadBoxes();
      if (mounted)
        setState(() {
          boxes = result;
          for (final e in entries) {
            e.box = null;
          }
          final initialBox = widget.initialBoxId;
          if (initialBox != null && mode == RegistrationAllocationMode.manual) {
            for (final box in result) {
              if (registrationSame(box.id, initialBox)) {
                entries.first.box = box.id;
                break;
              }
            }
            if (entries.first.box == null) {
              error = 'Hộp đã chọn hiện không còn trống hoặc không đủ điều kiện.';
            }
          }
        });
    } catch (_) {
      if (mounted)
        setState(() => error = 'Không tải được danh sách hộp ứng viên.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void review() {
    try {
      final d = widget.details;
      final r = RegistrationRequest(
        expectedLotVersion: d.lotConcurrencyVersion,
        expectedAssignmentVersion: d.assignment.concurrencyVersion,
        mode: mode,
        farmingRowId: rowId,
        items: entries
            .map(
              (e) => RegistrationItem(
                boxId: mode == RegistrationAllocationMode.manual ? e.box : null,
                weightGram: double.parse(e.weight.text.trim()),
                carapaceWidthMm: double.parse(e.width.text.trim()),
                carapaceLengthMm: double.parse(e.length.text.trim()),
                crabType: e.crabType.text.trim().isEmpty
                    ? null
                    : e.crabType.text.trim(),
                initialCondition: e.condition.text.trim().isEmpty
                    ? null
                    : e.condition.text.trim(),
                notes: e.notes.text.trim().isEmpty ? null : e.notes.text.trim(),
              ),
            )
            .toList(),
      );
      r.validate(d);
      setState(() {
        preview = r;
        error = null;
      });
    } catch (_) {
      setState(
        () => error =
            'Kiểm tra số đo dương, tối đa 2 chữ số thập phân, số lượng và hộp không trùng.',
      );
    }
  }

  Widget field(
    TextEditingController c,
    String label, {
    bool numeric = true,
    int textLimit = 1000,
  }) => TextField(
    controller: c,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    decoration: InputDecoration(labelText: label),
    maxLength: numeric ? null : textLimit,
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(preview == null ? 'Đăng ký cua' : 'Xác nhận đăng ký'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Còn lại: ${widget.details.remainingQuantity} • Tối đa $limit cua/lần',
            ),
            Text('Khu vực: ${widget.details.assignment.farmingAreaId}'),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (preview == null) ...[
              DropdownButton<RegistrationAllocationMode>(
                value: mode,
                isExpanded: true,
                onChanged: loading
                    ? null
                    : (v) {
                        if (v != null) chooseMode(v);
                      },
                items: const [
                  DropdownMenuItem(
                    value: RegistrationAllocationMode.automatic,
                    child: Text('Tự động chọn hộp'),
                  ),
                  DropdownMenuItem(
                    value: RegistrationAllocationMode.manual,
                    child: Text('Chọn hộp thủ công'),
                  ),
                ],
              ),
              if (loading) const LinearProgressIndicator(),
              TextButton(
                onPressed: loading ? null : () => chooseMode(mode),
                child: const Text('Tải lại hộp ứng viên'),
              ),
              if (boxes.isNotEmpty)
                DropdownButton<String>(
                  isExpanded: true,
                  value: rowId ?? '',
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Tất cả dãy'),
                    ),
                    for (final id in boxes.map((b) => b.farmingRowId).toSet())
                      DropdownMenuItem(value: id, child: Text(id)),
                  ],
                  onChanged: loading
                      ? null
                      : (v) => setState(() {
                          rowId = v == null || v.isEmpty ? null : v;
                          for (final e in entries) {
                            e.box = null;
                          }
                        }),
                ),
              for (var i = 0; i < entries.length; i++) ...[
                Text('Cua ${i + 1}'),
                field(entries[i].weight, 'Khối lượng (g)'),
                field(entries[i].width, 'Chiều rộng mai (mm)'),
                field(entries[i].length, 'Chiều dài mai (mm)'),
                field(
                  entries[i].crabType,
                  'Loại cua',
                  numeric: false,
                  textLimit: 100,
                ),
                field(
                  entries[i].condition,
                  'Tình trạng ban đầu',
                  numeric: false,
                  textLimit: 100,
                ),
                field(entries[i].notes, 'Ghi chú', numeric: false),
                if (mode == RegistrationAllocationMode.manual)
                  DropdownButton<String>(
                    isExpanded: true,
                    value: entries[i].box,
                    hint: const Text('Hộp ứng viên'),
                    items: boxes
                        .where(
                          (b) =>
                              rowId == null ||
                              registrationSame(b.farmingRowId, rowId!),
                        )
                        .map(
                          (b) => DropdownMenuItem(
                            value: b.id,
                            child: Text(b.code),
                          ),
                        )
                        .toList(),
                    onChanged: loading
                        ? null
                        : (v) => setState(() => entries[i].box = v),
                  ),
                const Divider(),
              ],
              Row(
                children: [
                  TextButton(
                    onPressed: entries.length >= limit
                        ? null
                        : () => setState(() => entries.add(_Entry())),
                    child: const Text('Thêm cua'),
                  ),
                  TextButton(
                    onPressed: entries.length <= 1
                        ? null
                        : () => setState(() => entries.removeLast().dispose()),
                    child: const Text('Bớt cua'),
                  ),
                ],
              ),
            ] else ...[
              Text('Số lượng: ${preview!.items.length} • ${mode.wire}'),
              Text('Dãy: ${preview!.farmingRowId ?? "Tất cả"}'),
              for (final i in preview!.items)
                Text(
                  '${i.weightGram} g • ${i.carapaceWidthMm} × ${i.carapaceLengthMm} mm • ${i.boxId ?? "Tự động"} • ${i.crabType ?? ""} • ${i.initialCondition ?? ""} • ${i.notes ?? ""}',
                ),
              const Text(
                'Backend kiểm tra và phân bổ nguyên tử toàn bộ yêu cầu.',
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      if (preview != null)
        TextButton(
          onPressed: () => setState(() => preview = null),
          child: const Text('Sửa'),
        ),
      FilledButton(
        onPressed: loading
            ? null
            : preview == null
            ? review
            : () => Navigator.pop(context, preview),
        child: Text(preview == null ? 'Xem trước' : 'Xác nhận'),
      ),
    ],
  );
}
