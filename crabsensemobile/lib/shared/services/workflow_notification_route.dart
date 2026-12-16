/// Resolves a rejected inspection notification to its read-only report.
String? rejectedInspectionLocation(Map<dynamic, dynamic> data) {
  final type = (data['typeCode'] ?? data['TypeCode'] ?? '').toString();
  final targetType = (data['targetType'] ?? data['TargetType'] ?? '').toString();
  if (type != 'crab_lot_inspection_report_rejected' &&
      targetType != 'crab_lot_inspection_rejected') return null;

  final id = (data['targetId'] ?? data['TargetId'] ?? '').toString();
  if (targetType == 'crab_lot_inspection_rejected' &&
      RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
    return Uri(path: '/work/rejected-crab-inspection',
        queryParameters: {'lotId': id}).toString();
  }

  // Older notifications contain only the lot code in the message.
  final body = (data['body'] ?? data['Body'] ?? data['message'] ?? '').toString();
  final code = RegExp(r'\bLOT-[A-Za-z0-9_-]+', caseSensitive: false)
      .firstMatch(body)?.group(0);
  if (code == null) return null;
  return Uri(path: '/work/rejected-crab-inspection',
      queryParameters: {'lotCode': code}).toString();
}

/// Opens an assigned inspection directly from the staff notification.
/// Assignment notifications currently carry the lot code in their body.
String? assignedInspectionLocation(Map<dynamic, dynamic> data) {
  final type =
      (data['typeCode'] ?? data['TypeCode'] ?? data['type'] ?? data['Type'] ?? '')
          .toString();
  if (type != 'assignment_assigned' && type != 'assignment_changed') {
    return null;
  }

  final explicit = (data['deepLink'] ?? data['DeepLink'] ?? '').toString();
  if (explicit.startsWith('/work/crab-lot-inspection')) return explicit;

  final body = (data['body'] ?? data['Body'] ?? data['message'] ?? '').toString();
  final tokenLotCode = (data['lotCode'] ?? data['LotCode'] ?? '').toString();
  final code = tokenLotCode.isNotEmpty
      ? tokenLotCode
      : RegExp(
    r'(?:Mã lô|Lot code):\s*([A-Za-z0-9_-]+)',
    caseSensitive: false,
  ).firstMatch(body)?.group(1) ??
      RegExp(r'\bLOT-[A-Za-z0-9_-]+', caseSensitive: false)
          .firstMatch(body)
          ?.group(0);
  if (code == null) return null;

  return Uri(
    path: '/work/crab-lot-inspection',
    queryParameters: {'lotCode': code},
  ).toString();
}

// Dùng cùng đích cho lịch sử, thông báo đẩy và thông báo cục bộ.
String? workflowNotificationLocation(Map<dynamic, dynamic> data) {
  final rejected = rejectedInspectionLocation(data);
  if (rejected != null) return rejected;
  final assignedInspection = assignedInspectionLocation(data);
  if (assignedInspection != null) return assignedInspection;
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
