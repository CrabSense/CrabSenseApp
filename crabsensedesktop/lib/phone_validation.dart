bool validPhone(String? value) {
  final raw = value?.trim() ?? '';
  if (raw.isEmpty) return true;
  final number = raw.replaceAll(RegExp(r'[ .-]'), '');
  return RegExp(
    r'^(?:0[1-9][0-9]{8,9}|\+84[1-9][0-9]{8,9}|\+(?!84)[1-9][0-9]{7,14})$',
  ).hasMatch(number);
}
