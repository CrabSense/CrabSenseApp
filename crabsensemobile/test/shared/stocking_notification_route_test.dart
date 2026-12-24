import 'package:crabsensemobile/shared/services/workflow_notification_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const lotId = '7fa49ef6-0fce-43ae-bea9-de2a2374e73c';

  test('Stocking push opens stocking by lot ID', () {
    final location = workflowNotificationLocation({
      'targetType': 'crab_lot_stocking',
      'targetId': lotId,
      'body': 'Bạn được phân công thả cua cho lô LOT-20261216-003.',
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/work/crab-lot-stocking');
    expect(uri.queryParameters['lotId'], lotId);
  });

  test('Shortfall approval opens the exact assignment from persisted notification data', () {
    const assignmentId = 'bf2c810a-ace0-467c-8b0d-2ac1a2867803';
    final location = workflowNotificationLocation({
      'targetType': 'crab_lot_stocking_assignment',
      'targetId': assignmentId,
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/work/crab-lot-stocking');
    expect(uri.queryParameters, {'assignmentId': assignmentId});
  });

  test('Older stocking history does not open inspection', () {
    final location = workflowNotificationLocation({
      'typeCode': 'assignment_assigned',
      'body': 'Bạn được phân công thả cua cho lô LOT-20261216-003.',
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/work/crab-lot-stocking');
    expect(uri.queryParameters['lotCode'], 'LOT-20261216-003');
  });

  test('Area inspection notification opens the inbound task', () {
    final location = workflowNotificationLocation({
      'targetType': 'crab_lot_area_inspection',
      'targetId': lotId,
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/work/inbound-tasks');
    expect(uri.queryParameters['areaTaskId'], lotId);
  });

  test('Inspection assignments still open inspection', () {
    final location = workflowNotificationLocation({
      'typeCode': 'assignment_assigned',
      'body': 'Bạn được phân công kiểm tra lô LOT-20261216-003.',
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/work/inbound-tasks');
    expect(uri.queryParameters['inspectionLotCode'], 'LOT-20261216-003');
  });
}
