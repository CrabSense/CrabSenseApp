import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/production_management_service.dart';
import '../../theme/dashboard_theme.dart';
import '../shared/mgmt_ui.dart';

Future<void> showBoxQrDialog(
  BuildContext context,
  ProductionManagementService service, {
  required String boxId,
  required String boxCode,
  bool print = false,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(boxCode, style: bvText(fontSize: 18, fontWeight: FontWeight.w800)),
      content: FutureBuilder<Uint8List>(
        future: service.fetchBoxQrPng(boxId),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Text('Không tải được mã QR. Vui lòng thử lại.');
          }
          if (!snapshot.hasData) {
            return const SizedBox(
              width: 240,
              height: 240,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: Image.memory(
                  snapshot.data!,
                  width: 240,
                  height: 240,
                  filterQuality: FilterQuality.none,
                  errorBuilder: (_, __, ___) =>
                      const Text('Ảnh QR không hợp lệ.'),
                ),
              ),
              if (print) const SizedBox(height: 8),
              if (print)
                Text('In mã hộp từ hộp thoại này.',
                    style: bvText(fontSize: 12, color: DashboardColors.textMuted)),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: boxCode));
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('Sao chép mã'),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
      ],
    ),
  );
}
