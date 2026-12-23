import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Displays above the lot drawer and the inline inspection form.
Future<bool?> showInspectionReportConfirmation(
  BuildContext context, {
  required int total,
  required List<int> counts,
  required bool isGood,
  String? notes,
  bool managerConfirmation = false,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final result = Completer<bool?>();
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  late final OverlayEntry entry;
  void close(bool? value) {
    if (result.isCompleted) return;
    entry.remove();
    entry.dispose();
    result.complete(value);
  }
  entry = OverlayEntry(builder: (_) => Positioned.fill(
    child: Stack(children: [
      Positioned.fill(child: ModalBarrier(color: Colors.black54, dismissible: true,
          onDismiss: () => close(null))),
      Positioned.fill(child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => close(null)},
        child: FocusScope(autofocus: true, child: themes.wrap(
          InspectionReportConfirmationDialog(
            total: total, counts: counts, isGood: isGood, notes: notes,
            managerConfirmation: managerConfirmation, onDecision: close,
          ),
        )),
      )),
    ]),
  ));
  overlay.insert(entry);
  return result.future;
}

/// Review the quantities and conclusion before sending an inspection report.
class InspectionReportConfirmationDialog extends StatelessWidget {
  const InspectionReportConfirmationDialog({
    super.key,
    required this.total,
    required this.counts,
    required this.isGood,
    this.notes,
    this.managerConfirmation = false,
    this.onDecision,
  });

  final ValueChanged<bool?>? onDecision;
  final bool managerConfirmation;
  final int total;
  final List<int> counts;
  final bool isGood;
  final String? notes;

  @override
  Widget build(BuildContext context) {
    final resultColor =
        isGood ? const Color(0xFF18765C) : const Color(0xFFB43B45);
    const labels = ['Cua khỏe', 'Cua yếu', 'Cua bị thương', 'Cua chết'];
    const groupColors = [
      Color(0xFF18765C),
      Color(0xFF986200),
      Color(0xFFAD5428),
      Color(0xFFB43B45),
    ];
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0F1EA),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.fact_check_outlined,
                        color: Color(0xFF18765C)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(managerConfirmation ? 'Xác nhận kết quả kiểm tra' : 'Xác nhận gửi báo cáo',
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0F1EA),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Flexible(
                                child: Text('Số cua thực nhận',
                                    style: TextStyle(
                                        color: Color(0xFF17664E),
                                        fontWeight: FontWeight.w600))),
                            Text('$total con',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(
                                        color: const Color(0xFF17664E),
                                        fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text('Phân loại chất lượng',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      for (var i = 0; i < labels.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                      color: groupColors[i],
                                      shape: BoxShape.circle)),
                              const SizedBox(width: 10),
                              Expanded(child: Text(labels[i])),
                              Text('${counts[i]} con',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: resultColor.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                                isGood
                                    ? Icons.check_circle_outline
                                    : Icons.cancel_outlined,
                                color: resultColor),
                            const SizedBox(width: 8),
                            const Expanded(child: Text('Kết quả kiểm tra')),
                            Text(isGood ? 'Đạt' : 'Không đạt',
                                style: TextStyle(
                                    color: resultColor,
                                    fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                      if (notes != null && notes!.trim().isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('Ghi chú',
                            style: Theme.of(context).textTheme.titleSmall),
                        Text(notes!.trim()),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                      child: OutlinedButton(
                    onPressed: () => onDecision != null ? onDecision!(false) : Navigator.pop(context, false),
                    child: const Text('Quay lại'),
                  )),
                  const SizedBox(width: 10),
                  Expanded(
                      child: FilledButton.icon(
                    onPressed: () => onDecision != null ? onDecision!(true) : Navigator.pop(context, true),
                    icon: Icon(managerConfirmation ? Icons.check_circle_outline : Icons.send_outlined, size: 18),
                    label: Text(managerConfirmation ? 'Xác nhận kết quả' : 'Xác nhận gửi'),
                  )),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
