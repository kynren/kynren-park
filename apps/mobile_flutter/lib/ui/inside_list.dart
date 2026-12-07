import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/eat_logic.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/sections.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'grouped_list.dart';

/// "Inside Fruma": the places listed under a park section, each opening its own page. Draws nothing for an empty pin.
class InsideList extends StatelessWidget {
  final Bundle bundle;
  final Poi section;
  const InsideList({super.key, required this.bundle, required this.section});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final now = ukNow();
    final places = placesInside(bundle, section.id, now.hour * 60 + now.minute);
    if (places.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16),
      Text(tr('INSIDE {name}', args: {'name': section.name.toUpperCase()}), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: c.sub)),
      const SizedBox(height: 8),
      GroupedList(indent: symbolIndent, rows: [
        for (final p in places)
          ListLine(
            onTap: () => context.push(p.route),
            label: [p.name, if (p.state != null) p.state!.text].join(', '),
            leading: ListSymbol(emoji: p.emoji),
            title: p.name,
            sub: p.line,
            lines: [
              if (p.state != null)
                Text(p.state!.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: switch (p.state!.kind) { OpenKind.open => Tokens.ok, OpenKind.closingSoon => Tokens.warn, OpenKind.closed => Tokens.danger, _ => c.sub })),
            ],
          ),
      ]),
    ]);
  }
}
