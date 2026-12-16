import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_registration_models.dart';

class CrabLotRegistrationDialog extends StatefulWidget {
  const CrabLotRegistrationDialog({
    super.key,
    required this.details,
    required this.loadBoxes,
    required this.areaName,
    this.initialBoxId,
  });
  final CrabLotStockingDetails details;
  final Future<List<RegistrationBoxCandidate>> Function() loadBoxes;
  final String areaName;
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
  String? error;
  RegistrationRequest? preview;
  int get limit => widget.details.remainingQuantity < 80
      ? widget.details.remainingQuantity
      : 80;

  @override
  void initState() {
    super.initState();
    if (widget.initialBoxId != null) {
      mode = RegistrationAllocationMode.manual;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) chooseMode(mode);
    });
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
      for (final entry in entries) {
        final value = double.tryParse(entry.weight.text.trim());
        if (value == null || !value.isFinite || value <= 0 || value > 5000) {
          setState(() {
            preview = null;
            error = 'Khối lượng mỗi con phải lớn hơn 0 và không quá 5.000 g.';
          });
          return;
        }
      }
      final r = RegistrationRequest(
        expectedLotVersion: d.lotConcurrencyVersion,
        expectedAssignmentVersion: d.assignment.concurrencyVersion,
        mode: mode,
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

  Widget _entryCard(int index) {
    final entry = entries[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: CrabSenseColors.primaryLight,
                  foregroundColor: CrabSenseColors.primary,
                  child: Text('${index + 1}'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Thông tin cua ${index + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (entries.length > 1)
                  IconButton(
                    tooltip: 'Xóa cua này',
                    onPressed: () => setState(() {
                      entries.removeAt(index).dispose();
                      preview = null;
                    }),
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            field(entry.weight, 'Khối lượng (g, tối đa 5.000)'),
            field(entry.width, 'Chiều rộng mai (mm)'),
            field(entry.length, 'Chiều dài mai (mm)'),
            field(
              entry.crabType,
              'Loại cua (không bắt buộc)',
              numeric: false,
              textLimit: 100,
            ),
            field(
              entry.condition,
              'Tình trạng ban đầu (không bắt buộc)',
              numeric: false,
              textLimit: 100,
            ),
            field(entry.notes, 'Ghi chú (không bắt buộc)', numeric: false),
            if (mode == RegistrationAllocationMode.manual)
              DropdownButtonFormField<String>(
                value: entry.box,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Chọn hộp trống',
                  prefixIcon: Icon(Icons.inbox_outlined),
                  filled: true,
                  fillColor: Colors.white,
                ),
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                menuMaxHeight: 260,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: CrabSenseColors.primary,
                ),
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                items: boxes
                    .map(
                      (box) => DropdownMenuItem(
                        value: box.id,
                        child: Text(
                          box.code,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: loading
                    ? null
                    : (value) => setState(() => entry.box = value),
              ),
          ],
        ),
      ),
    );
  }

  String _boxLabel(String? id) {
    if (id == null) return 'Tự động phân bổ';
    for (final box in boxes) {
      if (registrationSame(box.id, id)) return box.code;
    }
    return 'Hộp đã chọn';
  }

  Widget _previewCrabCard(int index, RegistrationItem item) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: CrabSenseColors.surfaceAlt,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: CrabSenseColors.border),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: CrabSenseColors.primaryLight,
          foregroundColor: CrabSenseColors.primary,
          child: Text('${index + 1}'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cua ${index + 1}',
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text('${item.weightGram} g'),
              Text(
                'Kích thước mai: ${item.carapaceWidthMm} × ${item.carapaceLengthMm} mm',
              ),
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: CrabSenseColors.primaryLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _boxLabel(item.boxId),
                  style: const TextStyle(
                    color: CrabSenseColors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (item.crabType?.isNotEmpty == true)
                Text('Loại cua: ${item.crabType}'),
              if (item.initialCondition?.isNotEmpty == true)
                Text('Tình trạng: ${item.initialCondition}'),
              if (item.notes?.isNotEmpty == true)
                Text('Ghi chú: ${item.notes}'),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        Icon(
          preview == null ? Icons.add_circle_outline : Icons.fact_check_outlined,
          color: CrabSenseColors.primary,
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(preview == null ? 'Đăng ký cua' : 'Xác nhận đăng ký')),
      ],
    ),
    content: SizedBox(
      width: 460,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          physics: const BouncingScrollPhysics(),
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: CrabSenseColors.primaryLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Lô ${widget.details.lotCode}',
                    style: const TextStyle(
                      color: CrabSenseColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text('Khu vực: ${widget.areaName}'),
                  Text(
                    'Còn ${widget.details.remainingQuantity} cua · Tối đa $limit cua mỗi lần',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: CrabSenseColors.dangerLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.error_outline, color: CrabSenseColors.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error!,
                        style: const TextStyle(color: CrabSenseColors.danger),
                      ),
                    ),
                  ],
                ),
              ),
            if (preview == null) ...[
              const Text(
                'Cách chọn hộp',
                style: TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              DropdownButtonFormField<RegistrationAllocationMode>(
                value: mode,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.inventory_2_outlined),
                  hintText: 'Chọn phương thức phân bổ',
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: CrabSenseColors.border),
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: CrabSenseColors.primary,
                      width: 1.6,
                    ),
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                ),
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                menuMaxHeight: 240,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: CrabSenseColors.primary,
                ),
                style: const TextStyle(
                  color: CrabSenseColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      loading
                          ? 'Đang tải hộp trống…'
                          : error == 'Không tải được danh sách hộp ứng viên.'
                          ? 'Không tải được số hộp trống'
                          : 'Hộp trống: ${boxes.length}',
                      style: const TextStyle(
                        color: CrabSenseColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: loading ? null : () => chooseMode(mode),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Tải lại'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Thông tin cua',
                      style: TextStyle(
                        color: CrabSenseColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text('${entries.length}/$limit'),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < entries.length; i++) _entryCard(i),
              OutlinedButton.icon(
                onPressed: entries.length >= limit
                    ? null
                    : () => setState(() {
                        entries.add(_Entry());
                        preview = null;
                      }),
                icon: const Icon(Icons.add),
                label: const Text('Thêm cua vào đợt đăng ký'),
              ),
            ] else ...[
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.checklist_rounded,
                            color: CrabSenseColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${preview!.items.length} cua trong đợt đăng ký',
                              style: const TextStyle(
                                color: CrabSenseColors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: CrabSenseColors.primaryLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Phân bổ hộp: ${mode == RegistrationAllocationMode.automatic ? 'Tự động' : 'Thủ công'}',
                          style: const TextStyle(
                            color: CrabSenseColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      for (var index = 0;
                          index < preview!.items.length;
                          index++)
                        _previewCrabCard(index, preview!.items[index]),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Kiểm tra lại thông tin trước khi xác nhận đăng ký.',
                  style: TextStyle(color: CrabSenseColors.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    actionsAlignment: MainAxisAlignment.end,
    actionsOverflowDirection: VerticalDirection.up,
    actionsOverflowButtonSpacing: 6,
    buttonPadding: const EdgeInsets.symmetric(horizontal: 8),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop<RegistrationRequest>(),
        child: const Text('Hủy'),
      ),
      if (preview != null)
        OutlinedButton.icon(
          onPressed: () => setState(() => preview = null),
          icon: const Icon(Icons.edit_outlined, size: 17),
          label: const Text('Sửa'),
        ),
      FilledButton.icon(
        onPressed: loading
            ? null
            : preview == null
            ? review
            : () => Navigator.of(context).pop(preview),
        icon: Icon(
          preview == null
              ? Icons.preview_outlined
              : Icons.check_circle_outline,
        ),
        label: Text(preview == null ? 'Xem lại' : 'Xác nhận'),
      ),
    ],
  );
}
