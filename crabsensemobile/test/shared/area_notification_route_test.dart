import 'package:flutter_test/flutter_test.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_route.dart';

void main() {
  test('area inspection target opens the assigned task', () {
    const id = '12345678-1234-1234-1234-123456789abc';
    final location = workflowNotificationLocation({
      'targetType': 'crab_lot_area_inspection',
      'targetId': id,
      'typeCode': 'assignment_assigned',
      'body': 'Bạn được phân công kiểm tra lô cua LOT-123.',
    });
    final uri = Uri.parse(location!);
    expect(uri.path, '/work/area-inspection');
    expect(uri.queryParameters['taskId'], id);
  });

  test('invalid area target does not produce an area task link', () {
    final location = workflowNotificationLocation({
      'targetType': 'crab_lot_area_inspection',
      'targetId': 'invalid',
    });
    expect(location, isNull);
  });
}
