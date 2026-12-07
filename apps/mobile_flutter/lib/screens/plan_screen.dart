import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/auth.dart';
import '../core/eat_logic.dart' show dietFilters;
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/my_day.dart';
import '../core/planner/live.dart';
import '../core/planner/planner.dart';
import '../core/planner/walking.dart';
import '../core/push.dart' show notificationsReach;
import '../core/search_logic.dart' show categoryWords;
import '../core/sync.dart';
import '../core/theme.dart';
import '../core/visit.dart' show inPark, leaveBuffer;
import '../core/weather_tips.dart' show hourly, rainLikely;
import '../l10n/tr.dart';
import '../ui/controls.dart';
import '../ui/grouped_list.dart';
import '../ui/ph.dart';
import '../ui/popups.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import 'plan/assistant_sheet.dart';
import 'plan/plan_parts.dart';

/// The day being planned and what is known about it.
class _Day {
  final String date;
  final bool today;
  final Bundle? bundle;
  final List<Session> sessions;

  /// The shows with a time that day, in the park's own order.
  final List<Attraction> shows;

  /// The time now, when the day is today.
  final int? now;
  const _Day(this.date, this.today, this.bundle, this.sessions, this.shows, this.now);
}

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  PlanSettings? _settings;
  DayPlan? _draft;
  SavedPlan? _saved;
  bool _editing = false, _saving = false, _assistant = false;
  String? _loadedFor, _note;
  bool _offerSignIn = false;
  Map<String, dynamic>? _weather;

  /// The next day with a programme, when today has nothing left.
  Bundle? _later;
  String? _laterFor;
  Timer? _tick;
  MyDayState? _myDay;
  final _result = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sync = context.read<SyncState>();
      if (sync.date != ukTodayStr()) sync.setDate(ukTodayStr());
      _myDay = context.read<MyDayState>()..watchGroup(true);
    });
    api('/weather').then((w) {
      if (mounted && w is Map<String, dynamic>) setState(() => _weather = w);
    }).catchError((_) {});
    api('/planner/assistant').then((r) {
      if (mounted && r is Map && r['available'] == true) setState(() => _assistant = true);
    }).catchError((_) {});
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _myDay?.watchGroup(false);
    super.dispose();
  }

  _Day _dayFrom(Bundle? bundle) {
    final today = ukTodayStr();
    final clock = ukNow();
    final nowMin = clock.hour * 60 + clock.minute;
    var date = today;
    var data = bundle?.date == today ? bundle : null;
    final left = data?.sessions.any((s) => s.status != 'CANCELLED' && sessionSpan(s).end > nowMin) ?? false;
    final next = data?.nextProgramDate;
    if (data != null && !left && next != null && next.compareTo(today) > 0) {
      date = next;
      _fetchLater(next);
      data = _later?.date == next ? _later : null;
    }
    final sessions = data?.sessions ?? const <Session>[];
    final on = {for (final s in sessions) s.attractionId};
    final shows = [for (final a in data?.attractions ?? const <Attraction>[]) if (on.contains(a.id)) a]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return _Day(date, date == today, data ?? bundle, sessions, shows, date == today ? nowMin : null);
  }

  void _fetchLater(String date) {
    if (_laterFor == date) return;
    _laterFor = date;
    api('/sync/bundle?date=$date').then((j) {
      if (mounted) setState(() => _later = Bundle.fromJson(j as Map<String, dynamic>));
    }).catchError((_) {
      _laterFor = null; // try again on the next look
    });
  }

  PlanSettings _settingsFor(_Day day) {
    final evening = (day.now ?? 0) >= 16 * 60;
    return _settings ?? PlanSettings(mode: evening ? PlanMode.evening : PlanMode.day, lunch: !evening, dinner: evening);
  }

  int Function(String?, String?) _walk(_Day day, PlanSettings s) {
    final gps = context.read<LocationState>().gps;
    return walkingTimes(
      pois: day.bundle?.pois ?? const [],
      grid: day.bundle?.defaultMap?.walkGrid,
      pace: s.pace,
      here: day.today && gps != null && inPark(gps) ? gps : null,
    );
  }

  bool _rain(_Day day, int minute) => hourly(_weather).any((h) => DateFormat('yyyy-MM-dd').format(h.at) == day.date && h.at.hour == minute ~/ 60 && (h.rain ?? 0) >= rainLikely);

  DayPlan _make(_Day day, PlanSettings s, {int? from}) => planDay(
        settings: s,
        attractions: day.shows,
        sessions: day.sessions,
        restaurants: day.bundle?.restaurants ?? const [],
        walk: _walk(day, s),
        nowMin: from ?? day.now,
        rainAt: (m) => _rain(day, m),
      );

  void _change(_Day day, PlanSettings next) => setState(() {
        _settings = next;
        if (_draft != null) _draft = _make(day, next);
      });

  void _plan(_Day day) {
    setState(() {
      _settings = _settingsFor(day);
      _draft = _make(day, _settings!);
    });
    _showResult();
  }

  void _showResult() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = _result.currentContext;
        if (at != null) Scrollable.ensureVisible(at, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
      });

  /// Keeps the plan on the phone, makes its shows the day's picks (shared with a group), and asks the server to send
  /// reminders and changes when the guest is signed in.
  Future<void> _save(_Day day, List<PlanStop> stops, PlanSettings settings) async {
    final user = context.read<AuthState>().user;
    final myDay = context.read<MyDayState>();
    final sync = context.read<SyncState>();
    final plan = SavedPlan(day.date, settings, stops, picked: day.today);
    final ids = {for (final s in stops) ?s.sessionId};
    setState(() {
      _saved = plan;
      _editing = false;
      _draft = null;
      _saving = true;
      _note = null;
      _offerSignIn = false;
    });
    await savePlan(plan);
    if (day.today) await myDay.setPicks(ids);
    String? note;
    if (user == null) {
      note = notificationsReach ? tr('Saved on this phone. Sign in to be reminded and told of changes.') : tr('Saved on this phone. Check back here for changes.');
    } else if (ids.isNotEmpty) {
      try {
        await api('/itinerary', method: 'POST', body: {'date': day.date, 'showSessionIds': ids.toList()});
        note = notificationsReach ? tr('✓ Saved — we’ll remind you before each show starts.') : tr('Saved. This phone is not getting notifications, so check back here for changes.');
        unawaited(sync.refresh());
      } catch (_) {
        note = tr('Saved on this phone. Reminders could not be set up. Save again when you have signal.');
      }
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _note = note;
      _offerSignIn = user == null && notificationsReach;
    });
  }

  /// Plans what is left of the day again, keeping what has been seen and what is on now.
  Future<void> _replan(_Day day) async {
    final saved = _saved!;
    final now = day.now;
    if (now == null) return _save(day, _make(day, saved.settings).stops, saved.settings);
    bool off(PlanStop s) => s.sessionId != null && s.end > now && (sessionFor(s, day.sessions)?.status ?? 'CANCELLED') == 'CANCELLED';
    final from = saved.stops.where((s) => s.start <= now && s.end > now && !off(s)).fold(now, (t, s) => math.max(t, s.end));
    final rest = _make(day, forTheRest(saved, from), from: from);
    await _save(day, [...saved.stops.where((s) => s.start < from && !off(s)), ...rest.stops], saved.settings);
  }

  Future<void> _clear(_Day day) async {
    final myDay = context.read<MyDayState>();
    final user = context.read<AuthState>().user;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => KDialog(
        icon: Ph.trash,
        title: tr('Clear this plan?'),
        message: myDay.inGroup ? tr('Your group keeps its shows.') : tr('Your picked shows and their reminders are removed.'),
        danger: true,
        primary: (label: tr('Clear the plan'), onPressed: () => Navigator.pop(dialog, true)),
        others: [(label: tr('Keep it'), onPressed: () => Navigator.pop(dialog, false))],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _saved = null;
      _draft = null;
      _note = null;
      _offerSignIn = false;
    });
    await savePlan(null);
    if (day.today && !myDay.inGroup) await myDay.clear();
    if (user != null) {
      try {
        await api('/itinerary', method: 'POST', body: {'date': day.date, 'showSessionIds': const <String>[]});
      } catch (_) {}
    }
  }

  /// Keeps the saved plan and the day's picks together: a show time staff have changed comes back under a new id, and a
  /// plan saved ahead of its day becomes the picks when the day comes.
  Future<void> _keepInStep(_Day day) async {
    final saved = _saved;
    if (saved == null || saved.date != day.date || _saving || !mounted || day.sessions.isEmpty) return;
    final moved = <String, String>{};
    for (final stop in saved.stops) {
      final found = sessionFor(stop, day.sessions);
      if (found != null && found.id != stop.sessionId) moved[stop.sessionId!] = found.id;
    }
    final fresh = day.today && !saved.picked;
    if (moved.isEmpty && !fresh) return;
    final myDay = context.read<MyDayState>();
    final stops = [for (final s in saved.stops) moved.containsKey(s.sessionId) ? s.withSession(moved[s.sessionId]!) : s];
    final next = SavedPlan(saved.date, saved.settings, stops, picked: saved.picked || fresh);
    setState(() => _saved = next);
    await savePlan(next);
    if (fresh && !myDay.inGroup && myDay.ids.isEmpty) {
      await myDay.setPicks({for (final s in stops) ?s.sessionId});
    } else if (day.today && myDay.ids.any(moved.containsKey)) {
      await myDay.setPicks({for (final id in myDay.ids) moved[id] ?? id});
    }
  }

  void _openAssistant(_Day day) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: context.ui.card,
      builder: (_) => AssistantSheet(
        settings: _settingsFor(day),
        date: day.date,
        apply: (s) {
          final plan = _make(day, s);
          if (mounted) {
            setState(() {
              _settings = s;
              _draft = plan;
              _editing = true;
            });
          }
          return plan;
        },
      ),
    ).then((_) {
      if (mounted && _draft != null) _showResult();
    });
  }

  void _openStop(_Day day, PlanStop stop) {
    if (stop.meal) {
      final place = day.bundle?.restaurants.where((r) => r.id == stop.restaurantId).firstOrNull;
      if (place != null) context.push('/restaurant/${place.slug}');
    } else {
      final show = day.shows.where((a) => a.id == stop.attractionId).firstOrNull;
      if (show != null) context.push('/attraction/${show.slug}');
    }
  }

  Color _colorOf(_Day day, PlanStop stop) {
    if (stop.meal) return Tokens.gold;
    final show = day.shows.where((a) => a.id == stop.attractionId).firstOrNull;
    return categoryColor[show?.category] ?? context.ui.primary;
  }

  Widget _timeline(_Day day, List<PlanStop> stops, {int? nowMin}) => PlanTimeline(stops: stops, nowMin: nowMin, colorOf: (s) => _colorOf(day, s), onTap: (s) => _openStop(day, s));

  /// A card about something to act on.
  Widget _prompt({required IconData icon, required Color color, required String title, required List<String> lines, String? button, VoidCallback? onPressed}) {
    final c = context.ui;
    return KCard(
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 40, height: 40, decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle), child: Icon(icon, size: 20, color: color)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
            for (final line in lines) Padding(padding: const EdgeInsets.only(top: 3), child: Text(line, style: TextStyle(fontSize: 13.5, height: 1.35, color: c.sub))),
            if (button != null) Padding(padding: const EdgeInsets.only(top: 10), child: KButton(button, small: true, onPressed: onPressed)),
          ]),
        ),
      ]),
    );
  }

  // ---- the plan being followed

  List<Widget> _following(_Day day, SavedPlan saved) {
    final c = context.ui;
    final now = day.now;
    final myDay = context.watch<MyDayState>();
    final gps = context.watch<LocationState>().gps;
    final walk = _walk(day, saved.settings);
    String? placeOf(PlanStop s) => s.meal
        ? day.bundle?.restaurants.where((r) => r.id == s.restaurantId).firstOrNull?.placeId
        : day.shows.where((a) => a.id == s.attractionId).firstOrNull?.placeId;
    final here = day.today && gps != null && inPark(gps);
    final problems = checkPlan(saved.stops, day.sessions, now ?? 0, walkFromHere: here ? (s) => walk(null, placeOf(s)) : null);
    final next = now == null ? null : saved.stops.where((s) => s.start > now).firstOrNull;
    final over = now != null && saved.stops.every((s) => s.end <= now);
    final last = now == null ? null : saved.stops.where((s) => s.end <= now).lastOrNull;
    final spare = now == null || problems.isNotEmpty
        ? null
        : spareTime(stops: saved.stops, attractions: day.shows, sessions: day.sessions, nowMin: now, walk: walk, settings: saved.settings, from: here || last == null ? null : placeOf(last));

    var changedPicks = false;
    if (now != null && day.sessions.isNotEmpty && !_saving && myDay.ids.isNotEmpty) {
      bool ahead(Session s) => s.status != 'CANCELLED' && sessionSpan(s).end > now;
      final planned = {for (final stop in saved.stops) if (sessionFor(stop, day.sessions) case final s? when ahead(s)) s.id};
      final picked = {for (final s in day.sessions) if (myDay.ids.contains(s.id) && ahead(s)) s.id};
      changedPicks = !setEquals(planned, picked);
    }

    String problemWords(PlanProblem p) => switch (p.kind) {
          ProblemKind.cancelled => tr('{name} has been cancelled', args: {'name': p.stop.name}),
          ProblemKind.full => tr('{name} is now full', args: {'name': p.stop.name}),
          ProblemKind.moved => tr('{name} now starts at {time}', args: {'name': p.stop.name, 'time': hhmm(p.newStart!)}),
          ProblemKind.cannotMakeIt => tr('You may not reach {name} in time', args: {'name': p.stop.name}),
        };

    return [
      if (problems.isNotEmpty)
        _prompt(icon: Ph.warning, color: Tokens.danger, title: tr('Your plan needs a change'), lines: [for (final p in problems) problemWords(p)], button: tr('Plan the rest again'), onPressed: () => _replan(day))
      else if (next != null)
        () {
          final minutes = here ? walk(null, placeOf(next)) : next.walk;
          final leaveAt = next.start - minutes - leaveBuffer;
          return _prompt(
            icon: Ph.personSimpleWalk,
            color: now! >= leaveAt ? Tokens.warn : c.link,
            title: now >= leaveAt ? tr('Time to set off') : tr('Leave by {time}', args: {'time': hhmm(leaveAt)}),
            lines: [tr('{name} at {time}', args: {'name': next.name, 'time': hhmm(next.start)}), if (minutes > 0) tr('{n} min walk', args: {'n': minutes})],
          );
        }(),
      if (spare != null)
        _prompt(
          icon: Ph.sparkle,
          color: Tokens.ok,
          title: tr('You have time to spare'),
          lines: [tr('{name} at {time}', args: {'name': spare.attraction.name, 'time': hhmm(spare.start)}), if (spare.walk > 0) tr('{n} min walk', args: {'n': spare.walk})],
          button: tr('Add it to my plan'),
          onPressed: () {
            final stop = PlanStop(sessionId: spare.session.id, planned: plannedStart(spare.session), attractionId: spare.attraction.id, name: spare.attraction.name, start: spare.start, end: spare.end, walk: spare.walk, notes: [if (spare.session.canOverlap) PlanNote.anyTime]);
            _save(day, [...saved.stops, stop]..sort((a, b) => a.start.compareTo(b.start)), saved.settings);
          },
        ),
      if (changedPicks)
        _prompt(
          icon: Ph.usersThree,
          color: c.link,
          title: myDay.inGroup ? tr('Your group’s shows have changed') : tr('Your picked shows have changed'),
          lines: const [],
          button: tr('Update my plan'),
          onPressed: () => _save(day, stopsFromPicks(picks: myDay.ids, sessions: day.sessions, attractions: day.shows, meals: saved.stops, walk: walk), saved.settings),
        ),
      if (over) _prompt(icon: Ph.checkCircleFill, color: Tokens.ok, title: tr('That was your plan for today'), lines: const []),
      PlanHeading(day.today ? tr('Your plan for today') : tr('Your plan for {day}', args: {'day': longDay(day.date)})),
      if (saved.stops.isEmpty) Text(tr('Nothing is left in your plan.'), style: TextStyle(fontSize: 13.5, color: c.sub)) else _timeline(day, saved.stops, nowMin: now),
      if (_note != null) KCard(color: c.tint, padding: const EdgeInsets.all(14), child: Text(_note!, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: c.text))),
      if (_offerSignIn) KButton(tr('Sign in to save & get reminders'), full: true, variant: ButtonVariant.soft, onPressed: () => context.push('/auth')),
      if (day.today && !over) KButton(tr('Plan the rest again'), full: true, loading: _saving, onPressed: () => _replan(day)),
      KButton(
        tr('Change my choices'),
        full: true,
        variant: ButtonVariant.soft,
        onPressed: () => setState(() {
          _settings = saved.settings;
          _draft = null;
          _editing = true;
        }),
      ),
      Center(child: Tap(onTap: () => _clear(day), label: tr('Clear this plan'), child: Padding(padding: const EdgeInsets.all(10), child: Text(tr('Clear this plan'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.sub))))),
    ];
  }

  // ---- making a plan

  Widget _wishButton({required IconData icon, required bool on, required Color color, required String label, required VoidCallback onTap}) => Tap(
        onTap: onTap,
        label: label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
          child: Container(width: 34, height: 34, decoration: BoxDecoration(color: on ? color : context.ui.soft, shape: BoxShape.circle), child: Icon(icon, size: 16, color: on ? Colors.white : context.ui.sub)),
        ),
      );

  Widget _showLine(_Day day, PlanSettings s, Attraction a) {
    final c = context.ui;
    final wish = s.wishFor(a.id);
    final times = [for (final x in day.sessions) if (x.attractionId == a.id && x.status != 'CANCELLED') hhmm(sessionSpan(x).start)]..sort();
    void set(Wish w) => _change(day, s.copyWith(wishes: {...s.wishes, a.id: wish == w ? Wish.nice : w}));
    return ListLine(
      color: wish == Wish.must ? c.tint : null,
      chevron: false,
      leading: Container(width: 10, height: 10, decoration: BoxDecoration(color: categoryColor[a.category] ?? c.sub, shape: BoxShape.circle)),
      title: a.name,
      heading: Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: listTitleStyle(context).copyWith(color: wish == Wish.skip ? c.sub : null, decoration: wish == Wish.skip ? TextDecoration.lineThrough : null)),
      sub: '${tr(categoryWords(a.category))} · ${times.join(', ')}',
      actions: [
        _wishButton(icon: wish == Wish.must ? Ph.starFill : Ph.star, on: wish == Wish.must, color: c.primary, label: tr('Must see {name}', args: {'name': a.name}), onTap: () => set(Wish.must)),
        _wishButton(icon: Ph.x, on: wish == Wish.skip, color: c.sub, label: tr('Skip {name}', args: {'name': a.name}), onTap: () => set(Wish.skip)),
      ],
    );
  }

  List<Widget> _choosing(_Day day) {
    final c = context.ui;
    final s = _settingsFor(day);
    final myDay = context.watch<MyDayState>();
    final draft = _draft;
    final evening = s.mode == PlanMode.evening;
    Widget chips(List<Widget> items) => Wrap(spacing: 8, runSpacing: 10, children: items);

    return [
      if (_assistant)
        KCard(
          onTap: () => _openAssistant(day),
          color: c.tint,
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(Ph.sparkle, size: 24, color: c.link),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Tell us about your visit'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
                Padding(padding: const EdgeInsets.only(top: 3), child: Text(tr('Say it in your own words and we’ll set up the planner.'), style: TextStyle(fontSize: 13, color: c.sub))),
              ]),
            ),
            Icon(Ph.caretRight, size: 20, color: c.sub),
          ]),
        ),
      chips([
        KChip(tr('Whole day'), active: !evening, onTap: () => _change(day, s.copyWith(mode: PlanMode.day, lunch: true, dinner: false))),
        KChip(tr('Just the evening'), active: evening, onTap: () => _change(day, s.copyWith(mode: PlanMode.evening, lunch: false, dinner: true))),
      ]),
      Row(children: [
        Expanded(child: TimeChoice(label: tr('Arriving'), value: s.arrive, onChanged: (v) => _change(day, s.copyWith(arrive: () => v)))),
        const SizedBox(width: 10),
        Expanded(child: TimeChoice(label: tr('Leaving'), value: s.leave, onChanged: (v) => _change(day, s.copyWith(leave: () => v)))),
      ]),
      PickMany<String>(
        icon: Ph.usersThree,
        label: tr('Who’s coming?'),
        none: tr('Nothing to note'),
        options: [
          (value: 'children', name: tr('Children')),
          (value: 'stepFree', name: tr('Wheelchair or pushchair')),
          (value: 'slow', name: tr('Walking is hard')),
          (value: 'quiet', name: tr('Noise is a problem')),
        ],
        chosen: {if (s.withChildren) 'children', if (s.stepFree) 'stepFree', if (s.slowPace) 'slow', if (s.avoidLoud) 'quiet'},
        onChanged: (v) => _change(day, s.copyWith(withChildren: v.contains('children'), stepFree: v.contains('stepFree'), slowPace: v.contains('slow'), avoidLoud: v.contains('quiet'))),
      ),
      PickMany<String>(
        icon: Ph.forkKnife,
        label: tr('Time to eat'),
        none: tr('No meal break'),
        options: [(value: 'lunch', name: tr('Lunch', ctx: 'meal')), (value: 'dinner', name: tr('Dinner', ctx: 'meal'))],
        chosen: {if (s.lunch) 'lunch', if (s.dinner) 'dinner'},
        onChanged: (v) => _change(day, s.copyWith(lunch: v.contains('lunch'), dinner: v.contains('dinner'))),
      ),
      if (s.lunch || s.dinner)
        PickMany<String>(
          icon: Ph.listChecks,
          label: tr('Food needs'),
          none: tr('No preference'),
          options: [for (final d in dietFilters) (value: d, name: tr(d))],
          chosen: s.diets,
          onChanged: (v) => _change(day, s.copyWith(diets: v)),
        ),
      PlanHeading(tr('Shows')),
      Text(tr('Star the ones you must see and cross off the ones to leave out.'), style: TextStyle(fontSize: 13.5, height: 1.35, color: c.sub)),
      GroupedList(indent: 36, rows: [for (final a in day.shows) _showLine(day, s, a)]),
      KButton(evening ? tr('Plan my evening') : tr('Plan my day'), full: true, icon: Ph.sparkle, onPressed: () => _plan(day)),
      if (draft != null) ..._outcome(day, s, draft, myDay.inGroup),
      if (_saved != null)
        Center(
          child: Tap(
            onTap: () => setState(() {
              _editing = false;
              _draft = null;
            }),
            label: tr('Back to my saved plan'),
            child: Padding(padding: const EdgeInsets.all(10), child: Text(tr('Back to my saved plan'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.link))),
          ),
        ),
    ];
  }

  List<Widget> _outcome(_Day day, PlanSettings s, DayPlan draft, bool inGroup) {
    final c = context.ui;
    final shows = draft.stops.where((x) => !x.meal).length;
    final missed = [for (final m in draft.missed) if (m.why != MissReason.notWanted) m];
    Widget cell(String n, String label) => Expanded(
          child: Column(children: [
            Text(n, style: TextStyle(fontFamily: Tokens.display, fontSize: 15.5, fontWeight: FontWeight.w800, color: c.link)),
            const SizedBox(height: 2),
            Text(label.toUpperCase(), textAlign: TextAlign.center, style: TextStyle(fontSize: 11, letterSpacing: 0.4, color: c.sub)),
          ]),
        );
    return [
      Padding(key: _result, padding: const EdgeInsets.only(top: 8), child: PlanHeading(s.mode == PlanMode.evening ? tr('Your evening, planned') : tr('Your day, planned'))),
      if (draft.stops.isEmpty)
        _prompt(icon: Ph.info, color: c.link, title: tr('Nothing could be scheduled'), lines: [tr('Try different times, or check you’re on an open day.')])
      else ...[
        KCard(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(children: [
            cell('$shows', trn(shows, 'Show', 'Shows')),
            cell('${hhmm(draft.stops.first.start)}–${hhmm(draft.stops.last.end)}', tr('Your window')),
            cell(tr('{n}m', args: {'n': draft.walking}), tr('Walking')),
          ]),
        ),
        _timeline(day, draft.stops),
      ],
      if (draft.noLunch) Text(tr('Lunch didn’t fit. Try other times or food choices.'), style: TextStyle(fontSize: 13.5, color: Tokens.warn)),
      if (draft.noDinner) Text(tr('Dinner didn’t fit. Try other times or food choices.'), style: TextStyle(fontSize: 13.5, color: Tokens.warn)),
      if (missed.isNotEmpty)
        KCard(
          color: c.tint,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Couldn’t fit these in'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: c.text)),
            for (final m in missed) Padding(padding: const EdgeInsets.only(top: 5), child: Text('${m.name}: ${missWords(m.why)}', style: TextStyle(fontSize: 13.5, height: 1.35, color: c.sub))),
          ]),
        ),
      if (draft.stops.isNotEmpty) ...[
        KButton(inGroup && day.today ? tr('Save and share with my group') : tr('Save my plan'), full: true, loading: _saving, onPressed: () => _save(day, draft.stops, s)),
        Text(tr('Show times can change on the day. Come back here and the plan will tell you.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: c.sub)),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final sync = context.watch<SyncState>();
    final day = _dayFrom(sync.bundle);
    if (day.shows.isNotEmpty && _loadedFor != day.date) {
      _loadedFor = day.date;
      loadPlan(day.date).then((p) {
        if (mounted) setState(() => _saved = p);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepInStep(day));
    final saved = _saved?.date == day.date ? _saved : null;

    return KScreen(
      title: tr('Build my perfect day'),
      subtitle: tr('Shows, meals and walks in the best order'),
      page: 'plan',
      colors: featureGradient['programme'],
      children: [
        if (!day.today) Text(tr('No more shows today. This plan is for {day}.', args: {'day': longDay(day.date)}), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.link)),
        if (day.shows.isEmpty && (sync.loading || (!day.today && _later == null && sync.online)))
          const LinearProgressIndicator(minHeight: 2)
        else if (day.shows.isEmpty)
          _prompt(icon: Ph.calendarBlank, color: c.link, title: tr('No shows to plan yet'), lines: [sync.online ? tr('The programme has no shows listed.') : tr('Connect once to download the programme. After that this works offline.')])
        else if (saved != null && !_editing)
          ..._following(day, saved)
        else
          ..._choosing(day),
      ],
    );
  }
}
