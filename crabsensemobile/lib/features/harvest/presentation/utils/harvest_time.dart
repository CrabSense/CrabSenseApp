/// Mốc thời gian từ API kho và nhiệm vụ được đọc theo UTC nếu thiếu múi giờ.
/// Giờ trên giao diện luôn theo giờ Việt Nam, kể cả khi thiết bị đổi múi giờ.
DateTime? parseHarvestInstant(Object? value) {
  if (value is DateTime) return value.toUtc();
  final raw = value?.toString().trim() ?? '';
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}').hasMatch(raw)) {
    return null;
  }
  final zone = RegExp(r'(?:Z|[+-]\d{2}(?::?\d{2})?)$', caseSensitive: false);
  return DateTime.tryParse(zone.hasMatch(raw) ? raw : '${raw}Z')?.toUtc();
}

DateTime harvestVietnamClock(DateTime value) =>
    value.toUtc().add(const Duration(hours: 7));

DateTime _calendarDay(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

String _two(int value) => value.toString().padLeft(2, '0');

String harvestCalendarDate(DateTime value) =>
    '${_two(value.day)}/${_two(value.month)}/${value.year}';

String harvestTimeLabel(Object? value, {bool relative = false, DateTime? now}) {
  final instant = parseHarvestInstant(value);
  if (instant == null) return '';
  final local = harvestVietnamClock(instant);
  final time = '${_two(local.hour)}:${_two(local.minute)}';
  if (relative) {
    final today = _calendarDay(harvestVietnamClock(now ?? DateTime.now()));
    final days = _calendarDay(local).difference(today).inDays;
    if (days == 0) return 'Hôm nay, $time';
    if (days == -1) return 'Hôm qua, $time';
  }
  return '${harvestCalendarDate(local)}, $time';
}

/// Ghép giờ Staff chọn với ngày Việt Nam tại thời điểm lưu.
DateTime harvestTimeOnVietnamDay(DateTime now, int hour, int minute) {
  final day = harvestVietnamClock(now);
  return DateTime.utc(day.year, day.month, day.day, hour, minute)
      .subtract(const Duration(hours: 7));
}
