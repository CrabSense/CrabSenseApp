// Dùng cùng đích cho lịch sử, thông báo đẩy và thông báo cục bộ.
String? workflowNotificationLocation(Map<dynamic, dynamic> data) {
  String value(String camel, String pascal) =>
      (data[camel] ?? data[pascal] ?? '').toString();
  final id = value('targetId', 'TargetId');
  final areaId = value('targetAreaId', 'TargetAreaId');
  if (id.isEmpty || areaId.isEmpty) return null;
  final path = switch (value('targetType', 'TargetType')) {
    'harvest_assignment' => '/work/harvest-assignment',
    'frozen_inbound' => '/work/frozen-inbound',
    'frozen_outbound' => '/work/frozen-outbound',
    _ => null,
  };
  if (path == null) return null;
  return Uri(path: path, queryParameters: {'id': id, 'areaId': areaId}).toString();
}
