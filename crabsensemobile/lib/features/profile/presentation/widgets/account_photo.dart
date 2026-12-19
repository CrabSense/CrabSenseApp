import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

const _path = '/auth/me/avatar';

final _photo = FutureProvider.autoDispose.family<Uint8List, String>((
  ref,
  version,
) async {
  final response = await sl<ApiClient>().get<List<int>>(
    _path,
    options: Options(
      responseType: ResponseType.bytes,
      headers: {'Accept': 'image/jpeg'},
    ),
  );
  if (response.statusCode != 200 || response.data == null)
    throw Exception('Ảnh không khả dụng.');
  return Uint8List.fromList(response.data!);
});

class AccountPhoto extends ConsumerWidget {
  const AccountPhoto({
    required this.version,
    required this.fallback,
    super.key,
  });
  final String? version;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (version?.startsWith('/api/auth/me/avatar?') != true) return fallback;
    final bytes = ref.watch(_photo(version!)).valueOrNull;
    if (bytes == null) return fallback;
    return ClipOval(
      child: Image.memory(
        bytes,
        fit: BoxFit.cover,
        width: 60,
        height: 60,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

Future<bool> pickAndUploadAccountPhoto() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (file == null) return false;
  final size = await file.length();
  if (size <= 0 || size > 5 * 1024 * 1024) {
    throw const FormatException('Chọn ảnh JPEG, PNG hoặc WebP tối đa 5 MB.');
  }
  final data = FormData.fromMap({
    'file': MultipartFile.fromBytes(
      await file.readAsBytes(),
      filename: file.name,
    ),
  });
  final result = await sl<ApiClient>().post<Map<String, dynamic>>(
    _path,
    data: data,
    options: Options(
      contentType: 'multipart/form-data',
      extra: const {'skipTokenRefresh': true},
    ),
  );
  if (result.data?['success'] != true)
    throw Exception('Không lưu được ảnh đại diện.');
  return true;
}
