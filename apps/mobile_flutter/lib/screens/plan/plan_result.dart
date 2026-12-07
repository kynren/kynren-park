/// The page a made plan opens on: the timetable, what would not fit, and the button that keeps it.
library;

import 'package:flutter/material.dart';
import '../../core/planner/planner.dart';
import '../../core/theme.dart';
import '../../l10n/tr.dart';
import '../../ui/controls.dart';
import '../../ui/screen.dart';
import 'plan_parts.dart';

/// Closes with true when the guest keeps the plan.
class PlanResultScreen extends StatelessWidget {
  final PlanSettings settings;
  final DayPlan plan;

  /// The day's name, when the plan is not for today.
  final String? dayName;

  /// Keeping it will make it the group's plan too.
  final bool share;
  final Color Function(PlanStop stop) colorOf;
  final void Function(BuildContext context, PlanStop stop) onOpen;
  const PlanResultScreen({super.key, required this.settings, required this.plan, required this.colorOf, required this.onOpen, this.dayName, this.share = false});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final shows = plan.stops.where((x) => !x.meal).length;
    final missed = [for (final m in plan.missed) if (m.why != MissReason.notWanted) m];
    Widget cell(String n, String label) => Expanded(
          child: Column(children: [
            Text(n, style: TextStyle(fontFamily: Tokens.display, fontSize: 15.5, fontWeight: FontWeight.w800, color: c.link)),
            const SizedBox(height: 2),
            Text(label.toUpperCase(), textAlign: TextAlign.center, style: TextStyle(fontSize: 11, letterSpacing: 0.4, color: c.sub)),
          ]),
        );

    return KScreen(
      title: settings.mode == PlanMode.evening ? tr('Your evening, planned') : tr('Your day, planned'),
      subtitle: dayName,
      page: 'plan',
      colors: featureGradient['programme'],
      onBack: () => Navigator.of(context).pop(),
      children: [
        if (plan.stops.isEmpty)
          KCard(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Nothing could be scheduled'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: c.text)),
              const SizedBox(height: 4),
              Text(tr('Try different times, or check you’re on an open day.'), style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
            ]),
          )
        else ...[
          KCard(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(children: [
              cell('$shows', trn(shows, 'Show', 'Shows')),
              cell('${hhmm(plan.stops.first.start)}–${hhmm(plan.stops.last.end)}', tr('Your window')),
              cell(tr('{n}m', args: {'n': plan.walking}), tr('Walking')),
            ]),
          ),
          PlanTimeline(stops: plan.stops, colorOf: colorOf, onTap: (s) => onOpen(context, s)),
        ],
        if (plan.noLunch) Text(tr('Lunch didn’t fit. Try other times or food choices.'), style: const TextStyle(fontSize: 13.5, color: Tokens.warn)),
        if (plan.noDinner) Text(tr('Dinner didn’t fit. Try other times or food choices.'), style: const TextStyle(fontSize: 13.5, color: Tokens.warn)),
        if (missed.isNotEmpty)
          KCard(
            color: c.tint,
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Couldn’t fit these in'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: c.text)),
              for (final m in missed) Padding(padding: const EdgeInsets.only(top: 5), child: Text('${m.name}: ${missWords(m.why)}', style: TextStyle(fontSize: 13.5, height: 1.35, color: c.sub))),
            ]),
          ),
        if (plan.stops.isNotEmpty) ...[
          KButton(share ? tr('Save and share with my group') : tr('Save my plan'), full: true, onPressed: () => Navigator.of(context).pop(true)),
          Text(tr('Show times can change on the day. Come back here and the plan will tell you.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: c.sub)),
        ],
        KButton(tr('Change my choices'), full: true, variant: ButtonVariant.soft, onPressed: () => Navigator.of(context).pop()),
      ],
    );
  }
}
