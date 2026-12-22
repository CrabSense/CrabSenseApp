import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Quality report for one assigned area. Counts are mutually exclusive.
class AreaInspectionDetailScreen extends StatefulWidget {
  const AreaInspectionDetailScreen({
    super.key,
    required this.task,
    this.onCancel,
    this.onSubmit,
  });
  final Map<String, dynamic> task;
  final VoidCallback? onCancel;
  final Future<void> Function(Map<String, dynamic>)? onSubmit;

  @override
  State<AreaInspectionDetailScreen> createState() => _AreaQualityFormState();
}

class _QualityGroup {
  const _QualityGroup(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

const _groups = [
  _QualityGroup(
    'Cua khỏe',
    Icons.favorite_outline,
    Color(0xFF18765C),
  ),
  _QualityGroup(
    'Cua yếu',
    Icons.speed_outlined,
    Color(0xFF986200),
  ),
  _QualityGroup(
    'Cua bị thương',
    Icons.healing_outlined,
    Color(0xFFAD5428),
  ),
  _QualityGroup(
    'Cua chết',
    Icons.cancel_outlined,
    Color(0xFFB43B45),
  ),
];

class _AreaQualityFormState extends State<AreaInspectionDetailScreen> {
  final _form = GlobalKey<FormState>();
  final _received = TextEditingController();
  final _counts = [
    TextEditingController(),
    TextEditingController(),
    TextEditingController(),
    TextEditingController(),
  ];
  final _notes = TextEditingController();
  String? _result;
  bool _confirming = false;
  String? _submitError;

  int? _number(TextEditingController controller) {
    final n = int.tryParse(controller.text.trim());
    return n != null && n >= 0 && n <= 2147483647 ? n : null;
  }

  int? get _boxLimit {
    final value = widget.task['totalBoxCount'];
    return value is int && value >= 0 ? value : null;
  }

  String? get _receivedError {
    final text = _received.text.trim();
    if (text.isEmpty) return null;
    if (text.startsWith('-')) return 'Số cua thực nhận không được là số âm.';
    if (text.contains('.') || text.contains(','))
      return 'Số cua thực nhận phải là số nguyên.';
    final n = _number(_received);
    if (n == null || n <= 0)
      return 'Số cua thực nhận phải là số nguyên lớn hơn 0.';
    final limit = _boxLimit;
    if (limit == null) return 'Chưa tải được tổng số hộp của khu vực.';
    if (n > limit)
      return 'Số cua thực nhận không được vượt quá $limit hộp của khu vực.';
    return null;
  }

  int? _countNumber(TextEditingController controller) =>
      controller.text.trim().isEmpty ? 0 : _number(controller);

  bool get _canClassify =>
      (_number(_received) ?? 0) > 0 &&
      _boxLimit != null &&
      _receivedError == null;

  bool get _canConclude {
    final total = _number(_received);
    final counts = _counts.map(_countNumber).toList();
    return _canClassify &&
        total != null &&
        total > 0 &&
        counts.every((n) => n != null) &&
        counts.fold<int>(0, (sum, n) => sum + (n ?? 0)) == total;
  }

  void _numbersChanged() {
    setState(() {
      _result = null;
    });
  }

  @override
  void dispose() {
    _received.dispose();
    for (final controller in _counts) {
      controller.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    bool positive = false,
    bool enabled = true,
  }) =>
      TextFormField(
        controller: controller,
        enabled: enabled,
        keyboardType: positive
            ? const TextInputType.numberWithOptions(signed: true, decimal: true)
            : TextInputType.number,
        inputFormatters: [
          if (positive)
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,+-]'))
          else
            FilteringTextInputFormatter.digitsOnly
        ],
        decoration: InputDecoration(
          labelText: label,
          errorText: positive ? _receivedError : null,
          hintText: positive ? null : '0',
          suffixText: 'con',
          isDense: true,
          filled: true,
          fillColor: Theme.of(context).colorScheme.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onChanged: (_) => _numbersChanged(),
        validator: (_) {
          final n = positive ? _number(controller) : _countNumber(controller);
          return n == null || (positive && !_canClassify)
              ? 'Nhập số nguyên hợp lệ.'
              : null;
        },
      );

  Widget _sectionTitle(String number, String title) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFE0F1EA),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                number,
                style: const TextStyle(
                  color: Color(0xFF17664E),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(
                      context,
                    )
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _groupField(int index) {
    final group = _groups[index];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: group.color.withValues(alpha: 0.06),
        border: Border.all(color: group.color.withValues(alpha: 0.23)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(group.icon, color: group.color, size: 21),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  group.label,
                  style: TextStyle(
                    color: group.color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _numberField(_counts[index], 'Số lượng', enabled: _canClassify),
        ],
      ),
    );
  }

  Widget _summary(int? total, List<int?> counts) {
    final classified = counts.fold<int>(0, (sum, n) => sum + (n ?? 0));
    if ((total == null || total <= 0) && classified == 0) {
      final colors = Theme.of(context).colorScheme;
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.summarize_outlined, color: colors.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tổng hợp phân loại',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Chưa có số liệu phân loại',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    final complete = total != null &&
        total > 0 &&
        counts.every((n) => n != null) &&
        classified == total;
    final color = complete ? const Color(0xFF18765C) : const Color(0xFF986200);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                complete ? Icons.check_circle_outline : Icons.info_outline,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tổng hợp phân loại',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            total == null || total <= 0
                ? 'Đã phân loại: $classified con'
                : 'Đã phân loại: $classified / $total con',
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
          if (total != null && total > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (var i = 0; i < counts.length; i++)
                      if ((counts[i] ?? 0) > 0)
                        Expanded(
                          flex: counts[i]!,
                          child: ColoredBox(color: _groups[i].color),
                        ),
                    if (classified < total)
                      Expanded(
                        flex: total - classified,
                        child: const ColoredBox(color: Color(0xFFE1E7E5)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < counts.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: _groups[i].color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${_groups[i].label}: ${((counts[i] ?? 0) * 100 / total).toStringAsFixed(1)}%',
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'SỐ CUA SỐNG THỰC TẾ: ${counts[3] != null && counts[3]! <= total ? total - counts[3]! : '—'} CON',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
            ),
            if (!complete)
              Text(
                classified > total
                    ? 'Phân loại vượt số thực nhận.'
                    : 'Còn ${total - classified} con chưa phân loại.',
                style: TextStyle(color: color),
              ),
          ],
        ],
      ),
    );
  }

  bool get _ready {
    final total = _number(_received);
    final counts = _counts.map(_countNumber).toList();
    if (!_canClassify ||
        total == null ||
        total <= 0 ||
        counts.any((n) => n == null)) return false;
    final sum = counts.fold<int>(0, (a, b) => a + b!);
    return sum == total &&
        _result != null &&
        !(_result == 'Good' && counts[3] == total) &&
        !((_result == 'Bad' || counts[2]! > 0) && _notes.text.trim().isEmpty);
  }

  Future<void> _confirm() async {
    if (_confirming || !(_form.currentState?.validate() ?? false) || !_ready)
      return;
    final total = _number(_received)!;
    final counts = _counts.map((c) => _countNumber(c)!).toList();
    setState(() => _confirming = true);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xác nhận gửi báo cáo'),
        content: Text(
          'Thực nhận: $total con\n'
          'Khỏe: ${counts[0]} · Yếu: ${counts[1]}\n'
          'Bị thương: ${counts[2]} · Chết: ${counts[3]}\n'
          'Kết quả: ${_result == 'Good' ? 'Đạt' : 'Không đạt'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận gửi'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (approved != true) {
      setState(() => _confirming = false);
      return;
    }
    final payload = <String, dynamic>{
      'expectedVersion': widget.task['version'],
      'actualQuantity': total,
      'healthyQuantity': counts[0],
      'weakQuantity': counts[1],
      'injuredQuantity': counts[2],
      'deadQuantity': counts[3],
      'result': _result,
      'notes': _notes.text.trim(),
    };
    if (widget.onSubmit == null) {
      Navigator.of(context).pop(payload);
      return;
    }
    try {
      await widget.onSubmit!(payload);
    } catch (e) {
      if (mounted) setState(() => _submitError = e.toString());
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _number(_received);
    final counts = _counts.map(_countNumber).toList();
    final planned = widget.task['plannedQuantity'];
    return PopScope(
      canPop: widget.onCancel == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_confirming) widget.onCancel?.call();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: widget.onCancel == null,
          leading: widget.onCancel == null
              ? null
              : IconButton(
                  tooltip: 'Đóng đánh giá',
                  onPressed: _confirming ? null : widget.onCancel,
                  icon: const Icon(Icons.close),
                ),
          title: const Text('Đánh giá chất lượng cua'),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE4F3ED),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.inventory_2_outlined,
                            color: Color(0xFF17664E),
                            size: 28,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'LÔ ĐƯỢC PHÂN CÔNG',
                                  style: TextStyle(
                                    color: Color(0xFF17664E),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${widget.task['lotCode'] ?? widget.task['crabLotId']}',
                                  style: const TextStyle(
                                    color: Color(0xFF153B56),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 19,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Khu vực: ${widget.task['areaName'] ?? widget.task['farmingAreaId']}',
                                  style: const TextStyle(
                                    color: Color(0xFF153B56),
                                  ),
                                ),
                                Text(
                                  'Dự kiến: $planned con',
                                  style: const TextStyle(
                                    color: Color(0xFF365E62),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    _sectionTitle(
                      '01',
                      'Số lượng tiếp nhận',
                    ),
                    _numberField(_received, 'Số cua thực nhận *',
                        positive: true),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _boxLimit == null
                            ? 'Chưa tải được tổng số hộp của khu vực.'
                            : 'Tổng số hộp trong khu: $_boxLimit hộp (gồm cả hộp đang sử dụng).',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (_canClassify &&
                        total != null &&
                        planned is int &&
                        total != planned)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Chênh lệch so với dự kiến: ${total - planned > 0 ? '+' : ''}${total - planned} con',
                          style: const TextStyle(color: Color(0xFF986200)),
                        ),
                      ),
                    const SizedBox(height: 22),
                    _sectionTitle(
                      '02',
                      'Phân loại chất lượng',
                    ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 330 ? 2 : 1;
                        final width =
                            (constraints.maxWidth - 12 * (columns - 1)) /
                                columns;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (var i = 0; i < _groups.length; i++)
                              SizedBox(width: width, child: _groupField(i)),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    _summary(total, counts),
                    const SizedBox(height: 22),
                    _sectionTitle(
                      '03',
                      'Kết luận kiểm tra',
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Đạt'),
                          selected: _result == 'Good',
                          onSelected: _canConclude
                              ? (_) => setState(() => _result = 'Good')
                              : null,
                        ),
                        ChoiceChip(
                          label: const Text('Không đạt'),
                          selected: _result == 'Bad',
                          onSelected: _canConclude
                              ? (_) => setState(() => _result = 'Bad')
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _notes,
                      enabled: _canConclude && _result != null,
                      maxLines: 4,
                      maxLength: 2000,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: _result == 'Bad' || (counts[2] ?? 0) > 0
                            ? 'Ghi chú *'
                            : 'Ghi chú',
                        hintText: 'Mô tả thương tích hoặc dấu hiệu bất thường',
                        alignLabelWithHint: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      validator: (v) => (_result == 'Bad' ||
                                  (_countNumber(_counts[2]) ?? 0) > 0) &&
                              (v ?? '').trim().isEmpty
                          ? 'Vui lòng nhập ghi chú.'
                          : null,
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 808),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_submitError != null)
                      Text(_submitError!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    if (widget.onCancel != null)
                      TextButton(
                          onPressed: _confirming ? null : widget.onCancel,
                          child: const Text('Hủy')),
                    FilledButton.icon(
                      onPressed: _ready && !_confirming ? _confirm : null,
                      icon: const Icon(Icons.send_outlined),
                      label: const Text('Gửi báo cáo'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
