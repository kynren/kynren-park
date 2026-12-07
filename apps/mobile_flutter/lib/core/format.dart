import 'package:intl/intl.dart';
import '../l10n/tr.dart';

// Kynren is a single-park, UK-only app: the backend stores show times as the admin's UK
// wall-clock digits with a UTC label (an admin-entered "10:00" is stored as `10:00:00.000Z`,
// not real UTC). Everything here reads and compares them that way. A raw `DateTime.now()` is
// a true instant, an hour ahead of what those stored times mean during BST (the whole season),
// so [ukNow] rebuilds "now" the same way the stored times were built.

/// "10:30" for a stored show time: the UTC digits are the UK wall clock.
String fmtTime(String iso) => DateFormat('HH:mm').format(DateTime.parse(iso).toUtc());

DateTime _dayOf(String ymd) => DateTime.parse('${ymd}T00:00:00Z');

/// "Friday 4 December" for a "2026-12-04" day.
String longDay(String ymd) => _capital(DateFormat('EEEE d MMMM', dateLocale).format(_dayOf(ymd)));

// a date heads its line, and some languages write days and months small
String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// "Fri 4 Dec".
String shortDay(String ymd) => _capital(DateFormat('EEE d MMM', dateLocale).format(_dayOf(ymd)));

/// "Tomorrow · Friday 4 December" for the day after [today], otherwise just the day.
String dayHeading(String ymd, String today) =>
    _dayOf(ymd).difference(_dayOf(today)).inDays == 1 ? '${tr('Tomorrow')} · ${longDay(ymd)}' : longDay(ymd);

/// The day, in the park, on which something really happened ("2026-12-04" for a message sent then).
String ukDayOf(DateTime instant) => DateFormat('yyyy-MM-dd').format(_londonWallClock(instant.toUtc()));

/// The heading over the messages of [ymd]: "Today", "Yesterday", the day's name, and the year once it is not this one.
String sentHeading(String ymd, String today) {
  final ago = _dayOf(today).difference(_dayOf(ymd)).inDays;
  if (ago == 0) return tr('Today');
  if (ago == 1) return tr('Yesterday');
  return ymd.substring(0, 4) == today.substring(0, 4) ? longDay(ymd) : '${longDay(ymd)} ${ymd.substring(0, 4)}';
}

/// Things in the order given, cut into the days they happened: each day once, in the order it first appears.
List<({String day, List<T> items})> byDay<T>(Iterable<T> things, DateTime Function(T) at) {
  final days = <String, List<T>>{};
  for (final thing in things) {
    (days[ukDayOf(at(thing))] ??= []).add(thing);
  }
  return [for (final e in days.entries) (day: e.key, items: e.value)];
}

/// "Now" expressed as UK wall-clock digits wearing a UTC label, comparable with stored times.
DateTime ukNow() {
  final london = _londonWallClock(DateTime.now().toUtc());
  return DateTime.utc(london.year, london.month, london.day, london.hour, london.minute, london.second);
}

String ukTodayStr() => DateFormat('yyyy-MM-dd').format(ukNow());

/// UK wall clock for a UTC instant: BST runs from the last Sunday of March 01:00 UTC to the
/// last Sunday of October 01:00 UTC.
DateTime _londonWallClock(DateTime utc) {
  DateTime lastSunday(int year, int month) {
    final last = DateTime.utc(year, month + 1, 0, 1);
    return last.subtract(Duration(days: last.weekday % 7));
  }

  final start = lastSunday(utc.year, 3);
  final end = lastSunday(utc.year, 10);
  final bst = !utc.isBefore(start) && utc.isBefore(end);
  return bst ? utc.add(const Duration(hours: 1)) : utc;
}

/// For a genuine instant (not a stored show time): the UK time of day.
String fmtTimeUK(DateTime date) => DateFormat('HH:mm').format(_londonWallClock(date.toUtc()));

String fmtRelative(DateTime? date) {
  if (date == null) return tr('never');
  final secs = DateTime.now().difference(date).inSeconds;
  if (secs < 60) return tr('just now');
  if (secs < 3600) return tr('{n} min ago', args: {'n': secs ~/ 60});
  return tr('{n} h ago', args: {'n': secs ~/ 3600});
}

String poundsFromCents(int cents) => cents == 0 ? tr('Free') : '£${(cents / 100).toStringAsFixed(2)}';
