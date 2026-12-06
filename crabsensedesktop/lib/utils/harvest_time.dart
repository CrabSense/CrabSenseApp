/// Mốc thời gian từ API kho và nhiệm vụ được đọc theo UTC nếu thiếu múi giờ.
/// Trường chỉ có ngày được định dạng riêng để giữ đúng ngày nghiệp vụ.
DateTime? parseHarvestInstant(Object? value) {
  if (value is DateTime) return value.toUtc();
  final raw = value?.toString().trim() ?? '';
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}').hasMatch(raw)) {
    return null;
  }
  final zone = RegExp(r'(?:Z|[+-]\d{2}(?::?\d{2})?)$', caseSensitive: false);
  return DateTime.tryParse(zone.hasMatch(raw) ? raw : '${raw}Z')?.toUtc();
}

DateTime _vietnamClock(DateTime value) =>
    value.toUtc().add(const Duration(hours: 7));

DateTime _calendarDay(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

/// Ngày nghiệp vụ tại Việt Nam, dùng chung cho lọc và hiển thị.
DateTime harvestVietnamCalendarDay(DateTime value) =>
    _calendarDay(_vietnamClock(value));

String _two(int value) => value.toString().padLeft(2, '0');

String harvestCalendarDate(DateTime value) =>
    '${_two(value.day)}/${_two(value.month)}/${value.year}';

int harvestDaysRemaining(DateTime date, {DateTime? now}) =>
    _calendarDay(date)
        .difference(harvestVietnamCalendarDay(now ?? DateTime.now()))
        .inDays;

String formatHarvestInstant(Object? value, {bool relative = false, DateTime? now}) {
  final instant = parseHarvestInstant(value);
  if (instant == null) return '—';
  final local = _vietnamClock(instant);
  final time = '${_two(local.hour)}:${_two(local.minute)}';
  if (relative) {
    final days = harvestDaysRemaining(local, now: now);
    if (days == 0) return 'Hôm nay, $time';
    if (days == -1) return 'Hôm qua, $time';
  }
  return '${harvestCalendarDate(local)}, $time';
}
