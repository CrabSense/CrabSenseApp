// 2026-11-30 01:12 (+07): ảnh chụp qua khung ray của một hộp. Chỉ dùng Dart thuần.

class RailPhoto {
  const RailPhoto({required this.id, required this.takenAt});

  final String id;

  /// Giờ máy chủ nhận ảnh, đã đổi sang giờ điện thoại.
  final DateTime takenAt;
}

/// Máy chủ trả giờ UTC; chuỗi thiếu múi giờ cũng hiểu là UTC.
DateTime? _serverTime(Object? value) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) return null;
  final zoned = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(text)
      ? text
      : '${text}Z';
  return DateTime.tryParse(zoned)?.toLocal();
}

/// Đọc câu trả lời của GET /api/media, chỉ giữ ảnh khung ray (tên tệp "rail-…"),
/// xếp mới nhất trước.
List<RailPhoto> railPhotosFrom(Object? body) {
  final data = body is Map ? body['data'] : body;
  if (data is! List) {
    throw const FormatException('Máy chủ trả dữ liệu ảnh không đúng dạng.');
  }
  final photos = <RailPhoto>[];
  for (final item in data.whereType<Map<dynamic, dynamic>>()) {
    final id = item['id']?.toString() ?? '';
    final name = item['fileName']?.toString() ?? '';
    final type = item['contentType']?.toString() ?? '';
    final takenAt = _serverTime(item['createdAt']);
    if (id.isEmpty || takenAt == null) continue;
    if (!name.startsWith('rail-') || !type.startsWith('image/')) continue;
    photos.add(RailPhoto(id: id, takenAt: takenAt));
  }
  photos.sort((a, b) => b.takenAt.compareTo(a.takenAt));
  return photos;
}

/// Giữ ảnh trong khoảng ngày, tính trọn cả ngày đầu và ngày cuối.
List<RailPhoto> railPhotosBetween(
  List<RailPhoto> photos,
  DateTime? from,
  DateTime? to,
) {
  final start = from == null ? null : DateTime(from.year, from.month, from.day);
  final end = to == null ? null : DateTime(to.year, to.month, to.day + 1);
  return [
    for (final photo in photos)
      if ((start == null || !photo.takenAt.isBefore(start)) &&
          (end == null || photo.takenAt.isBefore(end)))
        photo,
  ];
}

/// Dạng "30/11/2026 08:02".
String railPhotoTime(DateTime time) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(time.day)}/${two(time.month)}/${time.year} '
      '${two(time.hour)}:${two(time.minute)}';
}
