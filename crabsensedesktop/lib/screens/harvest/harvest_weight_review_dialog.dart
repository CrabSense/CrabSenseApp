import 'package:flutter/material.dart';

import '../../services/cloud_api_client.dart';
import '../../services/harvest_sales_service.dart';

class HarvestWeightReviewDialog extends StatefulWidget {
  const HarvestWeightReviewDialog({super.key, required this.service});
  final HarvestSalesService service;

  @override
  State<HarvestWeightReviewDialog> createState() =>
      _HarvestWeightReviewDialogState();
}

class _HarvestWeightReviewDialogState extends State<HarvestWeightReviewDialog> {
  late var _pending = widget.service.loadHarvestWeightReviews();
  bool _busy = false;
  String? _error;

  String _text(Map<String, dynamic> row, String key) =>
      HarvestSalesService.frozenText(row, key);

  Future<String?> _askForReason() async {
    var reason = '';
    final form = GlobalKey<FormState>();
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Yêu cầu Staff cân lại'),
        content: Form(
          key: form,
          child: TextFormField(
            maxLength: 1000,
            maxLines: 3,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Lý do'),
            onChanged: (value) => reason = value.trim(),
            validator: (_) => reason.isEmpty ? 'Cần ghi lý do.' : null,
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog), child: const Text('Hủy')),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, reason);
            },
            child: const Text('Gửi yêu cầu'),
          ),
        ],
      ),
    );
  }

  Future<void> _decide(Map<String, dynamic> row, bool approve) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final note = approve ? null : await _askForReason();
      if (!mounted || !approve && note == null) return;
      await widget.service.decideHarvestWeight(
        _text(row, 'id'),
        _text(row, 'farmingAreaId'),
        approve,
        note: note,
      );
      if (mounted)
        setState(() {
          _pending = widget.service.loadHarvestWeightReviews();
        });
    } on Object catch (error) {
      if (mounted)
        setState(() {
          _error = error is CloudApiException
              ? error.message
              : 'Không lưu được quyết định. Hãy thử lại.';
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: const Text('Duyệt cân nặng thu hoạch'),
          content: SizedBox(
            width: 590,
            height: 390,
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _pending,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Column(children: [
                    const Text('Không tải được yêu cầu duyệt cân nặng.'),
                    TextButton(
                        onPressed: () => setState(() {
                              _pending =
                                  widget.service.loadHarvestWeightReviews();
                            }),
                        child: const Text('Thử lại')),
                  ]);
                }
                final rows = snapshot.data ?? const [];
                return ListView(children: [
                  if (_error case final error?)
                    Text(error,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  if (rows.isEmpty) const Text('Không có yêu cầu chờ duyệt.'),
                  for (final row in rows)
                    Card(
                        child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_text(row, 'crabCode'),
                                style: Theme.of(context).textTheme.titleMedium),
                            Text(row['fromAssignment'] == true
                                ? 'Thu hoạch theo nhiệm vụ'
                                : 'Thu hoạch trực tiếp'),
                            if (_text(row, 'submittedBy').isNotEmpty)
                              Text('Staff: ${_text(row, 'submittedBy')}'),
                            Text(
                                'Cân tham chiếu: ${_text(row, 'referenceWeightGram')} g'),
                            Text(
                                'Lần đầu: ${_text(row, 'firstWeightGram')} g · Cân lại: ${_text(row, 'reweighedGram')} g'),
                            Text('Ghi chú: ${_text(row, 'note')}'),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, children: [
                              OutlinedButton(
                                  onPressed:
                                      _busy ? null : () => _decide(row, false),
                                  child: const Text('Yêu cầu cân lại')),
                              FilledButton(
                                  onPressed:
                                      _busy ? null : () => _decide(row, true),
                                  child: const Text('Duyệt cân nặng')),
                            ]),
                          ]),
                    )),
                ]);
              },
            ),
          ),
          actions: [
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Đóng')),
          ],
        ),
      );
}
