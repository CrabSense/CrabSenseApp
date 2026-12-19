import 'package:crab_farm_monitor_desktop/phone_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('allow optional local or international phone numbers', () {
    for (final input in ['', '0912 345 678', '+84 912-345-678', '+12025550110']) {
      expect(validPhone(input), isTrue);
    }
    for (final input in ['123', '0912345abc', '+840912345678', '---']) {
      expect(validPhone(input), isFalse);
    }
  });
}
