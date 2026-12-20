import 'package:flutter/material.dart';

class SoftDeleteLotDialog extends StatefulWidget {
  const SoftDeleteLotDialog({super.key, required this.lotCode});
  final String lotCode;

  @override
  State<SoftDeleteLotDialog> createState() => SoftDeleteLotDialogState();
}

class SoftDeleteLotDialogState extends State<SoftDeleteLotDialog> {
  final _reason = TextEditingController();
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Xóa mềm lô cua'),
    content: TextField(
      controller: _reason,
      maxLength: 1000,
      maxLines: 3,
      decoration: InputDecoration(
        labelText: 'Lý do xóa lô ${widget.lotCode}',
        alignLabelWithHint: true,
      ),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
      FilledButton(
        onPressed: _reason.text.trim().isEmpty ? null :
          () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Xác nhận xóa'),
      ),
    ],
  );
}
