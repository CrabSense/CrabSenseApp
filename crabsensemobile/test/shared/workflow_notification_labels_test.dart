import 'package:crabsensemobile/shared/services/workflow_notification_labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Giữ tiêu đề hết hạn và nhắc hạn thu hoạch', () {
    for (final label in ['Nhiệm vụ thu hoạch đã hết hạn', 'Hạn thu hoạch cua lột']) {
      expect(
        workflowNotificationTitle(
          typeCode: 'assignment_assigned',
          message: 'Box A01',
          title: label,
        ),
        label,
      );
    }
  });

  test('labels crab lot inspection assignments and reassignments', () {
    const message = 'Bạn được phân công kiểm tra lô cua. Mã lô: LOT-001.';
    expect(
      workflowNotificationTitle(
        typeCode: 'assignment_assigned',
        message: message,
        title: 'Assignment mới',
      ),
      'Yêu cầu kiểm tra lô cua',
    );
    expect(
      workflowNotificationTitle(
        typeCode: 'assignment_changed',
        message: message,
        title: 'Assignment mới',
      ),
      'Cập nhật phân công kiểm tra lô cua',
    );
  });

  test('keeps stocking and harvest labels distinct', () {
    expect(
      workflowNotificationTitle(
        typeCode: 'assignment_assigned',
        message: 'Bạn được phân công thả cua cho lô LOT-001.',
        title: 'Assignment mới',
      ),
      'Phân công thả cua vào hộp',
    );
    expect(
      workflowNotificationTitle(
        typeCode: 'assignment_assigned',
        message: 'Bạn được giao Assignment H-001.',
        title: 'Assignment mới',
      ),
      'Nhiệm vụ thu hoạch',
    );
  });
}
