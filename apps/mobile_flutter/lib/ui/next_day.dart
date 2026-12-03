import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/api.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/programme_logic.dart';
import '../core/theme.dart';
import 'controls.dart';
import 'cover.dart';
import 'skeleton.dart';
import 'tap.dart';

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
      Text(widget.hadShowsToday ? 'That’s all for today' : 'No shows today', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.sub)),
      const SizedBox(height: 2),
      Semantics(header: true, child: Text(dayHeading(widget.date, widget.today), style: TextStyle(fontFamily: Tokens.display, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text))),
      if (_failed) ...[
        note('The show times couldn’t be loaded. Check your connection and try again.'),
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerLeft, child: KButton('Try again', small: true, onPressed: _load)),
      ] else if (sessions == null) ...[
        const SizedBox(height: 14),
        const SkeletonCard(),
      ] else if (shows.isEmpty)
        note('The show times will appear here soon.')
      else ...[
        note('Tap a time to add it to your calendar.'),
        const SizedBox(height: 14),
        for (final id in shows)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _DayShow(
              attraction: known[id],
              sessions: byShow[id]!..sort((a, b) => (a.revisedStart ?? a.startTime).compareTo(b.revisedStart ?? b.startTime)),
              onCalendar: widget.onCalendar,
            ),
          ),
      ],
    ]);
  }
}

/// One show on that day: its picture and name (open it), and its times (add one to the calendar).
class _DayShow extends StatelessWidget {
  final Attraction? attraction;
  final List<Session> sessions;
  final ValueChanged<Session> onCalendar;
  const _DayShow({required this.attraction, required this.sessions, required this.onCalendar});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final first = sessions.first;
    final name = attraction?.name ?? first.attractionName;
    final slug = attraction?.slug ?? first.attractionSlug;
    return KCard(
      onTap: () => context.push('/attraction/$slug'),
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RowPicture(image: attraction?.heroImage, color: featureGradient['programme']![0], icon: Icons.calendar_month_rounded),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 20 / 15.5, color: c.text)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final s in sessions)
                if (s.status == 'CANCELLED')
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999)),
                    child: Text('${fmtTime(s.startTime)} cancelled', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Tokens.danger)),
                  )
                else
                  Tap(
                    onTap: () => onCalendar(s),
                    label: 'Add $name at ${fmtTime(s.revisedStart ?? s.startTime)} to your calendar',
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(999)),
                      child: Text(fmtTime(s.revisedStart ?? s.startTime), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c.link)),
                    ),
                  ),
            ]),
          ]),
        ),
      ]),
    );
  }
}
