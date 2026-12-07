import '../l10n/tr.dart';
import 'models.dart';

/// How far ahead a show counts as "starting soon".
const soonMins = 60;

/// Where one attraction stands right now: playing, about to start, or just a time later today.
class RunLine {
  final Session session;
  final bool live, soon;
  final String text;
  const RunLine({required this.session, required this.live, required this.soon, required this.text});
}

int _ms(String iso) => DateTime.parse(iso).millisecondsSinceEpoch;
int _startMs(Session s) => _ms(s.revisedStart ?? s.startTime);
String _hhmm(String iso) {
  final d = DateTime.parse(iso).toUtc();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// What an attraction is doing at [now] (UK wall-clock digits wearing a UTC label, as `ukNow()` gives), from its
/// sessions: the one playing, else the next one to start. Cancelled sessions never count. Null when nothing is left.
RunLine? runLine(List<Session> sessions, DateTime now) {
  final t = now.millisecondsSinceEpoch;
  final open = sessions.where((s) => s.status != 'CANCELLED').toList()..sort((a, b) => _startMs(a).compareTo(_startMs(b)));
  for (final s in open) {
    if (_startMs(s) <= t && _ms(s.endTime) > t) {
      return RunLine(session: s, live: true, soon: false, text: tr('On now · until {time}', args: {'time': _hhmm(s.endTime)}));
    }
  }
  for (final s in open) {
    final start = _startMs(s);
    if (start <= t) continue;
    final mins = ((start - t) / 60000).ceil();
    if (mins <= soonMins) {
      return RunLine(session: s, live: false, soon: true, text: mins <= 1 ? tr('Starts in a minute') : tr('Starts in {n} min', args: {'n': mins}));
    }
    return RunLine(session: s, live: false, soon: false, text: tr('Next at {time}', args: {'time': _hhmm(s.revisedStart ?? s.startTime)}));
  }
  return null;
}

/// [rows] with the soonest first: shows on now, then those still to start, each by time. One with no time left to go to
/// (all cancelled) drops to the bottom, and equals keep the order they came in.
List<T> soonestFirst<T>(List<T> rows, List<Session> Function(T row) sessionsOf, DateTime now) {
  final keyed = [
    for (var i = 0; i < rows.length; i++)
      () {
        final line = runLine(sessionsOf(rows[i]), now);
        return (row: rows[i], rank: line == null ? 2 : (line.live ? 0 : 1), at: line == null ? 0 : _startMs(line.session), was: i);
      }(),
  ];
  keyed.sort((a, b) => a.rank != b.rank ? a.rank - b.rank : (a.at != b.at ? a.at.compareTo(b.at) : a.was - b.was));
  return [for (final k in keyed) k.row];
}

/// The line to feature at the top of the programme: whatever is playing, otherwise the soonest to start.
({String attractionId, RunLine line})? nextUp(Map<String, RunLine?> lines) {
  String? bestId;
  RunLine? best;
  for (final e in lines.entries) {
    final l = e.value;
    if (l == null) continue;
    if (best == null || (l.live && !best.live) || (l.live == best.live && _startMs(l.session) < _startMs(best.session))) {
      bestId = e.key;
      best = l;
    }
  }
  return best == null ? null : (attractionId: bestId!, line: best);
}

/// How much time a guest has between two shows they picked, which may be less than none.
class DayNote {
  final Session first, second;

  /// Minutes between the end of [first] and the start of [second]: below zero when they overlap.
  final int gapMins;
  const DayNote(this.first, this.second, this.gapMins);
  bool get clash => gapMins < 0;
}

/// A gap shorter than this between two picked shows is flagged as tight.
const tightMins = 10;

int sessionStartMs(Session s) => _startMs(s);

/// The picks in the order they start, and a note for each pair of neighbours that overlap or leave under [tightMins] to
/// get from one to the next. Cancelled sessions are left out: nobody can go to them.
({List<Session> ordered, List<DayNote> notes}) planMyDay(Iterable<Session> picks) {
  final ordered = picks.where((s) => s.status != 'CANCELLED').toList()..sort((a, b) => _startMs(a).compareTo(_startMs(b)));
  final notes = <DayNote>[];
  // overlapping shows run alongside anything, so only the others are compared with each other
  final timed = ordered.where((s) => !s.canOverlap).toList();
  for (var i = 0; i + 1 < timed.length; i++) {
    final gap = ((_startMs(timed[i + 1]) - _ms(timed[i].endTime)) / 60000).round();
    if (gap < tightMins) notes.add(DayNote(timed[i], timed[i + 1], gap));
  }
  return (ordered: ordered, notes: notes);
}

/// "Overlaps" or "only 5 min to get there" for a note, about the second show.
String dayNoteText(DayNote n) => n.clash
    ? tr('Overlaps {name}', args: {'name': n.first.attractionName})
    : n.gapMins == 0
        ? tr('Starts as {name} ends', args: {'name': n.first.attractionName})
        : tr('Only {n} min after {name}', args: {'n': n.gapMins, 'name': n.first.attractionName});

/// A show's time as the guest should read it: the revised start if it moved.
String sessionTimeText(Session s) => _hhmm(s.revisedStart ?? s.startTime);

/// Minutes a show runs for, from its own times.
int sessionMins(Session s) => ((_ms(s.endTime) - _startMs(s)) / 60000).round();

/// The programme as plain text for sharing: one line per show, with a continuous attraction (many times) as a range.
String programmeText(String heading, List<({String name, List<Session> sessions})> shows) {
  final lines = <String>[heading];
  for (final show in shows) {
    final open = show.sessions.where((s) => s.status != 'CANCELLED').toList()..sort((a, b) => _startMs(a).compareTo(_startMs(b)));
    if (open.isEmpty) continue;
    if (open.length > 4) {
      lines.add('${_hhmm(open.first.revisedStart ?? open.first.startTime)}–${_hhmm(open.last.endTime)}  ${show.name} ${tr('(all day)')}');
    } else {
      lines.add('${open.map(sessionTimeText).join(', ')}  ${show.name}');
    }
  }
  return lines.join('\n');
}

/// A guest's own plan as plain text for sharing, in the order it happens.
String myDayText(String heading, List<Session> ordered) =>
    [heading, for (final s in ordered) '${sessionTimeText(s)}–${_hhmm(s.endTime)}  ${s.attractionName}'].join('\n');

/// Where a show's times go on a time bar [width] wide, given where each would like to start and how wide it is (in
/// start order). They stay on one line: times too close together are nudged apart, sideways, and nothing runs off
/// either edge. Only when they cannot all sit side by side does a second line start.
List<({double x, int line})> fitTimes(List<({double x, double w})> blocks, double width, {double gap = 6}) {
  final out = <({double x, int line})>[];
  var first = 0, line = 0;
  while (first < blocks.length) {
    // as many as fit side by side
    var last = first + 1;
    var used = blocks[first].w;
    while (last < blocks.length && used + gap + blocks[last].w <= width) {
      used += gap + blocks[last].w;
      last++;
    }
    // left to right: each at its own time, or just after the one before
    final xs = <double>[];
    var from = 0.0;
    for (var i = first; i < last; i++) {
      final x = blocks[i].x > from ? blocks[i].x : from;
      xs.add(x);
      from = x + blocks[i].w + gap;
    }
    // right to left: pull back whatever was pushed past the right edge
    var limit = width;
    for (var i = last - 1; i >= first; i--) {
      final most = limit - blocks[i].w;
      var x = xs[i - first] < most ? xs[i - first] : most;
      if (x < 0) x = 0;
      xs[i - first] = x;
      limit = x - gap;
    }
    out.addAll([for (final x in xs) (x: x, line: line)]);
    first = last;
    line++;
  }
  return out;
}
