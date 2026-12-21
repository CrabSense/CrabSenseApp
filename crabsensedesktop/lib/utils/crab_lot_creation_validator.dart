/// Input validation for WF-01 declared crab lot creation.
///
/// These checks improve client-side input handling. The Backend
/// remains authoritative for authorization, numeric normalization,
/// derived values, persistence and workflow state.
enum LotWeightReference { below, within, above }

class CrabLotCreationValidator {
  CrabLotCreationValidator._();

  static const int maxQuantity = 2147483647; // Int32 API limit
  static const int maxNameLength = 128;

  static const double maxIndividualWeightGram = 1000;
  static const double maxCostVnd = 999999999999.99;

  static const Set<String> supportedConditions = {
    'Good',
    'Average',
    'Problem',
  };

  static final RegExp _integerPattern = RegExp(r'^[0-9]+$');

  static final RegExp _decimalPattern =
      RegExp(r'^[+-]?(?:[0-9]+(?:[.,][0-9]*)?|[.,][0-9]+)$');

  static String _text(String? raw) => raw?.trim() ?? '';

  /// Accepts digits only, without rounding fractional quantities.
  static int? parseInteger(String? raw) {
    final value = _text(raw);

    if (!_integerPattern.hasMatch(value)) {
      return null;
    }

    final parsed = int.tryParse(value);

    if (parsed == null || parsed < 0 || parsed > maxQuantity) {
      return null;
    }

    return parsed;
  }

  /// Accepts a plain finite decimal with either decimal separator.
  ///
  /// Thousands separators and scientific notation are not supported.
  /// Blank and malformed input both return null; callers must validate
  /// nonblank fields before constructing a request.
  static double? parseDecimal(String? raw) {
    final value = _text(raw);

    if (!_decimalPattern.hasMatch(value)) {
      return null;
    }

    final parsed = double.tryParse(value.replaceAll(',', '.'));

    if (parsed == null || !parsed.isFinite) {
      return null;
    }

    return parsed;
  }

  static String? _weightDecimal(String? raw) =>
      raw?.replaceAll('.', '').replaceAll(',', '.');

  static double? parseWeightDecimal(String? raw) =>
      parseDecimal(_weightDecimal(raw));

  static bool _hasControl(String? raw) =>
      RegExp(r'[\x00-\x1F\x7F-\x9F]').hasMatch(raw ?? '');

  static String? validateName(String? raw) {
    if (_hasControl(raw)) return 'Tên lô không được chứa ký tự điều khiển.';
    final value = _text(raw);

    if (value.isEmpty) {
      return 'Vui lòng nhập tên lô.';
    }

    if (value.length > maxNameLength) {
      return 'Tên lô không được vượt quá 128 ký tự.';
    }

    return null;
  }

  static String? validateSupplier(String? raw) {
    if (_hasControl(raw)) return 'Nhà cung cấp không được chứa ký tự điều khiển.';
    final value = _text(raw);
    if (value.isEmpty) return 'Vui lòng nhập nhà cung cấp.';
    if (value.length > maxNameLength) {
      return 'Tên nhà cung cấp không được vượt quá 128 ký tự.';
    }
    return null;
  }

  static String? validateQuantity(String? raw) {
    final value = _text(raw);
    if (value.isEmpty) return 'Vui lòng nhập số lượng cua.';
    if (!_integerPattern.hasMatch(value)) {
      return 'Số lượng cua phải là số nguyên dương.';
    }
    final quantity = int.tryParse(value);
    if (quantity == null || quantity > maxQuantity) {
      return 'Số lượng cua vượt giới hạn dữ liệu.';
    }
    if (quantity <= 0) return 'Số lượng cua phải lớn hơn 0.';
    return null;
  }

  static String? validateDeadOnArrival(
    String? raw,
    int quantity,
  ) {
    if (_text(raw).isEmpty) {
      return null;
    }

    final dead = parseInteger(raw);

    if (dead == null) {
      return 'Số cua chết phải là số nguyên không âm.';
    }

    if (dead > quantity) {
      return 'Số cua chết không được lớn hơn số lượng nhập.';
    }

    return null;
  }

  /// Converts a validated nonnegative decimal to exact scaled units,
  /// applying midpoint rounding away from zero without binary
  /// floating-point multiplication.
  static BigInt _roundedUnits(String raw, int scale) {
    var normalized = raw.trim().replaceAll(',', '.');

    if (normalized.startsWith('+')) {
      normalized = normalized.substring(1);
    }

    final parts = normalized.split('.');
    final whole = parts.first.isEmpty ? '0' : parts.first;
    final fraction = parts.length == 2 ? parts[1] : '';

    final padded = fraction.padRight(scale, '0');
    final kept = padded.substring(0, scale);

    var units = BigInt.parse('$whole$kept');

    if (fraction.length > scale && int.parse(fraction[scale]) >= 5) {
      units += BigInt.one;
    }

    return units;
  }

  static String? _validateOptionalDecimal(
    String? raw, {
    required int scale,
    required String maximumUnits,
    required bool zeroAsNull,
    required String fieldLabel,
  }) {
    final value = _text(raw);

    if (value.isEmpty) {
      return null;
    }

    final parsed = parseDecimal(value);

    if (parsed == null) {
      return '$fieldLabel không hợp lệ.';
    }

    // Reject negative nonzero decimal strings even if their floating
    // representation underflows to negative zero.
    final negativeNonzero =
        value.startsWith('-') && RegExp(r'[1-9]').hasMatch(value);

    if (parsed < 0 || negativeNonzero) {
      return '$fieldLabel không được âm.';
    }

    final unsigned = value.startsWith('-') ? value.substring(1) : value;

    final units = _roundedUnits(unsigned, scale);
    final maximum = BigInt.parse(maximumUnits);

    if (units > maximum) {
      return '$fieldLabel vượt quá giới hạn cho phép.';
    }

    final positive = RegExp(r'[1-9]').hasMatch(unsigned);

    if (zeroAsNull && positive && units == BigInt.zero) {
      return '$fieldLabel nhỏ hơn độ chính xác được hỗ trợ.';
    }

    return null;
  }

  /// Converts Vietnamese kg input to whole grams for the existing lot rules.
  /// The form uses dots for grouping and a comma for decimals.
  static String? kilogramsToGramsText(String? raw) {
    final value = _text(raw);
    if (!RegExp(r'^-?(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]*)?$').hasMatch(value)) return null;
    final normalized = value.replaceAll('.', '');
    final parts = normalized.split(',');
    final whole = parts.first;
    var fraction = parts.length > 1 ? parts[1] : '';
    if (fraction.length > 3) {
      if (fraction.substring(3).contains(RegExp(r'[1-9]'))) return null;
      fraction = fraction.substring(0, 3);
    }
    final negative = whole.startsWith('-');
    final digits = negative ? whole.substring(1) : whole;
    if (digits.isEmpty) return null;
    final grams = BigInt.parse(digits) * BigInt.from(1000) +
        BigInt.parse(fraction.padRight(3, '0'));
    return '${negative ? '-' : ''}$grams';
  }

  /// Reference range for square-apron crabs, in grams per crab.
  static LotWeightReference? squareApronReference(int quantity, String kg) {
    if (quantity <= 0 || quantity > maxQuantity) return null;
    final gramsText = kilogramsToGramsText(kg);
    final grams = gramsText == null ? null : BigInt.tryParse(gramsText);
    if (grams == null || grams <= BigInt.zero) return null;
    final count = BigInt.from(quantity);
    if (grams < count * BigInt.from(150)) return LotWeightReference.below;
    if (grams > count * BigInt.from(200)) return LotWeightReference.above;
    return LotWeightReference.within;
  }

  static String? validateTotalKilograms(String? raw) {
    final grams = kilogramsToGramsText(raw);
    if (grams == null) {
      return 'Nhập kg hợp lệ, tối đa 3 chữ số thập phân.';
    }
    return validateTotalWeight(grams);
  }

  static String? validateTotalWeight(String? raw) {
    if (_text(raw).isNotEmpty && !RegExp(r'^[+-]?(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]*)?$').hasMatch(_text(raw))) {
      return 'Tổng trọng lượng không hợp lệ.';
    }
    final normalized = _weightDecimal(raw);
    if (_text(raw).isEmpty || parseDecimal(normalized) == 0) {
      return 'Tổng trọng lượng phải lớn hơn 0.';
    }
    return _validateOptionalDecimal(
      normalized,
      scale: 0,
      maximumUnits: '999999999999',
      zeroAsNull: true,
      fieldLabel: 'Tổng trọng lượng',
    );
  }

  static String? validateIndividualWeight(
    String? raw, {
    String fieldLabel = 'Trọng lượng',
  }) {
    if (_text(raw).isNotEmpty && !RegExp(r'^[+-]?(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]*)?$').hasMatch(_text(raw))) {
      return '$fieldLabel không hợp lệ.';
    }
    final normalized = _weightDecimal(raw);
    final fraction = (raw ?? '').trim().split(',');
    if (fraction.length == 2 && fraction[1].length > 2 &&
        RegExp(r'[1-9]').hasMatch(fraction[1].substring(2))) {
      return '$fieldLabel chỉ hỗ trợ tối đa 2 chữ số thập phân.';
    }
    final grams = parseDecimal(normalized);
    if (grams != null && grams > maxIndividualWeightGram) {
      return '$fieldLabel không được vượt 1.000 g/con.';
    }
    if (_text(raw).isNotEmpty && parseDecimal(normalized) == 0) {
      return '$fieldLabel phải lớn hơn 0 hoặc để trống.';
    }
    return _validateOptionalDecimal(
      normalized,
      scale: 2,
      maximumUnits: '100000',
      zeroAsNull: true,
      fieldLabel: fieldLabel,
    );
  }

  static String? validateTotalForQuantity(int quantity, String totalGrams) {
    if (quantity <= 0 || validateTotalWeight(totalGrams) != null) return null;
    final grams = parseWeightDecimal(totalGrams)!;
    if (grams > quantity * maxIndividualWeightGram) {
      return 'Tổng trọng lượng không được vượt 1.000 g × số lượng cua.';
    }
    return null;
  }

  /// Checks the average against each supplied bound using the precision
  /// supported by the backend (whole grams and hundredths of a gram).
  static String? validateWeightConsistency(
    int quantity,
    String totalGrams,
    String minimum,
    String maximum,
  ) {
    if (quantity <= 0 ||
        validateTotalWeight(totalGrams) != null ||
        validateWeightRange(minimum, maximum) != null) {
      return null;
    }
    final totalHundredths =
        BigInt.from(parseWeightDecimal(totalGrams)!.round()) * BigInt.from(100);
    final min = parseWeightDecimal(minimum);
    final max = parseWeightDecimal(maximum);
    final minHundredths = min == null ? null : (min * 100).round();
    final maxHundredths = max == null ? null : (max * 100).round();
    if (minHundredths != null &&
        totalHundredths < BigInt.from(quantity) * BigInt.from(minHundredths)) {
      return 'Trọng lượng trung bình thấp hơn mức tối thiểu.';
    }
    if (maxHundredths != null &&
        totalHundredths > BigInt.from(quantity) * BigInt.from(maxHundredths)) {
      return 'Trọng lượng trung bình cao hơn mức tối đa.';
    }
    return null;
  }

  /// Compares original decimal values, before storage rounding,
  /// consistently with the Backend minimum/maximum weight rule.
  static String? validateWeightRange(
    String? minimum,
    String? maximum,
  ) {
    final minError = validateIndividualWeight(
      minimum,
      fieldLabel: 'Trọng lượng tối thiểu',
    );

    if (minError != null) {
      return minError;
    }

    final maxError = validateIndividualWeight(
      maximum,
      fieldLabel: 'Trọng lượng tối đa',
    );

    if (maxError != null) {
      return maxError;
    }

    final minValue = parseWeightDecimal(minimum);
    final maxValue = parseWeightDecimal(maximum);

    if (minValue != null &&
        maxValue != null &&
        minValue > 0 &&
        maxValue > 0 &&
        minValue > maxValue) {
      return 'Trọng lượng tối thiểu không được lớn hơn tối đa.';
    }

    return null;
  }

  static String? validateCost(
    String? raw, {
    String fieldLabel = 'Chi phí',
  }) {
    return _validateOptionalDecimal(
      raw,
      scale: 2,
      maximumUnits: '99999999999999',
      zeroAsNull: false,
      fieldLabel: fieldLabel,
    );
  }

  static String? validateCondition(String? raw) {
    final value = _text(raw);

    if (value.isEmpty || supportedConditions.contains(value)) {
      return null;
    }

    return 'Tình trạng khai báo không hợp lệ.';
  }
}
