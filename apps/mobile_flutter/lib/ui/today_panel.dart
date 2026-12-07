import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/my_day.dart';
import '../core/parking.dart';
import '../core/passport.dart';
import '../core/ratings.dart';
import '../core/right_now_logic.dart';
import '../core/theme.dart';
import '../core/visit.dart';
import '../core/weather_tips.dart';
import '../l10n/tr.dart';
import 'controls.dart';
import 'feature_tile.dart';
import 'rating_sheet.dart';
import 'tap.dart';
import 'ph.dart';

/// What Home shows for the guest's day at the park: getting home after the evening show, a question about a show they
/// just saw or their whole day, the weather tip, and quick tiles for help, the passport, their group and their car.
/// Each part says nothing when it has nothing to say.
class TodayPanel extends StatelessWidget {
  final List<Session> sessions;
  final List<Attraction> attractions;
  final Passport? passport;
  final Map<String, dynamic>? weather;
  final List<dynamic>? shuttles;
  final ParkedSpot? car;
  final bool visiting;
  final DateTime now;
  final ValueChanged<ParkedSpot?> onCar;

  const TodayPanel({
    super.key,
    required this.sessions,
    required this.attractions,
    required this.passport,
    required this.weather,
    required this.shuttles,
    required this.car,
    required this.visiting,
    required this.now,
    required this.onCar,
  });

  @override
  Widget build(BuildContext context) {
    final day = context.watch<MyDayState>();
    final ratings = context.watch<RatingsState>();
    final passportState = context.watch<PassportState>();
    final here = context.watch<LocationState>().gps;
    final evening = eveningShow(sessions);
    final rate = visiting ? showToRate(sessions, day.ids, now, (s) => ratings.isDone('attraction', s.attractionId)) : null;
    final survey = visiting && rate == null && !ratings.isDone('visit', '') && surveyDue(sessions, day.ids, now);
    final tip = weatherTip(weather, attractions: attractions, sessions: sessions, now: now);

    final parts = <Widget>[
      if (visiting && headingHomeTime(evening, now)) _HeadingHome(shuttles: shuttles, car: car, here: here, now: now),
      if (rate != null)
        _Ask(
          emoji: '⭐',
          title: tr('How was {name}?', args: {'name': rate.attractionName}),
          text: tr('Tap to rate it. It helps the park make every show better.'),
          onRate: () => showRatingSheet(context, kind: 'attraction', targetId: rate.attractionId, title: tr('How was {name}?', args: {'name': rate.attractionName})),
          onLater: () => ratings.dismiss('attraction', rate.attractionId),
        ),
      if (survey)
        _Ask(
          emoji: '💬',
          title: tr('How was your day?'),
          text: tr('Two taps: how it went, and whether you would recommend us.'),
          onRate: () => showRatingSheet(context, kind: 'visit', title: tr('How was your day at Kynren?')),
          onLater: () => ratings.dismiss('visit', ''),
        ),
      if (tip != null) _Tip(tip: tip),
      _Tiles(passport: passport, found: passportState.countIn(passport), inGroup: day.inGroup, car: car, here: here, visiting: visiting, onCar: onCar),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(children: [
        for (var i = 0; i < parts.length; i++) ...[if (i > 0) const SizedBox(height: 12), parts[i]],
      ]),
    );
  }
}

class _HeadingHome extends StatelessWidget {
  final List<dynamic>? shuttles;
  final ParkedSpot? car;
  final Geo? here;
  final DateTime now;
  const _HeadingHome({required this.shuttles, required this.car, required this.here, required this.now});

  @override
  Widget build(BuildContext context) {
    final bus = soonestShuttle(shuttles ?? const [], now);
    final carText = car == null ? null : here == null ? tr('Saved on your map') : carDistance(here!, car!.lat, car!.lng);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(gradient: const LinearGradient(colors: [Tokens.bandFrom, Tokens.bandDusk], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('HEADING HOME?'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: Color(0xB3FFFFFF))),
        const SizedBox(height: 6),
        Text(
          bus != null ? tr('Next shuttle {time} from {stop}', args: {'time': bus.time, 'stop': bus.stop}) : tr('Thank you for coming tonight'),
          style: const TextStyle(fontFamily: Tokens.display, fontSize: 21, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white),
        ),
        if (carText != null) ...[
          const SizedBox(height: 4),
          Text(tr('Your car: {where}', args: {'where': carText}), style: const TextStyle(fontSize: 14, color: Color(0xE6FFFFFF))),
        ],
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          if (car != null) KButton(tr('Walk me to my car'), small: true, icon: Ph.car, onPressed: () => context.go('/map?focus=parked-car')),
          KButton(tr('Shuttle times'), small: true, variant: car != null ? ButtonVariant.soft : ButtonVariant.solid, icon: Ph.bus, onPressed: () => context.push('/shuttle')),
        ]),
      ]),
    );
  }
}

class _Ask extends StatelessWidget {
  final String emoji, title, text;
  final VoidCallback onRate, onLater;
  const _Ask({required this.emoji, required this.title, required this.text, required this.onRate, required this.onLater});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return KCard(
      onTap: onRate,
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        Text(emoji, style: const TextStyle(fontSize: 28)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
            const SizedBox(height: 2),
            Text(text, style: TextStyle(fontSize: 13, height: 18 / 13, color: c.sub)),
            const SizedBox(height: 6),
            Row(children: [
              for (var i = 0; i < 5; i++) Icon(Ph.star, size: 24, color: Tokens.warn),
            ]),
          ]),
        ),
        Tap(onTap: onLater, label: tr('Not now'), child: Padding(padding: const EdgeInsets.all(6), child: Icon(Ph.x, size: 20, color: c.placeholder))),
      ]),
    );
  }
}

class _Tip extends StatelessWidget {
  final WeatherTip tip;
  const _Tip({required this.tip});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return KCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(tip.emoji, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 10),
          Expanded(child: Text(tip.title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text))),
        ]),
        const SizedBox(height: 6),
        Text(tip.text, style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
        if (tip.suggest.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in tip.suggest.take(5)) KChip(a.name, onTap: () => context.push('/attraction/${a.slug}')),
          ]),
        ],
      ]),
    );
  }
}

class _Tiles extends StatelessWidget {
  final Passport? passport;
  final int found;
  final bool inGroup, visiting;
  final ParkedSpot? car;
  final Geo? here;
  final ValueChanged<ParkedSpot?> onCar;
  const _Tiles({required this.passport, required this.found, required this.inGroup, required this.car, required this.here, required this.visiting, required this.onCar});

  Future<void> _saveCar(BuildContext context) async {
    final gps = here;
    if (gps == null) {
      await context.read<LocationState>().enable();
      return;
    }
    final spot = ParkedSpot(gps.lat, gps.lng, DateTime.now());
    await saveParkedSpot(spot);
    onCar(spot);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Saved where you parked. Tap Your car to be walked back.'))));
  }

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      FeatureTile(color: Tokens.accent, icon: Ph.headset, title: tr('Need help?'), sub: tr('Staff and first aid'), onTap: () => context.push('/help')),
      if (passport != null && passport!.stamps.isNotEmpty)
        FeatureTile(color: const Color(0xFFD08A12), icon: Ph.gift, title: tr('Passport'), sub: tr('{found} of {total} stamps', args: {'found': found, 'total': passport!.stamps.length}), onTap: () => context.push('/passport')),
      FeatureTile(color: const Color(0xFF2F6FB5), icon: Ph.usersThree, title: tr('My group'), sub: inGroup ? tr('Plan shared') : tr('Share your plan'), onTap: () => context.push('/group')),
      if (car != null)
        FeatureTile(color: const Color(0xFF4B5D73), icon: Ph.car, title: tr('Your car'), sub: here == null ? tr('On your map') : carDistance(here!, car!.lat, car!.lng), onTap: () => context.go('/map?focus=parked-car'))
      else if (visiting)
        FeatureTile(color: const Color(0xFF4B5D73), icon: Ph.car, title: tr('Parked?'), sub: tr('Save the spot'), onTap: () => _saveCar(context)),
    ];
    // Two to a row at matching heights; a lone last tile takes the whole width, so there is never a gap.
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < tiles.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 12),
        if (i + 1 < tiles.length)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: tiles[i]), const SizedBox(width: 12), Expanded(child: tiles[i + 1])]),
          )
        else
          tiles[i],
      ],
    ]);
  }
}
