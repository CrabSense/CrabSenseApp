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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reason = _reason.text.trim();

    return AlertDialog(
      icon: Icon(Icons.delete_outline, color: colors.error),
      title: const Text('Xác nhận xóa lô'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Mã lô', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              widget.lotCode,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            Text.rich(
              TextSpan(
                text: 'Lý do xóa lô ',
                children: [
                  TextSpan(text: '*', style: TextStyle(color: colors.error)),
                ],
              ),
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reason,
              maxLength: 1000,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(
                hintText: 'Nhập lý do xóa lô',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          onPressed:
              reason.isEmpty ? null : () => Navigator.pop(context, reason),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Xác nhận xóa'),
        ),
      ],
    );
  }
}
