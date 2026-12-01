// 2026-12-01 10:23 (+07): việc kiểm tra hộp do Quản lý giao cho nhân viên.

class BoxInspectionItem {
  const BoxInspectionItem({
    required this.id,
    required this.boxId,
    required this.boxCode,
    required this.status,
    required this.assignedToName,
    required this.instructions,
    this.rowCode = '',
    this.crabCodes = const [],
    this.dueAt,
    this.acceptedAt,
    this.completedAt,
    this.completedByName = '',
    this.resultNote = '',
    this.cancelledAt,
    this.cancelReason = '',
  });

  final String id;
  final String boxId;
  final String boxCode;

  /// "Assigned", "Completed" hoặc "Cancelled".
  final String status;
  final String assignedToName;
  final String instructions;
  final String rowCode;
  final List<String> crabCodes;
  final DateTime? dueAt;
  final DateTime? acceptedAt;
  final DateTime? completedAt;
  final String completedByName;
  final String resultNote;
  final DateTime? cancelledAt;
  final String cancelReason;

  bool get isOpen => status == 'Assigned';

  String statusLabel(DateTime now) => switch (status) {
        'Completed' => 'Đã xong',
        'Cancelled' => 'Đã hủy',
        _ when dueAt != null && dueAt!.isBefore(now) => 'Quá hạn',
        _ when acceptedAt != null => 'Đã nhận',
        _ => 'Chờ nhận',
      };

  factory BoxInspectionItem.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString() ?? '';
    // Máy chủ trả giờ UTC; chuỗi thiếu múi giờ cũng hiểu là UTC.
    DateTime? time(String key) {
      final value = text(key).trim();
      if (value.isEmpty) return null;
      final zoned = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(value)
          ? value
          : '${value}Z';
      return DateTime.tryParse(zoned)?.toLocal();
    }

    final crabs = json['crabCodes'];
    return BoxInspectionItem(
      id: text('id'),
      boxId: text('boxId'),
      boxCode: text('boxCode'),
      status: text('status'),
      assignedToName: text('assignedToName'),
      instructions: text('instructions'),
      rowCode: text('rowCode'),
      crabCodes: crabs is List ? [for (final c in crabs) '$c'] : const [],
      dueAt: time('dueAt'),
      acceptedAt: time('acceptedAt'),
      completedAt: time('completedAt'),
      completedByName: text('completedByName'),
      resultNote: text('resultNote'),
      cancelledAt: time('cancelledAt'),
      cancelReason: text('cancelReason'),
    );
  }
}
