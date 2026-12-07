import '../l10n/tr.dart';
import 'format.dart';
import 'location.dart';
import 'models.dart';
import 'park_geo.dart';
import 'tickets.dart';

/// The guest's day at the park: whether today is a visit day, when to leave for the next show, how full a show is, and
/// what to say before and after the evening show. Pure, so it can be tested without a phone.

/// Whether the guest is visiting today: a ticket for today, or standing in the park.
bool isVisitDay({required List<TicketItem> tickets, Geo? here, required String today}) {
  if (tickets.any((t) => t.date != null && t.date!.startsWith(today) && !ticketIsUsedUp(t))) return true;
  return here != null && inPark(here);
}

/// A ticket a guest still has a use for today (not cancelled or refunded).
bool ticketIsUsedUp(TicketItem t) => RegExp('CANCEL|REFUND|VOID', caseSensitive: false).hasMatch(t.status ?? '');

/// Whether a real position is on the park's ground (the map's box, with a margin for the car parks and the gate).
bool inPark(Geo here) {
  final p = mapFrameOf(here);
  const margin = 0.002; // about 200 m
  return p.lat >= parkBounds.minLat - margin && p.lat <= parkBounds.maxLat + margin && p.lng >= parkBounds.minLng - margin && p.lng <= parkBounds.maxLng + margin;
}

DateTime sessionStart(Session s) => DateTime.parse(s.revisedStart ?? s.startTime);

/// When the show really ends: a delayed start pushes the end back by the same amount.
DateTime sessionEnd(Session s) {
  final end = DateTime.parse(s.endTime);
  if (s.revisedStart == null) return end;
  return end.add(DateTime.parse(s.revisedStart!).difference(DateTime.parse(s.startTime)));
}

/// Minutes kept in hand on top of the walk (finding a seat, a queue at the gate); the same as the reminders the API sends.
const leaveBuffer = 5;

/// When to set off for a show: the minutes left before the guest should leave (0 = now), from the walk there.
class LeaveInfo {
  final int walk, leaveIn;
  const LeaveInfo(this.walk, this.leaveIn);
  bool get now => leaveIn <= 0;
  String get text => now ? tr('Leave now') : tr('Leave in {time}', args: {'time': durationText(leaveIn)});
}

/// "Leave in 6 min" for [s], from a walk of [walk] minutes; null without a walk, or once the show has started.
LeaveInfo? leaveInfo(Session s, int? walk, DateTime ukNow) {
  if (walk == null) return null;
  final until = sessionStart(s).difference(ukNow).inMinutes;
  if (until < 0) return null;
  return LeaveInfo(walk, until - walk - leaveBuffer);
}

/// "45 min", "1 h 05 min".
String durationText(int mins) => mins < 60 ? tr('{n} min', args: {'n': mins}) : tr('{h} h {m} min', args: {'h': mins ~/ 60, 'm': (mins % 60).toString().padLeft(2, '0')});

/// What staff on the gate say about how full a show is.
String? crowdLabel(String? crowd) => switch (crowd) {
      'gates-open' => tr('Gates open'),
      'filling' => tr('Filling up'),
      'few-left' => tr('Few seats left'),
      _ => null,
    };

/// The guest's next show today: the first of their picks still to start (or on now), else null.
Session? nextPick(List<Session> sessions, Set<String> picks, DateTime ukNow) {
  final mine = sessions.where((s) => picks.contains(s.id) && s.status != 'CANCELLED' && sessionEnd(s).isAfter(ukNow)).toList()
    ..sort((a, b) => sessionStart(a).compareTo(sessionStart(b)));
  return mine.firstOrNull;
}

/// A show the guest picked that finished in the last three hours and that they have not rated or waved away: the one to
/// ask about ("How was Vikings?").
Session? showToRate(List<Session> sessions, Set<String> picks, DateTime ukNow, bool Function(Session) done) {
  final ended = sessions
      .where((s) => picks.contains(s.id) && s.status != 'CANCELLED' && !sessionEnd(s).isAfter(ukNow) && ukNow.difference(sessionEnd(s)).inMinutes <= 180 && !done(s))
      .toList()
    ..sort((a, b) => sessionEnd(b).compareTo(sessionEnd(a)));
  return ended.firstOrNull;
}

/// Tonight's evening show, if there is one today and it is not cancelled.
Session? eveningShow(List<Session> sessions) =>
    (sessions.where((s) => s.attractionCategory == 'EVENING_SHOW' && s.status != 'CANCELLED').toList()..sort((a, b) => sessionStart(a).compareTo(sessionStart(b)))).lastOrNull;

/// From ten minutes before the evening show ends until an hour after: time to think about getting home.
bool headingHomeTime(Session? evening, DateTime ukNow) {
  if (evening == null) return false;
  final mins = ukNow.difference(sessionEnd(evening)).inMinutes;
  return mins >= -10 && mins <= 60;
}

/// Whether to ask about the whole visit: on a visit day, once the guest's last show is over (or after the evening show, or
/// from 17:00 when they picked nothing).
bool surveyDue(List<Session> sessions, Set<String> picks, DateTime ukNow) {
  final mine = sessions.where((s) => picks.contains(s.id) && s.status != 'CANCELLED').toList();
  if (mine.isNotEmpty) return mine.every((s) => !sessionEnd(s).isAfter(ukNow));
  final evening = eveningShow(sessions);
  if (evening != null && !sessionEnd(evening).isAfter(ukNow)) return true;
  return ukNow.hour >= 17;
}

/// "Car park B · 6 min walk" style text for the parked car, from where the guest is.
String carDistance(Geo here, double lat, double lng) {
  final m = distMeters(here, Geo(lat, lng));
  if (m < 40) return tr('You are right by it');
  if (m > 3000) return tr('{n} km away', args: {'n': (m / 1000).toStringAsFixed(1)});
  final mins = (m * 1.25 / 80).round().clamp(1, 999);
  return tr('{n} min walk', args: {'n': mins});
}

/// Today's date, as the park counts it.
String parkToday() => ukTodayStr();
