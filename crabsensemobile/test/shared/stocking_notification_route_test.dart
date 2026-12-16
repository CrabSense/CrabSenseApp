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

  test('Older stocking history does not open inspection', () {
    final location = workflowNotificationLocation({
      'typeCode': 'assignment_assigned',
      'body': 'Bạn được phân công thả cua cho lô LOT-20261216-003.',
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/work/crab-lot-stocking');
    expect(uri.queryParameters['lotCode'], 'LOT-20261216-003');
  });

  test('Inspection assignments still open inspection', () {
    final location = workflowNotificationLocation({
      'typeCode': 'assignment_assigned',
      'body': 'Bạn được phân công kiểm tra lô LOT-20261216-003.',
    });
    expect(Uri.parse(location!).path, '/work/crab-lot-inspection');
  });
}
