import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/screens/harvest/outbound_snapshot.dart';

void main() {
  test('rejected outbound preserves originally requested barcodes', () {
    expect(outboundSnapshot('Shipment\n[FC snapshot] FC-A,FC-B'),
        ['FC-A', 'FC-B']);
    expect(outboundSnapshot('Legacy note'), isEmpty);
    expect(outboundSnapshot('[FC snapshot] FL-X'), isEmpty);
  });
}
