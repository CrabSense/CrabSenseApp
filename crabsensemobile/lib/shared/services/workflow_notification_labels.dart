/// Labels for assignment notifications that share the same event type.
String workflowNotificationTitle({
  required String? typeCode,
  required String message,
  required String title,
  String? deepLink,
}) {
  // Giữ tiêu đề nhắc hạn từ máy chủ, tránh hiển thị như một lần giao việc mới.
  if (typeCode == 'assignment_assigned' &&
      (title == 'Nhiệm vụ thu hoạch đã hết hạn' || title == 'Hạn thu hoạch cua lột')) {
    return title;
  }
  if (deepLink?.contains('notice=inspection-revoked') ?? false) {
    return 'Thu hồi phân công kiểm tra lô cua';
  }
  final body = message.toLowerCase();
  if ((deepLink?.startsWith('/work/crab-lot-stocking') ?? false) ||
      body.contains('phân công thả cua')) {
    return 'Phân công thả cua vào hộp';
  }
  if (typeCode == 'assignment_assigned' || typeCode == 'assignment_changed') {
    if ((deepLink?.startsWith('/work/crab-lot-inspection') ?? false) ||
        body.contains('phân công kiểm tra lô cua')) {
      return typeCode == 'assignment_changed'
          ? 'Cập nhật phân công kiểm tra lô cua'
          : 'Yêu cầu kiểm tra lô cua';
    }
  }
  return switch (typeCode) {
    'assignment_assigned' => 'Nhiệm vụ thu hoạch',
    'assignment_changed' => 'Phân công kiểm tra đã cập nhật',
    'assignment_completed' => 'Đã hoàn thành kiểm tra',
    _ => title,
  };
}
