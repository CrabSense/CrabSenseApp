import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';

/// Inspection for one assigned area. The caller submits the returned payload
/// to the area inspection endpoint.
class AreaInspectionDetailScreen extends StatefulWidget {
  const AreaInspectionDetailScreen({super.key, required this.task});

  final Map<String, dynamic> task;

  @override
  State<AreaInspectionDetailScreen> createState() =>
      _AreaInspectionDetailScreenState();
}

class _AreaInspectionDetailScreenState
    extends State<AreaInspectionDetailScreen> {
  final _form = GlobalKey<FormState>();
  final _received = TextEditingController();
  final _dead = TextEditingController(text: '0');
  final _notes = TextEditingController();
  String? _result;
  bool _confirming = false;

  @override
  void dispose() {
    _received.dispose();
    _dead.dispose();
    _notes.dispose();
    super.dispose();
  }

  int? _parse(String? value) {
    final raw = value?.trim() ?? '';
    if (!RegExp(r'^[0-9]+$').hasMatch(raw)) return null;
    final number = int.tryParse(raw);
    return number != null && number <= 2147483647 ? number : null;
  }

  int? get _live {
    final received = _parse(_received.text);
    final dead = _parse(_dead.text);
    if (received == null || received <= 0 || dead == null || dead > received) {
      return null;
    }
    return received - dead;
  }

  Future<void> _confirm() async {
    if (_confirming || !(_form.currentState?.validate() ?? false)) return;
    if (_result == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn kết quả kiểm tra.')),
      );
      return;
    }
    final received = _parse(_received.text)!;
    final dead = _parse(_dead.text)!;
    if (_result == 'Good' && received == dead) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kết quả Đạt cần ít nhất một cua sống.')),
      );
      return;
    }
    setState(() => _confirming = true);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xác nhận gửi báo cáo'),
        content: Text(
          'Lô ${widget.task['lotCode'] ?? ''} · ${widget.task['areaName'] ?? ''}\n'
          'Thực nhận: $received con\nCua chết: $dead con\n'
          'Cua sống: ${received - dead} con\n'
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
    setState(() => _confirming = false);
    if (approved == true) {
      Navigator.of(context).pop({
        'expectedVersion': widget.task['version'],
        'actualQuantity': received,
        'deadQuantity': dead,
        'result': _result,
        'notes': _notes.text.trim(),
      });
    }
  }

  Widget _countField(
    TextEditingController controller,
    String label,
    String? Function(String?) validate,
  ) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(
      labelText: label,
      suffixText: 'con',
      border: const OutlineInputBorder(),
    ),
    validator: validate,
    onChanged: (_) => setState(() {}),
  );

  @override
  Widget build(BuildContext context) {
    final live = _live;
    final planned = widget.task['plannedQuantity'];
    final received = _parse(_received.text);
    return Scaffold(
      appBar: AppBar(title: const Text('Kiểm tra lô cua')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: CrabSenseColors.primaryLight,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.task['lotCode'] ?? widget.task['crabLotId']}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        color: CrabSenseColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Khu vực: ${widget.task['areaName'] ?? widget.task['farmingAreaId']}',
                    ),
                    Text('Số cua dự kiến: $planned con'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _countField(_received, 'Số lượng cua thực nhận *', (value) {
                final n = _parse(value);
                return n == null || n <= 0 ? 'Nhập số nguyên lớn hơn 0.' : null;
              }),
              const SizedBox(height: 14),
              _countField(_dead, 'Số lượng cua chết thực tế *', (value) {
                final n = _parse(value);
                if (n == null) return 'Nhập số nguyên từ 0 trở lên.';
                if (received != null && n > received)
                  return 'Số cua chết vượt số thực nhận.';
                return null;
              }),
              if (live != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: CrabSenseColors.primaryLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Số cua sống thực tế: $live con',
                    style: const TextStyle(
                      color: CrabSenseColors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (planned is int && received != planned)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Chênh lệch so với dự kiến: ${received! - planned} con',
                    ),
                  ),
              ],
              const SizedBox(height: 20),
              const Text(
                'Kết quả kiểm tra *',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đạt'),
                value: 'Good',
                groupValue: _result,
                onChanged: (v) => setState(() => _result = v),
              ),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                title: const Text('Không đạt'),
                value: 'Bad',
                groupValue: _result,
                onChanged: (v) => setState(() => _result = v),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú kiểm tra',
                  border: OutlineInputBorder(),
                ),
                validator: (value) =>
                    _result == 'Bad' && (value ?? '').trim().isEmpty
                    ? 'Nhập ghi chú khi kết quả không đạt.'
                    : null,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _confirming ? null : _confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: CrabSenseColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(Icons.send_outlined),
                label: const Text('Gửi báo cáo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
