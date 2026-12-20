import 'package:flutter/services.dart';

/// Formats weights with dots for thousands and a comma for decimals.
class VietnameseWeightInputFormatter extends TextInputFormatter {
  const VietnameseWeightInputFormatter();

  static String _group(String raw) {
    final sign = raw.startsWith('-') ? '-' : '';
    final unsigned = sign.isEmpty ? raw : raw.substring(1);
    final parts = unsigned.split(',');
    final whole = parts.first.replaceAll('.', '');
    final grouped = whole.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return '$sign$grouped${parts.length > 1 ? ',${parts[1]}' : ''}';
  }

  static String fromNumber(num? value, {int decimals = 2}) {
    if (value == null) return '';
    var raw = value.toStringAsFixed(decimals);
    if (raw.contains('.')) {
      raw = raw.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return _group(raw.replaceAll('.', ','));
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final input = newValue.text;
    if (!RegExp(r'^-?[\d.]*,?\d*$').hasMatch(input)) return oldValue;
    final addedDot = '.'.allMatches(input).length > '.'.allMatches(oldValue.text).length;
    final pasted = input.length > oldValue.text.length + 1;
    if ((addedDot || pasted) && input.contains('.') &&
        !RegExp(r'^-?(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]*)?$').hasMatch(input)) {
      return oldValue;
    }
    final cursor = newValue.selection.extentOffset;
    final significantBefore = cursor < 0
        ? input.replaceAll('.', '').length
        : input.substring(0, cursor.clamp(0, input.length)).replaceAll('.', '').length;
    final formatted = _group(input);
    var offset = 0;
    var significant = 0;
    while (offset < formatted.length && significant < significantBefore) {
      if (formatted[offset] != '.') significant++;
      offset++;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
