/// The pieces of the planner screen: the timetable, the choice chips and the time picker.
library;

import 'package:flutter/material.dart';
import '../../core/planner/planner.dart';
import '../../core/theme.dart';
import '../../l10n/tr.dart';
import '../../ui/controls.dart';
import '../../ui/ph.dart';
import '../../ui/tap.dart';
import '../../ui/show_icon.dart';

String noteWords(PlanNote note) => switch (note) {
      PlanNote.coveredFromRain => tr('Under cover while rain is due'),
      PlanNote.mayRain => tr('Rain is due, so bring a coat'),
      PlanNote.getThereEarly => tr('Get there early'),
      PlanNote.loud => tr('Loud in places'),
      PlanNote.anyTime => tr('Go any time while it’s open'),
      PlanNote.hoursUnknown => tr('Check it is open'),
    };

String missWords(MissReason why) => switch (why) {
      MissReason.notWanted => tr('You chose to skip it'),
      MissReason.tooLoud => tr('Left out because it is loud'),
      MissReason.notStepFree => tr('Left out because it is not step-free'),
      MissReason.notOnToday => tr('Cancelled'),
      MissReason.over => tr('No more times'),
      MissReason.full => tr('Full'),
      MissReason.tooSoon => tr('Starts too soon to walk there'),
      MissReason.noRoom => tr('Doesn’t fit with the rest'),
    };

/// The stops of a plan down a line, with the walks between them. Stops over before [nowMin] are faded.
class PlanTimeline extends StatelessWidget {
  final List<PlanStop> stops;
  final int? nowMin;
  final Color Function(PlanStop stop) colorOf;
  final void Function(PlanStop stop)? onTap;
  const PlanTimeline({super.key, required this.stops, required this.colorOf, this.nowMin, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final now = nowMin;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < stops.length; i++)
        () {
          final s = stops[i];
          final color = colorOf(s);
          final over = now != null && s.end <= now;
          final on = now != null && s.start <= now && s.end > now;
          return Opacity(
            opacity: over ? 0.45 : 1,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (s.walk > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 42, top: 2, bottom: 6),
                  child: Text('🚶 ${tr('{n} min walk', args: {'n': s.walk})}', style: TextStyle(fontSize: 12.5, color: c.sub)),
                ),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(
                    width: 30,
                    child: Column(children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        child: Center(child: !s.meal && !over ? const ShowIcon(size: 20, color: Colors.white) : Icon(s.meal ? Ph.forkKnifeFill : Ph.check, size: 15, color: Colors.white)),
                      ),
                      if (i < stops.length - 1) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 2), color: c.line)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: KCard(
                        onTap: onTap == null ? null : () => onTap!(s),
                        color: on ? c.tint : null,
                        padding: const EdgeInsets.all(13),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text('${hhmm(s.start)}–${hhmm(s.end)}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: c.link))),
                            if (on) Text(tr('Now'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Tokens.ok)),
                          ]),
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              s.meal ? tr(s.dinner ? 'Dinner at {place}' : 'Lunch at {place}', args: {'place': s.name}) : s.name,
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: c.text),
                            ),
                          ),
                          for (final n in s.notes)
                            Padding(padding: const EdgeInsets.only(top: 3), child: Text(noteWords(n), style: TextStyle(fontSize: 12.5, color: n == PlanNote.loud || n == PlanNote.mayRain ? Tokens.warn : c.sub))),
                        ]),
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
          );
        }(),
    ]);
  }
}

class PlanHeading extends StatelessWidget {
  final String text;
  const PlanHeading(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(text, style: TextStyle(fontFamily: Tokens.display, fontSize: 15.5, fontWeight: FontWeight.w800, color: context.ui.text)),
      );
}

/// A time as a small card to press: "Arrive · Not sure".
class TimeChoice extends StatelessWidget {
  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;
  const TimeChoice({super.key, required this.label, required this.value, required this.onChanged});

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: context.ui.card,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              PlanHeading(label),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 10, children: [
                KChip(tr('Not sure'), active: value == null, onTap: () => Navigator.pop(sheet, -1)),
                for (var m = 9 * 60; m <= 23 * 60 + 30; m += 30) KChip(hhmm(m), active: value == m, onTap: () => Navigator.pop(sheet, m)),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (picked != null) onChanged(picked < 0 ? null : picked);
  }

  @override
  Widget build(BuildContext context) => _DropField(icon: Ph.clock, label: label, value: value == null ? tr('Not sure') : hhmm(value!), onTap: () => _pick(context));
}

/// A choice that opens a sheet: its name, what is chosen now, and a caret.
class _DropField extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final VoidCallback onTap;
  const _DropField({required this.icon, required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tap(
      onTap: onTap,
      label: '$label, $value',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(Tokens.radiusField), border: Border.all(color: c.line)),
        child: Row(children: [
          Icon(icon, size: 19, color: c.link),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: TextStyle(fontSize: 12, color: c.sub)),
              Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
            ]),
          ),
          const SizedBox(width: 6),
          Icon(Ph.caretDown, size: 16, color: c.sub),
        ]),
      ),
    );
  }
}

/// A drop-down for ticking any number of things.
class PickMany<T> extends StatelessWidget {
  final IconData icon;
  final String label;

  /// What the field says when nothing is ticked.
  final String none;
  final List<({T value, String name})> options;
  final Set<T> chosen;
  final ValueChanged<Set<T>> onChanged;
  const PickMany({super.key, required this.icon, required this.label, required this.none, required this.options, required this.chosen, required this.onChanged});

  Future<void> _open(BuildContext context) {
    var ticked = {...chosen};
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: context.ui.card,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final c = sheet.ui;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  PlanHeading(label),
                  const SizedBox(height: 8),
                  for (final o in options)
                    Semantics(
                      checked: ticked.contains(o.value),
                      child: Tap(
                        onTap: () {
                          setSheet(() => ticked = ticked.contains(o.value) ? ticked.difference({o.value}) : {...ticked, o.value});
                          onChanged(ticked);
                        },
                        label: o.name,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 52),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line.withValues(alpha: 0.6)))),
                          child: Row(children: [
                            Expanded(child: Text(o.name, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: c.text))),
                            Icon(ticked.contains(o.value) ? Ph.checkCircleFill : Ph.circle, size: 24, color: ticked.contains(o.value) ? c.primary : c.placeholder),
                          ]),
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  KButton(tr('Done'), full: true, onPressed: () => Navigator.pop(sheet)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final names = [for (final o in options) if (chosen.contains(o.value)) o.name];
    return _DropField(icon: icon, label: label, value: names.isEmpty ? none : names.join(', '), onTap: () => _open(context));
  }
}
