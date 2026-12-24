import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AreaInspectionDecision {
  const AreaInspectionDecision(this.decision, this.accepted, this.notes);
  final String decision;
  final int accepted;
  final String notes;
}

Future<AreaInspectionDecision?> showAreaInspectionDispositionForm(
    BuildContext context,
    {required String areaName,
    required int live,
    required bool canRejectLot}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final result = Completer<AreaInspectionDecision?>();
  late final OverlayEntry entry;
  void close(AreaInspectionDecision? value) {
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
                      onDismiss: () => close(null))),
              Positioned.fill(
                  child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      close(null)
                },
                child: FocusScope(
                    autofocus: true,
                    child: _DecisionForm(
                        areaName: areaName,
                        live: live,
                        canRejectLot: canRejectLot,
                        close: close)),
              )),
            ]),
          ));
  overlay.insert(entry);
  return result.future;
}

class _DecisionForm extends StatefulWidget {
  const _DecisionForm(
      {required this.areaName,
      required this.live,
      required this.canRejectLot,
      required this.close});
  final String areaName;
  final int live;
  final bool canRejectLot;
  final ValueChanged<AreaInspectionDecision?> close;
  @override
  State<_DecisionForm> createState() => _DecisionFormState();
}

class _DecisionFormState extends State<_DecisionForm> {
  String? decision;
  final quantity = TextEditingController();
  final notes = TextEditingController();
  @override
  void dispose() {
    quantity.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = decision == 'Accept'
        ? widget.live
        : decision == 'Partial'
            ? int.tryParse(quantity.text)
            : 0;
    final valid = decision != null &&
        notes.text.trim().isNotEmpty &&
        (decision != 'Partial' ||
            (count != null && count > 0 && count < widget.live));
    return Dialog(
      child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Text('Xử lý báo cáo không đạt',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text('${widget.areaName} · ${widget.live} con còn sống'),
                  const SizedBox(height: 12),
                  for (final option in [
                    if (widget.live > 0)
                      ('Accept', 'Tiếp nhận toàn bộ cua sống'),
                    if (widget.live > 1) ('Partial', 'Tiếp nhận một phần'),
                    ('RejectArea', 'Không tiếp nhận cua ở khu này'),
                    ('RejectLot', 'Từ chối toàn lô'),
                  ])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      enabled: option.$1 != 'RejectLot' || widget.canRejectLot,
                      leading: Icon(decision == option.$1
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked),
                      title: Text(option.$2),
                      onTap: option.$1 == 'RejectLot' && !widget.canRejectLot
                          ? null
                          : () => setState(() => decision = option.$1),
                    ),
                  if (decision == 'RejectLot')
                    const Text('Toàn bộ lô sẽ không được bố trí vào hộp.'),
                  if (decision == 'RejectArea')
                    const Text('Khu này sẽ không được bố trí cua.'),
                  if (decision == 'Partial')
                    TextField(
                        controller: quantity,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                            labelText: 'Số cua tiếp nhận',
                            helperText:
                                'Nhập từ 1 đến ${widget.live - 1} con')),
                  const SizedBox(height: 12),
                  TextField(
                      controller: notes,
                      maxLength: 2000,
                      minLines: 2,
                      maxLines: 4,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          labelText: 'Lý do xử lý *',
                          border: OutlineInputBorder())),
                  Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                    TextButton(
                        onPressed: () => widget.close(null),
                        child: const Text('Hủy')),
                    FilledButton(
                        onPressed: !valid
                            ? null
                            : () => widget.close(AreaInspectionDecision(
                                decision!, count!, notes.text.trim())),
                        child: const Text('Xác nhận xử lý')),
                  ]),
                ])),
          )),
    );
  }
}
