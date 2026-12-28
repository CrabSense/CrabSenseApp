import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_multi_area_section.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'splits accepted crabs proportionally and distributes rounding remainder',
      () {
    expect(suggestStockingAllocation({'a': 39, 'b': 47, 'c': 42}, 14),
        {'a': 4, 'b': 5, 'c': 5});
    expect(suggestStockingAllocation({'b': 5, 'a': 5, 'c': 0}, 1),
        {'a': 1, 'b': 0, 'c': 0});
  });

  test('uses all available boxes when target matches capacity', () {
    expect(suggestStockingAllocation({'a': 2, 'b': 0, 'c': 4}, 6),
        {'a': 2, 'b': 0, 'c': 4});
  });

  test('returns no suggestion when capacity cannot support the target', () {
    expect(suggestStockingAllocation({'a': 2, 'b': 3}, 6), isNull);
    expect(suggestStockingAllocation({'a': 0, 'b': 0}, 1), isNull);
    expect(suggestStockingAllocation({'a': 2, 'b': 3}, 0), isNull);
  });
}
