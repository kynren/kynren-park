import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/search_logic.dart' show categoryWords;
import '../core/api.dart';
import '../core/auth.dart';
import '../core/favorites.dart';
import '../core/models.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../ui/controls.dart';
import '../ui/cover.dart';
import '../ui/managed_image.dart';
import '../ui/screen.dart';
import '../ui/grouped_list.dart';
import '../ui/ph.dart';
import '../l10n/tr.dart';

/// A list of attractions the guest has saved (favourites, or ones they have done), or its empty state.
class AttractionListScreen extends StatelessWidget {
  final String page, title, label, emptyHeading, emptyBody, slot;
  final Set<String>? ids;
  const AttractionListScreen({super.key, required this.page, required this.title, required this.label, required this.emptyHeading, required this.emptyBody, required this.slot, required this.ids});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bundle = context.watch<SyncState>().bundle;
    final items = ids == null ? <Attraction>[] : (bundle?.attractions ?? <Attraction>[]).where((a) => ids!.contains(a.id)).toList();
    return KScreen(
      title: title,
      subtitle: tr('Shows and places you have saved'),
      page: page,
      colors: featureGradient['programme'],
      children: [
        if (items.isNotEmpty)
          GroupedList(rows: [
            for (final a in items)
              ListLine(
                onTap: () => context.push('/attraction/${a.slug}'),
                leading: RowPicture(image: a.heroImage, color: featureGradient['programme']![0], icon: Ph.starFill, castle: true),
                title: a.name,
                sub: (a.tagline ?? '').isNotEmpty ? a.tagline : null,
                lines: [Padding(padding: const EdgeInsets.only(top: 2), child: Text(tr(categoryWords(a.category)), style: TextStyle(fontSize: 11.5, color: c.sub)))],
              ),
          ])
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 48, 18, 0),
            child: Column(children: [
              SizedBox(width: 150, height: 150, child: ClipRRect(borderRadius: BorderRadius.circular(20), child: ManagedImage(slot: slot, fadeColor: c.screen))),
              const SizedBox(height: 18),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1, color: c.sub)),
              const SizedBox(height: 4),
              Text(emptyHeading, textAlign: TextAlign.center, style: TextStyle(fontFamily: Tokens.display, fontSize: 21, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 6),
              Text(emptyBody, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 21 / 14.5, color: c.sub)),
              const SizedBox(height: 18),
              KButton(tr('Discover'), onPressed: () => context.push('/shows')),
            ]),
          ),
      ],
    );
  }
}

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});
  @override
  Widget build(BuildContext context) => AttractionListScreen(
        page: 'favorites',
        title: tr('My favourites'),
        label: tr('MY FAVOURITES'),
        slot: 'favorites.empty',
        emptyHeading: tr('Create your favourites list'),
        emptyBody: tr('Shows, restaurants and activities appear here when you mark them as favourites.'),
        ids: context.watch<FavoritesState>().ids,
      );
}

class SeenScreen extends StatefulWidget {
  const SeenScreen({super.key});
  @override
  State<SeenScreen> createState() => _SeenScreenState();
}

class _SeenScreenState extends State<SeenScreen> {
  Set<String>? _ids;
  String? _loadedFor = '';

  void _load(AuthUser? user) {
    if (_loadedFor == user?.id) return;
    _loadedFor = user?.id;
    if (user == null) {
      _ids = {};
      return;
    }
    api('/me/seen').then((s) {
      if (mounted) setState(() => _ids = {for (final x in s as List) (x as Map)['attractionId'] as String});
    }).catchError((_) {
      if (mounted) setState(() => _ids = {});
    });
  }

  @override
  Widget build(BuildContext context) {
    _load(context.watch<AuthState>().user);
    return AttractionListScreen(
      page: 'seen',
      title: tr('I did it'),
      label: tr('I DID IT'),
      slot: 'seen.empty',
      emptyHeading: tr('Write your story at Kynren'),
      emptyBody: tr('Shows, restaurants and activities appear here when you mark them as done.'),
      ids: _ids,
    );
  }
}
