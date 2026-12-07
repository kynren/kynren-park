import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/planner/live.dart';
import 'package:storiedlands/core/planner/planner.dart';

Attraction show(String id, {String category = 'LAKE', int mins = 30, String? level, bool covered = false, bool step = true}) =>
    Attraction.fromJson({'id': id, 'slug': id, 'name': id, 'category': category, 'durationMins': mins, 'sensoryLevel': level, 'covered': covered, 'wheelchairAccessible': step, 'poiId': 'p-$id'});

Session at(String show, int from, {int mins = 30, String status = 'SCHEDULED', String? crowd, bool overlap = false, int? until, int? moved}) {
  String iso(int m) => '2026-12-08T${hhmm(m)}:00.000Z';
  return Session.fromJson({
    'id': '$show@$from',
    'attractionId': show,
    'startTime': iso(from),
    'endTime': iso(until ?? from + mins),
    'revisedStart': moved == null ? null : iso(moved),
    'status': status,
    'crowd': crowd,
    'attraction': {'id': show, 'slug': show, 'name': show, 'category': 'LAKE', 'canOverlap': overlap},
  });
}

Restaurant food(String id, {String? hours = '10:00–22:00', List<String> tags = const []}) => Restaurant.fromJson({
      'id': id,
      'slug': id,
      'name': id,
      'openingHours': hours,
      'poiId': 'p-$id',
      'menuItems': [
        {'id': 'm-$id', 'name': 'dish', 'priceCents': 500, 'dietaryTags': tags}
      ],
    });

int t(int h, [int m = 0]) => h * 60 + m;
int fiveMinutes(String? a, String? b) => a == b ? 0 : 5;

DayPlan plan(PlanSettings s, List<Attraction> shows, List<Session> times, {List<Restaurant> places = const [], int? now, bool Function(int)? rain, int Function(String?, String?)? walk}) =>
    planDay(settings: s, attractions: shows, sessions: times, restaurants: places, walk: walk ?? fiveMinutes, nowMin: now, rainAt: rain);

List<String> names(DayPlan p) => [for (final s in p.stops) '${hhmm(s.start)} ${s.name}'];

void main() {
  const noMeals = PlanSettings(lunch: false);

  test('it picks the times that fit them all in, where taking each first time would not', () {
    final p = plan(noMeals, [show('a'), show('b')], [at('a', t(11)), at('a', t(14)), at('b', t(11, 15))]);
    expect(names(p), ['11:15 b', '14:00 a']);
    expect(p.missed, isEmpty);
  });

  test('a must-see wins a clash, and the other says there was no room', () {
    final p = plan(noMeals.copyWith(wishes: {'b': Wish.must}), [show('a'), show('b')], [at('a', t(11)), at('b', t(11, 10))]);
    expect(names(p), ['11:10 b']);
    expect(p.missed.single, (attractionId: 'a', name: 'a', why: MissReason.noRoom));
  });

  test('today starts from now, and from the arrival and leaving times given', () {
    final shows = [show('a'), show('b'), show('c')];
    final times = [at('a', t(10, 30)), at('b', t(13)), at('c', t(17))];
    expect(names(plan(noMeals, shows, times, now: t(12))), ['13:00 b', '17:00 c']);
    final window = plan(noMeals.copyWith(arrive: () => t(10), leave: () => t(14)), shows, times);
    expect(names(window), ['10:30 a', '13:00 b']);
    expect(window.missed.single.why, MissReason.noRoom);
    expect(plan(noMeals, shows, times, now: t(12)).missed.single.why, MissReason.over);
  });

  test('walking is counted: a show too far to reach in time is not offered', () {
    final p = plan(noMeals, [show('a'), show('b')], [at('a', t(11)), at('b', t(11, 40))], walk: (from, to) => from == null ? 5 : 15);
    expect(p.stops, hasLength(1));
    expect(plan(noMeals, [show('a'), show('b')], [at('a', t(11)), at('b', t(11, 40))]).stops, hasLength(2));
  });

  test('party needs: loud shows left out unless a must, no steps, extra time when filling up', () {
    final shows = [show('loud', level: 'loud'), show('steps', step: false), show('calm')];
    final times = [at('loud', t(11)), at('steps', t(12)), at('calm', t(13), crowd: 'few-left')];
    final p = plan(noMeals.copyWith(avoidLoud: true, stepFree: true), shows, times);
    expect(names(p), ['13:00 calm']);
    expect({for (final m in p.missed) m.attractionId: m.why}, {'loud': MissReason.tooLoud, 'steps': MissReason.notStepFree});
    expect(p.stops.single.notes, contains(PlanNote.getThereEarly));
    final insisted = plan(noMeals.copyWith(avoidLoud: true, wishes: {'loud': Wish.must}), shows, times);
    expect(insisted.stops.first.notes, contains(PlanNote.loud));
  });

  test('cancelled and full times are never planned', () {
    final p = plan(noMeals, [show('a'), show('b')], [at('a', t(11), status: 'CANCELLED'), at('b', t(12), status: 'FULL')]);
    expect(p.stops, isEmpty);
    expect({for (final m in p.missed) m.attractionId: m.why}, {'a': MissReason.notOnToday, 'b': MissReason.full});
  });

  test('something open all day goes in the gap between shows', () {
    final shows = [show('a'), show('maze', mins: 40), show('b')];
    final times = [at('a', t(11)), at('maze', t(10), until: t(17), overlap: true), at('b', t(13))];
    final p = plan(noMeals, shows, times, now: t(10, 50));
    final maze = p.stops.singleWhere((s) => s.name == 'maze');
    expect(maze.notes, contains(PlanNote.anyTime));
    expect(maze.start >= t(11, 30) && maze.end <= t(13) - 10, isTrue, reason: '${hhmm(maze.start)}-${hhmm(maze.end)}');
  });

  test('something that opens several times a day is only visited while it is open', () {
    final shows = [show('maze', mins: 40), show('a')];
    final times = [at('maze', t(10), until: t(11), overlap: true), at('maze', t(13), until: t(14, 10), overlap: true), at('a', t(12))];
    final p = plan(noMeals, shows, times, now: t(10, 40));
    final maze = p.stops.singleWhere((s) => s.name == 'maze');
    expect(maze.start >= t(13) && maze.end <= t(14, 10), isTrue, reason: '${hhmm(maze.start)}-${hhmm(maze.end)}');
    expect(sessionFor(maze, times)!.id, 'maze@780');
    // the opening is put back past the visit: the plan says so
    final later = [at('maze', t(10), until: t(11), overlap: true), at('maze', t(13), until: t(14, 10), overlap: true, moved: t(13, 30)), at('a', t(12))];
    expect(checkPlan(p.stops, later, t(10, 40)).single.kind, ProblemKind.moved);
  });

  test('a show about to start is said to be too soon to walk to', () {
    final p = plan(noMeals, [show('a')], [at('a', t(11))], now: t(10, 58));
    expect(p.missed.single.why, MissReason.tooSoon);
  });

  test('lunch goes where it fits, somewhere open that has food to suit', () {
    final p = plan(const PlanSettings(diets: {'Vegan'}), [show('a'), show('b')], [at('a', t(11)), at('b', t(14))],
        places: [food('burgers'), food('greens', tags: ['vegan']), food('closed', hours: '17:00–22:00', tags: ['vegan'])]);
    final lunch = p.stops.singleWhere((s) => s.meal);
    expect(lunch.name, 'greens');
    expect(lunch.start >= lunchFrom && lunch.start <= lunchTo, isTrue);
    expect(p.noLunch, isFalse);
    expect(plan(const PlanSettings(diets: {'Nut free'}), [show('a')], [at('a', t(11))], places: [food('burgers')]).noLunch, isTrue);
  });

  test('an evening plan is dinner and the evening show; a day plan leaves the evening show out', () {
    final shows = [show('day'), show('kynren', category: 'EVENING_SHOW', mins: 90)];
    final times = [at('day', t(15)), at('kynren', t(20), mins: 90)];
    expect(plan(noMeals, shows, times).stops.map((s) => s.name), ['day']);
    final evening = plan(const PlanSettings(mode: PlanMode.evening, lunch: false, dinner: true), shows, times, places: [food('feast')]);
    expect(evening.stops.map((s) => s.name), ['feast', 'kynren']);
    expect(evening.stops.first.dinner, isTrue);
    expect(evening.stops.last.notes, contains(PlanNote.getThereEarly));
  });

  test('in rain a covered time is preferred', () {
    final shows = [show('open'), show('roof', covered: true)];
    final times = [at('open', t(11)), at('roof', t(11, 10))];
    final p = plan(noMeals, shows, times, rain: (_) => true);
    expect(p.stops.single.name, 'roof');
    expect(p.stops.single.notes, contains(PlanNote.coveredFromRain));
  });

  test('a far busier day than the park has is still planned without stalling', () {
    final shows = [for (var i = 0; i < 22; i++) show('s$i')];
    final times = [
      for (var i = 0; i < 18; i++)
        for (var k = 0; k < 5; k++) at('s$i', t(10) + i * 17 + k * 95),
      for (var i = 18; i < 22; i++) at('s$i', t(10), until: t(18), overlap: true),
    ];
    final took = Stopwatch()..start();
    final p = plan(const PlanSettings(), shows, times, places: [food('f')]);
    expect(took.elapsedMilliseconds, lessThan(4000));
    expect(p.stops.length, greaterThan(10));
  });

  test('settings go to the assistant and back unchanged', () {
    const s = PlanSettings(mode: PlanMode.evening, arrive: 660, wishes: {'a': Wish.must, 'b': Wish.skip}, dinner: true, diets: {'Vegan'}, slowPace: true);
    expect(PlanSettings.fromJson(s.toJson()).toJson(), s.toJson());
    expect(s.pace, 50);
  });

  group('a saved plan', () {
    final shows = [show('a'), show('b'), show('c')];
    final made = plan(noMeals, shows, [at('a', t(11)), at('b', t(13)), at('c', t(15))]);

    test('says what has changed: cancelled, moved, full, or too far to reach', () {
      final changed = [at('a', t(11)), at('b', t(13), moved: t(13, 30)), at('c', t(15), status: 'CANCELLED')];
      final problems = checkPlan(made.stops, changed, t(10));
      expect(problems.map((p) => (p.kind, p.stop.name)), [(ProblemKind.moved, 'b'), (ProblemKind.cancelled, 'c')]);
      expect(problems.first.newStart, t(13, 30));
      final late = checkPlan(made.stops, [at('a', t(11)), at('b', t(13)), at('c', t(15))], t(10, 55), walkFromHere: (_) => 12);
      expect(late.single.kind, ProblemKind.cannotMakeIt);
      expect(checkPlan(made.stops, const [], t(10)), isEmpty, reason: 'no programme loaded: nothing is claimed');
    });

    test('a time staff have touched comes back under a new id and is still the same show', () {
      final retouched = Session.fromJson({'id': 'real-row', 'attractionId': 'b', 'startTime': '2026-12-08T13:00:00.000Z', 'endTime': '2026-12-08T13:30:00.000Z', 'revisedStart': '2026-12-08T13:20:00.000Z', 'status': 'DELAYED', 'attraction': {'id': 'b', 'slug': 'b', 'name': 'b', 'category': 'LAKE'}});
      final problems = checkPlan(made.stops, [at('a', t(11)), retouched, at('c', t(15))], t(10));
      expect(problems.single.kind, ProblemKind.moved);
      expect(sessionFor(made.stops[1], [retouched])!.id, 'real-row');
    });

    test('picks made by hand or by the group become the plan, keeping meals that fit round them', () {
      const lunch = PlanStop(meal: true, name: 'lunch', start: 720, end: 760);
      const clashing = PlanStop(meal: true, dinner: true, name: 'tea', start: 900, end: 940);
      final stops = stopsFromPicks(picks: {'c@900', 'a@660'}, sessions: [at('a', t(11)), at('b', t(13)), at('c', t(15))], attractions: shows, meals: [lunch, clashing], walk: fiveMinutes);
      expect(stops.map((s) => s.name), ['a', 'lunch', 'c']);
    });

    test('re-planning keeps what has been seen out of it', () {
      final rest = forTheRest(SavedPlan('2026-12-08', const PlanSettings(), made.stops), t(12));
      expect(rest.wishFor('a'), Wish.skip);
      expect(rest.wishFor('b'), Wish.nice);
    });

    test('spare time finds a show that fits before the next stop', () {
      final extra = [...shows, show('x', mins: 20)];
      final times = [at('c', t(15)), at('x', t(12, 30), mins: 20)];
      final found = spareTime(stops: [made.stops.last], attractions: extra, sessions: times, nowMin: t(12), walk: fiveMinutes);
      expect(found?.attraction.id, 'x');
      expect(spareTime(stops: [made.stops.last], attractions: extra, sessions: times, nowMin: t(14, 50), walk: fiveMinutes), isNull);
      // not something they crossed off
      expect(spareTime(stops: [made.stops.last], attractions: extra, sessions: times, nowMin: t(12), walk: fiveMinutes, settings: const PlanSettings(wishes: {'x': Wish.skip})), isNull);
    });
  });
}
