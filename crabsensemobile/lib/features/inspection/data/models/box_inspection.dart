// 2026-12-01 10:18 (+07): việc kiểm tra hộp được giao. Chỉ dùng Dart thuần.

class BoxInspection {
  const BoxInspection({
    required this.id,
    required this.boxId,
    required this.boxCode,
    required this.status,
    required this.dueAt,
    required this.instructions,
    this.rowCode = '',
    this.areaName = '',
    this.crabCodes = const [],
    this.assignedByName = '',
    this.acceptedAt,
    this.completedAt,
    this.resultNote = '',
    this.cancelledAt,
    this.cancelReason = '',
  });

  final String id;
  final String boxId;
  final String boxCode;

  /// "Assigned", "Completed" hoặc "Cancelled".
  final String status;

  /// Các mốc giờ đã đổi sang giờ điện thoại.
  final DateTime dueAt;
  final String instructions;
  final String rowCode;
  final String areaName;
  final List<String> crabCodes;
  final String assignedByName;
  final DateTime? acceptedAt;
  final DateTime? completedAt;
  final String resultNote;
  final DateTime? cancelledAt;
  final String cancelReason;

  bool get isOpen => status == 'Assigned';
  bool get isAccepted => acceptedAt != null;

  bool isOverdue(DateTime now) => isOpen && dueAt.isBefore(now);

  /// Còn mở, chưa quá hạn và còn dưới [soonWindow].
  bool isDueSoon(DateTime now) =>
      isOpen && !dueAt.isBefore(now) && dueAt.difference(now) <= soonWindow;

  bool isDoneOn(DateTime day) {
    final done = completedAt;
    return status == 'Completed' &&
        done != null &&
        done.year == day.year &&
        done.month == day.month &&
        done.day == day.day;
  }

  static const Duration soonWindow = Duration(hours: 2);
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

BoxInspection? boxInspectionFrom(Object? item) {
  if (item is! Map) return null;
  String text(String key) => item[key]?.toString() ?? '';
  final dueAt = _serverTime(item['dueAt']);
  if (text('id').isEmpty || text('boxId').isEmpty || dueAt == null) return null;
  final crabs = item['crabCodes'];
  return BoxInspection(
    id: text('id'),
    boxId: text('boxId'),
    boxCode: text('boxCode'),
    status: text('status'),
    dueAt: dueAt,
    instructions: text('instructions'),
    rowCode: text('rowCode'),
    areaName: text('areaName'),
    crabCodes: crabs is List ? [for (final c in crabs) '$c'] : const [],
    assignedByName: text('assignedByName'),
    acceptedAt: _serverTime(item['acceptedAt']),
    completedAt: _serverTime(item['completedAt']),
    resultNote: text('resultNote'),
    cancelledAt: _serverTime(item['cancelledAt']),
    cancelReason: text('cancelReason'),
  );
}

/// Đọc câu trả lời của GET /api/box-inspections, giữ thứ tự máy chủ xếp.
List<BoxInspection> boxInspectionsFrom(Object? body) {
  final data = body is Map ? body['data'] : body;
  if (data is! List) {
    throw const FormatException('Máy chủ trả dữ liệu việc kiểm tra không đúng dạng.');
  }
  return data.map(boxInspectionFrom).whereType<BoxInspection>().toList();
}
