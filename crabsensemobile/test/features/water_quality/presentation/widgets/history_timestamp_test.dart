import 'package:crabsensemobile/features/water_quality/presentation/widgets/scoped_history_chart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('history crosses midnight in Vietnam independently of client timezone', () {
    expect(historyTimestamp(DateTime.utc(2026, 12, 31, 16, 59, 59)),
        '31/12 23:59:59 UTC+7');
    expect(historyTimestamp(DateTime.parse('2026-12-31T18:00:00+01:00')),
        '01/01 00:00:00 UTC+7');
  });
}
