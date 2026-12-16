import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import '../models/auth_models.dart';
import '../phone_validation.dart';
import '../services/cloud_api_client.dart';

class AccountResult {
  const AccountResult.saved(this.user);
  const AccountResult.passwordChanged() : user = null;
  final AuthUser? user;
}

class AccountDialog extends StatefulWidget {
  const AccountDialog({super.key, required this.api, required this.token});
  final CloudApiClient api;
  final String token;

  @override
  State<AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<AccountDialog> {
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  final current = TextEditingController();
  final replacement = TextEditingController();
  final confirm = TextEditingController();
  bool changing = false;
  bool saving = false;
  bool loading = true;
  String? username;
  String? error;
  bool hadEmail = false;
  Uint8List? photo;

  Future<void> _changePhoto() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
        withData: true,
      );
      if (result == null || !mounted) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        throw CloudApiException('Chọn ảnh JPEG, PNG hoặc WebP tối đa 5 MB.');
      }
      await widget.api.uploadProfilePhoto(widget.token, bytes, file.name);
      final image = await widget.api.getProfilePhoto(widget.token);
      if (mounted) setState(() => photo = image);
    } catch (e) {
      if (mounted)
        setState(() => error = e is CloudApiException
            ? e.message
            : 'Không cập nhật được ảnh đại diện.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.getProfile(widget.token);
      if (!mounted) return;
      name.text = data['fullName']?.toString() ?? '';
      email.text = data['email']?.toString() ?? '';
      hadEmail = email.text.isNotEmpty;
      phone.text = data['phone']?.toString() ?? '';
      username = data['username']?.toString() ?? '';
      if (data['avatarUrl']?.toString().startsWith('/api/auth/me/avatar?') ==
          true) {
        try {
          photo = await widget.api.getProfilePhoto(widget.token);
        } on Exception {
          // Keep the profile usable if the image store is unavailable.
        }
      }
    } catch (_) {
      error = 'Không tải được hồ sơ. Vui lòng thử lại.';
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  void dispose() {
    for (final controller in [
      name,
      email,
      phone,
      current,
      replacement,
      confirm
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final AccountResult result;
      if (changing) {
        final next = replacement.text;
        if (current.text.isEmpty) {
          throw CloudApiException('Nhập mật khẩu hiện tại.');
        }
        if (next.trim().length < 8 || utf8.encode(next).length > 72) {
          throw CloudApiException('Tối thiểu 8 ký tự và tối đa 72 byte UTF-8.');
        }
        if (next == current.text) {
          throw CloudApiException('Mật khẩu mới phải khác mật khẩu hiện tại.');
        }
        if (confirm.text != next) {
          throw CloudApiException('Mật khẩu xác nhận không khớp.');
        }
        await widget.api.changePassword(widget.token, current.text, next);
        result = const AccountResult.passwordChanged();
      } else {
        if (name.text.trim().isEmpty) {
          throw CloudApiException('Vui lòng nhập họ tên.');
        }
        if (!validPhone(phone.text)) {
          throw CloudApiException(
              'Số điện thoại không hợp lệ. Ví dụ 0912345678.');
        }
        final address = email.text.trim();
        if ((hadEmail || address.isNotEmpty) &&
            !RegExp(r'^[^\s@]+@[^\s@]+$').hasMatch(address)) {
          throw CloudApiException('Email không hợp lệ.');
        }
        result = AccountResult.saved(await widget.api.updateProfile(
            widget.token,
            fullName: name.text.trim(),
            email: address,
            phone: phone.text.trim()));
      }
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is CloudApiException
              ? e.message
              : 'Không lưu được thay đổi. Vui lòng thử lại.';
        });
      }
    }
  }

  Widget field(String label, TextEditingController controller) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: TextField(
            key: ObjectKey(controller),
            controller: controller,
            enabled: !saving,
            obscureText: changing,
            autocorrect: false,
            enableSuggestions: !changing,
            decoration: InputDecoration(
                labelText: label, border: const OutlineInputBorder())),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !saving,
        child: AlertDialog(
          scrollable: true,
          title: Text(changing ? 'Đổi mật khẩu' : 'Hồ sơ'),
          content: SizedBox(
              width: 400,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loading) const LinearProgressIndicator(),
                  if (username != null) ...[
                    Text('$username · Farm Manager'),
                    if (changing) ...[
                      field('Mật khẩu hiện tại', current),
                      field('Mật khẩu mới', replacement),
                      field('Xác nhận mật khẩu mới', confirm),
                      const SizedBox(height: 12),
                      const Text(
                          'Bạn sẽ cần đăng nhập lại sau khi đổi mật khẩu.'),
                    ] else ...[
                      Row(children: [
                        CircleAvatar(
                            radius: 28,
                            backgroundImage:
                                photo == null ? null : MemoryImage(photo!),
                            child: photo == null
                                ? const Icon(Icons.person)
                                : null),
                        TextButton.icon(
                            onPressed: saving || loading ? null : _changePhoto,
                            icon: const Icon(Icons.add_a_photo_outlined),
                            label: const Text('Đổi ảnh đại diện')),
                      ]),
                      const Text('Tối đa 5 MB · Lưu ngay khi chọn'),
                      field('Họ tên', name),
                      field('Email', email),
                      field('Số điện thoại', phone),
                    ],
                  ],
                  if (error != null)
                    Text(error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                ],
              )),
          actions: [
            if (username != null)
              TextButton(
                  onPressed: saving
                      ? null
                      : () => setState(() {
                            changing = !changing;
                            current.clear();
                            replacement.clear();
                            confirm.clear();
                            error = null;
                          }),
                  child: Text(changing ? 'Hồ sơ' : 'Đổi mật khẩu')),
            TextButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                child: const Text('Đóng')),
            if (username != null)
              FilledButton(
                  onPressed: saving ? null : _save,
                  child: Text(saving ? 'Đang lưu…' : 'Lưu')),
          ],
        ),
      );
}
