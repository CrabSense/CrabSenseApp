part of 'alert_system_widgets.dart';

Future<void> showResolveAlertDialog(
  BuildContext context,
  AlertService service,
  FarmAlert alert,
) async {
  String reason = 'WIFI_LOSS';
  final action = TextEditingController();
  final note = TextEditingController();
  var recovered = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSt) {
          return AlertDialog(
            backgroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text(
              'Xử lý cảnh báo',
              style: bvText(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: DashboardColors.textPrimary,
              ),
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Nguyên nhân *',
                      style: bvText(
                          fontSize: 12, color: DashboardColors.textMuted)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: reason,
                    dropdownColor: Colors.white,
                    items: const [
                      DropdownMenuItem(
                          value: 'WIFI_LOSS', child: Text('Mất kết nối Wi-Fi')),
                      DropdownMenuItem(
                          value: 'POWER_LOSS', child: Text('Mất nguồn')),
                      DropdownMenuItem(
                          value: 'DEVICE_HANG', child: Text('Thiết bị treo')),
                      DropdownMenuItem(
                          value: 'THRESHOLD', child: Text('Vượt ngưỡng thật')),
                      DropdownMenuItem(value: 'OTHER', child: Text('Khác')),
                    ],
                    onChanged: (v) => setSt(() => reason = v ?? reason),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: action,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Cách xử lý *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: note,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: recovered,
                    onChanged: (v) => setSt(() => recovered = v ?? false),
                    title: Text(
                      'Thiết bị đã hoạt động lại',
                      style: bvText(color: DashboardColors.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Hủy')),
              MgmtPrimaryButton(
                label: 'Xác nhận đã xử lý',
                onTap: () {
                  if (action.text.trim().isEmpty) return;
                  Navigator.pop(ctx, true);
                },
              ),
            ],
          );
        },
      );
    },
  );
  if (ok == true) {
    final saved = await service.resolve(
      alert.id,
      reason: reason,
      action: action.text.trim(),
      note: note.text.trim(),
      recovered: recovered,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(saved ? 'Đã đánh dấu xử lý.' : 'Chưa thể đóng cảnh báo.')),
      );
    }
  }
  action.dispose();
  note.dispose();
}
