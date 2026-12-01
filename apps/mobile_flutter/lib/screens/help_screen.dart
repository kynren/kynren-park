import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/essentials.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/park_geo.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../ui/controls.dart';
import '../ui/meeting_card.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';

/// The kinds of place where a guest finds staff, nearest first.
const helpTypes = ['INFO', 'HELP', 'FIRST_AID'];

/// The place nearest to the guest, to tell staff where they are: "near Vikings, 40 m away". Places never placed on the
/// map are skipped.
({Poi poi, double meters})? nearestLandmark(Iterable<Poi> pois, Geo here) {
  ({Poi poi, double meters})? best;
  for (final p in pois) {
    if (p.lat == 0 && p.lng == 0) continue;
    final m = metresToPlace(here, p.lat, p.lng);
    if (best == null || m < best.meters) best = (poi: p, meters: m);
  }
  return best;
}

/// "Need help?": who to call, where the nearest staff point and first aid are, and where the guest is, to show staff.
/// Nothing is sent anywhere: the guest's position only shows on their own screen.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  Future<void> _call(BuildContext context, String number) async {
    final ok = await launchUrl(Uri(scheme: 'tel', path: number.replaceAll(RegExp(r'[^0-9+]'), ''))).catchError((_) => false);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Couldn’t start a call. The number is $number.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bundle = context.watch<SyncState>().bundle;
    final location = context.watch<LocationState>();
    final here = location.gps;
    final pois = bundle?.pois ?? const <Poi>[];
    final groups = {for (final g in essentialGroups(pois, here)) g.type: g};
    final points = [for (final t in helpTypes) ?groups[t]];
    final landmark = here == null ? null : nearestLandmark(pois.where((p) => !facilityHidden(p.type)), here);
    final phone = bundle?.guest.helpPhone;

    return KScreen(
      title: 'Need help?',
      subtitle: 'Staff, first aid and where you are',
      page: 'help',
      padded: false,
      colors: featureGradient['essentials'],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Tap(
            onTap: () => _call(context, '999'),
            label: 'Emergency: call 999',
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Tokens.danger, borderRadius: BorderRadius.circular(20)),
              child: const Row(children: [
                Icon(Icons.phone_rounded, color: Colors.white, size: 26),
                SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Emergency? Call 999', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Text('Then tell the nearest member of staff.', style: TextStyle(color: Color(0xE6FFFFFF), fontSize: 13.5)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
        if (phone != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: KCard(
              onTap: () => _call(context, phone),
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(Icons.support_agent_rounded, color: c.link)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Call the park', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
                    Text(phone, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.link)),
                    if (bundle?.guest.helpText case final t?) ...[const SizedBox(height: 4), Text(t, style: TextStyle(fontSize: 13, height: 18 / 13, color: c.sub))],
                  ]),
                ),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: KCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.my_location_rounded, size: 19, color: c.link),
                const SizedBox(width: 8),
                Text('Where you are', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
              ]),
              const SizedBox(height: 8),
              if (landmark != null) ...[
                Text(
                  landmark.meters < 30 ? 'At ${landmark.poi.name}' : 'Near ${landmark.poi.name}, about ${(landmark.meters / 10).round() * 10} m away',
                  style: TextStyle(fontFamily: Tokens.display, fontSize: 22, height: 1.2, fontWeight: FontWeight.w800, color: c.text),
                ),
                const SizedBox(height: 6),
                Text('Show this screen to a member of staff. Your position is only on your phone.', style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
                const SizedBox(height: 12),
                KButton('Show me on the map', small: true, variant: ButtonVariant.soft, icon: Icons.map_rounded, onPressed: () => context.go('/map')),
              ] else ...[
                Text('Turn on location to see where you are in the park, to tell staff.', style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
                const SizedBox(height: 12),
                KButton('Turn on location', small: true, onPressed: location.enable),
              ],
            ]),
          ),
        ),
        if (points.isNotEmpty) ...[
          const Padding(padding: EdgeInsets.only(top: 22), child: SectionHeader('Nearest help')),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Column(children: [
              for (final g in points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: KCard(
                    onTap: () => context.go('/map?focus=${g.nearest.poi.id}'),
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      Text(facilityEmoji(g.type), style: const TextStyle(fontSize: 24)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(g.label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.sub)),
                          Text(g.nearest.poi.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
                        ]),
                      ),
                      if (g.nearest.distanceText case final d?) Text(d, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.link)),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right_rounded, color: c.placeholder),
                    ]),
                  ),
                ),
            ]),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: KCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Lost someone?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 4),
              Text('Tell any member of staff straight away, or go to the nearest information point. Agree a meeting place with your group before you split up.', style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
            ]),
          ),
        ),
        const Padding(padding: EdgeInsets.fromLTRB(20, 12, 20, 0), child: MeetingCard()),
        const SizedBox(height: 12),
      ],
    );
  }
}
