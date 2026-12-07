import '../core/sections.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/favorites.dart';
import '../core/eat_logic.dart';
import '../core/essentials.dart' show facilityLabel;
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/park_geo.dart';
import '../core/programme_logic.dart';
import '../core/restaurant_favs.dart';
import '../core/search_logic.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import '../ui/controls.dart';
import '../ui/cover.dart';
import '../ui/thumb_row.dart';
import '../ui/reveal.dart';
import '../ui/screen.dart';
import 'map/map_logic.dart' show fmtDist, halfMileM;
import '../ui/grouped_list.dart';
import '../ui/ph.dart';

enum Kind { show, food, shop, facility }

class _Result {
  final String key, title, subtitle, to, haystack;
  final Kind kind;
  final String? image;

  /// The id the map takes to show this place, and the park spot it sits on (null when it has no place on the map).
  final String? focus, poiId;
  final bool saved;

  /// For a show: what it is doing right now.
  final RunLine? line;
  _Result(this.key, this.kind, this.title, this.subtitle, this.image, this.to, this.haystack, {this.focus, this.poiId, this.saved = false, this.line});
}

/// A screen the guest may be looking for by name rather than a place: matched on its keywords.
class _Page {
  final String label, hint, to;
  final IconData icon;

  /// English words that find it, space separated. Translated under "keywords|…" for the other languages.
  final String keywords;
  final bool tab; // a tab of the bottom bar is switched to, not pushed over the top
  const _Page(this.label, this.hint, this.icon, this.to, this.keywords, {this.tab = false});

  /// Whether every typed word starts one of its words: the English ones always, and the guest's own language's too.
  bool answers(List<String> words) {
    final terms = [
      for (final k in searchWords(appLanguage == 'en' ? keywords : '$keywords ${tr(keywords, ctx: 'keywords')} ${tr(label)}')) foldAccents(k),
    ];
    return words.every((w) => terms.any((k) => k.startsWith(foldAccents(w))));
  }
}

const _recentKey = 'kynren_recent_searches';
const _filters = <(String, String)>[('all', 'All'), ('saved', 'Saved'), ('show', 'Shows'), ('food', 'Food'), ('shop', 'Shops'), ('facility', 'Facilities')];
const _kindIcon = {Kind.show: Ph.calendarBlank, Kind.food: Ph.forkKnife, Kind.shop: Ph.storefront, Kind.facility: Ph.mapPinFill};
const _tileTitle = {Kind.show: 'Shows', Kind.food: 'Food & drink', Kind.shop: 'Shops', Kind.facility: 'Facilities'};
const _kindTitle = {Kind.show: 'Shows & attractions', Kind.food: 'Food & drink', Kind.shop: 'Shops', Kind.facility: 'Facilities'};
final _kindColor = {Kind.show: featureGradient['programme']![0], Kind.food: featureGradient['restaurants']![0], Kind.shop: const Color(0xFF2F3E52), Kind.facility: const Color(0xFF4B5D73)};
const _facilityLabel = {
  'RESTROOM': 'Toilets', 'FIRST_AID': 'First aid', 'PARKING': 'Parking', 'ACCESSIBILITY': 'Accessibility',
  'BABY_CHANGING': 'Baby changing', 'PICNIC': 'Picnic area', 'ENTRANCE': 'Entrance', 'INFO': 'Information', 'AREA': 'Park section',
};

/// What search shows under a facility, and the words that find it; null for a type search does not list. Toilets go by
/// the name set in the admin ("Toilet Facilities") and are still found by "toilets".
({String label, String words})? facilitySearch(String type) {
  final builtIn = _facilityLabel[type];
  if (builtIn == null) return null;
  final label = type == 'RESTROOM' ? facilityLabel(type) : builtIn;
  final words = label == builtIn ? label : '$label $builtIn';
  return (label: tr(label), words: appLanguage == 'en' ? words : '$words ${tr(label)} ${tr(builtIn)}');
}

/// More words for a place's search text in another language: the kind of place, in English and in the guest's own.
String _kindWords(List<String> english) => appLanguage == 'en' ? '' : [for (final e in english) '$e ${tr(e)}'].join(' ');

const _quick = [
  (label: 'Programme', hint: 'What is on, and when', icon: Ph.calendarBlank, to: '/shows'),
  (label: 'My tickets', hint: 'Your QR codes', icon: Ph.ticket, to: '/tickets'),
  (label: 'Shuttle', hint: 'Timetable and stops', icon: Ph.bus, to: '/shuttle'),
  (label: 'Accessibility', hint: 'Step-free routes and support', icon: Ph.wheelchair, to: '/accessibility'),
];

// What the search box can take the guest to besides places, found by the words people use for them.
final _pages = [
  _Page('Programme', 'What is on, and when', Ph.calendarBlank, '/shows', 'programme program schedule timetable times showtimes today'),
  _Page('My tickets', 'Your QR codes', Ph.ticket, '/tickets', 'tickets ticket qr code booking entry'),
  _Page('Shuttle', 'Timetable and stops', Ph.bus, '/shuttle', 'shuttle bus transport stops travel'),
  _Page('Accessibility', 'Step-free routes and support', Ph.wheelchair, '/accessibility', 'accessibility accessible wheelchair disabled stepfree help support'),
  _Page('Plan my day', 'A route through the shows', Ph.path, '/plan', 'plan itinerary route day schedule'),
  _Page('Park map', 'Find your way around', Ph.mapTrifoldFill, '/map', 'map directions navigate find where', tab: true),
  if (onlineOrderingOpen) _Page('My orders', 'Food and shop orders', Ph.receipt, '/orders', 'orders order receipt purchase'),
  _Page('Notifications', 'News from the park', Ph.bell, '/notifications', 'notifications alerts news messages'),
];

class SearchScreen extends StatefulWidget {
  /// A filter handed in by a link (Home's "Shops") applies until the guest picks another chip.
  final String? linkedFilter;
  const SearchScreen({super.key, this.linkedFilter});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';
  String? _chosen;
  bool _nearest = false;
  List<String> _recent = [];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _recent = p.getStringList(_recentKey) ?? []);
    });
  }

  /// Remember a search the guest acted on: newest first, no repeats, six at most.
  void _remember(String q) {
    final t = q.trim();
    if (t.length < 2) return;
    setState(() => _recent = [t, ..._recent.where((r) => r.toLowerCase() != t.toLowerCase())].take(6).toList());
    SharedPreferences.getInstance().then((p) => p.setStringList(_recentKey, _recent));
  }

  void _forget(String q) {
    setState(() => _recent = _recent.where((r) => r != q).toList());
    SharedPreferences.getInstance().then((p) => p.setStringList(_recentKey, _recent));
  }

  /// Empty the box, keeping what was in it among the recent searches.
  void _clearBox() {
    _remember(_query);
    _setQuery('');
  }

  void _clearRecent() {
    setState(() => _recent = []);
    SharedPreferences.getInstance().then((p) => p.remove(_recentKey));
  }

  void _setQuery(String q) {
    _controller.text = q;
    _controller.selection = TextSelection.collapsed(offset: q.length);
    setState(() => _query = q);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<_Result> _all(SyncState sync, Set<String> favs, Set<String> restFavs) {
    final b = sync.bundle;
    final now = ukNow();
    final sessionsBy = <String, List<Session>>{};
    for (final s in b?.sessions ?? <Session>[]) {
      (sessionsBy[s.attractionId] ??= []).add(s);
    }
    final out = <_Result>[];
    for (final a in b?.attractions ?? []) {
      final extra = appLanguage == 'en' ? '' : ' ${_kindWords([categoryWords(a.category), 'Shows'])} ${tr('Show', ctx: 'kind')}';
      out.add(_Result('a-${a.id}', Kind.show, a.name, inSection(b, a.insidePoiId) ?? ((a.tagline ?? '').isNotEmpty ? a.tagline! : categoryLine(a.category)), a.heroImage, '/attraction/${a.slug}', '${a.name} ${a.tagline ?? ''} ${a.category} ${a.synopsis} ${a.sourceText}$extra',
          focus: a.placeId == null ? null : a.id, poiId: a.placeId, saved: favs.contains(a.id), line: runLine(sessionsBy[a.id] ?? const [], now)));
    }
    for (final r in b?.restaurants ?? []) {
      out.add(_Result('r-${r.id}', Kind.food, r.name, [(r.cuisine ?? '').isNotEmpty ? r.cuisine! : tr('Restaurant'), ?inSection(b, r.insidePoiId)].join(' · '), r.heroImage, '/restaurant/${r.slug}', '${r.name} ${r.cuisine ?? ''} ${inSection(b, r.insidePoiId) ?? ''} ${r.description ?? ''} ${r.menuItems.map((m) => '${m.name} ${m.sourceName}').join(' ')} ${r.sourceText} ${_kindWords(const ['Restaurant', 'Food & drink'])}',
          focus: r.placeId == null ? null : r.id, poiId: r.placeId, saved: restFavs.contains(r.id)));
    }
    for (final s in b?.shops ?? []) {
      out.add(_Result('s-${s.id}', Kind.shop, s.name, [(s.category ?? '').isNotEmpty ? s.category! : tr('Shop'), ?inSection(b, s.insidePoiId)].join(' · '), s.heroImage, '/shop/${s.slug}', '${s.name} ${s.category ?? ''} ${s.description ?? ''} ${s.items.map((i) => '${i.name} ${i.sourceName}').join(' ')} ${s.sourceText} ${_kindWords(const ['Shop', 'Shops'])}', focus: s.placeId, poiId: s.placeId));
    }
    for (final p in b?.pois ?? []) {
      final kind = facilitySearch(p.type);
      if (kind == null) continue;
      out.add(_Result('p-${p.id}', Kind.facility, p.name, kind.label, p.image ?? p.heroImage, '/facility/${p.id}', '${p.name} ${p.sourceName} ${kind.words} ${p.description ?? ''} ${p.mapZone ?? ''}', focus: p.id, poiId: p.id));
    }
    return out;
  }

  /// The text with whatever the guest typed picked out in the link colour.
  Widget _marked(String text, List<String> words, TextStyle style, Color hit, {int maxLines = 1}) {
    final spans = matchSpans(text, words);
    if (spans.isEmpty) return Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: style);
    final parts = <TextSpan>[];
    var at = 0;
    for (final s in spans) {
      if (s.$1 > at) parts.add(TextSpan(text: text.substring(at, s.$1)));
      parts.add(TextSpan(text: text.substring(s.$1, s.$2), style: TextStyle(color: hit, fontWeight: FontWeight.w800)));
      at = s.$2;
    }
    if (at < text.length) parts.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: parts, style: style), maxLines: maxLines, overflow: TextOverflow.ellipsis);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final sync = context.watch<SyncState>();
    final favIds = context.watch<FavoritesState>().ids;
    final restFavIds = context.watch<RestaurantFavs>().ids;
    final gps = context.watch<LocationState>().gps;
    final linked = _filters.any((f) => f.$1 == widget.linkedFilter) ? widget.linkedFilter! : 'all';
    final filter = _chosen ?? linked;
    final all = _all(sync, favIds, restFavIds);
    final q = _query.trim().toLowerCase();
    final browsing = q.isEmpty && filter == 'all';
    final words = searchWords(q);

    // How far each place is, for a guest who is in the park.
    final pois = {for (final p in sync.bundle?.pois ?? <Poi>[]) p.id: p};
    Geo? centre;
    if (pois.isNotEmpty) centre = groundOfMapFrame(Geo(pois.values.fold(0.0, (s, p) => s + p.lat) / pois.length, pois.values.fold(0.0, (s, p) => s + p.lng) / pois.length));
    final inPark = gps != null && centre != null && distMeters(gps, centre) <= halfMileM;
    double? distOf(_Result r) {
      final p = r.poiId == null ? null : pois[r.poiId];
      return inPark && p != null ? metresToPlace(gps, p.lat, p.lng) : null;
    }

    // Best match first; or, when asked, nearest first.
    final scored = <({_Result r, int score, double? dist})>[];
    if (!browsing) {
      for (final r in all) {
        final inFilter = filter == 'all' || (filter == 'saved' ? r.saved : r.kind.name == filter);
        if (!inFilter) continue;
        final score = words.isEmpty ? 1 : matchScore(title: r.title, subtitle: r.subtitle, haystack: r.haystack, words: words);
        if (score > 0) scored.add((r: r, score: score, dist: distOf(r)));
      }
      scored.sort((a, b) {
        if (_nearest && inPark) {
          if (a.dist != null && b.dist != null) return a.dist!.compareTo(b.dist!);
          if (a.dist != null) return -1;
          if (b.dist != null) return 1;
        }
        final bySc = b.score.compareTo(a.score);
        return bySc != 0 ? bySc : a.r.title.compareTo(b.r.title);
      });
    }
    final results = [for (final s in scored) s.r];
    final dists = {for (final s in scored) s.r.key: s.dist};

    final pages = (words.isEmpty || (filter != 'all' && filter != 'saved')) ? <_Page>[] : _pages.where((p) => p.answers(words)).take(3).toList();
    final suggestion = q.isNotEmpty && results.isEmpty && pages.isEmpty ? didYouMean(words, vocabularyOf([for (final r in all) '${r.title} ${r.subtitle}'])) : null;

    // A real photo for each category tile, and how much is in it.
    final tiles = [
      for (final kind in Kind.values)
        (kind: kind, count: all.where((r) => r.kind == kind).length, image: all.where((r) => r.kind == kind && r.image != null).map((r) => r.image).firstOrNull),
    ];
    final grouped = [for (final kind in Kind.values) (kind: kind, items: results.where((r) => r.kind == kind).toList())].where((g) => g.items.isNotEmpty);

    return KScreen(
      title: tr('Search'),
      page: 'search',
      back: false,
      padded: false,
      pinned: SearchPill(
        placeholder: tr('Shows, food, shops and facilities'),
        controller: _controller,
        onChanged: (t) => setState(() => _query = t),
        onSubmitted: _remember,
        onFilter: _query.isEmpty ? null : _clearBox,
        filterIcon: Ph.x,
        filterLabel: tr('Clear search'),
      ),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(children: [
            for (final f in _filters) Padding(padding: const EdgeInsets.only(right: 10), child: KChip(tr(f.$2), active: filter == f.$1, onTap: () => setState(() => _chosen = f.$1))),
            if (inPark) KChip(tr('Nearest first'), active: _nearest, onTap: () => setState(() => _nearest = !_nearest)),
          ]),
        ),
        if (browsing) ...[
          Padding(padding: const EdgeInsets.only(top: 4, bottom: 12), child: SectionHeader(tr('Recent searches'), action: _recent.isEmpty ? null : tr('Clear'), onAction: _clearRecent)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: GroupedList(indent: symbolIndent, rows: [
              if (_recent.isEmpty)
                ListLine(leading: const ListSymbol(icon: Ph.clock), title: tr('Nothing yet'), sub: tr('What you search for is kept here, on your phone.'))
              else
                for (final r in _recent)
                  ListLine(
                    onTap: () {
                      _setQuery(r);
                      _remember(r);
                    },
                    chevron: false,
                    leading: const ListSymbol(icon: Ph.clock),
                    title: r,
                    actions: [ListAction(icon: Ph.x, color: c.sub, label: tr('Remove {search} from recent searches', args: {'search': r}), onTap: () => _forget(r))],
                  ),
            ]),
          ),
        ],
        if (browsing) ...[
          Padding(padding: const EdgeInsets.only(top: 4, bottom: 12), child: SectionHeader(tr('Browse the park'))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: GroupedList(rows: [
              for (final t in tiles)
                ThumbRow(
                  title: tr(_tileTitle[t.kind]!),
                  text: trn(t.count, '{n} place', '{n} places'),
                  image: t.image,
                  color: _kindColor[t.kind]!,
                  icon: _kindIcon[t.kind]!,
                  castle: t.kind == Kind.show,
                  label: '${tr(_kindTitle[t.kind]!)}, ${t.count}',
                  onTap: () => setState(() => _chosen = t.kind.name),
                ),
            ]),
          ),
          Padding(padding: const EdgeInsets.only(top: 14, bottom: 12), child: SectionHeader(tr('Quick links'))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: GroupedList(indent: symbolIndent, rows: [
              for (final item in _quick) ListLine(onTap: () => context.push(item.to), leading: ListSymbol(icon: item.icon), title: tr(item.label), sub: tr(item.hint)),
            ]),
          ),
        ] else ...[
          if (pages.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.only(top: 4, bottom: 10), child: SectionHeader(tr('Go to', ctx: 'heading'))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: GroupedList(indent: symbolIndent, rows: [
                for (final p in pages)
                  ListLine(
                    onTap: () {
                      _remember(_query);
                      p.tab ? context.go(p.to) : context.push(p.to);
                    },
                    leading: ListSymbol(icon: p.icon),
                    title: tr(p.label),
                    heading: _marked(tr(p.label), words, listTitleStyle(context), c.link),
                    sub: tr(p.hint),
                  ),
              ]),
            ),
          ],
          if (results.isEmpty && pages.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(40, 56, 40, 0),
              child: Column(children: [
                Icon(Ph.magnifyingGlass, color: c.placeholder, size: 34),
                const SizedBox(height: 10),
                Text(
                  q.isNotEmpty
                      ? tr('Nothing found for “{query}”', args: {'query': _query.trim()})
                      : filter == 'saved'
                          ? tr('Nothing saved yet')
                          : tr('Nothing here yet'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
                ),
                const SizedBox(height: 2),
                Text(filter == 'saved' && q.isEmpty ? tr('Tap ♡ on a show or restaurant to keep it here.') : tr('Try a different word, or another filter.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: c.sub)),
                if (suggestion != null) ...[
                  const SizedBox(height: 14),
                  KChip(tr('Did you mean “{word}”?', args: {'word': suggestion}), active: true, onTap: () => _setQuery(suggestion)),
                ],
              ]),
            ),
          if (results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                _nearest && inPark
                    ? trn(results.length, '{n} result, nearest first', '{n} results, nearest first')
                    : trn(results.length, '{n} result', '{n} results'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.sub),
              ),
            ),
          for (final g in grouped)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(children: [
                SectionHeader(tr(_kindTitle[g.kind]!)),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: GroupedList(rows: [
                    for (var i = 0; i < g.items.length; i++) Reveal(index: i, child: _row(context, g.items[i], words, dists[g.items[i].key])),
                  ]),
                ),
              ]),
            ),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, _Result r, List<String> words, double? dist) {
    final c = context.ui;
    final live = r.line != null && (r.line!.live || r.line!.soon);
    final sub = dist == null ? r.subtitle : '${r.subtitle} · ${fmtDist(dist)}';
    return ListLine(
      onTap: () {
        _remember(_query);
        context.push(r.to);
      },
      leading: RowPicture(image: r.image, color: _kindColor[r.kind]!, icon: _kindIcon[r.kind]!, castle: r.kind == Kind.show),
      title: r.title,
      heading: Row(children: [
        Flexible(child: _marked(r.title, words, listTitleStyle(context), c.link)),
        if (r.saved) ...[const SizedBox(width: 6), Icon(Ph.heartFill, size: 14, color: c.link)],
      ]),
      lines: [
        Padding(padding: const EdgeInsets.only(top: 2), child: _marked(sub, words, listSubStyle(context), c.link)),
        if (live)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: r.line!.live ? Tokens.danger : Tokens.warn, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Flexible(child: Text(r.line!.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: r.line!.live ? Tokens.danger : c.text))),
            ]),
          ),
      ],
      actions: [
        if (r.focus != null)
          ListAction(
            icon: Ph.mapPin,
            label: tr('Show {name} on the map', args: {'name': r.title}),
            onTap: () {
              _remember(_query);
              context.go('/map?focus=${r.focus}');
            },
          ),
      ],
    );
  }
}
