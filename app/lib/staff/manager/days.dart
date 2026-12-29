import '../../shared/language.dart';

// Calendar days in Spain, as `DateTime.utc(year, month, day)`: the API groups the
// history by them, whatever the clock of this device says.

const _months = [
  LocalText('enero', 'January'),
  LocalText('febrero', 'February'),
  LocalText('marzo', 'March'),
  LocalText('abril', 'April'),
  LocalText('mayo', 'May'),
  LocalText('junio', 'June'),
  LocalText('julio', 'July'),
  LocalText('agosto', 'August'),
  LocalText('septiembre', 'September'),
  LocalText('octubre', 'October'),
  LocalText('noviembre', 'November'),
  LocalText('diciembre', 'December'),
];

const _weekdays = [
  LocalText('lunes', 'Monday'),
  LocalText('martes', 'Tuesday'),
  LocalText('miércoles', 'Wednesday'),
  LocalText('jueves', 'Thursday'),
  LocalText('viernes', 'Friday'),
  LocalText('sábado', 'Saturday'),
  LocalText('domingo', 'Sunday'),
];

/// From 1, as in [DateTime.month].
String monthName(int month) => _months[month - 1].shown;

/// From Monday, which is 1, as in [DateTime.weekday].
String weekdayName(int weekday) => _weekdays[weekday - 1].shown;

/// The day it is in mainland Spain at [moment]. Summer time in the EU goes from
/// the last Sunday of March to that of October, at 01:00 UTC.
DateTime spainDay(DateTime moment) {
  final utc = moment.toUtc();
  DateTime lastSunday(int month) {
    final last = DateTime.utc(utc.year, month, 31, 1);
    return DateTime.utc(utc.year, month, 31 - last.weekday % 7, 1);
  }

  final summer =
      !utc.isBefore(lastSunday(DateTime.march)) &&
      utc.isBefore(lastSunday(DateTime.october));
  final local = utc.add(Duration(hours: summer ? 2 : 1));
  return DateTime.utc(local.year, local.month, local.day);
}

DateTime addDays(DateTime day, int days) =>
    DateTime.utc(day.year, day.month, day.day + days);

/// `2026-12-24`
String dayCode(DateTime day) => day.toIso8601String().substring(0, 10);

/// The day of a [dayCode], or null if it is not one.
DateTime? parseDay(String? code) {
  if (code == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(code)) {
    return null;
  }
  final day = DateTime.tryParse('${code}T00:00:00Z');
  // `2026-02-31` is read as another day.
  return day != null && dayCode(day) == code ? day : null;
}

/// `24 de diciembre`
String dayAndMonth(DateTime day) => tr(
  '${day.day} de ${monthName(day.month)}',
  '${day.day} ${monthName(day.month)}',
);

/// `Hoy, 24 de diciembre`, `martes, 22 de diciembre`...
String dayLabel(DateTime day, {required DateTime today}) {
  final name = day == today
      ? tr('Hoy', 'Today')
      : day == addDays(today, -1)
      ? tr('Ayer', 'Yesterday')
      : weekdayName(day.weekday);
  final year = day.year == today.year
      ? ''
      : tr(' de ${day.year}', ' ${day.year}');
  return '${name[0].toUpperCase()}${name.substring(1)}, ${dayAndMonth(day)}$year';
}
