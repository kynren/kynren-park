import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/widgets.dart' show Matrix4;
import '../../core/location.dart';
import '../../core/models.dart' show Poi, FacilityCategory;
import '../../core/park_geo.dart';
import '../../l10n/tr.dart';

// The box the admin map editor places hotspots in, and the ground the picture covers (see core/park_geo.dart).
export '../../core/park_geo.dart' show parkBounds, parkMetresAcross, parkMetresDown;

/// Markers whose spots are closer than this on screen are gathered under a number: those covering each other, and those
/// crowding each other (a marker is 38 across).
const overlapPx = 60.0;

/// Zoomed in this far, nothing is gathered: every marker shows.
const declusterScale = 5.0;
const halfMileM = 804.672; // only show the location beacon within this distance of the park
const minScale = 1.0;
const maxScaleCeiling = 12.0; // absolute ceiling; the effective max comes from the admin map config
const calloutH = 104.0;
const calloutW = 292.0;

/// The colour round the edge of a picture, when the edge is one flat colour (a logo on a plain background): then the slot
/// beside the picture can be filled with that colour and the whole picture sits on it, seamlessly. Null when the edge is
/// busy (a photo) or see-through. [rgba] is the picture's pixels, four bytes each, row by row.
Color? uniformEdgeColour(Uint8List rgba, int w, int h, {int tolerance = 28}) {
  if (w < 2 || h < 2 || rgba.length < w * h * 4) return null;
  final samples = <int>[]; // pixel indexes along the border, about 24 along each side
  void side(int count, int Function(int) at) {
    final step = math.max(1, count ~/ 24);
    for (var i = 0; i < count; i += step) {
      samples.add(at(i));
    }
  }

  side(w, (x) => x); // top
  side(w, (x) => (h - 1) * w + x); // bottom
  side(h, (y) => y * w); // left
  side(h, (y) => y * w + w - 1); // right
  var r = 0, g = 0, b = 0, a = 0;
  for (final p in samples) {
    r += rgba[p * 4];
    g += rgba[p * 4 + 1];
    b += rgba[p * 4 + 2];
    a += rgba[p * 4 + 3];
  }
  final n = samples.length;
  if (a / n < 235) return null; // see-through: the card shows through, so there is no colour to match
  final mr = r ~/ n, mg = g ~/ n, mb = b ~/ n;
  for (final p in samples) {
    if ((rgba[p * 4] - mr).abs() > tolerance || (rgba[p * 4 + 1] - mg).abs() > tolerance || (rgba[p * 4 + 2] - mb).abs() > tolerance) return null;
  }
  return Color.fromARGB(255, mr, mg, mb);
}

/// How far to slide the place card sideways, in screen pixels, so that it stays inside the screen when its marker is near
/// an edge: the card is centred on the marker, then held [margin] pixels in from each side.
double calloutShift(double markerX, double viewportW, {double margin = 12}) {
  final want = markerX - calloutW / 2;
  final left = want.clamp(margin, math.max(margin, viewportW - margin - calloutW)).toDouble();
  return left - want;
}

/// The picture slot on the left of the place card. It never grows: the text beside it keeps its room.
const calloutSlotW = 96.0;
const _slotInset = 8.0;

/// The picture's box inside the slot, for a picture of this shape (width over height; null while it is not known yet).
/// A picture close to the slot's own shape fills the slot edge to edge. Any other shape (a wide logo, a tall banner) gets
/// a box of its own shape, centred in the slot with a margin, so the whole picture shows and nothing needs filling round it.
({double w, double h, bool bleed}) calloutPictureBox(double? aspect) {
  const slot = calloutSlotW / calloutH;
  if (aspect == null || !aspect.isFinite || aspect <= 0 || (aspect >= slot * 0.85 && aspect <= slot * 1.25)) {
    return (w: calloutSlotW, h: calloutH, bleed: true);
  }
  const availW = calloutSlotW - _slotInset * 2, availH = calloutH - _slotInset * 2;
  final wide = aspect >= availW / availH;
  final w = wide ? availW : availH * aspect, h = wide ? availW / aspect : availH;
  return (w: w.clamp(40.0, availW).toDouble(), h: h.clamp(28.0, availH).toDouble(), bleed: false);
}

/// The groups the markers are sorted into, one button each.
enum Cat { soon, shows, restaurants, toilets, services }

const pills = [
  (key: Cat.soon, label: 'Soon'),
  (key: Cat.shows, label: 'Shows'),
  (key: Cat.restaurants, label: 'Food'),
  (key: Cat.toilets, label: 'Toilets'),
  (key: Cat.services, label: 'Services'),
];

/// The group a kind of facility sits in. Anything the park adds in the admin counts as a service.
Cat facilityGroup(String type) => const {'RESTROOM', 'BABY_CHANGING'}.contains(type) ? Cat.toilets : Cat.services;

/// The sensory map (the Calm layer): how each attraction is marked by how intense it is.
const sensoryMarks = {
  'calm': (emoji: '🌿', color: 0xFF2E8B57, label: 'Calm'),
  'lively': (emoji: '🎶', color: 0xFFE2A53B, label: 'Lively'),
  'loud': (emoji: '🔊', color: 0xFFD1382E, label: 'Loud moments'),
};

/// The words under a sensory pin: how intense it is, and when its loud moments come.
String sensorySubtitle(String level, String? loudMoments) {
  final label = tr(sensoryMarks[level]?.label ?? level);
  return loudMoments == null || loudMoments.isEmpty ? label : tr('{label}: {moments}', args: {'label': label, 'moments': loudMoments});
}

/// Facility POI types shown under the "Facilities" filter, with default markers.
const facilityTypes = {
  'RESTROOM': (emoji: '🚻', color: 0xFF3A86C8),
  'FIRST_AID': (emoji: '⛑️', color: 0xFFE5544B),
  'SHOP': (emoji: '🛍️', color: 0xFF8B6FF0),
  'PARKING': (emoji: '🅿️', color: 0xFF6B6460),
  'ACCESSIBILITY': (emoji: '♿', color: 0xFF3A86C8),
  'BABY_CHANGING': (emoji: '🍼', color: 0xFFE2A53B),
  'PICNIC': (emoji: '🧺', color: 0xFF2E8B57),
  'ENTRANCE': (emoji: '🚪', color: 0xFF22B365),
  'INFO': (emoji: 'ℹ️', color: 0xFF6D5DF6),
  'QUIET_SPACE': (emoji: '🤫', color: 0xFF6D5DF6),
  'AREA': (emoji: '🏡', color: 0xFF2E7D5B),
};

/// Short names for the facility chips shown while the Facilities layer is on.
const facilityLabels = {
  'RESTROOM': 'Toilets',
  'FIRST_AID': 'First aid',
  'SHOP': 'Shops',
  'PARKING': 'Parking',
  'ACCESSIBILITY': 'Accessible',
  'BABY_CHANGING': 'Baby changing',
  'PICNIC': 'Picnic',
  'ENTRANCE': 'Entrance',
  'INFO': 'Info',
  'QUIET_SPACE': 'Quiet',
  'AREA': 'Sections',
};

/// A kind of facility as the map shows it: its pin symbol and colour, its filter name, and whether it is shown.
class FacilityKind {
  final String key, label, emoji;
  final int color;
  final bool visible;
  const FacilityKind({required this.key, required this.label, required this.emoji, required this.color, this.visible = true});
}

/// The facility kinds in filter order: as set in the admin (App Settings > Facility categories), or the standard ones
/// when the data has none (an older server, or data saved before categories could be edited).
List<FacilityKind> facilityKinds(List<FacilityCategory> fromServer) {
  if (fromServer.isEmpty) {
    return [
      for (final e in facilityTypes.entries) FacilityKind(key: e.key, label: facilityLabels[e.key] ?? e.key, emoji: e.value.emoji, color: e.value.color),
    ];
  }
  final sorted = [...fromServer]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  return [
    for (final c in sorted)
      FacilityKind(
        key: c.key,
        label: c.label,
        emoji: c.emoji,
        color: parseHexColor(c.color) ?? facilityTypes[c.key]?.color ?? 0xFF6B6460,
        visible: c.visible,
      ),
  ];
}

/// "#3a86c8" as an opaque ARGB colour, or null when it is not a colour.
int? parseHexColor(String? hex) {
  final h = (hex ?? '').replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(h)) return null;
  return 0xFF000000 | int.parse(h, radix: 16);
}

/// The marker for the car the guest saved. Its id is reserved; it is never a park place.
const parkedCarId = 'parked-car';

enum PinKind { show, evening, restaurant, facility }

class Pin {
  final String id;
  final String? attractionId, slug, image, emoji, subtitle, nextTime, zone;

  /// The callout's link text, when it should not be the usual "More information".
  final String? hint;
  final double x, y;
  final double? lat, lng;
  final Color? color;
  final PinKind kind;
  final String title;

  /// Set on a marker that came out of a park section: where on the screen it stands, from the section's spot (x, y).
  final Offset? spread;

  /// The page it opens, when that cannot be told from its kind.
  final String? route;
  const Pin({
    this.spread,
    this.route,
    required this.id,
    this.attractionId,
    required this.x,
    required this.y,
    this.lat,
    this.lng,
    this.slug,
    this.color,
    this.image,
    required this.kind,
    this.emoji,
    required this.title,
    this.subtitle,
    this.nextTime,
    this.zone,
    this.hint,
  });
}

/// One thing drawn on the map: a marker on its own, or several covering each other, shown as their number.
class Cluster {
  double x, y;
  final List<Pin> pins;
  Cluster(this.x, this.y, this.pins);
}

/// The markers that would cover each other at [scale] (closer than [within] on screen), gathered into groups: the closest
/// two join first, until what is left stands clear. Those named in [alone] are never gathered.
List<Cluster> clusterPins(List<Pin> pins, double scale, {Set<String> alone = const {}, double within = overlapPx}) {
  final groups = [for (final p in pins) Cluster(p.x, p.y, [p])];
  final reach = within / math.max(scale, 0.001);
  bool free(Cluster c) => !alone.contains(c.pins.first.id);
  while (true) {
    var best = reach * reach;
    int? a, b;
    for (var i = 0; i < groups.length; i++) {
      if (!free(groups[i])) continue;
      for (var j = i + 1; j < groups.length; j++) {
        final dx = groups[i].x - groups[j].x, dy = groups[i].y - groups[j].y;
        if (dx * dx + dy * dy < best && free(groups[j])) {
          best = dx * dx + dy * dy;
          a = i;
          b = j;
        }
      }
    }
    if (a == null) return groups;
    final into = groups[a], from = groups.removeAt(b!);
    final n = into.pins.length + from.pins.length;
    into.x = (into.x * into.pins.length + from.x * from.pins.length) / n;
    into.y = (into.y * into.pins.length + from.y * from.pins.length) / n;
    into.pins.addAll(from.pins);
  }
}

/// How close the map must come for the markers of [group] to stand clear of each other, never past [most].
double declusterZoom(Cluster group, double now, double most) {
  var nearest = double.infinity;
  for (var i = 0; i < group.pins.length; i++) {
    for (var j = i + 1; j < group.pins.length; j++) {
      final dx = group.pins[i].x - group.pins[j].x, dy = group.pins[i].y - group.pins[j].y;
      nearest = math.min(nearest, math.sqrt(dx * dx + dy * dy));
    }
  }
  final need = nearest <= 0 ? most : overlapPx * 1.15 / nearest;
  return math.min(most, math.max(need, now * 1.25));
}

/// Once zoomed right in, markers on (nearly) the same spot are stood side by side so that each can still be pressed:
/// how far across the screen to move each one that needs it.
Map<String, double> sideBySide(List<Pin> pins, double scale) => {
      for (final group in clusterPins(pins, scale, within: 22))
        if (group.pins.length > 1)
          for (final (i, p) in ([...group.pins]..sort((a, b) => a.x.compareTo(b.x))).indexed) p.id: (i - (group.pins.length - 1) / 2) * 34,
    };

/// The picture a map pin shows: the one an admin set on the pin itself, otherwise the featured picture of the attraction,
/// restaurant or shop it stands for, otherwise none (the pin draws its number or emoji).
String? markerImage(String? pinOwn, String? featured) {
  if ((pinOwn ?? '').trim().isNotEmpty) return pinOwn;
  if ((featured ?? '').trim().isNotEmpty) return featured;
  return null;
}

String fmtDist(double m) => m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1)} km';
int walkMins(double m) => math.max(1, (m / 80).round()); // ~80 m/min stroll

/// Minutes to walk from [from] to the park spot [poiId], when the guest is in the park (within 2.5 km, with a little extra
/// for paths that are not a straight line). Null when their position or the spot is unknown.
int? walkMinsToPoi(Geo? from, String? poiId, List<Poi> pois) {
  if (from == null || poiId == null) return null;
  final poi = pois.where((p) => p.id == poiId).firstOrNull;
  if (poi == null) return null;
  final m = metresToPlace(from, poi.lat, poi.lng);
  return m > 2500 ? null : walkMins(m * 1.25);
}

/// A k-nearest-neighbour graph over the POIs, so a route hops between real park spots (following the walkable
/// network) rather than cutting a straight line.
List<List<int>> buildPoiGraph(List<Geo> nodes, {int k = 3}) {
  final adj = List.generate(nodes.length, (_) => <int>[]);
  for (var i = 0; i < nodes.length; i++) {
    final near = [for (var j = 0; j < nodes.length; j++) if (j != i) j]..sort((a, b) => distMeters(nodes[i], nodes[a]).compareTo(distMeters(nodes[i], nodes[b])));
    for (final j in near.take(k)) {
      if (!adj[i].contains(j)) adj[i].add(j);
      if (!adj[j].contains(i)) adj[j].add(i); // keep it walkable both ways
    }
  }
  return adj;
}

int nearestNode(List<Geo> nodes, Geo p) {
  var best = -1;
  var bd = double.infinity;
  for (var i = 0; i < nodes.length; i++) {
    final d = distMeters(nodes[i], p);
    if (d < bd) {
      bd = d;
      best = i;
    }
  }
  return best;
}

List<int>? dijkstra(List<List<int>> adj, List<Geo> nodes, int start, int goal) {
  final n = nodes.length;
  final dist = List.filled(n, double.infinity), prev = List.filled(n, -1), seen = List.filled(n, false);
  dist[start] = 0;
  for (var it = 0; it < n; it++) {
    var u = -1;
    var ud = double.infinity;
    for (var i = 0; i < n; i++) {
      if (!seen[i] && dist[i] < ud) {
        ud = dist[i];
        u = i;
      }
    }
    if (u == -1 || u == goal) break;
    seen[u] = true;
    for (final v in adj[u]) {
      final w = distMeters(nodes[u], nodes[v]);
      if (dist[u] + w < dist[v]) {
        dist[v] = dist[u] + w;
        prev[v] = u;
      }
    }
  }
  if (dist[goal] == double.infinity) return null;
  final path = <int>[];
  for (var c = goal; c != -1; c = prev[c]) {
    path.insert(0, c);
  }
  return path.first == start ? path : null;
}

/// Clamp one axis of the pan so the map never leaves the viewport: when the map is larger than the viewport on
/// this axis you can pan to its edges; when it is smaller it stays centred. [t] is the screen position of the
/// content's start edge, with screen = content * s + t.
///
/// [slackEnd] lets the content's far edge come up that far off the screen's far edge: room for a card over the bottom of the map.
double clampAxis(double t, double s, double contentLen, double vp, {double slackEnd = 0}) {
  final len = contentLen * s;
  if (len >= vp) return t.clamp(vp - len - slackEnd, 0.0);
  return (vp - len) / 2;
}

// ------------------------------------------------------------------ rotatable view
// The map's view is one 2D transform: screen = T(t) * R(angle) * S(scale) * content. These helpers read and build it.

double viewAngle(Matrix4 m) => math.atan2(m.storage[1], m.storage[0]);

/// The view that puts [content] at [screen] with the given scale and rotation.
Matrix4 composeView({required double scale, required double angle, required Offset content, required Offset screen}) {
  final c = math.cos(angle) * scale, s = math.sin(angle) * scale;
  final tx = screen.dx - (c * content.dx - s * content.dy);
  final ty = screen.dy - (s * content.dx + c * content.dy);
  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..rotateZ(angle)
    ..scaleByDouble(scale, scale, 1, 1);
}

Offset viewToScreen(Matrix4 m, Offset content) {
  final k = m.storage;
  return Offset(k[0] * content.dx + k[4] * content.dy + k[12], k[1] * content.dx + k[5] * content.dy + k[13]);
}

Offset viewToContent(Matrix4 m, Offset screen) {
  final k = m.storage;
  final det = k[0] * k[5] - k[4] * k[1];
  if (det.abs() < 1e-12) return Offset.zero;
  final x = screen.dx - k[12], y = screen.dy - k[13];
  return Offset((k[5] * x - k[4] * y) / det, (k[0] * y - k[1] * x) / det);
}

/// Keep the screen filled with the map picture, so the background behind it never shows. Unrotated, the picture's edges
/// stop at the screen's edges (see [clampAxis]). Turned, the whole screen (seen from the picture it is a turned
/// rectangle) must stay on the picture: the view zooms in just far enough for it to fit at that angle, then the middle
/// of the screen is kept far enough from the picture's edges.
///
/// [slackBottom] is room under a card: that strip at the bottom of the screen may run off the picture.
Matrix4 clampView(Matrix4 m, Size canvas, Size vp, {double slackBottom = 0}) {
  final s0 = m.getMaxScaleOnAxis(), a = viewAngle(m);
  if (a.abs() < 1e-3) {
    return Matrix4.identity()
      ..translateByDouble(clampAxis(m.storage[12], s0, canvas.width, vp.width), clampAxis(m.storage[13], s0, canvas.height, vp.height, slackEnd: slackBottom), 0, 1)
      ..scaleByDouble(s0, s0, 1, 1);
  }
  if (canvas.width <= 0 || canvas.height <= 0) return m;
  // the part of the screen that must show the picture, and its middle
  final w = vp.width, h = math.max(1.0, vp.height - slackBottom);
  final mid = Offset(w / 2, h / 2);
  final ca = math.cos(a).abs(), sa = math.sin(a).abs();
  // a turned rectangle fits inside the upright picture exactly when its upright bounding box does
  final boxW = w * ca + h * sa, boxH = w * sa + h * ca; // in screen pixels
  final s = math.max(s0, math.max(boxW / canvas.width, boxH / canvas.height));
  final hx = boxW / (2 * s), hy = boxH / (2 * s); // half the box, in picture units
  final p = viewToContent(m, mid);
  final q = Offset(
    hx * 2 >= canvas.width ? canvas.width / 2 : p.dx.clamp(hx, canvas.width - hx),
    hy * 2 >= canvas.height ? canvas.height / 2 : p.dy.clamp(hy, canvas.height - hy),
  );
  if (q == p && s == s0) return m;
  return composeView(scale: s, angle: a, content: q, screen: mid);
}

/// The shortest signed turn from [from] to [to], in radians.
double angleDelta(double from, double to) => (to - from + math.pi) % (2 * math.pi) - math.pi;
