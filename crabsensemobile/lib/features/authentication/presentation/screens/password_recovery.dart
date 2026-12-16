import 'package:flutter/material.dart';

Future<void> showPasswordRecovery(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    scrollable: true,
    title: const Text('Đặt lại mật khẩu'),
    content: const Text(
      '1. Liên hệ quản trị viên trang trại qua kênh nội bộ. Cung cấp tên đăng nhập để xác minh danh tính. Không gửi mật khẩu cũ.\n\n'
      '2. Nhận mật khẩu mới từ quản trị viên qua kênh riêng.\n\n'
      '3. Đăng nhập và chọn Hồ sơ → Đổi mật khẩu để đặt mật khẩu riêng.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Đã hiểu'),
      ),
    ],
  ),
);
