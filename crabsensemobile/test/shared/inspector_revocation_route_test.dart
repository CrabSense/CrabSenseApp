import 'package:flutter_test/flutter_test.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_route.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_labels.dart';

void main() {
  test('revoked inspection does not open an inaccessible task', () {
    final link = workflowNotificationLocation({
      'targetType': 'crab_lot_area_inspection_revoked',
      'targetId': '12345678-1234-1234-1234-123456789abc',
      'typeCode': 'assignment_changed',
      'body': 'Quyền kiểm tra lô LOT-123 đã được thu hồi.',
    });
    expect(link, '/work/inbound-tasks?notice=inspection-revoked');
    expect(workflowNotificationTitle(typeCode: 'assignment_changed',
      message: 'Quyền kiểm tra lô LOT-123 đã được thu hồi.',
      title: 'Thu hồi phân công kiểm tra lô cua', deepLink: link),
      'Thu hồi phân công kiểm tra lô cua');
  });
}
