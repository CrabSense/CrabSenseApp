/// Opens the stocking assignment, including older notifications with only a lot code.
String? assignedStockingLocation(Map<dynamic, dynamic> data) {
  final targetType =
      (data['targetType'] ?? data['TargetType'] ?? data['resourceType'] ?? '')
          .toString();
  final type = (data['typeCode'] ?? data['TypeCode'] ?? '').toString();
  final body = (data['body'] ?? data['Body'] ?? data['message'] ?? '')
      .toString();
  final isLegacyAssignment =
      (type == 'assignment_assigned' || type == 'assignment_changed') &&
      body.toLowerCase().contains('phân công thả cua');
  if (targetType == 'crab_lot_stocking_assignment') {
    final assignmentId = (data['targetId'] ?? data['TargetId'] ??
        data['assignmentId'] ?? '').toString();
    if (!RegExp(r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$')
        .hasMatch(assignmentId)) return null;
    return Uri(path: '/work/crab-lot-stocking',
        queryParameters: {'assignmentId': assignmentId}).toString();
  }
  if (targetType != 'crab_lot_stocking' && !isLegacyAssignment) return null;

  final id = (data['targetId'] ?? data['TargetId'] ?? '').toString();
  final code = RegExp(
    r'\bLOT-[A-Za-z0-9_-]+',
    caseSensitive: false,
  ).firstMatch(body)?.group(0);
  if (RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(id)) {
    return Uri(
      path: '/work/crab-lot-stocking',
      queryParameters: {'lotId': id},
    ).toString();
  }
  if (code == null) return null;
  return Uri(
    path: '/work/crab-lot-stocking',
    queryParameters: {'lotCode': code},
  ).toString();
}

/// Resolves a rejected inspection notification to its read-only report.
String? rejectedInspectionLocation(Map<dynamic, dynamic> data) {
  final type = (data['typeCode'] ?? data['TypeCode'] ?? '').toString();
  final targetType = (data['targetType'] ?? data['TargetType'] ?? '')
      .toString();
  if (type != 'crab_lot_inspection_report_rejected' &&
      targetType != 'crab_lot_inspection_rejected')
    return null;

  final id = (data['targetId'] ?? data['TargetId'] ?? '').toString();
  if (targetType == 'crab_lot_inspection_rejected' &&
      RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
    return Uri(
      path: '/work/rejected-crab-inspection',
      queryParameters: {'lotId': id},
    ).toString();
  }

  // Older notifications contain only the lot code in the message.
  final body = (data['body'] ?? data['Body'] ?? data['message'] ?? '')
      .toString();
  final code = RegExp(
    r'\bLOT-[A-Za-z0-9_-]+',
    caseSensitive: false,
  ).firstMatch(body)?.group(0);
  if (code == null) return null;
  return Uri(
    path: '/work/rejected-crab-inspection',
    queryParameters: {'lotCode': code},
  ).toString();
}

/// Redirects a retired inspection destination to the staff stocking inbox.
String? redirectRetiredInspectionLink(String? link) {
  if (link == null) return null;
  final uri = Uri.tryParse(link);
  if (uri == null) return null;
  if (uri.path == '/work/crab-lot-inspection' ||
      (uri.path == '/work/inbound-tasks' &&
          (uri.queryParameters.containsKey('areaTaskId') ||
              uri.queryParameters.containsKey('inspectionLotCode')))) {
    return '/work/inbound-tasks';
  }
  return null;
}

/// Resolves older staff assignment notifications to the stocking inbox.
/// Assignment notifications currently carry the lot code in their body.
String? assignedInspectionLocation(Map<dynamic, dynamic> data) {
  final type =
      (data['typeCode'] ??
              data['TypeCode'] ??
              data['type'] ??
              data['Type'] ??
              '')
          .toString();
  if (type != 'assignment_assigned' && type != 'assignment_changed') {
    return null;
  }

  final explicit = (data['deepLink'] ?? data['DeepLink'] ?? '').toString();
  final retired = redirectRetiredInspectionLink(explicit);
  if (retired != null) return retired;

  final body = (data['body'] ?? data['Body'] ?? data['message'] ?? '')
      .toString();
  final tokenLotCode = (data['lotCode'] ?? data['LotCode'] ?? '').toString();
  final code = tokenLotCode.isNotEmpty
      ? tokenLotCode
      : RegExp(
              r'(?:Mã lô|Lot code):\s*([A-Za-z0-9_-]+)',
              caseSensitive: false,
            ).firstMatch(body)?.group(1) ??
            RegExp(
              r'\bLOT-[A-Za-z0-9_-]+',
              caseSensitive: false,
            ).firstMatch(body)?.group(0);
  if (code == null) return null;

  return '/work/inbound-tasks';
}

// Dùng cùng đích cho lịch sử, thông báo đẩy và thông báo cục bộ.
String? workflowNotificationLocation(Map<dynamic, dynamic> data) {
  final targetType = (data['targetType'] ?? data['TargetType'] ?? '')
      .toString();
  if (targetType == 'crab_lot_area_inspection_revoked') {
    return '/work/inbound-tasks?notice=inspection-revoked';
  }
  if (targetType == 'crab_lot_area_inspection') {
    return '/work/inbound-tasks';
  }
  final rejected = rejectedInspectionLocation(data);
  if (rejected != null) return rejected;
  final stocking = assignedStockingLocation(data);
  if (stocking != null) return stocking;
  final retired = redirectRetiredInspectionLink(
    (data['deepLink'] ?? data['DeepLink'])?.toString(),
  );
  if (retired != null) return retired;
  final assignedInspection = assignedInspectionLocation(data);
  if (assignedInspection != null) return assignedInspection;
  String value(String camel, String pascal) =>
      (data[camel] ?? data[pascal] ?? '').toString();
  final id = value('targetId', 'TargetId');
  final areaId = value('targetAreaId', 'TargetAreaId');
  if (id.isEmpty || areaId.isEmpty) return null;
  final target = value('targetType', 'TargetType');
  final dispatch = const {
    'frozen_dispatch_assigned',
    'frozen_dispatch_rescheduled',
    'frozen_dispatch_upcoming',
    'frozen_dispatch_overdue',
  }.contains(target);
  final path = dispatch ? '/work/frozen-outbound' : switch (target) {
    'harvest_assignment' => '/work/harvest-assignment',
    'frozen_inbound' => '/work/frozen-inbound',
    'frozen_outbound' => '/work/frozen-outbound',
    _ => null,
  };
  if (path == null) return null;
  return Uri(
    path: path,
    queryParameters: {'id': id, 'areaId': areaId,
      if (dispatch) 'dispatch': '1'},
  ).toString();
}
