import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/api.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/programme_logic.dart';
import '../core/theme.dart';
import 'controls.dart';
import 'skeleton.dart';
import 'programme_card.dart';
import 'show_cards.dart';
import '../l10n/tr.dart';

Future<List<Session>> _fetchDay(String date) async => [for (final j in await api('/schedule?date=$date') as List) Session.fromJson(j as Map<String, dynamic>)];

/// What the Programme shows once today has nothing left: the next day's shows and their times.
class NextDayProgramme extends StatefulWidget {
  /// The next day with a programme, and today ("2026-12-04").
  final String date, today;
  final List<Attraction> attractions;

  /// Whether today had shows (they are over now) or none at all.
  final bool hadShowsToday;
  final ValueChanged<Session> onCalendar;

  /// How a day's shows are fetched; the park's server unless given.
  final Future<List<Session>> Function(String date) load;

  const NextDayProgramme({super.key, required this.date, required this.today, required this.attractions, required this.hadShowsToday, required this.onCalendar, this.load = _fetchDay});

  @override
  State<NextDayProgramme> createState() => _NextDayProgrammeState();
}

class _NextDayProgrammeState extends State<NextDayProgramme> {
  List<Session>? _sessions;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant NextDayProgramme old) {
    super.didUpdateWidget(old);
    if (old.date != widget.date) _load();
  }

  Future<void> _load() async {
    final date = widget.date;
    setState(() {
      _sessions = null;
      _failed = false;
    });
    try {
      final found = await widget.load(date);
      if (mounted && widget.date == date) setState(() => _sessions = found);
    } catch (_) {
      if (mounted && widget.date == date) setState(() => _failed = true);
    }
  }

  /// One show on that day: its picture and name (open it), and its times (add one to the calendar).
  Widget _dayShow(BuildContext context, Attraction? attraction, List<Session> sessions) {
    final first = sessions.first;
    final name = attraction?.name ?? first.attractionName;
    final slug = attraction?.slug ?? first.attractionSlug;
    return ProgrammeCard(
      name: name,
      picture: attraction == null ? null : showPicture(attraction),
      color: categoryColor[attraction?.category ?? first.attractionCategory] ?? Tokens.brand,
      meta: attraction == null || attraction.durationMins == 0 ? null : tr('{n} mins', args: {'n': attraction.durationMins}),
      times: [
        for (final s in sessions)
          if (s.status == 'CANCELLED')
            TimeButton(text: tr('{time} cancelled', args: {'time': fmtTime(s.startTime)}), kind: TimeKind.cancelled)
          else
            TimeButton(
              text: fmtTime(s.revisedStart ?? s.startTime),
              kind: TimeKind.later,
              label: tr('Add {name} at {time} to your calendar', args: {'name': name, 'time': fmtTime(s.revisedStart ?? s.startTime)}),
              onTap: () => widget.onCalendar(s),
            ),
      ],
      onOpen: () => context.push('/attraction/$slug'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final sessions = _sessions;
    final byShow = <String, List<Session>>{};
    for (final s in sessions ?? const <Session>[]) {
      (byShow[s.attractionId] ??= []).add(s);
    }
    final known = {for (final a in widget.attractions) a.id: a};
    // the show that starts first heads the list
    final shows = soonestFirst(byShow.keys.toList(), (id) => byShow[id]!, DateTime.parse('${widget.date}T00:00:00.000Z'));

    Widget note(String text) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.hadShowsToday ? tr('That’s all for today') : tr('No shows today'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.sub)),
      const SizedBox(height: 2),
      Semantics(header: true, child: Text(dayHeading(widget.date, widget.today), style: TextStyle(fontFamily: Tokens.display, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text))),
      if (_failed) ...[
        note(tr('The show times couldn’t be loaded. Check your connection and try again.')),
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerLeft, child: KButton(tr('Try again'), small: true, onPressed: _load)),
      ] else if (sessions == null) ...[
        const SizedBox(height: 14),
        const SkeletonCard(),
      ] else if (shows.isEmpty)
        note(tr('The show times will appear here soon.'))
      else ...[
        note(tr('Tap a time to add it to your calendar.')),
        const SizedBox(height: 14),
        for (final id in shows)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _dayShow(context, known[id], byShow[id]!..sort((a, b) => (a.revisedStart ?? a.startTime).compareTo(b.revisedStart ?? b.startTime))),
          ),
      ],
    ]);
  }
}
