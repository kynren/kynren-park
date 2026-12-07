import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../core/passport.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import '../ui/controls.dart';
import '../ui/empty_state.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import '../ui/ph.dart';

/// The Storied Lands passport: the stamps found and still to find, and the reward once they are all collected.
class PassportScreen extends StatelessWidget {
  const PassportScreen({super.key});

  Future<void> _claim(BuildContext context, PassportState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('For staff')),
        content: Text(tr('Press “Reward given” once you have handed over the reward. The passport then shows it has been claimed.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Not yet'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Reward given'))),
        ],
      ),
    );
    if (ok == true) await state.markClaimed();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final passport = context.watch<SyncState>().bundle?.passport;
    final state = context.watch<PassportState>();

    if (passport == null || passport.stamps.isEmpty) {
      return KScreen(title: tr('Passport'), page: 'passport', children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
          child: EmptyState(icon: Ph.gift, title: tr('No passport this season'), body: tr('The park has not set up a stamp trail yet. Check back on your next visit.')),
        ),
      ]);
    }

    final count = state.countIn(passport);
    final total = passport.stamps.length;
    final complete = state.completeIn(passport);

    return KScreen(
      title: passport.title,
      subtitle: tr('{count} of {total} stamps found', args: {'count': count, 'total': total}),
      page: 'passport',
      padded: false,
      colors: featureGradient['programme'],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: KCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(value: total == 0 ? 0 : count / total, minHeight: 10, backgroundColor: c.tint, color: complete ? Tokens.ok : Tokens.gold),
              ),
              const SizedBox(height: 10),
              Text(
                complete ? tr('You found every stamp!') : tr('Find the posters around the park and scan them to collect each stamp.'),
                style: TextStyle(fontSize: 14, height: 20 / 14, fontWeight: complete ? FontWeight.w800 : FontWeight.w500, color: c.text),
              ),
              if (!complete) ...[
                const SizedBox(height: 12),
                KButton(tr('Scan a stamp'), small: true, icon: Ph.scan, onPressed: () => context.push('/scan')),
              ],
            ]),
          ),
        ),
        if (complete) Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: _Reward(reward: passport.reward, claimedAt: state.claimedAt, onClaim: () => _claim(context, state))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth > 520 ? 4 : 3;
            final w = (box.maxWidth - (cols - 1) * 12) / cols;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (final s in passport.stamps)
                SizedBox(
                  width: w,
                  child: _StampTile(
                    emoji: s.emoji,
                    name: s.name,
                    clue: s.clue,
                    foundAt: state.found[s.id],
                    onTap: state.found.containsKey(s.id) && s.poiId != null ? () => context.go('/map?focus=${s.poiId}') : null,
                  ),
                ),
            ]);
          }),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _StampTile extends StatelessWidget {
  final String emoji, name;
  final String? clue;
  final DateTime? foundAt;
  final VoidCallback? onTap;
  const _StampTile({required this.emoji, required this.name, this.clue, this.foundAt, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final found = foundAt != null;
    return Tap(
      onTap: onTap,
      label: found
          ? tr('{name}, found', args: {'name': name})
          : clue == null
              ? tr('{name}, not found yet', args: {'name': name})
              : tr('{name}, not found yet. Clue: {clue}', args: {'name': name, 'clue': clue}),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: found ? c.card : c.soft,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: found ? Tokens.gold : c.line, width: found ? 2 : 1),
        ),
        child: Column(children: [
          Opacity(opacity: found ? 1 : 0.28, child: Text(emoji, style: const TextStyle(fontSize: 34))),
          const SizedBox(height: 6),
          Text(found ? name : '?', maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: found ? c.text : c.sub)),
          const SizedBox(height: 3),
          Text(
            found ? DateFormat('d MMM', dateLocale).format(foundAt!) : (clue ?? tr('Not found yet')),
            maxLines: 3,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, height: 15 / 11.5, color: c.sub),
          ),
        ]),
      ),
    );
  }
}

/// The finished passport, for the shop: the reward, and a clock that keeps moving so a screenshot is easy to spot.
class _Reward extends StatelessWidget {
  final String? reward;
  final DateTime? claimedAt;
  final VoidCallback onClaim;
  const _Reward({this.reward, this.claimedAt, required this.onClaim});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Tokens.brand, Color(0xFF5A1A2E)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('🏆  ${tr('PASSPORT COMPLETE')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: Tokens.gold)),
        const SizedBox(height: 6),
        Text(reward ?? tr('Show this screen to a member of staff.'), style: const TextStyle(fontFamily: Tokens.display, fontSize: 19, height: 1.3, fontWeight: FontWeight.w800, color: Colors.white)),
        const SizedBox(height: 10),
        claimedAt != null
            ? Text(tr('Reward given {when}', args: {'when': DateFormat('d MMM, HH:mm', dateLocale).format(claimedAt!)}), style: const TextStyle(fontSize: 13, color: Color(0xCCFFFFFF)))
            : const _LiveClock(),
        if (claimedAt == null) ...[
          const SizedBox(height: 12),
          KButton(tr('For staff: reward given'), small: true, onPressed: onClaim),
        ],
      ]),
    );
  }
}

/// Today's date and the time to the second, ticking: a live screen, not a screenshot.
class _LiveClock extends StatefulWidget {
  const _LiveClock();
  @override
  State<_LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<_LiveClock> {
  late final Timer _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        DateFormat('EEEE d MMMM · HH:mm:ss', dateLocale).format(DateTime.now()),
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xE6FFFFFF), fontFeatures: [FontFeature.tabularFigures()]),
      );
}
