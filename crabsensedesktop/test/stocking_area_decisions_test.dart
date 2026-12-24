import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/utils/stocking_area_decisions.dart';

void main() {
  Map<String, dynamic> row(String id, String? decision, int? quantity) => {
        'farmingAreaId': id,
        'status': 'Accepted',
        'disposition': decision,
        'acceptedLiveQuantity': quantity,
      };
  test('rejected and partial areas use accepted counts', () {
    final d = StockingAreaDecisions.fromRows([
      row('a', 'Accepted', 5),
      row('b', 'RejectArea', 0),
      row('c', 'Partial', 3),
    ], expectedAreas: [
      'a',
      'b',
      'c'
    ]);
    expect(d.target('a', 5), 5);
    expect(d.target('b', 5), 0);
    expect(d.label('b'), 'Không tiếp nhận cua ở khu này');
    expect(d.target('c', 5), 3);
  });
  test('incomplete decisions prevent assignment', () {
    final d = StockingAreaDecisions.fromRows([row('a', 'Accepted', 5)],
        expectedAreas: ['a', 'b']);
    expect(d.target('a', 5), 0);
    final pending = StockingAreaDecisions.fromRows([row('a', null, null)]);
    expect(pending.target('a', 5), 0);
  });
  test('recorded decisions lock plan even when other areas are pending', () {
    expect(StockingAreaDecisions.fromRows([row('a', null, null)]).hasRecordedDecision, isFalse);
    expect(StockingAreaDecisions.fromRows([
      row('a', 'RejectArea', 0), row('b', null, null)
    ]).hasRecordedDecision, isTrue);
    expect(StockingAreaDecisions.fromRows([row('a', 'Accepted', 5)]).hasRecordedDecision, isTrue);
  });
  test('legacy lots without area inspections retain their plan', () {
    expect(StockingAreaDecisions.fromRows([]).target('a', 5), 5);
  });
}
