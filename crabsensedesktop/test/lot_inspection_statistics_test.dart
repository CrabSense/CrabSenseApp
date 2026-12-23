import 'package:flutter_test/flutter_test.dart';
import '../lib/utils/lot_inspection_statistics.dart';

Map<String, dynamic> row(String id, int actual, int dead, int? accepted,
        {String status = 'Accepted', String? disposition = 'Accepted'}) =>
    {
      'farmingAreaId': id,
      'actualQuantity': actual,
      'deadQuantity': dead,
      'acceptedLiveQuantity': accepted,
      'status': status,
      'disposition': disposition,
    };

void main() {
  test('rejected live crabs are not counted as dead', () {
    final stats = LotInspectionStatistics.fromReports(areaIds: [
      'a',
      'b'
    ], rows: [
      row('a', 10, 0, 10),
      row('b', 5, 0, 0, disposition: 'RejectArea'),
    ]);
    expect(stats.received, 15);
    expect(stats.dead, 0);
    expect(stats.eligible, 10);
    expect(stats.liveNotAccepted, 5);
  });
  test('actual deaths and rejected live crabs remain separate', () {
    final stats = LotInspectionStatistics.fromReports(areaIds: [
      'a',
      'b'
    ], rows: [
      row('a', 10, 0, 10),
      row('b', 5, 3, 0, disposition: 'RejectArea'),
    ]);
    expect(stats.dead, 3);
    expect(stats.liveNotAccepted, 2);
  });
  test('unreviewed reports do not establish eligible quantities', () {
    final stats = LotInspectionStatistics.fromReports(areaIds: [
      'a'
    ], rows: [
      row('a', 5, 1, null, status: 'Submitted', disposition: null),
    ]);
    expect(stats.received, 5);
    expect(stats.dead, 1);
    expect(stats.eligible, isNull);
    expect(stats.liveNotAccepted, isNull);
  });
  test('missing or duplicate areas cannot establish whole-lot totals', () {
    for (final rows in [
      [row('a', 5, 0, 5)],
      [row('a', 5, 0, 5), row('a', 5, 0, 5)]
    ]) {
      final stats =
          LotInspectionStatistics.fromReports(areaIds: ['a', 'b'], rows: rows);
      expect(stats.received, isNull);
      expect(stats.eligible, isNull);
    }
  });
}
