/// The day planner: from what the guest wants and the day's programme, the order of shows and meals that fits in most of
/// it with the least walking. It runs on the phone, so it works with no signal. All times are minutes after midnight in
/// the park.
library;

import 'dart:math' as math;
import '../eat_logic.dart' show parseHours, restaurantHasDiet;
import '../models.dart';

enum PlanMode { day, evening }

/// How much the guest wants a show. One they have said nothing about is [nice].
enum Wish { must, nice, skip }

const lunchFrom = 11 * 60 + 30, lunchTo = 14 * 60 + 30, lunchMins = 40;
const dinnerFrom = 17 * 60, dinnerTo = 20 * 60, dinnerMins = 60;
const eveningStart = 17 * 60, dayStartDefault = 10 * 60, dayEndDefault = 18 * 60;

String hhmm(int min) => '${((min ~/ 60) % 24).toString().padLeft(2, '0')}:${(min % 60).toString().padLeft(2, '0')}';

int? minutesFrom(String? text) {
  final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(text ?? '');
  return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
}

class PlanSettings {
  final PlanMode mode;

  /// When they arrive and leave; null when they have not said.
  final int? arrive, leave;
  final Map<String, Wish> wishes;
  final bool lunch, dinner;
  final Set<String> diets;

  /// Wheelchair or pushchair; cannot walk far or fast; noise and fire are a problem; children are coming.
  final bool stepFree, slowPace, avoidLoud, withChildren;

  const PlanSettings({
    this.mode = PlanMode.day,
    this.arrive,
    this.leave,
    this.wishes = const {},
    this.lunch = true,
    this.dinner = false,
    this.diets = const {},
    this.stepFree = false,
    this.slowPace = false,
    this.avoidLoud = false,
    this.withChildren = false,
  });

  Wish wishFor(String attractionId) => wishes[attractionId] ?? Wish.nice;

  /// Metres a minute for this party.
  double get pace => slowPace ? 50 : (withChildren ? 65 : 80);

  PlanSettings copyWith({PlanMode? mode, int? Function()? arrive, int? Function()? leave, Map<String, Wish>? wishes, bool? lunch, bool? dinner, Set<String>? diets, bool? stepFree, bool? slowPace, bool? avoidLoud, bool? withChildren}) => PlanSettings(
        mode: mode ?? this.mode,
        arrive: arrive == null ? this.arrive : arrive(),
        leave: leave == null ? this.leave : leave(),
        wishes: wishes ?? this.wishes,
        lunch: lunch ?? this.lunch,
        dinner: dinner ?? this.dinner,
        diets: diets ?? this.diets,
        stepFree: stepFree ?? this.stepFree,
        slowPace: slowPace ?? this.slowPace,
        avoidLoud: avoidLoud ?? this.avoidLoud,
        withChildren: withChildren ?? this.withChildren,
      );

  /// The shape the planning assistant on the server reads and writes.
  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'arrive': arrive == null ? null : hhmm(arrive!),
        'leave': leave == null ? null : hhmm(leave!),
        'mustSee': [for (final e in wishes.entries) if (e.value == Wish.must) e.key],
        'niceToSee': [for (final e in wishes.entries) if (e.value == Wish.nice) e.key],
        'skip': [for (final e in wishes.entries) if (e.value == Wish.skip) e.key],
        'lunch': lunch,
        'dinner': dinner,
        'diets': diets.toList(),
        'stepFree': stepFree,
        'slowPace': slowPace,
        'avoidLoud': avoidLoud,
        'withChildren': withChildren,
      };

  factory PlanSettings.fromJson(Map<String, dynamic> j) {
    List<String> ids(String key) => [for (final x in (j[key] as List?) ?? const []) '$x'];
    return PlanSettings(
      mode: j['mode'] == 'evening' ? PlanMode.evening : PlanMode.day,
      arrive: minutesFrom(j['arrive'] as String?),
      leave: minutesFrom(j['leave'] as String?),
      wishes: {for (final id in ids('niceToSee')) id: Wish.nice, for (final id in ids('mustSee')) id: Wish.must, for (final id in ids('skip')) id: Wish.skip},
      lunch: j['lunch'] != false,
      dinner: j['dinner'] == true,
      diets: ids('diets').toSet(),
      stepFree: j['stepFree'] == true,
      slowPace: j['slowPace'] == true,
      avoidLoud: j['avoidLoud'] == true,
      withChildren: j['withChildren'] == true,
    );
  }
}

/// Something worth saying about a stop.
enum PlanNote { coveredFromRain, mayRain, getThereEarly, loud, anyTime, hoursUnknown }

/// Why a show is not in the plan.
enum MissReason { notWanted, tooLoud, notStepFree, notOnToday, over, full, tooSoon, noRoom }

class PlanStop {
  /// A show time, or a meal.
  final String? sessionId, attractionId, restaurantId;
  final bool meal, dinner;
  final String name;
  final int start, end;

  /// Minutes of walking to get there from the stop before.
  final int walk;

  /// The show time's start on the programme, before any delay: a saved plan finds it again by this if its id changes.
  final int? planned;
  final List<PlanNote> notes;
  const PlanStop({this.sessionId, this.attractionId, this.restaurantId, this.meal = false, this.dinner = false, required this.name, required this.start, required this.end, this.walk = 0, this.notes = const [], this.planned});

  /// The same stop under the id its show time now has.
  PlanStop withSession(String id) => PlanStop(sessionId: id, attractionId: attractionId, restaurantId: restaurantId, meal: meal, dinner: dinner, name: name, start: start, end: end, walk: walk, notes: notes, planned: planned);

  Map<String, dynamic> toJson() => {'s': sessionId, 'a': attractionId, 'r': restaurantId, 'meal': meal, 'dinner': dinner, 'name': name, 'start': start, 'end': end, 'walk': walk, 'planned': planned, 'notes': [for (final n in notes) n.name]};

  factory PlanStop.fromJson(Map<String, dynamic> j) => PlanStop(
        sessionId: j['s'] as String?,
        attractionId: j['a'] as String?,
        restaurantId: j['r'] as String?,
        meal: j['meal'] == true,
        dinner: j['dinner'] == true,
        name: j['name'] as String? ?? '',
        start: (j['start'] as num).toInt(),
        end: (j['end'] as num).toInt(),
        walk: (j['walk'] as num?)?.toInt() ?? 0,
        planned: (j['planned'] as num?)?.toInt(),
        notes: [for (final n in (j['notes'] as List?) ?? const []) ...PlanNote.values.where((v) => v.name == n)],
      );
}

class DayPlan {
  final List<PlanStop> stops;
  final List<({String attractionId, String name, MissReason why})> missed;

  /// A meal asked for that could not be fitted in (or nowhere suits).
  final bool noLunch, noDinner;
  const DayPlan({required this.stops, this.missed = const [], this.noLunch = false, this.noDinner = false});

  int get walking => stops.fold(0, (sum, s) => sum + s.walk);
}

int _clock(String iso) {
  final d = DateTime.parse(iso).toUtc();
  return d.hour * 60 + d.minute;
}

/// The start printed on the programme, before any delay.
int plannedStart(Session s) => _clock(s.startTime);

/// When a show time starts and ends, in minutes: a delayed start pushes the end back by as much.
({int start, int end}) sessionSpan(Session s) {
  final planned = _clock(s.startTime);
  var end = _clock(s.endTime);
  if (end < planned) end += 24 * 60;
  final start = s.revisedStart == null ? planned : _clock(s.revisedStart!);
  return (start: start, end: end + (start - planned));
}

/// One thing that could go in the plan.
class _Option {
  final int show; // index into the wanted shows, or -1 for a meal
  final Session? session;
  final int earliest, latestStart, length, buffer;
  const _Option(this.show, this.session, this.earliest, this.latestStart, this.length, this.buffer);
}

/// A plan part way through: where the guest is and when, what has been done, and the stop that got them there.
class _State {
  final int time, done;
  final String? at;
  final bool lunch, dinner;
  final double score, promise;
  final PlanStop? stop;
  final _State? before;
  const _State(this.time, this.at, this.done, this.lunch, this.dinner, this.score, this.promise, [this.stop, this.before]);
}

/// How many part-made plans are carried forward at each step. Enough to try every order for a day the size of the park's;
/// on a far busier one it keeps the most promising, so the phone never stalls.
const _width = 300;

DayPlan planDay({
  required PlanSettings settings,
  required List<Attraction> attractions,
  required List<Session> sessions,
  required List<Restaurant> restaurants,

  /// Minutes on foot between two park places; null stands for where the guest starts from.
  required int Function(String? from, String? to) walk,

  /// The time now, when the plan is for today: nothing earlier is offered.
  int? nowMin,
  bool Function(int minute)? rainAt,
}) {
  final evening = settings.mode == PlanMode.evening;
  bool isEveningShow(Attraction a) => a.category == 'EVENING_SHOW';
  var opening = settings.arrive ?? (evening ? eveningStart : dayStartDefault);
  // nobody said when they arrive: early enough to walk to the first show of the day
  if (settings.arrive == null && !evening) {
    final dayShows = {for (final a in attractions) if (!isEveningShow(a)) a.id};
    for (final s in sessions) {
      if (dayShows.contains(s.attractionId)) opening = math.min(opening, sessionSpan(s).start - 30);
    }
  }
  if (nowMin != null) opening = math.max(opening, nowMin);

  final byShow = <String, List<Session>>{};
  for (final s in sessions) {
    (byShow[s.attractionId] ??= []).add(s);
  }

  var until = settings.leave;
  if (until == null) {
    final ends = [
      for (final a in attractions)
        if (evening || !isEveningShow(a) || settings.wishFor(a.id) == Wish.must)
          for (final s in byShow[a.id] ?? const <Session>[]) sessionSpan(s).end,
    ];
    until = ends.isEmpty ? (evening ? 23 * 60 : dayEndDefault) : ends.reduce(math.max);
    if (!evening) until = math.max(until, dayEndDefault);
    if (settings.dinner) until = math.max(until, dinnerFrom + dinnerMins);
  }

  // ---- which shows are in the running, and why the others are not
  final wanted = <Attraction>[];
  final options = <_Option>[];
  final missed = <({String attractionId, String name, MissReason why})>[];
  for (final a in attractions) {
    var wish = settings.wishFor(a.id);
    // the evening show is what an evening plan is built around; a day plan leaves it out unless asked for
    if (isEveningShow(a)) {
      if (evening && wish == Wish.nice) wish = Wish.must;
      if (!evening && wish != Wish.must) continue;
    }
    void miss(MissReason why) => missed.add((attractionId: a.id, name: a.name, why: why));
    if (wish == Wish.skip) {
      miss(MissReason.notWanted);
      continue;
    }
    final times = byShow[a.id] ?? const <Session>[];
    if (times.where((s) => s.status != 'CANCELLED').isEmpty) {
      miss(MissReason.notOnToday);
      continue;
    }
    if (settings.stepFree && !a.wheelchairAccessible) {
      miss(MissReason.notStepFree);
      continue;
    }
    if (settings.avoidLoud && a.sensoryLevel == 'loud' && wish != Wish.must) {
      miss(MissReason.tooLoud);
      continue;
    }
    final index = wanted.length;
    final mine = <_Option>[];
    final open = [for (final s in times) if (s.status != 'CANCELLED' && s.status != 'FULL') s];
    for (final s in open) {
      final span = sessionSpan(s);
      if (s.canOverlap) {
        // something open for a while (a maze): go in at any point of that opening, which may be one of several in a day
        final length = math.min(a.durationMins > 0 ? a.durationMins : 30, span.end - span.start);
        final first = math.max(opening, span.start);
        final last = math.min(until, span.end) - length;
        if (last >= first) mine.add(_Option(index, s, first, last, length, 0));
      } else {
        if (span.start < opening || span.end > until) continue;
        final buffer = isEveningShow(a) ? 20 : (s.crowd == 'few-left' || s.crowd == 'filling' ? 10 : 5);
        mine.add(_Option(index, s, span.start, span.start, span.end - span.start, buffer));
      }
    }
    if (mine.isEmpty) {
      miss(open.isEmpty ? MissReason.full : (times.every((s) => sessionSpan(s).start < opening) ? MissReason.over : MissReason.noRoom));
      continue;
    }
    wanted.add(a);
    options.addAll(mine);
  }
  options.sort((a, b) => a.earliest.compareTo(b.earliest));

  double worth(int show) {
    final a = wanted[show];
    return settings.wishFor(a.id) == Wish.must || (evening && isEveningShow(a)) ? 1000 : 100;
  }

  final walkCost = settings.slowPace ? 3.0 : 1.0;

  // ---- somewhere to eat: nearest of the places that are open then and have food to suit
  final suiting = [
    for (final r in restaurants)
      if (r.placeId != null && settings.diets.every((d) => restaurantHasDiet(r, d))) (place: r, hours: parseHours(r.openingHours)),
  ];
  ({Restaurant place, int walk, bool hoursKnown})? eatAt(String? at, int start, int length) {
    ({Restaurant place, int walk, bool hoursKnown})? best;
    for (final (:place, :hours) in suiting) {
      if (hours != null && !(hours.isOpenAt(start) && start + length <= hours.close)) continue;
      final minutes = walk(at, place.placeId);
      // a place whose hours are known is preferred to one that may be shut
      final better = best == null || (hours != null && !best.hoursKnown) || ((hours != null) == best.hoursKnown && minutes < best.walk);
      if (better) best = (place: place, walk: minutes, hoursKnown: hours != null);
    }
    return best;
  }

  // ---- the search: add one stop at a time to every part-made plan, keep the best, and remember the best seen
  final lastStart = List<int>.filled(wanted.length, 0);
  for (final o in options) {
    lastStart[o.show] = math.max(lastStart[o.show], o.latestStart);
  }

  /// What is still there to be had from here, used only to choose which part-made plans to carry on with.
  double ahead(int time, int done) {
    var sum = 0.0;
    for (var i = 0; i < wanted.length; i++) {
      if (done & (1 << i) == 0 && lastStart[i] >= time) sum += worth(i);
    }
    return sum;
  }

  var best = _State(opening, null, 0, false, false, 0, 0);
  var frontier = [best];
  while (frontier.isNotEmpty) {
    final found = <(int, bool, bool, String?), List<_State>>{};

    void consider(_State from, PlanStop stop, double value, String? at, int done, bool lunch, bool dinner) {
      final score = from.score + value - stop.walk * walkCost - math.max(0, stop.start - from.time - stop.walk) * 0.01;
      final same = found[(done, lunch, dinner, at)] ??= [];
      // no use for a plan that has done the same, is in the same place, and is both later and worth no more
      if (same.any((x) => x.time <= stop.end && x.score >= score)) return;
      same.removeWhere((x) => x.time >= stop.end && x.score <= score);
      final next = _State(stop.end, at, done, lunch, dinner, score, score + ahead(stop.end, done) * 0.5 - stop.end * 0.1, stop, from);
      same.add(next);
      if (score > best.score) best = next;
    }

    for (final state in frontier) {
      for (final o in options) {
        if (state.done & (1 << o.show) != 0) continue;
        final a = wanted[o.show];
        final minutes = walk(state.at, a.placeId);
        final ready = state.time + minutes;
        final flexible = o.session!.canOverlap;
        final start = flexible ? math.max(ready, o.earliest) : o.earliest;
        if (start > o.latestStart || ready + o.buffer > start) continue;
        final notes = <PlanNote>[
          if (flexible) PlanNote.anyTime,
          if (rainAt?.call(start) ?? false) (a.covered ? PlanNote.coveredFromRain : PlanNote.mayRain),
          if (o.buffer >= 10) PlanNote.getThereEarly,
          if (settings.avoidLoud && a.sensoryLevel == 'loud') PlanNote.loud,
        ];
        var value = worth(o.show);
        if (notes.contains(PlanNote.coveredFromRain)) value += 15;
        if (notes.contains(PlanNote.mayRain)) value -= 15;
        consider(
          state,
          PlanStop(sessionId: o.session!.id, planned: plannedStart(o.session!), attractionId: a.id, name: a.name, start: start, end: start + o.length, walk: minutes, notes: notes),
          value,
          a.placeId,
          state.done | (1 << o.show),
          state.lunch,
          state.dinner,
        );
      }

      void meal(bool dinner) {
        final open = dinner ? dinnerFrom : lunchFrom, close = dinner ? dinnerTo : lunchTo, length = dinner ? dinnerMins : lunchMins;
        var start = math.max(state.time, open);
        var place = eatAt(state.at, start, length);
        if (place == null) return;
        start = math.max(state.time + place.walk, open);
        if (start > close || start + length > until!) return;
        place = eatAt(state.at, start, length);
        if (place == null) return;
        consider(
          state,
          PlanStop(restaurantId: place.place.id, meal: true, dinner: dinner, name: place.place.name, start: start, end: start + length, walk: place.walk, notes: [if (!place.hoursKnown) PlanNote.hoursUnknown]),
          dinner && evening ? 600 : 180,
          place.place.placeId,
          state.done,
          state.lunch || !dinner,
          state.dinner || dinner,
        );
      }

      if (settings.lunch && !state.lunch && state.time <= lunchTo) meal(false);
      if (settings.dinner && !state.dinner && state.time <= dinnerTo) meal(true);
    }

    frontier = [for (final list in found.values) ...list]..sort((a, b) => b.promise.compareTo(a.promise));
    if (frontier.length > _width) frontier = frontier.sublist(0, _width);
  }

  final stops = <PlanStop>[];
  for (_State? x = best; x?.stop != null; x = x.before) {
    stops.insert(0, x!.stop!);
  }
  final seen = {for (final s in stops) ?s.attractionId};
  for (var i = 0; i < wanted.length; i++) {
    final a = wanted[i];
    if (seen.contains(a.id)) continue;
    // not even as the first thing they do: there is no time to walk to it
    final minutes = walk(null, a.placeId);
    final unreachable = options.where((o) => o.show == i).every((o) => opening + minutes + o.buffer > o.latestStart);
    missed.add((attractionId: a.id, name: a.name, why: unreachable ? MissReason.tooSoon : MissReason.noRoom));
  }
  return DayPlan(
    stops: stops,
    missed: missed,
    noLunch: settings.lunch && !stops.any((s) => s.meal && !s.dinner) && opening <= lunchTo && until >= lunchFrom + lunchMins,
    noDinner: settings.dinner && !stops.any((s) => s.meal && s.dinner),
  );
}
