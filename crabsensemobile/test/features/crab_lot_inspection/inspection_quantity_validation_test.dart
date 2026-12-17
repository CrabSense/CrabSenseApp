import 'package:crabsensemobile/features/crab_lot_inspection/domain/validators/crab_lot_inspection_validator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Live and dead counts accept zero and reject invalid values', () {
    for (final live in [true, false]) {
      expect(
        CrabLotInspectionValidator.validateCountField('0', live: live),
        isNull,
      );
      expect(
        CrabLotInspectionValidator.validateCountField('999', live: live),
        isNull,
      );
      for (final input in ['', '-1', '1.5', '1000']) {
        expect(
          CrabLotInspectionValidator.validateCountField(input, live: live),
          isNotNull,
        );
      }
    }
  });

  test('Combined count must be between 1 and 999', () {
    expect(CrabLotInspectionValidator.validateCountTotal(5, 3), isNull);
    expect(CrabLotInspectionValidator.validateCountTotal(0, 999), isNull);
    expect(CrabLotInspectionValidator.validateCountTotal(0, 0), isNotNull);
    expect(CrabLotInspectionValidator.validateCountTotal(999, 1), isNotNull);
  });

  test('Received count includes dead crabs and may differ from declaration', () {
    for (final received in [4, 5, 6]) {
      expect(CrabLotInspectionValidator.validateReceivedCounts(received, 1), isNull);
    }
    expect(CrabLotInspectionValidator.validateReceivedCounts(5, 4), isNull);
    expect(CrabLotInspectionValidator.validateReceivedCounts(5, 5), isNull);
    expect(CrabLotInspectionValidator.validateReceivedCounts(5, 6), isNotNull);
    expect(CrabLotInspectionValidator.validateReceivedCounts(0, 0), isNotNull);
    expect(CrabLotInspectionValidator.validateReceivedCounts(1000, 0), isNotNull);
  });
}
