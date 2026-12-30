import 'package:flutter/material.dart';

import '../../utils/harvest_time.dart';

Future<DateTime?> pickFrozenDispatchTime(
  BuildContext context,
  DateTime initial,
) async {
  const offset = Duration(hours: 7);
  final now = DateTime.now().toUtc().add(offset);
  final today = DateTime(now.year, now.month, now.day);
  final local = initial.toUtc().add(offset);
  final day = DateTime(local.year, local.month, local.day);
  final date = await showDatePicker(
    context: context,
    helpText: 'Ngày giao (giờ Việt Nam)',
    initialDate: day.isBefore(today) ? today : day,
    firstDate: today,
    lastDate: DateTime(today.year + 2, 12, 31),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    helpText: 'Giờ giao (giờ Việt Nam)',
    initialTime: TimeOfDay(hour: local.hour, minute: local.minute),
  );
  if (time == null) return null;
  final result = DateTime.utc(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  ).subtract(offset);
  if (!result.isAfter(DateTime.now())) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Giờ hẹn giao phải ở tương lai.')),
      );
    }
    return null;
  }
  return result;
}

String frozenDispatchTimeLabel(Object? value) =>
    'Hẹn giao lúc: ${formatHarvestInstant(value)}';
