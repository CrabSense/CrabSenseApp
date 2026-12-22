import 'package:crabsensemobile/features/notifications/data/models/notification_history_item_model.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('area recheck opens the assigned area task', () {
    const id = '7fa49ef6-0fce-43ae-bea9-de2a2374e73c';
    final item = NotificationHistoryItemModel.fromApi({
      'typeCode': 'crab_lot_inspection_report_rejected',
      'targetType': 'crab_lot_area_inspection',
      'targetId': id,
      'body': 'Quản lý yêu cầu kiểm tra lại.',
    });
    expect(Uri.parse(item.deepLink!).path, '/work/inbound-tasks');
    expect(Uri.parse(item.deepLink!).queryParameters['areaTaskId'], id);
  });

  test('opens rejected report by target ID', () {
    const id = '7fa49ef6-0fce-43ae-bea9-de2a2374e73c';
    final location = workflowNotificationLocation({
      'targetType': 'crab_lot_inspection_rejected',
      'targetId': id,
    });
    expect(Uri.parse(location!).queryParameters['lotId'], id);
    expect(Uri.parse(location).path, '/work/rejected-crab-inspection');
  });

  test('opens older rejected notifications by lot code', () {
    final location = rejectedInspectionLocation({
      'typeCode': 'crab_lot_inspection_report_rejected',
      'body': 'Báo cáo kiểm tra lô cua LOT-20261214-002 đã bị quản lý từ chối.',
    });
    expect(Uri.parse(location!).queryParameters['lotCode'], 'LOT-20261214-002');
  });

  test('does not redirect unrelated notifications', () {
    expect(rejectedInspectionLocation({'typeCode': 'system'}), isNull);
  });
}
