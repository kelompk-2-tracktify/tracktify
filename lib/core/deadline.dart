import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

final deadlineZone = _loadDeadlineZone();

tz.Location _loadDeadlineZone() {
  tzdata.initializeTimeZones();
  return tz.getLocation('Asia/Makassar');
}

DateTime inDeadlineZone(DateTime instant) =>
    tz.TZDateTime.from(instant, deadlineZone);

DateTime? parseDeadline(String? value) {
  if (value == null) return null;
  // Before the timestamp migration, deadlines were calendar dates.
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    final day = DateTime.parse('${value}T00:00:00Z');
    return tz.TZDateTime(deadlineZone, day.year, day.month, day.day, 23, 59);
  }
  return inDeadlineZone(DateTime.parse(value));
}

String? serializeDeadline(DateTime? value) => value?.toUtc().toIso8601String();

String formatDeadline(DateTime value) =>
    "${DateFormat('d MMM yyyy, HH:mm').format(inDeadlineZone(value))} WITA";
