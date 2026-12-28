import 'package:crabsensemobile/features/harvest/presentation/utils/harvest_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Dùng ngày Việt Nam khi UTC vẫn ở tháng trước', () {
    final now = DateTime.utc(2026, 12, 31, 17, 10);
    expect(harvestTimeOnVietnamDay(now, 0, 5),
        DateTime.utc(2026, 12, 31, 17, 5));
    expect(harvestTimeOnVietnamDay(now, 23, 55).isAfter(now), isTrue);
    expect(harvestTimeOnVietnamDay(now, 0, 10).isAfter(now), isFalse);
  });
}
