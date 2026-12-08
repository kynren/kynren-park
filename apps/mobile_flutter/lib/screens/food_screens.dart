import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../core/eat_logic.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/restaurant_favs.dart';
import '../core/saved_dishes.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import '../ui/controls.dart';
import '../ui/filter_chips.dart';
import '../ui/minute_tick.dart';
import '../ui/restaurant_card.dart';
import '../ui/reveal.dart';
import '../ui/skeleton.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import 'map/map_logic.dart' show walkMinsToPoi;
import '../ui/grouped_list.dart';
import '../ui/ph.dart';

const _slots = [
  (slot: 'lunch', label: 'Lunch', icon: Ph.forkKnife),
  (slot: 'dinner', label: 'Dinner', icon: Ph.starFill),
  (slot: 'sweet', label: 'Sweet break', icon: Ph.heartFill),
];

class _RestaurantList extends StatelessWidget {
  final List<Restaurant> restaurants;
  final String emptyText;

  /// The park data has not arrived yet, so an empty list means "still loading", not "nothing here".
  final bool loading;
  const _RestaurantList({required this.restaurants, required this.emptyText, this.loading = false});

  @override
  Widget build(BuildContext context) {
    final favs = context.watch<RestaurantFavs>();
    final gps = context.watch<LocationState>().gps;
    final pois = context.watch<SyncState>().bundle?.pois ?? const <Poi>[];
    final nowMin = nowMinute();
    final restaurants = openFirst(this.restaurants, nowMin);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(children: [
        if (restaurants.isEmpty && loading) const Column(children: [SkeletonCard(imageHeight: 176), SizedBox(height: 20), SkeletonCard(imageHeight: 176)])
        else if (restaurants.isEmpty) Padding(padding: const EdgeInsets.only(top: 20), child: Text(emptyText, textAlign: TextAlign.center, style: TextStyle(color: context.ui.sub))),
        for (var i = 0; i < restaurants.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
            child: Reveal(
              index: i,
              child: GroupedList(rows: [
                RestaurantCard(
                  r: restaurants[i],
                  faved: favs.ids.contains(restaurants[i].id),
                  onFav: () => favs.toggle(restaurants[i].id),
                  state: restaurantState(restaurants[i], nowMin),
                  walk: walkMinsToPoi(gps, restaurants[i].placeId, pois),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// The dishes a guest saved, each a tap away from its restaurant.
class _SavedDishes extends StatelessWidget {
  final List<({Restaurant r, MenuItem m})> dishes;
  const _SavedDishes({required this.dishes});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final saved = context.read<SavedDishes>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: KCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Ph.heartFill, color: Tokens.danger, size: 18),
            const SizedBox(width: 8),
            Flexible(child: Text(tr('Your saved dishes'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text))),
          ]),
          const SizedBox(height: 4),
          for (final d in dishes)
            Tap(
              onTap: () => context.push('/restaurant/${d.r.slug}?menu=1'), // a dish: straight to the menu
              label: tr('{name} at {place}', args: {'name': d.m.name, 'place': d.r.name}),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.text)),
                      Text('${d.r.name}${d.m.priceCents > 0 ? ' · ${poundsFromCents(d.m.priceCents)}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.sub)),
                    ]),
                  ),
                  Tap(
                    onTap: () => saved.toggle(d.m.id),
                    label: tr('Remove {name} from saved dishes', args: {'name': d.m.name}),
                    child: Padding(padding: const EdgeInsets.all(10), child: Icon(Ph.x, size: 18, color: c.sub)),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The Restaurants tab.
class FoodScreen extends StatefulWidget {
  const FoodScreen({super.key});
  @override
  State<FoodScreen> createState() => _FoodScreenState();
}

class _FoodScreenState extends State<FoodScreen> with MinuteTick {
  String _filter = 'All';

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bundle = context.watch<SyncState>().bundle;
    final all = bundle?.restaurants ?? <Restaurant>[];
    final favs = context.watch<RestaurantFavs>().ids;
    final savedIds = context.watch<SavedDishes>().ids;
    final gps = context.watch<LocationState>().gps;
    final pois = bundle?.pois ?? const <Poi>[];
    final nowMin = nowMinute();

    int? walk(Restaurant r) => walkMinsToPoi(gps, r.placeId, pois);
    final diets = dietsOnMenu([for (final r in all) ...r.menuItems]);
    final canSort = all.any((r) => walk(r) != null);
    final labels = ['All', 'Open now', if (canSort) 'Nearest', if (favs.isNotEmpty) 'Favourites', ...diets];
    if (!labels.contains(_filter)) _filter = 'All'; // a chip that has gone (the last favourite removed) is not left chosen

    var shown = all.where((r) {
      return switch (_filter) {
        'All' || 'Nearest' => true,
        'Open now' => restaurantState(r, nowMin)?.isOpen ?? false,
        'Favourites' => favs.contains(r.id),
        _ => restaurantHasDiet(r, _filter),
      };
    }).toList();
    if (_filter == 'Nearest') shown.sort((a, b) => (walk(a) ?? 1 << 30).compareTo(walk(b) ?? 1 << 30));

    final openCount = all.where((r) => restaurantState(r, nowMin)?.isOpen ?? false).length;
    final saved = [
      for (final r in all)
        for (final m in r.menuItems)
          if (savedIds.contains(m.id)) (r: r, m: m),
    ];
    final collect = onlineOrderingOpen ? all.where((r) => r.clickCollect != false && r.menuItems.isNotEmpty).length : 0;
    return KScreen(
      title: tr('Restaurants'),
      subtitle: onlineOrderingOpen ? tr('Menus, opening hours and order ahead') : tr('Menus, opening hours and dietary choices'),
      page: 'restaurants',
      back: false,
      padded: false,
      colors: featureGradient['restaurants'],
      below: SearchPill(placeholder: tr('Find a restaurant or a dish'), onTap: () => context.go('/search?filter=food')),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Row(children: [
            for (var i = 0; i < _slots.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: Tap(
                  onTap: () => context.push('/restaurants?slot=${_slots[i].slot}'),
                  label: tr(_slots[i].label),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18)),
                    child: Column(children: [
                      Container(width: 44, height: 44, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(_slots[i].icon, color: c.link, size: 22)),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(_slots[i].label), maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text))),
                      ),
                    ]),
                  ),
                ),
              ),
            ],
          ]),
        ),
        if (all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Row(children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: openCount > 0 ? Tokens.ok : c.sub, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  openCount == 0 ? tr('Nothing is open right now') : trn(openCount, '{n} place is open now', '{n} places are open now'),
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: c.text),
                ),
              ),
            ]),
          ),
        if (collect > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: KCard(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Click & Collect'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.text)),
                const SizedBox(height: 4),
                Text(tr('Order online, pick up on-site. Available only on the day of your visit.'), style: TextStyle(fontSize: 13.5, height: 19 / 13.5, color: c.sub)),
                const SizedBox(height: 12),
                KButton(tr('Order food'), small: true, onPressed: () => context.push('/restaurants?slot=collect')),
              ]),
            ),
          ),
        if (saved.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16), child: _SavedDishes(dishes: saved)),
        if (all.isNotEmpty) ...[
          const SizedBox(height: 16),
          FilterChips(labels: labels, chosen: _filter, onPick: (l) => setState(() => _filter = l)),
        ],
        Padding(padding: const EdgeInsets.only(top: 18), child: SectionHeader(tr('Our restaurants'))),
        _RestaurantList(
          restaurants: shown,
          emptyText: switch (_filter) {
            'Open now' => tr('Nothing is open right now. Check the opening times below.'),
            'All' || 'Nearest' => tr('Nothing to show here yet.'),
            _ => tr('No restaurants match this filter.'),
          },
          loading: bundle == null,
        ),
      ],
    );
  }
}

const _slotTitle = {'sweet': 'Sweet break', 'collect': 'Click & Collect'};

/// The list of restaurants reached from a meal shortcut: those open at the time of day the meal stands for (lunch around
/// half past twelve, dinner at five), or the ones with something sweet on the menu.
class RestaurantsScreen extends StatefulWidget {
  final String? slot;
  const RestaurantsScreen({super.key, this.slot});
  @override
  State<RestaurantsScreen> createState() => _RestaurantsScreenState();
}

class _RestaurantsScreenState extends State<RestaurantsScreen> with MinuteTick {
  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final sync = context.watch<SyncState>();
    final all = sync.bundle?.restaurants ?? <Restaurant>[];
    final restaurants = switch (slot) {
      'collect' => onlineOrderingOpen ? all.where((r) => r.clickCollect != false && r.menuItems.isNotEmpty).toList() : all,
      'lunch' || 'dinner' => all.where((r) => openAtMinute(r, mealMinute[slot]!)).toList(),
      'sweet' => all.where(restaurantHasSweet).toList(),
      _ => all,
    };
    // "4 December", written the way each language writes a day and month
    String day() => (dateLocale == null ? DateFormat('d MMMM') : DateFormat.MMMMd(dateLocale)).format(DateTime.parse('${sync.date}T00:00:00.000Z'));
    final heading = switch (slot) {
      'lunch' => tr('Lunch of {date}', args: {'date': day()}),
      'dinner' => tr('Dinner of {date}', args: {'date': day()}),
      _ => tr(_slotTitle[slot] ?? 'Our restaurants'),
    };
    final empty = switch (slot) {
      'lunch' => tr('Nothing is open for lunch today.'),
      'dinner' => tr('Nothing is open for dinner today.'),
      'sweet' => tr('No sweet treats on the menus yet.'),
      _ => tr('Nothing to show here yet.'),
    };
    return KScreen(
      title: heading,
      page: 'restaurants',
      padded: false,
      colors: featureGradient['restaurants'],
      children: [_RestaurantList(restaurants: restaurants, emptyText: empty, loading: sync.bundle == null)],
    );
  }
}
