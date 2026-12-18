import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/utils/crab_lot_creation_validator.dart';
import 'package:crab_farm_monitor_desktop/utils/vietnamese_weight_input_formatter.dart';

void main() {
  test('kg input converts to whole grams without losing precision', () {
    expect(CrabLotCreationValidator.kilogramsToGramsText('1'), '1000');
    expect(CrabLotCreationValidator.kilogramsToGramsText('1,234'), '1234');
    expect(
        CrabLotCreationValidator.kilogramsToGramsText('1.000,005'), '1000005');
    expect(CrabLotCreationValidator.kilogramsToGramsText('0,001'), '1');
    expect(CrabLotCreationValidator.kilogramsToGramsText('1,2345'), isNull);
    expect(CrabLotCreationValidator.validateTotalKilograms('0'), isNotNull);
    expect(CrabLotCreationValidator.validateTotalKilograms('-1'), isNotNull);
    expect(CrabLotCreationValidator.validateTotalKilograms('4.996'), isNotNull);
    expect(CrabLotCreationValidator.validateTotalKilograms('1,234'), isNull);
    expect(
        VietnameseWeightInputFormatter.fromNumber(1.234, decimals: 3), '1,234');
  });

  test('quantity and per-crab bounds still use grams', () {
    final grams = CrabLotCreationValidator.kilogramsToGramsText('1')!;
    expect(CrabLotCreationValidator.validateTotalForQuantity(5, grams), isNull);
    expect(
        CrabLotCreationValidator.validateWeightConsistency(
            5, grams, '150', '250'),
        isNull);
    expect(
        CrabLotCreationValidator.validateWeightConsistency(
            5, grams, '250', '300'),
        isNotNull);
    expect(CrabLotCreationValidator.validateTotalForQuantity(1, grams), isNull);
    expect(CrabLotCreationValidator.validateTotalForQuantity(1, '5001'),
        isNotNull);
  });
}
