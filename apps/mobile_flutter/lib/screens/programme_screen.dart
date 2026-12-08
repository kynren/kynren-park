import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../app/shell.dart' show navClearance;
import '../core/auth.dart';
import '../core/calendar.dart';
import '../core/favorites.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/my_day.dart';
import '../core/notifications.dart';
import '../core/programme_logic.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../ui/controls.dart';
import '../ui/cover.dart';
import '../ui/next_day.dart';
import '../ui/reveal.dart';
import '../ui/skeleton.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import 'map/map_logic.dart' show walkMinsToPoi;
import '../ui/grouped_list.dart';
import '../ui/ph.dart';
import '../ui/programme_card.dart';
import '../ui/show_cards.dart';
import '../l10n/tr.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/app_link.dart';

// Screen edge, then the card's own padding: the ruler and every show's timeline sit inside identical
// cards, so their hours line up.
const _edge = 20.0;
const _cardPad = 14.0;
// Half the tick label's width: the leftmost/rightmost ticks are centred on the very edge of the
// scrollable ruler, so without this lead-in/trail-out room their labels would be clipped.
const _tickPad = 20.0;
const _rulerH = 46.0;

int _mins(String iso) {
  final d = DateTime.parse(iso).toUtc();
  return d.hour * 60 + d.minute;
}

class ProgrammeScreen extends StatefulWidget {
  const ProgrammeScreen({super.key});
  @override
  State<ProgrammeScreen> createState() => _ProgrammeScreenState();
}

enum _Filter { all, soon, mine, favourites, day, evening }

String _filterLabel(_Filter f) => switch (f) {
      _Filter.all => tr('All'),
      _Filter.soon => tr('On now & soon'),
      _Filter.mine => tr('My day'),
      _Filter.favourites => tr('Favourites'),
      _Filter.day => tr('Daytime'),
      _Filter.evening => tr('Evening'),
    };

/// Whether the guest last looked at the day as picture cards or as the time bar.
const _viewKey = 'kynren_programme_view';

class _ProgrammeScreenState extends State<ProgrammeScreen> {
  Timer? _tick;
  _Filter _filter = _Filter.all;
  bool _timeline = false;
  /// The show times this guest (or their group) picked for today.
  Set<String> get _mine => context.read<MyDayState>().ids;

  @override
  void initState() {
    super.initState();
    // The programme always reflects the current day; the date is not selectable.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final sync = context.read<SyncState>();
      final today = ukTodayStr();
      if (sync.date != today) sync.setDate(today);
      context.read<UnreadNotifications>().refresh();
    });
    SharedPreferences.getInstance().then((p) {
      if (mounted && p.getString(_viewKey) == 'timeline') setState(() => _timeline = true);
    }).catchError((_) {});
    // Re-check which sessions have finished once a minute so a show drops off on its own.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _setView(bool timeline) {
    setState(() => _timeline = timeline);
    SharedPreferences.getInstance().then((p) => p.setString(_viewKey, timeline ? 'timeline' : 'cards')).catchError((_) => false);
  }

  Future<void> _addToCalendar(Session s) async {
    try {
      await addSessionToCalendar(s);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Couldn’t open your calendar. Try again.'))));
    }
  }

  void _toggleMine(Session s) => context.read<MyDayState>().toggle(s.id);

  void _clearMine() {
    context.read<MyDayState>().clear();
    if (_filter == _Filter.mine) setState(() => _filter = _Filter.all);
  }

  Future<void> _share(String text) async {
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Couldn’t open sharing. Try again.'))));
    }
  }

  Future<void> _addAllToCalendar(List<Session> sessions) async {
    try {
      await addSessionsToCalendar(sessions);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Couldn’t open your calendar. Try again.'))));
    }
  }

  int? _walkTo(Attraction a, Geo? from, List<Poi> pois) => walkMinsToPoi(from, a.placeId, pois);

  void _openSession(Session s, Attraction a, {int? walk}) {
    final c = context.ui;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.card,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => _SessionSheet(
          session: s,
          attraction: a,
          walk: walk,
          picked: _mine.contains(s.id),
          onPick: () {
            _toggleMine(s);
            setSheet(() {});
          },
          onCalendar: () {
            Navigator.pop(sheet);
            _addToCalendar(s);
          },
          onMap: () {
            Navigator.pop(sheet);
            context.go('/map?focus=${a.id}');
          },
          onOpen: () {
            Navigator.pop(sheet);
            context.push('/attraction/${a.slug}');
          },
          onShare: () {
            Navigator.pop(sheet);
            _share(withAppLink(tr('{name} · {time} today at Kynren – The Storied Lands', args: {'name': a.name, 'time': fmtTime(s.revisedStart ?? s.startTime)}), '/attraction/${a.slug}'));
          },
        ),
      ),
    );
  }

  /// One show as a picture card with its times as buttons.
  Widget _showCard(Attraction a, List<Session> sessions, RunLine? line, {required bool featured, required int? walk, required bool fav, required VoidCallback onFav}) {
    final status = _statusOf(sessions);
    final badge = status != null
        ? (text: status.$1, color: status.$2)
        : line != null && (line.live || line.soon)
            ? (text: line.text, color: line.live ? Tokens.danger : const Color(0xFFD97706))
            : null;
    TimeButton time(Session s) {
      final dead = s.status == 'CANCELLED', picked = _mine.contains(s.id);
      final at = fmtTime(s.revisedStart ?? s.startTime);
      return TimeButton(
        text: dead ? tr('{time} cancelled', args: {'time': at}) : '${picked ? '✓ ' : ''}$at',
        kind: dead ? TimeKind.cancelled : picked ? TimeKind.picked : s.id == line?.session.id ? TimeKind.next : TimeKind.later,
        label: '$at, ${picked ? tr('in your day') : tr('details')}',
        onTap: () => _openSession(s, a, walk: walk),
      );
    }

    return ProgrammeCard(
      name: a.name,
      picture: showPicture(a),
      color: categoryColor[a.category] ?? Tokens.brand,
      eyebrow: featured && line != null ? (line.live ? tr('ON NOW') : tr('UP NEXT')) : null,
      badge: badge,
      meta: [
        if (a.sortOrder >= 90) tr('NEW'), // convention: a high sortOrder flags "new" attractions
        tr('{n} mins', args: {'n': a.durationMins}),
        if (walk != null) tr('{n} min walk', args: {'n': walk}),
      ].join(' · '),
      actions: [
        PictureButton(icon: fav ? Ph.heartFill : Ph.heart, color: fav ? Tokens.danger : null, label: fav ? tr('Remove {name} from your favourites', args: {'name': a.name}) : tr('Add {name} to your favourites', args: {'name': a.name}), onTap: onFav),
        PictureButton(icon: Ph.mapPin, label: tr('Show {name} on the map', args: {'name': a.name}), onTap: () => context.go('/map?focus=${a.id}')),
      ],
      // something running all day (a maze) has one button for its hours rather than a wall of times
      times: sessions.length > 4
          ? [TimeButton(text: tr('From {from} to {to}', args: {'from': fmtTime(sessions.first.startTime), 'to': fmtTime(sessions.last.endTime)}), kind: TimeKind.later, label: tr('Details for {name}', args: {'name': a.name}), onTap: () => _openSession(line?.session ?? sessions.first, a, walk: walk))]
          : [for (final s in sessions) time(s)],
      onOpen: () => context.push('/attraction/${a.slug}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<MyDayState>(); // picks (shared with a group) change the screen
    final c = context.ui;
    final bundle = context.watch<SyncState>().bundle;
    final gps = context.watch<LocationState>().gps;
    final user = context.watch<AuthState>().user;
    final today = ukTodayStr();
    final trackW = MediaQuery.sizeOf(context).width - (_edge + _cardPad) * 2;

    final attractions = bundle?.attractions ?? <Attraction>[];
    // Once a session has ended for the day it comes off the timeline entirely.
    final nowMs = ukNow().millisecondsSinceEpoch;
    final sessions = (bundle?.sessions ?? <Session>[]).where((s) => DateTime.parse(s.endTime).millisecondsSinceEpoch > nowMs).toList();

    final byAttraction = <String, List<Session>>{};
    for (final s in sessions) {
      (byAttraction[s.attractionId] ??= []).add(s);
    }
    for (final arr in byAttraction.values) {
      arr.sort((a, b) => _mins(a.revisedStart ?? a.startTime).compareTo(_mins(b.revisedStart ?? b.startTime)));
    }

    // The daytime window drives the shared ruler; the late evening show would otherwise stretch the axis.
    ({int start, int end, List<int> hours})? ruler;
    final day = sessions.where((s) => s.attractionCategory != 'EVENING_SHOW').toList();
    final basis = day.isNotEmpty ? day : sessions;
    if (basis.isNotEmpty) {
      var lo = 1 << 30, hi = -1;
      for (final s in basis) {
        lo = math.min(lo, _mins(s.revisedStart ?? s.startTime));
        hi = math.max(hi, _mins(s.endTime));
      }
      final start = (lo ~/ 60) * 60;
      final end = math.max(start + 120, ((hi + 59) ~/ 60) * 60);
      ruler = (start: start, end: end, hours: [for (var h = start; h <= end; h += 60) h]);
    }

    // The whole day fits across the card, so every show time is in view without sliding anything.
    double pos(int min) => ruler == null ? 0 : _tickPad + ((min - ruler.start) / (ruler.end - ruler.start)) * (trackW - _tickPad * 2);
    // every hour is named while there is room, else every other one
    final hourStep = ruler != null && ruler.hours.length > 1 && (trackW - _tickPad * 2) / (ruler.hours.length - 1) < 28 ? 2 : 1;

    // The list runs by what is on now and what starts soonest; shows starting together keep the park's own order.
    final dayA = attractions.where((a) => a.category != 'EVENING_SHOW').toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final evening = attractions.where((a) => a.category == 'EVENING_SHOW');
    final inParkOrder = [
      for (final a in dayA) (a: a),
      for (final a in evening) (a: a),
    ].where((r) => (byAttraction[r.a.id]?.length ?? 0) > 0).toList();
    final nowDt = ukNow();
    final allRows = soonestFirst(inParkOrder, (r) => byAttraction[r.a.id] ?? const <Session>[], nowDt);

    // Where each show stands right now, the featured "up next", and the filter the guest picked.
    final nowMin = nowDt.hour * 60 + nowDt.minute;
    final favs = context.watch<FavoritesState>().ids;
    final lines = {for (final r in allRows) r.a.id: runLine(byAttraction[r.a.id] ?? const [], nowDt)};
    final upNext = nextUp(lines);
    final upAttraction = upNext == null ? null : allRows.where((r) => r.a.id == upNext.attractionId).firstOrNull?.a;
    final plan = planMyDay(sessions.where((x) => _mine.contains(x.id)));
    final mineIds = {for (final x in sessions.where((x) => _mine.contains(x.id))) x.attractionId};
    final pois = bundle?.pois ?? const <Poi>[];
    final rows = allRows.where((r) {
      final l = lines[r.a.id];
      return switch (_filter) {
        _Filter.all => true,
        _Filter.soon => l != null && (l.live || l.soon),
        _Filter.mine => mineIds.contains(r.a.id),
        _Filter.favourites => favs.contains(r.a.id),
        _Filter.day => r.a.category != 'EVENING_SHOW',
        _Filter.evening => r.a.category == 'EVENING_SHOW',
      };
    }).toList();

    // Once today has nothing left, the next day with a programme takes its place.
    final next = bundle?.nextProgramDate;
    final nextDay = allRows.isEmpty && next != null && next.compareTo(today) > 0 ? next : null;

    return KScreen(
      title: tr('Programme'),
      subtitle: nextDay != null ? tr('The next shows and when they start') : tr('Every show today and when it starts'),
      page: 'programme',
      colors: featureGradient['programme'],
      padded: false,
      children: [
        if (allRows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(_edge, 18, _edge, 0),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Today'), style: TextStyle(fontFamily: Tokens.display, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text)),
                  const SizedBox(height: 2),
                  Row(children: [
                    Flexible(child: Text(longDay(today), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: c.sub))),
                    const SizedBox(width: 10),
                    Container(width: 7, height: 7, decoration: const BoxDecoration(color: Tokens.danger, shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Text(tr('Now {time}', args: {'time': fmtTime(nowDt.toIso8601String())}), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.sub)),
                  ]),
                ]),
              ),
              const SizedBox(width: 12),
              Tap(
                onTap: () => _share(withAppLink(programmeText(tr('Kynren – The Storied Lands · Today, {day}', args: {'day': longDay(today)}), [for (final r in allRows) (name: r.a.name, sessions: byAttraction[r.a.id] ?? const <Session>[])]), '/shows')),
                label: tr('Share today’s programme'),
                child: Container(width: 42, height: 42, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(Ph.export, color: c.link, size: 20)),
              ),
            ]),
          ),
        if (allRows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(_edge, 14, _edge, 0),
            child: _ViewSwitch(timeline: _timeline, onChanged: _setView),
          ),
        if (_timeline && upNext != null && upAttraction != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(_edge, 14, _edge, 0),
            child: _UpNextCard(
              attraction: upAttraction,
              line: upNext.line,
              onTap: () => context.push('/attraction/${upAttraction.slug}'),
              onMap: () => context.go('/map?focus=${upAttraction.id}'),
              onCalendar: () => _addToCalendar(upNext.line.session),
              walk: _walkTo(upAttraction, gps, pois),
            ),
          ),
        if (plan.ordered.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(_edge, 14, _edge, 0),
            child: _MyDayCard(
              plan: plan,
              onRemove: _toggleMine,
              onCalendar: () => _addAllToCalendar(plan.ordered),
              onShare: () => _share(withAppLink(myDayText(tr('My day at Kynren – The Storied Lands · {day}', args: {'day': longDay(today)}), plan.ordered), '/shows')),
              onClear: _clearMine,
            ),
          ),
        if (allRows.isNotEmpty) const SizedBox(height: 14),
        if (allRows.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: _edge),
              children: [
                for (final f in _Filter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Tap(
                      onTap: () => setState(() => _filter = f),
                      label: _filterLabel(f),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: _filter == f ? c.primary : c.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: _filter == f ? c.primary : c.line)),
                        child: Text(f == _Filter.mine && plan.ordered.isNotEmpty ? tr('My day ({n})', args: {'n': plan.ordered.length}) : _filterLabel(f), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _filter == f ? Colors.white : c.text)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (allRows.isNotEmpty) const SizedBox(height: 14),
        if (_timeline && ruler != null && rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(_edge, 0, _edge, 14),
            child: KCard(
              padding: const EdgeInsets.all(_cardPad),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  height: _rulerH,
                  width: double.infinity,
                  child: Stack(children: [
                    Positioned(left: 0, right: 0, top: 22, height: 1, child: ColoredBox(color: c.line)),
                    if (nowMin >= ruler.start && nowMin <= ruler.end)
                      Positioned(
                        left: pos(nowMin) - 1,
                        top: 10,
                        width: 2,
                        height: _rulerH - 10,
                        child: DecoratedBox(decoration: BoxDecoration(color: Tokens.danger, borderRadius: BorderRadius.circular(1))),
                      ),
                    for (var i = 0; i < ruler.hours.length; i += hourStep)
                      Positioned(
                        left: pos(ruler.hours[i]) - 20,
                        width: 40,
                        child: Column(children: [
                          Container(margin: const EdgeInsets.only(top: 14), width: 1, height: 8, color: c.line),
                          const SizedBox(height: 2),
                          Text('${ruler.hours[i] ~/ 60}h', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 11, color: c.sub)),
                        ]),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
        if (bundle == null)
          const Padding(padding: EdgeInsets.all(_edge), child: Column(children: [SkeletonCard(), SizedBox(height: 20), SkeletonCard()]))
        else if (allRows.isNotEmpty && rows.isEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(40, 40, 40, 60),
            alignment: Alignment.center,
            child: Text(
              switch (_filter) {
                _Filter.favourites => tr('No favourites on today. Tap ♡ on a show to keep it here.'),
                _Filter.mine => tr('Nothing picked yet. Tap a show time and choose “Add to my day”.'),
                _Filter.soon => tr('Nothing is on or starting within the hour.'),
                _ => tr('Nothing to show here today.'),
              },
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 21 / 15, color: c.sub),
            ),
          )
        else if (nextDay != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(_edge, 20, _edge, 14),
            child: NextDayProgramme(
              date: nextDay,
              today: today,
              attractions: attractions,
              hadShowsToday: bundle.date == today && bundle.sessions.isNotEmpty,
              onCalendar: _addToCalendar,
            ),
          )
        else if (rows.isEmpty)
          Container(
            // fills what is left of the screen below the header and above the bottom bar, so the message sits in the middle of it
            constraints: BoxConstraints(minHeight: math.max(240.0, MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).top - 190 - navClearance)),
            padding: const EdgeInsets.symmetric(horizontal: 40),
            alignment: Alignment.center,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Ph.calendarBlank, size: 40, color: c.placeholder),
              const SizedBox(height: 14),
              Text(
                // a later day is shown above; an older bundle may still name today, which would read as wrong once the shows are over
                next == null ? tr('The programme isn’t available yet.') : tr('There are no more shows today. The next programme will be available soon.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: Tokens.display, fontSize: 16.5, fontWeight: FontWeight.w800, height: 23 / 16.5, color: c.text),
              ),
            ]),
          ),
        if (!_timeline && bundle != null && rows.isNotEmpty)
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.fromLTRB(_edge, 0, _edge, 14),
              child: Reveal(
                index: i,
                child: _showCard(
                  rows[i].a,
                  byAttraction[rows[i].a.id] ?? const [],
                  lines[rows[i].a.id],
                  featured: i == 0 && upNext?.attractionId == rows[i].a.id,
                  walk: _walkTo(rows[i].a, gps, pois),
                  fav: favs.contains(rows[i].a.id),
                  onFav: () => user == null ? context.push('/auth') : context.read<FavoritesState>().toggle(rows[i].a.id),
                ),
              ),
            ),
        if (_timeline && bundle != null && rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(_edge, 0, _edge, 14),
            child: GroupedList(indent: _cardPad, rows: [
              for (var i = 0; i < rows.length; i++)
                Reveal(
                  index: i,
                  child: _ProgramRow(
                  attraction: rows[i].a,
                  sessions: byAttraction[rows[i].a.id] ?? const [],
                  line: lines[rows[i].a.id],
                  mine: _mine,
                  walk: _walkTo(rows[i].a, gps, pois),
                  fav: favs.contains(rows[i].a.id),
                  onFav: () => user == null ? context.push('/auth') : context.read<FavoritesState>().toggle(rows[i].a.id),
                  onTime: (s) => _openSession(s, rows[i].a, walk: _walkTo(rows[i].a, gps, pois)),
                  pos: pos,
                  trackW: trackW,
                  window: ruler == null ? null : (start: ruler.start, end: ruler.end),
                  onTap: () => context.push('/attraction/${rows[i].a.slug}'),
                  onMap: () => context.go('/map?focus=${rows[i].a.id}'),
                ),
                ),
            ]),
          ),
      ],
    );
  }
}

/// Cancelled or delayed, said once for the whole show.
(String, Color)? _statusOf(List<Session> sessions) {
  final cancelled = sessions.where((x) => x.status == 'CANCELLED').length;
  if (sessions.isNotEmpty && cancelled == sessions.length) return (tr('Cancelled today'), Tokens.danger);
  if (cancelled > 0) return (tr('Some times cancelled'), Tokens.danger);
  return sessions.any((x) => x.status == 'DELAYED') ? (tr('Delayed'), Tokens.warn) : null;
}

/// "Cards" or "Timeline".
class _ViewSwitch extends StatelessWidget {
  final bool timeline;
  final ValueChanged<bool> onChanged;
  const _ViewSwitch({required this.timeline, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    Widget side(String text, bool on, bool value) => Expanded(
          child: Tap(
            onTap: () => onChanged(value),
            label: text,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? c.card : Colors.transparent, borderRadius: BorderRadius.circular(999), boxShadow: on ? softShadow(context.isDark) : null),
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: on ? c.text : c.sub)),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999)),
      child: Row(children: [side(tr('Cards'), !timeline, false), side(tr('Timeline'), timeline, true)]),
    );
  }
}

class _ProgramRow extends StatelessWidget {
  final Attraction attraction;
  final List<Session> sessions;
  final RunLine? line;
  final Set<String> mine;
  final int? walk;
  final bool fav;
  final VoidCallback onFav;
  final void Function(Session) onTime;
  final double Function(int) pos;
  final double trackW;

  /// The hours the time bar spans.
  final ({int start, int end})? window;
  final VoidCallback onTap, onMap;
  const _ProgramRow({required this.attraction, required this.sessions, required this.line, required this.mine, required this.walk, required this.fav, required this.onFav, required this.onTime, required this.pos, required this.trackW, required this.window, required this.onTap, required this.onMap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final continuous = sessions.length > 4;
    final isNew = attraction.sortOrder >= 90; // convention: a high sortOrder flags "new" attractions
    final status = _statusOf(sessions);

    Widget timeLabel(String text, Color color) => Padding(padding: const EdgeInsets.only(bottom: 5), child: Text(text, maxLines: 1, softWrap: false, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)));
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final lineH = 22 * scale + 18;

    /// One show time: its time over a bar, tappable.
    Widget block(Session s, double barW) {
      final dead = s.status == 'CANCELLED';
      final picked = mine.contains(s.id);
      return Tap(
        onTap: () => onTime(s),
        label: '${fmtTime(s.revisedStart ?? s.startTime)}, ${picked ? tr('in your day') : tr('details')}',
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          timeLabel('${picked ? '✓ ' : ''}${fmtTime(s.revisedStart ?? s.startTime)}', dead ? Tokens.danger : c.text),
          Opacity(opacity: dead ? 0.5 : 1, child: Container(width: barW, height: 11, decoration: BoxDecoration(color: dead ? Tokens.danger : picked ? Tokens.gold : c.primary, borderRadius: BorderRadius.circular(6)))),
        ]),
      );
    }

    // A time outside the hours the bar spans (the evening show) has no place on it: those are listed side by side.
    final offBar = window == null || sessions.any((s) => _mins(s.revisedStart ?? s.startTime) < window!.start || _mins(s.revisedStart ?? s.startTime) > window!.end);

    Widget track;
    if (continuous) {
      final a = sessions.first, b = sessions.last;
      final text = tr('From {from} to {to}', args: {'from': fmtTime(a.startTime), 'to': fmtTime(b.endTime)});
      final left = math.max(0.0, math.min(pos(_mins(a.revisedStart ?? a.startTime)), trackW - 150 * scale));
      final width = math.max(40.0, math.min(pos(_mins(b.endTime)), trackW) - left);
      track = Padding(
        padding: EdgeInsets.only(left: offBar ? 0 : left),
        child: Tap(
          onTap: () => onTime(line?.session ?? a),
          label: tr('Details for {name}', args: {'name': attraction.name}),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            timeLabel(text, c.text),
            Container(width: offBar ? trackW : width, height: 11, decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(6))),
          ]),
        ),
      );
    } else if (offBar) {
      track = Wrap(spacing: 14, runSpacing: 10, children: [for (final s in sessions) block(s, 56)]);
    } else {
      final bars = [for (final s in sessions) math.max(30.0, math.min(pos(_mins(s.endTime)) - pos(_mins(s.revisedStart ?? s.startTime)), 120.0))];
      final places = fitTimes([
        for (var i = 0; i < sessions.length; i++) (x: pos(_mins(sessions[i].revisedStart ?? sessions[i].startTime)), w: math.max(bars[i], (mine.contains(sessions[i].id) ? 52 : 38) * scale)),
      ], trackW);
      final lines = places.fold(0, (n, p) => math.max(n, p.line + 1)); // one, unless they cannot sit side by side
      track = SizedBox(
        width: trackW,
        height: lines * lineH,
        child: Stack(children: [
          for (var i = 0; i < sessions.length; i++) Positioned(left: places[i].x, top: places[i].line * lineH, child: block(sessions[i], bars[i])),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(_cardPad, _cardPad, 6, 0),
          child: Row(children: [
            Tap(
              onTap: onTap,
              label: attraction.name,
              child: RowPicture(image: attraction.heroImage, color: categoryColor[attraction.category] ?? Tokens.brand, icon: Ph.calendarBlank, castle: true),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Tap(
                onTap: onTap,
                label: attraction.name,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(attraction.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: 17, fontWeight: FontWeight.w700, color: c.text))),
                    if (isNew) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: Tokens.gold, borderRadius: BorderRadius.circular(4)),
                        child: Text(tr('NEW'), style: const TextStyle(color: Color(0xFF3A2C00), fontSize: 10, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ]),
                  Padding(padding: const EdgeInsets.only(top: 2), child: Text('${tr('{n} mins', args: {'n': attraction.durationMins})} · ${trn(sessions.length, '{n} time', '{n} times')}${walk == null ? '' : ' · ${tr('{n} min walk', args: {'n': walk})}'}', style: TextStyle(fontSize: 12.5, color: c.sub))),
                  if (status != null)
                    Padding(padding: const EdgeInsets.only(top: 3), child: Text(status.$1, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: status.$2)))
                  else if (line != null && (line!.live || line!.soon))
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(width: 7, height: 7, decoration: BoxDecoration(color: line!.live ? Tokens.danger : Tokens.warn, shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Flexible(child: Text(line!.text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: line!.live ? Tokens.danger : c.text))),
                      ]),
                    ),
                ]),
              ),
            ),
            const SizedBox(width: 4),
            ListAction(icon: fav ? Ph.heartFill : Ph.heart, color: fav ? Tokens.danger : c.link, label: fav ? tr('Remove {name} from your favourites', args: {'name': attraction.name}) : tr('Add {name} to your favourites', args: {'name': attraction.name}), onTap: onFav),
            ListAction(icon: Ph.mapPin, label: tr('Show {name} on the map', args: {'name': attraction.name}), onTap: onMap),
          ]),
        ),
        // The time bar: always whole, with every time in view.
        Padding(padding: const EdgeInsets.all(_cardPad), child: SizedBox(width: double.infinity, child: track)),
    ]);
  }
}

/// The show that is on now, or the next to start: a one-glance answer to "what should I see?".
class _UpNextCard extends StatelessWidget {
  final Attraction attraction;
  final RunLine line;
  final VoidCallback onTap, onMap, onCalendar;
  final int? walk;
  const _UpNextCard({required this.attraction, required this.line, required this.onTap, required this.onMap, required this.onCalendar, this.walk});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final accent = line.live ? Tokens.danger : c.link;
    Widget action(IconData icon, String label, VoidCallback onTap) => Tap(
          onTap: onTap,
          label: label,
          child: Container(width: 38, height: 38, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(icon, color: c.link, size: 19)),
        );
    return KCard(
      padding: const EdgeInsets.all(_cardPad),
      child: Row(children: [
        Expanded(
          child: Tap(
            onTap: onTap,
            label: attraction.name,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(line.live ? tr('ON NOW') : tr('UP NEXT'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: accent)),
              const SizedBox(height: 3),
              Text(attraction.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: 17, fontWeight: FontWeight.w700, color: c.text)),
              const SizedBox(height: 2),
              Text('${line.live || line.soon ? line.text : tr('{what} today', args: {'what': line.text})}${walk == null ? '' : ' · ${tr('{n} min walk', args: {'n': walk})}'}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.sub)),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        if (!line.live) ...[action(Ph.calendarPlus, tr('Add {name} to your calendar', args: {'name': attraction.name}), onCalendar), const SizedBox(width: 8)],
        action(Ph.mapPin, tr('Show {name} on the map', args: {'name': attraction.name}), onMap),
      ]),
    );
  }
}

/// The show times a guest picked for today, in order, with a warning wherever two of them overlap or leave too little
/// time to walk from one to the next.
class _MyDayCard extends StatelessWidget {
  final ({List<Session> ordered, List<DayNote> notes}) plan;
  final void Function(Session) onRemove;
  final VoidCallback onCalendar, onShare, onClear;
  const _MyDayCard({required this.plan, required this.onRemove, required this.onCalendar, required this.onShare, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final noteFor = {for (final n in plan.notes) n.second.id: n};
    Widget action(IconData icon, String label, VoidCallback onTap) => Tap(
          onTap: onTap,
          label: label,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(999)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: c.link, size: 16),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c.link)),
            ]),
          ),
        );
    return KCard(
      padding: const EdgeInsets.all(_cardPad),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Ph.starFill, color: Tokens.gold, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(trn(plan.ordered.length, 'My day · {n} show', 'My day · {n} shows'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text))),
        ]),
        const SizedBox(height: 8),
        for (final s in plan.ordered) ...[
          Row(children: [
            SizedBox(width: 52, child: Text(sessionTimeText(s), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.text))),
            Expanded(child: Text(s.attractionName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text))),
            Tap(onTap: () => onRemove(s), label: tr('Remove {name} from my day', args: {'name': s.attractionName}), child: Padding(padding: const EdgeInsets.all(6), child: Icon(Ph.x, size: 18, color: c.sub))),
          ]),
          if (s.canOverlap)
            Padding(
              padding: const EdgeInsets.only(left: 52, bottom: 4),
              child: Text(tr('Runs alongside your other shows'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.sub)),
            ),
          if (noteFor[s.id] != null)
            Padding(
              padding: const EdgeInsets.only(left: 52, bottom: 4),
              child: Row(children: [
                Icon(Ph.warning, size: 15, color: noteFor[s.id]!.clash ? Tokens.danger : Tokens.warn),
                const SizedBox(width: 5),
                Expanded(child: Text(dayNoteText(noteFor[s.id]!), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: noteFor[s.id]!.clash ? Tokens.danger : c.sub))),
              ]),
            ),
        ],
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          action(Ph.calendarPlus, tr('Add all to calendar'), onCalendar),
          action(Ph.export, tr('Share'), onShare),
          action(Ph.trash, tr('Clear'), onClear),
        ]),
      ]),
    );
  }
}

/// What a guest can do with one show time.
class _SessionSheet extends StatelessWidget {
  final Session session;
  final Attraction attraction;
  final int? walk;
  final bool picked;
  final VoidCallback onPick, onCalendar, onMap, onOpen, onShare;
  const _SessionSheet({required this.session, required this.attraction, required this.walk, required this.picked, required this.onPick, required this.onCalendar, required this.onMap, required this.onOpen, required this.onShare});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final s = session;
    final moved = s.revisedStart != null && s.revisedStart != s.startTime;
    final dead = s.status == 'CANCELLED';
    Widget item(IconData icon, String label, VoidCallback onTap, {Color? color}) => Tap(
          onTap: onTap,
          label: label,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(icon, color: color ?? c.link, size: 19)),
              const SizedBox(width: 14),
              Expanded(child: Text(label, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: c.text))),
            ]),
          ),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(_edge, 0, _edge, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(attraction.name, style: TextStyle(fontFamily: Tokens.display, fontSize: 20, fontWeight: FontWeight.w700, color: c.text)),
          const SizedBox(height: 4),
          Text('${sessionTimeText(s)} – ${fmtTime(s.endTime)} · ${tr('{n} mins', args: {'n': sessionMins(s)})}${walk == null ? '' : ' · ${tr('{n} min walk', args: {'n': walk})}'}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.sub)),
          if (dead || moved || s.status == 'DELAYED' || (s.note ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            if (dead) Text(tr('This time is cancelled.'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Tokens.danger)),
            if (!dead && moved) Text(tr('Moved from {time}.', args: {'time': fmtTime(s.startTime)}), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Tokens.warn)),
            if (!dead && !moved && s.status == 'DELAYED') Text(tr('This show is delayed.'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Tokens.warn)),
            if ((s.note ?? '').isNotEmpty) Text(s.note!, style: TextStyle(fontSize: 13.5, color: c.sub)),
          ],
          const SizedBox(height: 6),
          if (!dead) item(picked ? Ph.checkCircleFill : Ph.star, picked ? tr('In my day · tap to remove') : tr('Add to my day'), onPick, color: picked ? Tokens.gold : null),
          if (!dead) item(Ph.calendarPlus, tr('Add to calendar'), onCalendar),
          item(Ph.mapPin, tr('Find it on the map'), onMap),
          item(Ph.export, tr('Share this time'), onShare),
          item(Ph.info, tr('About the show'), onOpen),
        ]),
      ),
    );
  }
}
