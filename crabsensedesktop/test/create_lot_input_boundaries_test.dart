import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/utils/crab_lot_creation_validator.dart';
import 'package:crab_farm_monitor_desktop/utils/vietnamese_weight_input_formatter.dart';

void main() {
  test('Vietnamese kg boundaries and invalid separators', () {
    final validate = CrabLotCreationValidator.validateTotalKilograms;
    for (final value in ['0,001', '0,750', '1,2', '1.000', '1.234,567', '1,2340']) {
      expect(validate(value), isNull, reason: value);
    }
    for (final value in ['', '0', '-2', '0,0001', '1,2,3', '1.2', '1e3', 'NaN', 'Infinity', '1000000000']) {
      expect(validate(value), isNotNull, reason: value);
    }
  });
  test('Formatter groups digits and rejects malformed pasted separators', () {
    const formatter = VietnameseWeightInputFormatter();
    const empty = TextEditingValue();
    TextEditingValue value(String text) => TextEditingValue(text: text,
      selection: TextSelection.collapsed(offset: text.length));
    expect(formatter.formatEditUpdate(value('999'), value('9999')).text, '9.999');
    expect(formatter.formatEditUpdate(empty, value('1.2')).text, isEmpty);
    expect(formatter.formatEditUpdate(empty, value('1.234,567')).text, '1.234,567');
  });
  test('Reference is inclusive and hard limit is independent', () {
    final reference = CrabLotCreationValidator.squareApronReference;
    expect(reference(5, '0,750'), LotWeightReference.within);
    expect(reference(5, '1'), LotWeightReference.within);
    expect(reference(5, '1,2'), LotWeightReference.above);
    expect(CrabLotCreationValidator.validateTotalForQuantity(5, '25.000'), isNull);
    expect(CrabLotCreationValidator.validateTotalForQuantity(5, '25.001'), isNotNull);
  });
}
