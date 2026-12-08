/// Park sections (e.g. Fruma): one pin on the map, with the places inside it listed under it. A restaurant, shop or
/// attraction inside a section has no pin of its own; wherever the app needs its spot, it uses the section's.
library;

import '../l10n/tr.dart';
import 'eat_logic.dart';
import 'models.dart';
import 'shop_logic.dart';

enum InsideKind { restaurant, shop, attraction }

/// One place listed under a section.
class InsidePlace {
  final String id, name, emoji, route;
  final InsideKind kind;

  /// Open or shut right now, when its hours are known.
  final OpenState? state;

  /// A short line about it.
  final String? line;
  final String? openingHours;
  const InsidePlace({required this.id, required this.kind, required this.name, required this.emoji, required this.route, this.state, this.line, this.openingHours});
}

/// A fitting symbol from what the place is called or serves.
String insideEmoji(InsideKind kind, String text) {
  final t = text.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(t);
  if (has(r'ice ?cream|gelato')) return '🍦';
  if (has(r'pizza')) return '🍕';
  if (has(r'coffee|caf[eé]|tea\b|cake|bakery')) return '☕';
  if (has(r'waffle|crêpe|crepe|pancake')) return '🧇';
  if (has(r'sandwich|salad|deli')) return '🥪';
  if (has(r'fire|grill|bbq|barbecue|burger')) return '🔥';
  if (has(r'\bbar\b|beer|ale|pub\b|cider')) return '🍺';
  if (has(r'play|playground')) return '🛝';
  return switch (kind) { InsideKind.restaurant => '🍴', InsideKind.shop => '🛍️', InsideKind.attraction => '🎭' };
}

/// The first sentence of a description: enough for one line in a list.
String? firstSentence(String? text) {
  final t = (text ?? '').trim();
  if (t.isEmpty) return null;
  final end = RegExp(r'[.!?](\s|$)|\n').firstMatch(t);
  return end == null ? t : t.substring(0, end.start + (t[end.start] == '\n' ? 0 : 1)).trim();
}

/// Everything listed inside the section pin [poiId], the open places first (see [openFirstBy]). Among those that stand
/// alike: food in the order it was added, then shops, then things to do, each by name.
List<InsidePlace> placesInside(Bundle bundle, String poiId, int nowMin) {
  int byName(InsidePlace a, InsidePlace b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
  final places = [
    ...[
      for (final r in bundle.restaurants)
        if (r.insidePoiId == poiId)
          InsidePlace(id: r.id, kind: InsideKind.restaurant, name: r.name, emoji: insideEmoji(InsideKind.restaurant, '${r.sourceName} ${r.sourceCuisine ?? ''}'), route: '/restaurant/${r.slug}', state: restaurantState(r, nowMin), line: firstSentence(r.description) ?? r.cuisine, openingHours: r.openingHours),
    ],
    ...[
      for (final s in bundle.shops)
        if (s.insidePoiId == poiId)
          InsidePlace(id: s.id, kind: InsideKind.shop, name: s.name, emoji: insideEmoji(InsideKind.shop, '${s.sourceName} ${s.sourceCategory ?? ''}'), route: '/shop/${s.slug}', state: shopState(s, nowMin), line: firstSentence(s.description) ?? s.category, openingHours: s.openingHours),
    ]..sort(byName),
    ...[
      for (final a in bundle.attractions)
        if (a.insidePoiId == poiId)
          InsidePlace(id: a.id, kind: InsideKind.attraction, name: a.name, emoji: insideEmoji(InsideKind.attraction, a.sourceName), route: '/attraction/${a.slug}', line: a.tagline ?? firstSentence(a.synopsis)),
    ]..sort(byName),
  ];
  return openFirstBy(places, nowMin, (p) => p.openingHours);
}

/// The ids of the pins that have places inside them.
Set<String> sectionIds(Bundle bundle) => {
      for (final r in bundle.restaurants) ?r.insidePoiId,
      for (final s in bundle.shops) ?s.insidePoiId,
      for (final a in bundle.attractions) ?a.insidePoiId,
    };

String _countText(int n) => trn(n, '{n} place inside', '{n} places inside');

/// "6 places inside", or null for a pin with nothing in it.
String? insideCount(Bundle bundle, String poiId) {
  final n = bundle.restaurants.where((r) => r.insidePoiId == poiId).length +
      bundle.shops.where((s) => s.insidePoiId == poiId).length +
      bundle.attractions.where((a) => a.insidePoiId == poiId).length;
  return n == 0 ? null : _countText(n);
}

/// "In Fruma" for a place inside a section.
String? inSection(Bundle? bundle, String? insidePoiId) {
  if (bundle == null || insidePoiId == null) return null;
  for (final p in bundle.pois) {
    if (p.id == insidePoiId) return tr('In {name}', args: {'name': p.name});
  }
  return null;
}

/// What the map should show when asked for [id]: the section's pin for a place inside one, otherwise [id] itself.
String mapTargetOf(Bundle bundle, String id) {
  for (final r in bundle.restaurants) {
    if (r.id == id) return r.poiId == null ? r.insidePoiId ?? id : id; // a place with its own pin is known by its own id
  }
  for (final s in bundle.shops) {
    if (s.id == id) return s.insidePoiId ?? id;
  }
  for (final a in bundle.attractions) {
    if (a.id == id) return a.poiId == null ? a.insidePoiId ?? id : id;
  }
  return id;
}
