import 'package:flutter_test/flutter_test.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_route.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_labels.dart';

void main() {
  test('stored inspection links cannot reopen a retired form', () {
    for (final link in [
      '/work/crab-lot-inspection?lotCode=LOT-20261228-001',
      '/work/inbound-tasks?areaTaskId=old-task',
      '/work/inbound-tasks?inspectionLotCode=LOT-20261228-001',
    ]) {
      expect(workflowNotificationLocation({'deepLink': link}), '/work/inbound-tasks');
    }
    expect(redirectRetiredInspectionLink('/work/rejected-crab-inspection?lotId=1'), isNull);
  });
  test('old inspection assignments open the stocking inbox', () {
    for (final data in [
      {'targetType': 'crab_lot_area_inspection', 'targetId': '00000000-0000-0000-0000-000000000001'},
      {'typeCode': 'assignment_assigned', 'body': 'Yêu cầu kiểm tra lô cua LOT-20261228-001'},
    ]) {
      expect(workflowNotificationLocation(data), '/work/inbound-tasks');
    }
  });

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
