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
import 'controls.dart';
import 'rating_sheet.dart';
import 'tap.dart';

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
          title: 'How was ${rate.attractionName}?',
          text: 'Tap to rate it. It helps the park make every show better.',
          onRate: () => showRatingSheet(context, kind: 'attraction', targetId: rate.attractionId, title: 'How was ${rate.attractionName}?'),
          onLater: () => ratings.dismiss('attraction', rate.attractionId),
        ),
      if (survey)
        _Ask(
          emoji: '💬',
          title: 'How was your day?',
          text: 'Two taps: how it went, and whether you would recommend us.',
          onRate: () => showRatingSheet(context, kind: 'visit', title: 'How was your day at Kynren?'),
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
    final carText = car == null ? null : here == null ? 'Saved on your map' : carDistance(here!, car!.lat, car!.lng);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(gradient: const LinearGradient(colors: [Tokens.bandFrom, Tokens.bandDusk], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('HEADING HOME?', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: Color(0xB3FFFFFF))),
        const SizedBox(height: 6),
        Text(
          bus != null ? 'Next shuttle ${bus.time} from ${bus.stop}' : 'Thank you for coming tonight',
          style: const TextStyle(fontFamily: Tokens.display, fontSize: 21, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white),
        ),
        if (carText != null) ...[
          const SizedBox(height: 4),
          Text('Your car: $carText', style: const TextStyle(fontSize: 14, color: Color(0xE6FFFFFF))),
        ],
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          if (car != null) KButton('Walk me to my car', small: true, icon: Icons.local_parking_rounded, onPressed: () => context.go('/map?focus=parked-car')),
          KButton('Shuttle times', small: true, variant: car != null ? ButtonVariant.soft : ButtonVariant.solid, icon: Icons.directions_bus_rounded, onPressed: () => context.push('/shuttle')),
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
              for (var i = 0; i < 5; i++) Icon(Icons.star_border_rounded, size: 24, color: Tokens.warn),
            ]),
          ]),
        ),
        Tap(onTap: onLater, label: 'Not now', child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.close_rounded, size: 20, color: c.placeholder))),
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
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved where you parked. Tap Your car to be walked back.')));
  }

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _Tile(icon: Icons.support_agent_rounded, title: 'Need help?', sub: 'Staff and first aid', onTap: () => context.push('/help')),
      if (passport != null && passport!.stamps.isNotEmpty)
        _Tile(icon: Icons.card_giftcard_rounded, title: 'Passport', sub: '$found of ${passport!.stamps.length} stamps', onTap: () => context.push('/passport')),
      _Tile(icon: Icons.groups_rounded, title: 'My group', sub: inGroup ? 'Plan shared' : 'Share your plan', onTap: () => context.push('/group')),
      if (car != null)
        _Tile(icon: Icons.local_parking_rounded, title: 'Your car', sub: here == null ? 'On your map' : carDistance(here!, car!.lat, car!.lng), onTap: () => context.go('/map?focus=parked-car'))
      else if (visiting)
        _Tile(icon: Icons.local_parking_rounded, title: 'Parked?', sub: 'Save the spot', onTap: () => _saveCar(context)),
    ];
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - 12) / 2;
      return Wrap(spacing: 12, runSpacing: 12, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
    });
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  const _Tile({required this.icon, required this.title, required this.sub, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tap(
      onTap: onTap,
      label: '$title, $sub',
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18), boxShadow: softShadow(context.isDark)),
        child: Row(children: [
          Container(width: 40, height: 40, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(icon, size: 21, color: c.link)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.text)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.sub)),
            ]),
          ),
        ]),
      ),
    );
  }
}
