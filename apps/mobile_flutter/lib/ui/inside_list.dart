import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/eat_logic.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/sections.dart';
import '../core/theme.dart';
import 'tap.dart';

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
      Text('INSIDE ${section.name.toUpperCase()}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: c.sub)),
      const SizedBox(height: 4),
      for (final p in places)
        Tap(
          onTap: () => context.push(p.route),
          label: [p.name, if (p.state != null) p.state!.text].join(', '),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
            child: Row(children: [
              Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(13)), child: Text(p.emoji, style: const TextStyle(fontSize: 19))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
                  if ((p.line ?? '').isNotEmpty) Text(p.line!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.sub)),
                  if (p.state != null)
                    Text(p.state!.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: switch (p.state!.kind) { OpenKind.open => Tokens.ok, OpenKind.closingSoon => Tokens.warn, OpenKind.closed => Tokens.danger, _ => c.sub })),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.placeholder),
            ]),
          ),
        ),
    ]);
  }
}
