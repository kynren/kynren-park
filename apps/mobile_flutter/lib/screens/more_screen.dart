import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/auth.dart';
import '../core/i18n.dart';
import '../core/profile.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import '../core/tickets.dart';
import '../ui/controls.dart';
import '../ui/screen.dart';
import 'menu_screen.dart' show MenuEntry, menuGroups;
import 'profile_screen.dart' show profilePhoto;
import '../ui/grouped_list.dart';
import '../ui/ph.dart';
import '../ui/tap.dart';

/// The colour of each tile's picture. Mid tones, so they read on a light or a dark card.
const _colours = {
  '/tickets': Tokens.accent,
  '/shows': Color(0xFF2F76C4),
  '/plan': Color(0xFFB8902F),
  '/group': Tokens.full,
  '/passport': Tokens.ok,
  '/orders': Tokens.warn,
  '/scan': Color(0xFF2F76C4),
  '/essentials': Color(0xFF0F8B8D),
  '/shuttle': Tokens.warn,
  '/accessibility': Tokens.full,
  '/favorites': Tokens.accent,
  '/notifications': Color(0xFFB8902F),
};

/// A line about what each card opens, mostly in the words of the page itself.
const _about = {
  '/tickets': 'Tap a ticket to show it at the gate',
  '/shows': 'Every show today and when it starts',
  '/plan': 'Shows, meals and walks in the best order',
  '/group': 'One plan for everyone you came with',
  '/passport': 'Collect stamps around the park',
  '/orders': 'Follow your food from kitchen to collection',
  '/scan': 'Map spots, menus, stamps and group plans',
  '/essentials': 'Toilets, first aid, parking and more',
  '/shuttle': 'Timetable and stops',
  '/accessibility': 'Your preferences and step-free information',
  '/favorites': 'Shows and places you have saved',
  '/notifications': 'Park announcements and your reminders',
};

/// The More tab: who the guest is signed in as, and everything the park app offers beyond the other tabs.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final user = context.watch<AuthState>().user;
    final profile = context.watch<ProfileState>();
    final name = user == null ? '' : profile.firstName(user, context.watch<TicketsState>().tickets);
    final language = context.watch<I18nState>().locale;

    List<MenuEntry> open(List<MenuEntry> entries) => [for (final e in entries) if (!e.personal || user != null) e];
    final help = [for (final g in menuGroups) ...g.entries].where((e) => e.to == '/help').firstOrNull;

    Widget heading(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
          child: Semantics(header: true, child: Text(tr(title), style: TextStyle(fontFamily: Tokens.display, fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: c.text))),
        );

    return KScreen(
      title: tr('More'),
      subtitle: tr('Everything else in the park app'),
      page: 'more',
      back: false,
      children: [
        _Account(user: user, name: name, photo: user == null ? null : profilePhoto(profile.saved['photoUri'] as String?)),
        for (final g in menuGroups)
          if (g.title != 'You' && open(g.entries).isNotEmpty)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              heading(g.title),
              _Masonry(entries: [for (final e in open(g.entries)) if (e.to != '/help') e]),
            ]),
        if (help != null)
          KCard(
            onTap: () => context.push(help.to),
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              _Bubble(icon: help.icon, colour: Tokens.danger),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr(help.label), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
                  const SizedBox(height: 2),
                  Text(tr('Staff, first aid and where you are'), style: TextStyle(fontSize: 13, height: 1.35, color: c.sub)),
                ]),
              ),
              Icon(Ph.caretRight, color: c.placeholder, size: 20),
            ]),
          ),
        for (final g in menuGroups)
          if (g.title == 'You' && open(g.entries).isNotEmpty)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              heading(g.title),
              GroupedList(indent: symbolIndent, rows: [
                for (final e in open(g.entries))
                  ListLine(
                    onTap: () => context.push(e.to),
                    label: tr(e.label),
                    leading: ListSymbol(icon: e.icon),
                    title: tr(e.label),
                    sub: e.to == '/language' ? locales.where((l) => l.code == language).firstOrNull?.label : null,
                  ),
              ]),
            ]),
      ],
    );
  }
}

/// The guest, on the park's navy: their picture and name, or the way to sign in.
class _Account extends StatelessWidget {
  final AuthUser? user;
  final String name;
  final ImageProvider? photo;
  const _Account({required this.user, required this.name, required this.photo});

  @override
  Widget build(BuildContext context) {
    final signedIn = user != null;
    final email = user?.email ?? '';
    final avatar = Container(
      width: 56,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.12),
        border: Border.all(color: Tokens.gold, width: 2),
        image: photo == null ? null : DecorationImage(image: photo!, fit: BoxFit.cover),
      ),
      child: photo != null
          ? null
          : (name.isNotEmpty ? Text(name.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)) : const Icon(Ph.user, color: Colors.white, size: 26)),
    );
    final card = Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Tokens.bandTo, Tokens.bandFrom]),
        borderRadius: BorderRadius.circular(Tokens.radiusCard),
        boxShadow: softShadow(context.isDark),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          avatar,
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                !signedIn ? tr('Welcome') : (name.isNotEmpty ? tr('Hello, {name}', args: {'name': name}) : tr('Hello')),
                style: const TextStyle(fontFamily: Tokens.display, fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              if (!signedIn || email.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    signedIn ? email : tr('Sign in to see your tickets, reminders and your day.'),
                    maxLines: signedIn ? 1 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, height: 1.35, color: Colors.white.withValues(alpha: 0.78)),
                  ),
                ),
            ]),
          ),
          if (signedIn) Icon(Ph.caretRight, color: Colors.white.withValues(alpha: 0.6), size: 22),
        ]),
        if (!signedIn) Padding(padding: const EdgeInsets.only(top: 16), child: KButton(tr('Sign in or create account'), full: true, onPressed: () => context.push('/auth'))),
      ]),
    );
    return signedIn ? Tap(onTap: () => context.push('/profile'), scaleTo: 1.02, label: tr('Profile'), child: card) : card;
  }
}

class _Bubble extends StatelessWidget {
  final IconData icon;
  final Color colour;
  const _Bubble({required this.icon, required this.colour});

  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(color: colour.withValues(alpha: context.isDark ? 0.26 : 0.12), borderRadius: BorderRadius.circular(16)),
        child: Icon(icon, size: 24, color: context.isDark ? Color.lerp(colour, Colors.white, 0.35) : colour),
      );
}

/// Two columns of cards of differing heights. Each goes under the shorter column, and the cards of whichever ends short
/// are drawn out a little so the two finish level.
class _Masonry extends StatelessWidget {
  final List<MenuEntry> entries;
  const _Masonry({required this.entries});

  static const _gap = 12.0, _tall = 206.0, _short = 150.0;

  @override
  Widget build(BuildContext context) {
    final columns = [<({MenuEntry entry, double height, bool tall})>[], <({MenuEntry entry, double height, bool tall})>[]];
    final heights = [0.0, 0.0];
    for (var i = 0; i < entries.length; i++) {
      final tall = i % 4 == 0 || i % 4 == 3;
      final height = tall ? _tall : _short;
      final to = heights[0] <= heights[1] ? 0 : 1;
      heights[to] += height + (columns[to].isEmpty ? 0 : _gap);
      columns[to].add((entry: entries[i], height: height, tall: tall));
    }
    // the difference is shared among the cards of the shorter column, so none is stretched out of shape
    final short = heights[0] <= heights[1] ? 0 : 1;
    final extra = columns[short].isEmpty ? 0.0 : (heights[1 - short] - heights[short]) / columns[short].length;
    columns[short] = [for (final card in columns[short]) (entry: card.entry, height: card.height + extra, tall: card.tall)];
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var column = 0; column < 2; column++) ...[
        if (column > 0) const SizedBox(width: _gap),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < columns[column].length; i++)
              Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : _gap), child: _Card(entry: columns[column][i].entry, height: columns[column][i].height, tall: columns[column][i].tall)),
          ]),
        ),
      ],
    ]);
  }
}

class _Card extends StatelessWidget {
  final MenuEntry entry;
  final double height;

  /// Room for a large faded picture in the corner.
  final bool tall;
  const _Card({required this.entry, required this.height, required this.tall});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dark = context.isDark;
    final colour = _colours[entry.to] ?? c.link;
    Color wash(double amount) => Color.alphaBlend(colour.withValues(alpha: amount), c.card);
    final about = _about[entry.to];
    return Tap(
      onTap: () => context.push(entry.to),
      scaleTo: 1.02,
      label: tr(entry.label),
      child: Container(
        constraints: BoxConstraints(minHeight: height),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [wash(dark ? 0.30 : 0.15), wash(dark ? 0.10 : 0.04)]),
          borderRadius: BorderRadius.circular(Tokens.radiusCard),
          border: Border.all(color: colour.withValues(alpha: dark ? 0.35 : 0.18)),
          boxShadow: softShadow(dark),
        ),
        child: Stack(children: [
          if (tall) Positioned(right: -16, bottom: -16, child: Icon(entry.icon, size: 96, color: colour.withValues(alpha: dark ? 0.2 : 0.12))),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(14)), child: Icon(entry.icon, size: 23, color: Colors.white)),
              const SizedBox(height: 12),
              Text(tr(entry.label), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: 15.5, height: 1.2, fontWeight: FontWeight.w800, color: c.text)),
              if (about != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(tr(about), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.35, color: c.sub)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
