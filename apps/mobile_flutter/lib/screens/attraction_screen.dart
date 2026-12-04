import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/auth.dart';
import '../core/calendar.dart';
import '../core/favorites.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/ratings.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../core/visit.dart';
import '../ui/rating_sheet.dart';
import '../ui/show_widgets.dart' show crowdNote, crowdColor;
import '../ui/detail_kit.dart';
import '../ui/tap.dart';
import '../ui/controls.dart';
import '../ui/grouped_list.dart';

class AttractionScreen extends StatefulWidget {
  final String slug;
  const AttractionScreen({super.key, required this.slug});
  @override
  State<AttractionScreen> createState() => _AttractionScreenState();
}

class _AttractionScreenState extends State<AttractionScreen> {
  bool _seen = false;
  bool _showAccess = false;
  String? _loadedFor;

  void _loadSeen(Attraction a, AuthUser? user) {
    if (user == null || _loadedFor == a.id) return;
    _loadedFor = a.id;
    api('/me/seen').then((s) {
      if (mounted) setState(() => _seen = (s as List).any((x) => (x as Map)['attractionId'] == a.id));
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final sync = context.watch<SyncState>();
    final user = context.watch<AuthState>().user;
    final favs = context.watch<FavoritesState>();
    final bundle = sync.bundle;
    final attraction = bundle?.attractions.where((a) => a.slug == widget.slug).firstOrNull;
    if (attraction == null) return NotFound('Show not found.', loading: bundle == null);
    _loadSeen(attraction, user);

    final sessions = (bundle?.sessions ?? []).where((s) => s.attractionSlug == widget.slug).toList()
      ..sort((a, b) => DateTime.parse(a.startTime).compareTo(DateTime.parse(b.startTime)));
    final images = attraction.images.isNotEmpty ? attraction.images : (attraction.heroImage != null ? [attraction.heroImage!] : <String>[]);
    final favorite = favs.ids.contains(attraction.id);
    final ratings = context.watch<RatingsState>();
    final isToday = sync.date == ukTodayStr();
    // A show can be rated once one of today's times has started.
    final canRate = isToday && sessions.any((s) => s.status != 'CANCELLED' && !sessionStart(s).isAfter(ukNow()));
    final rated = ratings.isDone('attraction', attraction.id);
    final sensory = sensoryTag(attraction.sensoryLevel);

    final access = <Feature>[
      if (attraction.wheelchairAccessible) (icon: Icons.accessible_rounded, label: 'Step-free access'),
      if (attraction.hasAudioDescription) (icon: CupertinoIcons.speaker_2_fill, label: 'Audio described'),
      if (attraction.hasCaptioning) (icon: CupertinoIcons.captions_bubble_fill, label: 'Captioned performances'),
      if (attraction.hasBSL) (icon: CupertinoIcons.ear, label: 'BSL interpreted'),
    ];
    final features = <Feature>[
      ...access,
      if (sensory != null) (icon: CupertinoIcons.speaker_1_fill, label: sensory.$2),
      if (attraction.covered) (icon: CupertinoIcons.umbrella_fill, label: 'Under cover'),
    ];
    final kind = attraction.category.replaceAll('_', ' ').toLowerCase();

    Future<void> markSeen() async {
      if (user == null) {
        context.push('/auth');
        return;
      }
      setState(() => _seen = true);
      await api('/me/seen', method: 'POST', body: {'attractionId': attraction.id}).catchError((_) {
        if (mounted) setState(() => _seen = false);
        return null;
      });
    }

    final dateLong = DateFormat('EEEE, d MMMM').format(DateTime.parse('${sync.date}T00:00:00.000Z'));

    return DetailPage(
      images: images,
      colors: featureGradient['programme']!,
      title: attraction.name,
      children: [
        SheetTitle(attraction.name),
        if ((attraction.tagline ?? '').isNotEmpty || attraction.synopsis.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              '${(attraction.tagline ?? '').isNotEmpty ? '${attraction.tagline}\n\n' : ''}${attraction.synopsis}',
              style: TextStyle(color: c.sub, fontSize: 14.5, height: 21 / 14.5),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: ActionBar(actions: [
            PlaceAction(icon: CupertinoIcons.location_north_fill, label: 'Go to', primary: true, onTap: () => context.go('/map?focus=${attraction.id}')),
            PlaceAction(
              icon: favorite ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              label: favorite ? 'Favourited' : 'Favourite',
              on: favorite,
              onTap: () => user == null ? context.push('/auth') : favs.toggle(attraction.id),
            ),
            PlaceAction(icon: CupertinoIcons.checkmark_alt, label: _seen ? 'Seen it' : 'I did it', on: _seen, onTap: markSeen),
            if (attraction.category == 'EVENING_SHOW') PlaceAction(icon: CupertinoIcons.moon_stars, label: 'Show mode', onTap: () => context.push('/show-mode/${attraction.slug}')),
            if (canRate)
              PlaceAction(
                icon: rated ? CupertinoIcons.star_fill : CupertinoIcons.star,
                label: rated ? 'Rated' : 'Rate it',
                on: rated,
                onTap: rated ? () {} : () => showRatingSheet(context, kind: 'attraction', targetId: attraction.id, title: 'How was ${attraction.name}?'),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: FactCard(
            facts: [
              (icon: attraction.category == 'EVENING_SHOW' ? CupertinoIcons.moon_stars : CupertinoIcons.compass, value: kind.isEmpty ? 'Show' : '${kind[0].toUpperCase()}${kind.substring(1)}', caption: 'Type'),
              (icon: CupertinoIcons.clock, value: '${attraction.durationMins} min', caption: 'Duration'),
            ],
            features: features,
          ),
        ),
        const SectionLabel('Schedules'),
        Transform.translate(offset: const Offset(0, -4), child: Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(sessions.isEmpty ? dateLong : '$dateLong  ·  tap a time to add it to your calendar', style: TextStyle(color: c.sub, fontSize: 12.5)))),
        if (sessions.isEmpty)
          const Muted('No sessions listed for this day.')
        else
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final s in sessions)
              Tap(
                label: 'Add ${fmtTime(s.revisedStart ?? s.startTime)} to your calendar',
                onTap: s.status == 'CANCELLED' ? null : () => addSessionToCalendar(s),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                  decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(999)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(
                      fmtTime(s.revisedStart ?? s.startTime),
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: s.status == 'CANCELLED' ? const Color(0xFFD64545) : c.link, decoration: s.status == 'CANCELLED' ? TextDecoration.lineThrough : null),
                    ),
                    if (s.status != 'SCHEDULED') ...[
                      const SizedBox(width: 6),
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: statusColor[s.status], shape: BoxShape.circle)),
                    ] else if (crowdNote(s) case final note?) ...[
                      const SizedBox(width: 6),
                      Text(note, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: crowdColor(s.crowd))),
                    ],
                    if (s.status != 'CANCELLED') ...[
                      const SizedBox(width: 8),
                      Icon(CupertinoIcons.calendar_badge_plus, size: 16, color: c.link),
                    ],
                  ]),
                ),
              ),
          ]),
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: KCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Tap(
                onTap: () => setState(() => _showAccess = !_showAccess),
                scaleTo: 0.99,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    const ListSymbol(icon: CupertinoIcons.info_circle),
                    const SizedBox(width: 14),
                    Expanded(child: Text('Accessibility & Other Information', style: listTitleStyle(context))),
                    Icon(_showAccess ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down, color: c.placeholder),
                  ]),
                ),
              ),
              if (_showAccess) ...[
                Divider(height: 1, thickness: 1, color: c.line.withValues(alpha: 0.7)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (access.isNotEmpty)
                      for (final a in access)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            Icon(a.icon, size: 18, color: Tokens.ok),
                            const SizedBox(width: 10),
                            Expanded(child: Text(a.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text))),
                          ]),
                        )
                    else
                      const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Muted('No specific accessibility features listed.')),
                    if (attraction.sensoryNotes != null)
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text('Sensory: ${attraction.sensoryNotes}', style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub))),
                    if (attraction.loudMoments != null)
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text('Loud moments: ${attraction.loudMoments}', style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub))),
                  ]),
                ),
              ],
            ]),
          ),
        ),
      ],
    );
  }
}

/// How intense a show is, as a tag: calm, lively or loud. Null when the park has not said.
(String, String)? sensoryTag(String? level) => switch (level) {
      'calm' => ('🌿', 'Calm'),
      'lively' => ('🎶', 'Lively'),
      'loud' => ('🔊', 'Loud moments'),
      _ => null,
    };
