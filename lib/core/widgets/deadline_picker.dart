import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;

import '../deadline.dart';

Future<DateTime?> pickDeadline(BuildContext context, DateTime? previous) async {
  final now = inDeadlineZone(DateTime.now());
  final initial = previous == null ? now : inDeadlineZone(previous);
  final day = await showDatePicker(
    context: context,
    initialDate: DateTime(initial.year, initial.month, initial.day),
    currentDate: DateTime(now.year, now.month, now.day),
    firstDate: DateTime(initial.year < 1900 ? initial.year : 1900),
    lastDate: DateTime(initial.year > 2100 ? initial.year : 2100, 12, 31),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    helpText: 'Select time (WITA)',
    initialTime: previous == null
        ? const TimeOfDay(hour: 23, minute: 59)
        : TimeOfDay(hour: initial.hour, minute: initial.minute),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
      child: child!,
    ),
  );
  if (time == null) return null;
  if (previous != null &&
      day.year == initial.year &&
      day.month == initial.month &&
      day.day == initial.day &&
      time.hour == initial.hour &&
      time.minute == initial.minute) {
    return previous;
  }
  return tz.TZDateTime(
    deadlineZone,
    day.year,
    day.month,
    day.day,
    time.hour,
    time.minute,
  );
}
