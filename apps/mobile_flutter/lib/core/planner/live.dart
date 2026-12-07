/// Keeping a saved plan honest as the day goes: what has changed since it was made, and what to do with spare time.
library;

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models.dart';
import 'planner.dart';

const _key = 'kynren_day_plan';

/// A plan the guest chose to follow, kept on the phone for its day.
class SavedPlan {
  final String date;
  final PlanSettings settings;
  final List<PlanStop> stops;

  /// Whether its shows have been made the day's picks. A plan saved ahead of its day has not been yet.
  final bool picked;
  const SavedPlan(this.date, this.settings, this.stops, {this.picked = false});
}

Future<SavedPlan?> loadPlan(String date) async {
  try {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    if (j['date'] != date) return null;
    return SavedPlan(date, PlanSettings.fromJson(j['settings'] as Map<String, dynamic>), [for (final s in j['stops'] as List) PlanStop.fromJson(s as Map<String, dynamic>)], picked: j['picked'] == true);
  } catch (_) {
    return null;
  }
}

Future<void> savePlan(SavedPlan? plan) async {
  try {
    final p = await SharedPreferences.getInstance();
    if (plan == null) {
      await p.remove(_key);
    } else {
      await p.setString(_key, jsonEncode({'date': plan.date, 'settings': plan.settings.toJson(), 'picked': plan.picked, 'stops': [for (final s in plan.stops) s.toJson()]}));
    }
  } catch (_) {}
}

enum ProblemKind { cancelled, full, moved, cannotMakeIt }

class PlanProblem {
  final ProblemKind kind;
  final PlanStop stop;

  /// The new start, for a show that has moved.
  final int? newStart;
  const PlanProblem(this.kind, this.stop, {this.newStart});
}

/// The show time a stop stands for. A time staff have since touched comes back under a new id, so it is also found by its
/// show and its start on the programme.
Session? sessionFor(PlanStop stop, List<Session> sessions) {
  if (stop.sessionId == null) return null;
  return sessions.where((s) => s.id == stop.sessionId).firstOrNull ??
      sessions.where((s) => s.attractionId == stop.attractionId && plannedStart(s) == stop.planned).firstOrNull;
}

/// What is wrong with the rest of a plan at [nowMin]: shows cancelled, full or moved, and a next stop too far to reach.
List<PlanProblem> checkPlan(List<PlanStop> stops, List<Session> sessions, int nowMin, {int? Function(PlanStop stop)? walkFromHere}) {
  final out = <PlanProblem>[];
  var next = true;
  for (final stop in stops) {
    if (stop.end <= nowMin) continue;
    // a day with no programme loaded says nothing about the plan
    if (stop.sessionId != null && sessions.isNotEmpty) {
      final session = sessionFor(stop, sessions);
      if (session == null || session.status == 'CANCELLED') {
        out.add(PlanProblem(ProblemKind.cancelled, stop));
        continue;
      }
      if (session.status == 'FULL' && stop.start > nowMin) {
        out.add(PlanProblem(ProblemKind.full, stop));
        continue;
      }
      final span = sessionSpan(session);
      // a visit to something open for a while is only upset if it now falls outside the opening
      final moved = stop.notes.contains(PlanNote.anyTime) ? stop.start < span.start || stop.end > span.end : span.start != stop.start;
      if (moved) {
        out.add(PlanProblem(ProblemKind.moved, stop, newStart: span.start));
        continue;
      }
    }
    if (next && stop.start > nowMin) {
      next = false;
      final walk = walkFromHere?.call(stop);
      if (walk != null && nowMin + walk > stop.start && !stop.notes.contains(PlanNote.anyTime)) out.add(PlanProblem(ProblemKind.cannotMakeIt, stop));
    }
  }
  return out;
}

/// A plan made of show times picked by hand (or by the guest's group), keeping the meals that do not run into them.
List<PlanStop> stopsFromPicks({required Set<String> picks, required List<Session> sessions, required List<Attraction> attractions, required List<PlanStop> meals, required int Function(String? from, String? to) walk}) {
  final byId = {for (final a in attractions) a.id: a};
  final shows = [
    for (final s in sessions)
      if (picks.contains(s.id) && s.status != 'CANCELLED' && byId[s.attractionId] != null)
        PlanStop(sessionId: s.id, planned: plannedStart(s), attractionId: s.attractionId, name: byId[s.attractionId]!.name, start: sessionSpan(s).start, end: sessionSpan(s).end, notes: [if (s.canOverlap) PlanNote.anyTime]),
  ];
  final kept = [for (final m in meals) if (m.meal && !shows.any((s) => !s.notes.contains(PlanNote.anyTime) && s.start < m.end && m.start < s.end)) m];
  final all = [...shows, ...kept]..sort((a, b) => a.start.compareTo(b.start));
  String? at;
  return [
    for (final stop in all)
      () {
        final place = byId[stop.attractionId]?.placeId;
        final walked = place == null ? stop.walk : walk(at, place);
        at = place ?? at;
        return PlanStop(sessionId: stop.sessionId, planned: stop.planned, attractionId: stop.attractionId, restaurantId: stop.restaurantId, meal: stop.meal, dinner: stop.dinner, name: stop.name, start: stop.start, end: stop.end, walk: walked, notes: stop.notes);
      }(),
  ];
}

/// The plan made again from now: what has already been seen is not offered again, and meals already eaten are not repeated.
PlanSettings forTheRest(SavedPlan plan, int nowMin) {
  final gone = [for (final s in plan.stops) if (s.end <= nowMin) s];
  return plan.settings.copyWith(
    arrive: () => null,
    wishes: {...plan.settings.wishes, for (final s in gone) ?s.attractionId: Wish.skip},
    lunch: plan.settings.lunch && !gone.any((s) => s.meal && !s.dinner),
    dinner: plan.settings.dinner && !gone.any((s) => s.meal && s.dinner),
  );
}

/// Something to do with the time before the next stop: a show not in the plan whose time fits, walking there and on to the
/// next stop. Null when there is under [least] minutes to spare or nothing fits.
({Attraction attraction, Session session, int start, int end, int walk})? spareTime({
  required List<PlanStop> stops,
  required List<Attraction> attractions,
  required List<Session> sessions,
  required int nowMin,
  required int Function(String? from, String? to) walk,
  PlanSettings settings = const PlanSettings(),

  /// The place the guest is at, or null to go by their position.
  String? from,
  int least = 25,
}) {
  final next = stops.where((s) => s.start > nowMin).firstOrNull;
  final busy = stops.any((s) => s.start <= nowMin && s.end > nowMin);
  if (next == null || busy || next.start - nowMin < least) return null;
  final planned = {for (final s in stops) ?s.attractionId};
  final nextPlace = attractions.where((a) => a.id == next.attractionId).firstOrNull?.placeId;
  ({Attraction attraction, Session session, int start, int end, int walk})? best;
  for (final a in attractions) {
    if (planned.contains(a.id) || a.category == 'EVENING_SHOW') continue;
    // never suggest what they crossed off or said would not suit them
    if (settings.wishFor(a.id) == Wish.skip || (settings.stepFree && !a.wheelchairAccessible) || (settings.avoidLoud && a.sensoryLevel == 'loud')) continue;
    for (final s in sessions.where((s) => s.attractionId == a.id && s.status != 'CANCELLED' && s.status != 'FULL')) {
      final span = sessionSpan(s);
      final there = walk(from, a.placeId);
      final start = s.canOverlap ? (nowMin + there > span.start ? nowMin + there : span.start) : span.start;
      final end = s.canOverlap ? start + (a.durationMins > 0 ? a.durationMins : 30) : span.end;
      if (start < nowMin + there || end > span.end || end + walk(a.placeId, nextPlace) > next.start) continue;
      if (best == null || start < best.start) best = (attraction: a, session: s, start: start, end: end, walk: there);
    }
  }
  return best;
}
