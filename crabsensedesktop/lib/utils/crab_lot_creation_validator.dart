/// Input validation for WF-01 declared crab lot creation.
///
/// These checks improve client-side input handling. The Backend
/// remains authoritative for authorization, numeric normalization,
/// derived values, persistence and workflow state.
class CrabLotCreationValidator {
  CrabLotCreationValidator._();

  static const int maxQuantity = 2147483647;
  static const int maxNameLength = 128;

  static const double maxTotalWeightKg = 999999999.999;
  static const double maxIndividualWeightGram = 99999999.99;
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

  static String? validateName(String? raw) {
    final value = _text(raw);

    if (value.isEmpty) {
      return 'Vui lòng nhập tên lô.';
    }

    if (value.length > maxNameLength) {
      return 'Tên lô không được vượt quá 128 ký tự.';
    }

    return null;
  }

  static String? validateQuantity(String? raw) {
    final quantity = parseInteger(raw);

    if (quantity == null || quantity <= 0) {
      return 'Số lượng phải là số nguyên từ 1 đến 2.147.483.647.';
    }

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

  static String? validateTotalWeight(String? raw) {
    return _validateOptionalDecimal(
      raw,
      scale: 3,
      maximumUnits: '999999999999',
      zeroAsNull: true,
      fieldLabel: 'Tổng trọng lượng',
    );
  }

  static String? validateIndividualWeight(
    String? raw, {
    String fieldLabel = 'Trọng lượng',
  }) {
    return _validateOptionalDecimal(
      raw,
      scale: 2,
      maximumUnits: '9999999999',
      zeroAsNull: true,
      fieldLabel: fieldLabel,
    );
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

    final minValue = parseDecimal(minimum);
    final maxValue = parseDecimal(maximum);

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
