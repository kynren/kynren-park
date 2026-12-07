import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/auth.dart';
import '../core/profile.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import '../core/tickets.dart';
import '../ui/controls.dart';
import '../ui/screen.dart';
import 'menu_screen.dart' show menuGroups;
import '../ui/grouped_list.dart';
import '../ui/ph.dart';

/// The More tab: who the guest is signed in as, and everything the park app offers beyond the other tabs, in groups.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final user = context.watch<AuthState>().user;
    final name = user == null ? '' : context.watch<ProfileState>().firstName(user, context.watch<TicketsState>().tickets);

    final account = KCard(
      padding: const EdgeInsets.all(18),
      child: user != null
          ? Row(children: [
              Container(width: 48, height: 48, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(Ph.user, color: c.link, size: 26)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name.isNotEmpty ? tr('Hello, {name}', args: {'name': name}) : tr('Hello'), style: TextStyle(fontFamily: Tokens.display, fontSize: 19, fontWeight: FontWeight.w800, color: c.text)),
                  if ((user.email ?? '').isNotEmpty) Text(user.email!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.sub)),
                ]),
              ),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Welcome'), style: TextStyle(fontFamily: Tokens.display, fontSize: 19, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 4),
              Text(tr('Sign in to see your tickets, reminders and your day.'), style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
              const SizedBox(height: 14),
              KButton(tr('Sign in or create account'), small: true, onPressed: () => context.push('/auth')),
            ]),
    );

    return KScreen(
      title: tr('More'),
      subtitle: tr('Everything else in the park app'),
      page: 'more',
      back: false,
      children: [
        account,
        for (final g in menuGroups)
          if (g.entries.any((e) => !e.personal || user != null))
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                child: Semantics(header: true, child: Text(tr(g.title).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: c.sub))),
              ),
              GroupedList(indent: symbolIndent, rows: [
                for (final e in g.entries.where((e) => !e.personal || user != null))
                  ListLine(onTap: () => context.push(e.to), label: tr(e.label), leading: ListSymbol(icon: e.icon), title: tr(e.label)),
              ]),
            ]),
      ],
    );
  }
}
