import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Displays above the lot drawer, which is also hosted in the root overlay.
Future<String?> showAreaInspectionRecheckForm(
  BuildContext context, {
  required String lotCode,
  required String areaName,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final result = Completer<String?>();
  late final OverlayEntry entry;
  void close(String? value) {
    if (result.isCompleted) return;
    entry.remove();
    entry.dispose();
    result.complete(value);
  }

  entry = OverlayEntry(
    builder: (_) => Positioned.fill(
      child: Stack(children: [
        Positioned.fill(
          child: ModalBarrier(
            color: Colors.black54,
            dismissible: true,
            onDismiss: () => close(null),
          ),
        ),
        Positioned.fill(
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  close(null),
            },
            child: FocusScope(
              autofocus: true,
              child: _RecheckForm(
                lotCode: lotCode,
                areaName: areaName,
                onClose: close,
              ),
            ),
          ),
        ),
      ]),
    ),
  );
  overlay.insert(entry);
  return result.future;
}

class _RecheckForm extends StatefulWidget {
  const _RecheckForm({
    required this.lotCode,
    required this.areaName,
    required this.onClose,
  });

  final String lotCode;
  final String areaName;
  final ValueChanged<String?> onClose;

  @override
  State<_RecheckForm> createState() => _RecheckFormState();
}

class _RecheckFormState extends State<_RecheckForm> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.assignment_return_outlined, color: colors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Từ chối duyệt',
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => widget.onClose(null),
                    icon: const Icon(Icons.close),
                  ),
                ]),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text('${widget.lotCode} · ${widget.areaName}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _reason,
                  onChanged: (_) => setState(() {}),
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Lý do từ chối *',
                    hintText: 'Nhập lý do từ chối',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => widget.onClose(null),
                      child: const Text('Hủy'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.error,
                        foregroundColor: colors.onError,
                      ),
                      onPressed: _reason.text.trim().isEmpty
                          ? null
                          : () => widget.onClose(_reason.text.trim()),
                      child: const Text('Xác nhận từ chối'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
