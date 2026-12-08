import '../../ui/popups.dart';
import '../../core/sections.dart';
import '../../core/search_logic.dart' show foldAccents;
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../app/shell.dart' show navBarHeight, navHiddenByMap, navHomeRise;
import '../../core/essentials.dart' show facilityLabel;
import '../../core/favorites.dart';
import '../../core/format.dart';
import '../../core/location.dart';
import '../../core/models.dart';
import '../../core/park_geo.dart';
import '../../core/parking.dart';
import '../../core/walk_grid.dart';
import '../../core/programme_logic.dart';
import '../../core/sync.dart';
import '../../core/side_menu.dart';
import '../../core/theme.dart';
import '../../l10n/tr.dart';
import '../../ui/controls.dart';
import '../../ui/cover.dart';
import '../../ui/kimage.dart';
import '../../ui/tap.dart';
import 'map_logic.dart';
import 'map_widgets.dart';
import 'place_sheet.dart';
import 'section_fan.dart';
import 'rotatable_viewer.dart';
import '../../ui/ph.dart';
import '../../ui/show_icon.dart';

const _grass = Color(0xFFA9C97F);

/// The "tap the map to explore" hint is for first-time visitors: shown once, for a few seconds, then never again.
const _hintSeenKey = 'kynren_map_hint_seen';
const _hintFor = Duration(seconds: 5);
const _tapZoom = 5.44; // how close the map comes to a marker that is pressed, or asked for

// Module-level so dismissing the "outside the park" banner sticks for the rest of this app session,
// surviving tab switches, and only resets on an actual relaunch.
bool _outsideBannerDismissed = false;

/// The park map: a pan/zoom/rotate basemap with category filters, search, a "near you" list, shield markers that group
/// into areas, a callout for the chosen place and a walking route from the guest's position.
/// The colour of each layer's badge, in keeping with the cards on the More screen.
const _layerColour = {
  Cat.soon: Tokens.warn,
  Cat.shows: Color(0xFFB8902F),
  Cat.restaurants: Color(0xFF2F76C4),
  Cat.toilets: Color(0xFF0F8B8D),
  Cat.services: Color(0xFF6D5DF6),
};

class MapScreen extends StatefulWidget {
  /// Deep links: focus a place by id ("Go to"), or a scanned spot as `type:id`.
  final String? focus, spot;
  const MapScreen({super.key, this.focus, this.spot});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  final _view = TransformationController();
  late final AnimationController _viewAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  late final AnimationController _popupIn = AnimationController(vsync: this, duration: const Duration(milliseconds: 200));
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  final _searchCtl = TextEditingController();

  final Set<Cat> _cats = {Cat.shows};

  /// Narrower choices: only favourite shows (the heart among the map's buttons), the sensory map (under Services).
  bool _favsOnly = false, _calm = false;
  final Set<String> _facilityPicked = {}; // facility types chosen under Facilities; empty means all of them
  ParkedSpot? _car;
  Pin? _selected, _closing;
  String? _open; // the park section whose outlets are out on the map
  bool _linkWaits = false; // a link asked for a place before the park's details had loaded
  bool _searchOpen = true, _nearOpen = false, _hintDismissed = false, _hintVisible = false;
  Timer? _hintTimer;
  bool _bannerDismissed = _outsideBannerDismissed;
  String? _pendingSelect, _pendingSpot, _appliedFocus;
  double _zoom = 1;
  bool _rotated = false;
  double _imgAspect = 0; // 0 until the basemap image has been measured
  String? _measuredUrl;
  Size _vp = Size.zero;
  bool _appliedInitial = false;
  Matrix4? _from, _to;

  Pin? get _displayPin => _selected ?? _closing;
  double get _scale => _view.value.getMaxScaleOnAxis();

  @override
  void initState() {
    super.initState();
    _view.addListener(_onView);
    _viewAnim.addListener(_tickView);
    _showHintOnce();
    _handleParams();
    loadParkedSpot().then((s) => mounted && s != null ? setState(() => _car = s) : null);
  }

  Future<void> _showHintOnce() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool(_hintSeenKey) ?? false) return;
      await p.setBool(_hintSeenKey, true); // counted as seen as soon as it appears, so it never comes back
    } catch (_) {
      return; // can't remember it, so better not to nag
    }
    if (!mounted) return;
    setState(() => _hintVisible = true);
    _hintTimer = Timer(_hintFor, () => mounted ? setState(() => _hintVisible = false) : null);
  }

  @override
  void didUpdateWidget(MapScreen old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus || old.spot != widget.spot) _handleParams();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => navHiddenByMap.value = false);
    _hintTimer?.cancel();
    _view.dispose();
    _viewAnim.dispose();
    _popupIn.dispose();
    _pulse.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  void _onView() {
    final z = (_scale * 2).round() / 2;
    final turned = _angle.abs() > 0.005;
    if (z != _zoom || turned != _rotated) {
      setState(() {
        _zoom = z;
        _rotated = turned;
      });
    }
  }

  // ------------------------------------------------------------------ view

  Size get _fit {
    final vw = _vp.width, vh = _vp.height;
    if (_imgAspect <= 0) return Size(vw, vh);
    if (_imgAspect > vw / vh) return Size(vh * _imgAspect, vh);
    return Size(vw, vw / _imgAspect);
  }

  double _clampScale(double s, double max) => s.clamp(minScale, max);

  double get _angle => viewAngle(_view.value);
  Offset _screenOf(Offset content) => viewToScreen(_view.value, content);
  // While the place card is up the map may slide further up, so a pin near the bottom can come clear of the card.
  Matrix4 _constrain(Matrix4 view) => clampView(view, _fit, _vp, slackBottom: _selected != null ? math.max(0.0, _sheetReserve - 60) : 0);

  /// Glide to the view that puts [content] at [screen] (the middle of the screen unless given). The map keeps the turn
  /// it has, unless [angle] says otherwise (0 points it north again).
  void _goTo(Offset content, double scale, double maxScale, {Offset? screen, double? angle, bool animate = true, int ms = 220}) {
    final target = _constrain(composeView(scale: _clampScale(scale, maxScale), angle: angle ?? _angle, content: content, screen: screen ?? Offset(_vp.width / 2, _vp.height / 2)));
    if (!animate) {
      _view.value = target;
      return;
    }
    _from = _view.value.clone();
    _to = target;
    _viewAnim.duration = Duration(milliseconds: ms);
    _viewAnim.forward(from: 0);
  }

  void _tickView() {
    final a = _from, b = _to;
    if (a == null || b == null) return;
    final t = Curves.easeInOut.transform(_viewAnim.value);
    final s0 = a.getMaxScaleOnAxis(), s1 = b.getMaxScaleOnAxis(), a0 = viewAngle(a);
    final s = s0 + (s1 - s0) * t;
    final p = Offset.lerp(Offset(a.storage[12], a.storage[13]), Offset(b.storage[12], b.storage[13]), t)!;
    _view.value = Matrix4.identity()
      ..translateByDouble(p.dx, p.dy, 0, 1)
      ..rotateZ(a0 + angleDelta(a0, viewAngle(b)) * t)
      ..scaleByDouble(s, s, 1, 1);
  }

  /// Zoom to an exact target scale while keeping content point (x, y) at its current on-screen position.
  void _zoomKeeping(double x, double y, double target, double maxScale, {int ms = 220}) {
    final at = Offset(x, y);
    _goTo(at, target, maxScale, screen: _screenOf(at), ms: ms);
  }

  /// Bring a pin to the centre of the viewport and zoom in on it, whatever the earlier pan and zoom were.
  /// With the place card up, the pin sits in the part of the map the card leaves clear, not behind it.
  void _focusPin(Pin pin, double target, double maxScale, {int ms = 220}) => _goTo(Offset(pin.x, pin.y), target, maxScale, screen: _selected?.id == pin.id ? Offset(_vp.width / 2, _clearY) - (pin.spread ?? Offset.zero) : null, ms: ms);

  /// How much of the screen's bottom the place card covers (set while building), and the middle of what is left above it.
  double _sheetReserve = 360;
  double get _clearY => math.max(110.0, (_vp.height - _sheetReserve) / 2);

  /// Selecting a pin that would sit behind the card (or off the edge) slides the map so it does not.
  void _bringIntoClear(Pin pin) {
    if (_vp.isEmpty) return;
    final lift = pin.spread ?? Offset.zero; // a section's outlet stands to one side of the section's spot
    final s = _screenOf(Offset(pin.x, pin.y)) + lift;
    final hidden = s.dy > _vp.height - _sheetReserve - 30 || s.dy < 90 || s.dx < 30 || s.dx > _vp.width - 30;
    if (hidden) _goTo(Offset(pin.x, pin.y), _scale, _scale, screen: Offset(s.dx.clamp(60.0, _vp.width - 60), _clearY) - lift);
  }

  // ------------------------------------------------------------- sections

  /// Bring the outlets of a park section out around its pin, with the map centred on it.
  void _openSection(Pin pin, double maxScale) {
    HapticFeedback.selectionClick();
    _dismissPopup();
    setState(() {
      _open = pin.id;
      _hintDismissed = true;
    });
    _goTo(Offset(pin.x, pin.y), math.max(_scale, _tapZoom), maxScale, screen: Offset(_vp.width / 2, _vp.height * 0.5));
  }

  void _closeSection() {
    if (_open == null) return;
    _dismissPopup();
    setState(() => _open = null);
  }

  // ---------------------------------------------------------------- popup

  void _select(Pin pin) {
    HapticFeedback.selectionClick();
    setState(() {
      _selected = pin;
      _closing = null;
      _hintDismissed = true;
    });
    _popupIn.forward();
    navHiddenByMap.value = true;
    _bringIntoClear(pin);
  }

  void _dismissPopup() {
    if (_selected == null) return;
    navHiddenByMap.value = false;
    setState(() {
      _closing = _selected;
      _selected = null;
    });
    _popupIn.reverse().whenComplete(() {
      if (mounted && _selected == null) setState(() => _closing = null);
    });
    // the extra room under the card goes with it: settle the map back inside its edges
    if (!_vp.isEmpty) {
      final mid = Offset(_vp.width / 2, _vp.height / 2);
      _goTo(viewToContent(_view.value, mid), _scale, _scale);
    }
  }

  // ------------------------------------------------------------ deep links

  void _handleParams() {
    final b = context.read<SyncState>().bundle;
    _linkWaits = b == null && (widget.focus != null || widget.spot != null);
    if (widget.focus != null) {
      final isRestaurant = b?.restaurants.any((r) => r.id == widget.focus) ?? false;
      final kinds = {for (final k in facilityKinds(b?.facilityCategories ?? const [])) k.key: k};
      final facility = b?.pois.where((p) => p.id == widget.focus && kinds.containsKey(p.type)).firstOrNull;
      final isShop = b?.shops.any((s) => s.id == widget.focus) ?? false;
      _show(isRestaurant ? Cat.restaurants : facility != null ? facilityGroup(facility.type) : isShop ? Cat.services : Cat.shows);
      _appliedFocus = null;
    }
    if (widget.spot != null && b != null) {
      final parts = widget.spot!.split(':');
      final type = parts.first, id = parts.length > 1 ? parts[1] : '';
      var target = id;
      var cat = Cat.shows;
      if (type == 'restaurant') {
        cat = Cat.restaurants;
      } else if (type == 'shop') {
        target = b.shops.where((s) => s.id == id).firstOrNull?.placeId ?? id;
        cat = Cat.services;
      } else if (type == 'attraction') {
        cat = Cat.shows;
      } else {
        // A generic "poi" code: the map editor's per-hotspot QR always encodes this, whatever the hotspot is.
        final poi = b.pois.where((p) => p.id == id).firstOrNull;
        if (poi?.type == 'RESTAURANT') {
          target = b.restaurants.where((r) => r.poiId == id).firstOrNull?.id ?? id;
          cat = Cat.restaurants;
        } else if (poi?.type == 'ATTRACTION') {
          target = b.attractions.where((a) => a.poiId == id).firstOrNull?.id ?? id;
          cat = Cat.shows;
        } else {
          cat = facilityGroup(poi?.type ?? '');
        }
      }
      _show(cat);
      _pendingSpot = target;
    }
  }

  /// Turns a group on so a place in it is on the map, whatever had been narrowed away.
  void _show(Cat cat) {
    _cats.add(cat);
    if (cat == Cat.services) {
      _facilityPicked.clear();
      _calm = false;
    }
    if (cat == Cat.shows) _favsOnly = false;
  }

  void _measureImage(String? url) {
    if (url == _measuredUrl) return;
    _measuredUrl = url;
    if (url == null) {
      _imgAspect = 0;
      return;
    }
    final stream = kImageProvider(url).resolve(const ImageConfiguration());
    late ImageStreamListener l;
    l = ImageStreamListener((info, _) {
      stream.removeListener(l);
      if (mounted && _measuredUrl == url) setState(() => _imgAspect = info.image.width / info.image.height);
    }, onError: (_, _) => stream.removeListener(l));
    stream.addListener(l);
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dark = context.isDark;
    final sync = context.watch<SyncState>();
    final bundle = sync.bundle;
    if (_linkWaits && bundle != null) _handleParams(); // now it can tell which layer the place is on
    final favs = context.watch<FavoritesState>().ids;
    final gps = context.watch<LocationState>().gps;
    final top = MediaQuery.paddingOf(context).top;
    // the top of the bottom bar, including the Home button that stands above it: the map's own controls sit above this
    final barTop = navBarHeight + navHomeRise + MediaQuery.paddingOf(context).bottom;
    _sheetReserve = MediaQuery.paddingOf(context).bottom + 330; // the tab bar is out of the way while the card is up
    final cfg = bundle?.mapConfig;
    final mapImageUrl = (bundle?.defaultMap?.imageUrl?.isNotEmpty ?? false) ? bundle!.defaultMap!.imageUrl : (cfg?.mapImageUrl?.isNotEmpty ?? false) ? cfg!.mapImageUrl : null;
    final mapBg = parseHex(bundle?.defaultMap?.bgColor, _grass);
    // the kinds of facility, in filter order, as set in the admin
    final kinds = facilityKinds(bundle?.facilityCategories ?? const []);
    final kindBy = {for (final k in kinds) k.key: k};
    final maxScale = math.min(maxScaleCeiling, cfg?.maxZoom ?? 8);
    final markerColor = parseHex(cfg?.markerColor, const Color(0xFF1A73E8));

    return LayoutBuilder(builder: (context, box) {
      final vp = Size(box.maxWidth, box.maxHeight);
      if (vp != _vp) {
        _vp = vp;
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() {}) : null);
      }
      _measureImage(mapImageUrl);
      final fit = _fit;
      final pois = bundle?.pois ?? <Poi>[];
      final poiById = {for (final p in pois) p.id: p};

      Offset toXY(double lat, double lng) => Offset(
            (lng - parkBounds.minLng) / (parkBounds.maxLng - parkBounds.minLng) * fit.width,
            (parkBounds.maxLat - lat) / (parkBounds.maxLat - parkBounds.minLat) * fit.height,
          );
      bool inBounds(double lat, double lng) => lat >= parkBounds.minLat && lat <= parkBounds.maxLat && lng >= parkBounds.minLng && lng <= parkBounds.maxLng;

      // The soonest still-to-come session per attraction.
      final ref = (sync.date == ukTodayStr() ? ukNow() : DateTime.parse('${sync.date}T00:00:00.000Z')).millisecondsSinceEpoch;
      final nextBy = <String, String>{};
      for (final s in bundle?.sessions ?? <Session>[]) {
        if (DateTime.parse(s.endTime).millisecondsSinceEpoch <= ref) continue;
        final t = s.revisedStart ?? s.startTime;
        final cur = nextBy[s.attractionId];
        if (cur == null || DateTime.parse(t).isBefore(DateTime.parse(cur))) nextBy[s.attractionId] = t;
      }

      // Attractions that are on right now or start within the hour.
      final soonIds = <String>{};
      for (final s in bundle?.sessions ?? <Session>[]) {
        if (s.status == 'CANCELLED') continue;
        final start = DateTime.parse(s.revisedStart ?? s.startTime).millisecondsSinceEpoch;
        if (DateTime.parse(s.endTime).millisecondsSinceEpoch > ref && start - ref <= soonMins * 60000) soonIds.add(s.attractionId);
      }

      // ---- pins
      final sections = bundle == null ? <String>{} : sectionIds(bundle);
      final pins = <Pin>[];
      if (_cats.contains(Cat.restaurants)) {
        for (final r in bundle?.restaurants ?? <Restaurant>[]) {
          final poi = r.poiId == null ? null : poiById[r.poiId];
          if (poi == null) continue;
          final p = toXY(poi.lat, poi.lng);
          pins.add(Pin(id: r.id, x: p.dx, y: p.dy, lat: poi.lat, lng: poi.lng, slug: r.slug, image: markerImage(poi.image, r.heroImage), kind: PinKind.restaurant, emoji: '🍴', title: r.name, subtitle: r.cuisine, zone: poi.mapZone));
        }
      }
      final calm = _calm && _cats.contains(Cat.services);
      if (_cats.contains(Cat.toilets) || _cats.contains(Cat.services)) {
        final shopByPoi = {for (final s in bundle?.shops ?? const []) if (s.poiId != null) s.poiId!: s};
        for (final poi in pois) {
          final def = kindBy[poi.type];
          if (def == null || !def.visible) continue; // attractions and restaurants have their own filters; hidden kinds stay off the map
          final group = facilityGroup(poi.type);
          if (!_cats.contains(group)) continue;
          // a choice in the row above narrows the services; the sensory map on its own shows none of the others
          if (group == Cat.services && (_facilityPicked.isNotEmpty || calm) && !_facilityPicked.contains(poi.type)) continue;
          final p = toXY(poi.lat, poi.lng);
          pins.add(Pin(id: poi.id, x: p.dx, y: p.dy, lat: poi.lat, lng: poi.lng, image: markerImage(poi.image, shopByPoi[poi.id]?.heroImage ?? (sections.contains(poi.id) ? poi.heroImage : null)), kind: PinKind.facility, emoji: (poi.icon ?? '').isNotEmpty ? poi.icon : def.emoji, color: parseHex(poi.color, Color(def.color)), title: poi.name, subtitle: (bundle == null ? null : insideCount(bundle, poi.id)) ?? tr(def.label), zone: poi.mapZone));
        }
      }
      final showAll = _cats.contains(Cat.shows), showSoon = _cats.contains(Cat.soon);
      final favsOnly = _favsOnly && (bundle?.attractions ?? <Attraction>[]).any((a) => favs.contains(a.id));
      bool keepShow(String id) => (showAll && (!favsOnly || favs.contains(id))) || (showSoon && soonIds.contains(id));
      if (showAll || showSoon) {
        final day = (bundle?.attractions ?? <Attraction>[]).where((a) => a.category != 'EVENING_SHOW').toList();
        for (final a in day) {
          if (a.poiId == null) continue;
          if (!keepShow(a.id)) continue; // favourites-only and soon-only filters
          if (calm && a.sensoryLevel != null) continue; // drawn by the Calm layer instead
          final poi = poiById[a.poiId];
          if (poi == null) continue;
          final p = toXY(poi.lat, poi.lng);
          // The attraction's featured picture, unless an admin gave the pin a picture of its own.
          pins.add(Pin(id: a.id, attractionId: a.id, x: p.dx, y: p.dy, lat: poi.lat, lng: poi.lng, slug: a.slug, image: markerImage(poi.image, a.heroImage), kind: PinKind.show, title: a.name, subtitle: a.tagline, nextTime: nextBy[a.id], zone: poi.mapZone));
        }
        final evening = (bundle?.attractions ?? <Attraction>[]).where((a) => a.category == 'EVENING_SHOW').firstOrNull;
        if (evening != null && evening.poiId != null && keepShow(evening.id) && !(calm && evening.sensoryLevel != null)) {
          final poi = poiById[evening.poiId];
          if (poi != null) {
            final p = toXY(poi.lat, poi.lng);
            pins.add(Pin(id: evening.id, attractionId: evening.id, x: p.dx, y: p.dy, lat: poi.lat, lng: poi.lng, slug: evening.slug, image: markerImage(poi.image, evening.heroImage), kind: PinKind.evening, emoji: '🌙', title: evening.name, subtitle: evening.tagline, nextTime: nextBy[evening.id], zone: poi.mapZone));
          }
        }
      }

      // A park section (Fruma) is always on the map, whichever layers are on: it is the way to everything inside it.
      if (bundle != null) {
        for (final id in sections) {
          final poi = poiById[id];
          if (poi == null || pins.any((p) => p.id == id)) continue;
          final p = toXY(poi.lat, poi.lng);
          final def = kindBy[poi.type];
          pins.add(Pin(id: poi.id, x: p.dx, y: p.dy, lat: poi.lat, lng: poi.lng, image: markerImage(poi.image, poi.heroImage), kind: PinKind.facility, emoji: (poi.icon ?? '').isNotEmpty ? poi.icon : def?.emoji ?? '🏡', color: parseHex(poi.color, Color(def?.color ?? 0xFF2E7D5B)), title: poi.name, subtitle: insideCount(bundle, poi.id), zone: poi.mapZone));
        }
      }

      // The Calm layer (sensory map): quiet spaces, and each attraction marked calm, lively or loud.
      if (calm) {
        for (final poi in pois.where((p) => p.type == 'QUIET_SPACE' && kindBy[p.type]?.visible != false)) {
          if (pins.any((p) => p.id == poi.id)) continue;
          final p = toXY(poi.lat, poi.lng);
          pins.add(Pin(id: poi.id, x: p.dx, y: p.dy, lat: poi.lat, lng: poi.lng, kind: PinKind.facility, emoji: (poi.icon ?? '').isNotEmpty ? poi.icon : '🤫', color: parseHex(poi.color, const Color(0xFF6D5DF6)), title: poi.name, subtitle: tr('Quiet space'), zone: poi.mapZone));
        }
        for (final a in bundle?.attractions ?? <Attraction>[]) {
          final mark = sensoryMarks[a.sensoryLevel];
          final poi = a.poiId == null ? null : poiById[a.poiId];
          if (mark == null || poi == null) continue;
          final p = toXY(poi.lat, poi.lng);
          pins.add(Pin(id: 'sense:${a.id}', attractionId: a.id, x: p.dx, y: p.dy, lat: poi.lat, lng: poi.lng, slug: a.slug, kind: PinKind.facility, emoji: mark.emoji, color: Color(mark.color), title: a.name, subtitle: sensorySubtitle(a.sensoryLevel!, a.loudMoments), nextTime: nextBy[a.id], zone: poi.mapZone));
        }
      }

      // The saved car stays on the map whichever layers are on.
      final car = _car;
      if (car != null) {
        final at = mapFrameOf(Geo(car.lat, car.lng)); // saved from the phone's GPS: put it on the picture the way the guest's own dot is
        final p = toXY(at.lat, at.lng);
        pins.add(Pin(id: parkedCarId, x: p.dx, y: p.dy, lat: at.lat, lng: at.lng, kind: PinKind.facility, emoji: '🚗', color: const Color(0xFF1F7A5C), title: tr('Your car'), subtitle: tr('Saved {when}', args: {'when': fmtRelative(car.savedAt)}), hint: tr('Forget this spot')));
      }

      // The open section, while its pin is on the map, and the markers that came out of it.
      final openPin = _open == null || bundle == null ? null : pins.where((p) => p.id == _open).firstOrNull;
      final nowMin = ukNow().hour * 60 + ukNow().minute;
      final fan = openPin == null ? const <Pin>[] : fanPins(bundle!, openPin, nowMin, nextBy);

      // The selected pin's current position (it re-projects when the map changes).
      final dp = _displayPin;
      final selPin = dp == null ? null : ([...pins, ...fan].where((p) => p.id == dp.id).firstOrNull ?? dp);

      // ---- clustering: pins group into their area (mapZone) and open into single pins as the guest zooms in.
      final zones = <String, List<Pin>>{};
      final loose = <Pin>[];
      for (final p in pins) {
        if (groupPins && p.zone != null && p.zone!.isNotEmpty && p.id != dp?.id) {
          (zones[p.zone!] ??= []).add(p);
        } else {
          loose.add(p);
        }
      }
      final clusters = <Cluster>[];
      for (final e in zones.entries) {
        final zp = e.value;
        if (zp.length < 2) {
          loose.addAll(zp);
          continue;
        }
        final cx = zp.fold(0.0, (s, p) => s + p.x) / zp.length, cy = zp.fold(0.0, (s, p) => s + p.y) / zp.length;
        final r = zp.map((p) => math.sqrt(math.pow(p.x - cx, 2) + math.pow(p.y - cy, 2))).reduce(math.max);
        if (r * _zoom <= areaOpenPx) {
          clusters.add(Cluster(cx, cy, zp, zone: e.key, r: r)); // closed: an area bubble
        } else {
          loose.addAll(zp); // opened: individual pins
        }
      }
      final thr = 44 / math.max(_zoom, 0.001);
      for (final p in loose) {
        var placed = false;
        if (groupPins && p.id != dp?.id) {
          for (final cl in clusters) {
            if (cl.zone != null || (cl.pins.length == 1 && cl.pins.first.id == dp?.id)) continue;
            final dx = cl.x - p.x, dy = cl.y - p.y;
            if (dx * dx + dy * dy <= thr * thr) {
              cl.pins.add(p);
              cl.x += (p.x - cl.x) / cl.pins.length;
              cl.y += (p.y - cl.y) / cl.pins.length;
              placed = true;
              break;
            }
          }
        }
        if (!placed) clusters.add(Cluster(p.x, p.y, [p]));
      }

      void zoomToCluster(Cluster cl) {
        HapticFeedback.selectionClick();
        final need = cl.r != null ? (areaOpenPx / cl.r!) * 1.15 : 0.0;
        final s = math.min(maxScale, math.max(math.max(_zoom * 1.9, 2.4), need));
        _goTo(Offset(cl.x, cl.y), s, maxScale);
      }

      // ---- location
      // The guest's GPS fix in the frame the places are stored in: through the landmarks staff marked in the admin when
      // there are any, so the dot lands where they really are on the picture.
      final gpsMap = gps == null ? null : mapFrameOf(gps);
      final locationReal = gps != null && gpsMap != null && inBounds(gpsMap.lat, gpsMap.lng);
      final entrance = pois.where((p) => p.type == 'ENTRANCE').firstOrNull;
      Geo? parkCenter;
      if (pois.isNotEmpty) parkCenter = groundOfMapFrame(Geo(pois.fold(0.0, (s, p) => s + p.lat) / pois.length, pois.fold(0.0, (s, p) => s + p.lng) / pois.length));
      final distToPark = gps != null && parkCenter != null ? distMeters(gps, parkCenter) : null;
      final showMe = distToPark != null && distToPark <= halfMileM;
      final Offset youAreHere = locationReal ? toXY(gpsMap.lat, gpsMap.lng) : entrance != null ? toXY(entrance.lat, entrance.lng) : Offset(_vp.width / 2, _vp.height * 0.7);

      // ---- route: the guest → nearest spot → … → destination, following the path network (not a straight line)
      final routeNodes = [for (final p in pois) groundOfMapFrame(Geo(p.lat, p.lng))]; // real positions, so distances are real metres
      List<Offset>? routePoints;
      double? routeMeters;
      final sel = _selected;
      // Along the real footpaths the admin's map editor found on the picture, when there are any...
      final walkGrid = bundle?.defaultMap?.walkGrid;
      if (sel != null && locationReal && walkGrid != null && fit.width > 0 && fit.height > 0) {
        final from = Offset(youAreHere.dx / fit.width, youAreHere.dy / fit.height), to = Offset(sel.x / fit.width, sel.y / fit.height);
        // the search is not free, and the guest's position drifts a little every second: only redo it when the start or end moves to another cell
        final key = '${identityHashCode(walkGrid)}:${walkGrid.cellOf(from)}>${walkGrid.cellOf(to)}';
        if (key != _routeKey) {
          _routeKey = key;
          _route = walkGrid.route(from, to, metresAcross: pictureMetresAcross, metresDown: pictureMetresDown);
        }
        final r = _route!;
        routePoints = smoothLine([for (final p in r.points) Offset(p.dx * fit.width, p.dy * fit.height)]);
        routeMeters = r.metres;
      }
      // ...otherwise hopping between the park's places.
      if (routePoints == null && sel != null && sel.lat != null && locationReal && routeNodes.length >= 2) {
        final target = groundOfMapFrame(Geo(sel.lat!, sel.lng!));
        final s = nearestNode(routeNodes, gps), g = nearestNode(routeNodes, target);
        final nodePath = s == g ? [g] : dijkstra(buildPoiGraph(routeNodes), routeNodes, s, g);
        if (s >= 0 && g >= 0 && nodePath != null) {
          final pts = [youAreHere, for (final i in nodePath) toXY(pois[i].lat, pois[i].lng)];
          if ((pts.last - Offset(sel.x, sel.y)).distance > 2) pts.add(Offset(sel.x, sel.y));
          var meters = distMeters(gps, routeNodes[s]);
          for (var i = 0; i < nodePath.length - 1; i++) {
            meters += distMeters(routeNodes[nodePath[i]], routeNodes[nodePath[i + 1]]);
          }
          meters += distMeters(routeNodes[g], target);
          routePoints = pts;
          routeMeters = meters;
        }
      }
      final selectedDist = routeMeters;

      // ---- search + near you
      final searchIndex = [
        for (final a in bundle?.attractions ?? <Attraction>[]) (id: a.id, name: a.name, source: a.sourceName, kind: Cat.shows, sub: a.category == 'EVENING_SHOW' ? tr('Evening show') : tr('Show', ctx: 'kind')),
        for (final r in bundle?.restaurants ?? <Restaurant>[]) (id: r.id, name: r.name, source: r.sourceName, kind: Cat.restaurants, sub: inSection(bundle, r.insidePoiId) ?? r.cuisine ?? tr('Restaurant')),
        // shops inside a section have no pin of their own, so they are searched by name here
        for (final s in bundle?.shops ?? <Shop>[])
          if (s.insidePoiId != null) (id: s.id, name: s.name, source: s.sourceName, kind: Cat.services, sub: inSection(bundle, s.insidePoiId) ?? tr('Shop')),
        for (final p in pois) if (kindBy[p.type]?.visible ?? false) (id: p.id, name: p.name, source: p.sourceName, kind: facilityGroup(p.type), sub: tr(kindBy[p.type]!.label)),
      ];
      // found by the name as shown or as the park's signs have it, with or without accents
      final q = foldAccents(_searchCtl.text.trim());
      final searchResults = q.isEmpty ? [] : searchIndex.where((s) => foldAccents('${s.name}\n${s.source}').contains(q)).take(6).toList();

      final nearby = <({String id, Cat kind, String title, String? zone, double? dist})>[];
      void addNear(String id, Cat kind, String title, String? poiId) {
        final p = poiId == null ? null : poiById[poiId];
        if (p == null) return;
        nearby.add((id: id, kind: kind, title: title, zone: p.mapZone, dist: locationReal ? metresToPlace(gps, p.lat, p.lng) : null));
      }
      for (final a in bundle?.attractions ?? <Attraction>[]) {
        addNear(a.id, Cat.shows, a.name, a.placeId);
      }
      for (final r in bundle?.restaurants ?? <Restaurant>[]) {
        addNear(r.id, Cat.restaurants, r.name, r.placeId);
      }
      nearby.sort((a, b) => a.dist != null && b.dist != null ? a.dist!.compareTo(b.dist!) : 0);
      final nearList = nearby.take(12).toList();

      void goToResult(String id, Cat kind) {
        setState(() {
          _show(kind);
          _pendingSelect = id;
          _searchCtl.clear();
        });
        FocusScope.of(context).unfocus();
      }

      // The closest toilets, first aid and food, for the guest standing in the park.
      final quick = <({String id, Cat kind, String label, String emoji, double dist})>[];
      if (locationReal) {
        void nearest(String label, String emoji, Cat kind, Iterable<({String id, Poi poi})> from) {
          ({String id, double d})? best;
          for (final e in from) {
            final d = metresToPlace(gps, e.poi.lat, e.poi.lng);
            if (best == null || d < best.d) best = (id: e.id, d: d);
          }
          if (best != null) quick.add((id: best.id, kind: kind, label: label, emoji: emoji, dist: best.d));
        }

        // toilets go by the name set in the admin ("Toilet Facilities")
        nearest(facilityLabel('RESTROOM'), '🚻', Cat.toilets, [for (final p in pois) if (p.type == 'RESTROOM') (id: p.id, poi: p)]);
        nearest('First aid', '⛑️', Cat.services, [for (final p in pois) if (p.type == 'FIRST_AID') (id: p.id, poi: p)]);
        nearest('Food', '🍴', Cat.restaurants, [
          for (final r in bundle?.restaurants ?? <Restaurant>[])
            if (r.placeId != null && poiById[r.placeId] != null) (id: r.id, poi: poiById[r.placeId]!),
        ]);
      }

      // one choice in the row above the groups
      Widget narrower(String label, bool on, Color colour, Widget Function(Color) symbol, VoidCallback change) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: MapChip(
              label: label,
              on: on,
              colour: colour,
              symbol: symbol,
              onTap: () {
                setState(change);
                _dismissPopup();
              },
            ),
          );

      // floats above the bottom bar instead of sliding over it
      void say(String text) {
        final msg = ScaffoldMessenger.of(context);
        msg.hideCurrentSnackBar();
        msg.showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating, margin: EdgeInsets.fromLTRB(16, 0, 16, barTop + 8)));
      }

      // the heart: only the shows the guest has saved
      final hasFavShows = (bundle?.attractions ?? <Attraction>[]).any((a) => favs.contains(a.id));
      final favsOn = _favsOnly && hasFavShows && _cats.contains(Cat.shows);
      void favouritesTap() {
        if (!hasFavShows) {
          say(tr('No favourites yet — open a show and tap ♡ to add it here.'));
          return;
        }
        setState(() {
          _favsOnly = !favsOn;
          if (_favsOnly) _cats.add(Cat.shows);
        });
        _dismissPopup();
      }

      void parkingTap() {
        HapticFeedback.selectionClick();
        if (_car != null) {
          setState(() => _pendingSelect = parkedCarId);
          return;
        }
        if (!locationReal) return; // the button is only there in the park
        final spot = ParkedSpot(gps.lat, gps.lng, DateTime.now());
        saveParkedSpot(spot);
        setState(() => _car = spot);
        say(tr('Saved. Tap the P button any time to be walked back to your car.'));
      }

      Future<void> forgetCar() async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => KDialog(
            icon: Ph.car,
            title: tr('Forget your parking spot?'),
            message: tr('The car marker comes off the map. You can save a new spot any time.'),
            primary: (label: tr('Forget'), onPressed: () => Navigator.pop(ctx, true)),
            others: [(label: tr('Keep it'), onPressed: () => Navigator.pop(ctx, false))],
          ),
        );
        if (ok != true || !mounted) return;
        await clearParkedSpot();
        if (!mounted) return;
        _dismissPopup();
        setState(() => _car = null);
      }

      // ---- post-frame work: the opening view, and pending selections once the pins exist
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _vp.isEmpty) return;
        final ready = mapImageUrl == null || _imgAspect > 0;
        if (!_appliedInitial && cfg != null && ready) {
          _appliedInitial = true;
          // A deep link owns the opening view, so the initial view never overrides the focus.
          if (widget.focus == null && widget.spot == null) {
            final z = _clampScale(cfg.initialZoom ?? 2, maxScale);
            final cp = cfg.centerLat != null && cfg.centerLng != null ? toXY(cfg.centerLat!, cfg.centerLng!) : Offset(fit.width / 2, fit.height / 2);
            _goTo(cp, z, maxScale, angle: 0, animate: false);
          }
        }
        if (!ready) return;
        // Show the place asked for: a section opens, and a place inside one opens it and picks that place out.
        bool reveal(String id) {
          final target = bundle == null ? id : mapTargetOf(bundle, id);
          final pin = pins.where((p) => p.id == target || p.attractionId == target).firstOrNull;
          if (pin == null) return false;
          if (sections.contains(pin.id)) {
            _openSection(pin, maxScale);
            final inner = target == id ? null : fanPins(bundle!, pin, nowMin, nextBy).where((p) => p.id == id).firstOrNull;
            if (inner != null) {
              _select(inner);
              _focusPin(inner, _tapZoom, maxScale);
            }
          } else {
            _open = null;
            _select(pin);
            _focusPin(pin, _tapZoom, maxScale);
          }
          return true;
        }

        if (_pendingSelect != null && reveal(_pendingSelect!)) _pendingSelect = null;
        if (_pendingSpot != null && reveal(_pendingSpot!)) _pendingSpot = null;
        if (widget.focus != null && _appliedFocus != widget.focus) {
          _appliedFocus = widget.focus;
          if (!reveal(widget.focus!)) _appliedFocus = null; // its pin is not there yet
        }
      });

      void openDetail() {
        final s = _selected;
        if (s == null) return;
        if (s.id == parkedCarId) {
          forgetCar();
          return;
        }
        if (s.route != null) {
          context.push(s.route!); // an outlet inside a section
          return;
        }
        if (s.kind == PinKind.restaurant && s.slug != null) {
          context.push('/restaurant/${s.slug}');
          return;
        }
        if ((s.kind == PinKind.show || s.kind == PinKind.evening || s.attractionId != null) && s.slug != null) {
          context.push('/attraction/${s.slug}'); // an attraction, including its Calm-layer marker
          return;
        }
        if (s.kind == PinKind.facility) {
          // A shop placed on the map opens its shop page; other facilities open the facility page.
          final shop = bundle?.shops.where((x) => x.poiId == s.id).firstOrNull;
          context.push(shop != null ? '/shop/${shop.slug}' : '/facility/${s.id}');
        }
      }

      // "Go to": bring the place up close, and ask for the guest's position when it is not known so the walking route can show.
      void goToSelected() {
        final s = _selected;
        if (s == null) return;
        _focusPin(s, math.max(_scale, _tapZoom), maxScale);
        if (!locationReal) context.read<LocationState>().enable();
      }

      void zoomBy(double next) {
        final s = _clampScale(double.parse(next.toStringAsFixed(2)), maxScale);
        // With a place selected, the buttons zoom around ITS spot so the pin (and its popup) never appears to jump.
        if (selPin != null) {
          _zoomKeeping(selPin.x, selPin.y, s, maxScale, ms: 160);
        } else {
          // otherwise around the centre of the screen
          final mid = Offset(_vp.width / 2, _vp.height / 2);
          _goTo(viewToContent(_view.value, mid), s, maxScale, screen: mid, ms: 160);
        }
      }

      // ----------------------------------------------------------- widgets

      Widget markers() {
        final items = <Widget>[];
        // pressing a marker opens its card and brings the map in to it (never back out, if the guest is closer already)
        void open(Pin pin) {
          _select(pin);
          _focusPin(pin, math.max(_scale, _tapZoom), maxScale, ms: 380);
        }

        // a section pin brings its outlets out (or puts them away) instead of opening a card
        void press(Pin pin) {
          if (sections.contains(pin.id)) {
            pin.id == openPin?.id ? _closeSection() : _openSection(pin, maxScale);
            return;
          }
          if (_open != null) setState(() => _open = null);
          open(pin);
        }

        for (final cl in clusters) {
          if (cl.zone != null) {
            items.add(Anchored(controller: _view, x: cl.x, y: cl.y, width: 130, height: 76, anchorX: 65, anchorY: 23, child: Align(alignment: Alignment.topCenter, child: AreaBubble(count: cl.pins.length, zone: cl.zone!, onTap: () => zoomToCluster(cl)))));
          } else if (cl.pins.length == 1) {
            final pin = cl.pins.first;
            if (pin.id == openPin?.id) continue; // drawn last, on top
            final marker = PinMarker(pin: pin, selected: _selected?.id == pin.id, onTap: () => press(pin));
            items.add(Anchored(key: ValueKey('pin-${pin.id}'), controller: _view, x: pin.x, y: pin.y, width: 60, height: 66, anchorX: 30, anchorY: 44, child: openPin == null ? marker : Opacity(opacity: 0.3, child: marker)));
          } else {
            items.add(Anchored(controller: _view, x: cl.x, y: cl.y, width: 40, height: 40, anchorX: 20, anchorY: 20, child: CountBubble(count: cl.pins.length, onTap: () => zoomToCluster(cl))));
          }
        }
        if (openPin != null) {
          final half = SectionFan.half(fan);
          items.add(Anchored(key: ValueKey('open-${openPin.id}'), controller: _view, x: openPin.x, y: openPin.y, width: 60, height: 66, anchorX: 30, anchorY: 44, child: PinMarker(pin: openPin, selected: true, onTap: () => press(openPin))));
          items.add(Anchored(key: ValueKey('fan-of-${openPin.id}'), controller: _view, x: openPin.x, y: openPin.y, width: half.width * 2, height: half.height * 2, anchorX: half.width, anchorY: half.height, child: SectionFan(pins: fan, selectedId: _selected?.id, onTap: open)));
        }
        return Stack(clipBehavior: Clip.none, children: items);
      }

      final canvas = SizedBox(
        width: fit.width,
        height: fit.height,
        child: Stack(clipBehavior: Clip.none, children: [
          if (mapImageUrl != null) Positioned.fill(child: KImage(mapImageUrl, fit: BoxFit.fill, cacheWidth: 3072)),
          // Tapping the map background (not a pin) dismisses the popup and closes lists.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                // first the card goes, then (on the next tap) the section's outlets
                _selected != null ? _dismissPopup() : _closeSection();
                FocusScope.of(context).unfocus();
              },
              onDoubleTapDown: (d) => _lastDoubleTap = d.localPosition,
              onDoubleTap: () {
                final p = _lastDoubleTap;
                if (p == null) return;
                final target = math.min(maxScale, _scale * 1.8);
                if (target > _scale + 0.001) _zoomKeeping(p.dx, p.dy, target, maxScale, ms: 180);
              },
            ),
          ),
          if (_selected != null && routePoints != null)
            Positioned.fill(
              child: IgnorePointer(
                // redrawn as the map zooms, so the footprints stay the same size on screen
                child: AnimatedBuilder(animation: _view, builder: (_, _) => CustomPaint(painter: RoutePainter(routePoints!, scale: _scale))),
              ),
            ),
          markers(),
          if (showMe) Anchored(controller: _view, x: youAreHere.dx, y: youAreHere.dy, width: 60, height: 60, anchorX: 30, anchorY: 30, child: IgnorePointer(child: Beacon(pulse: _pulse, color: markerColor))),
        ]),
      );

      final fade = math.min(_vp.width, _vp.height) * 0.16;
      Widget edgeFade(bool topEdge) => Positioned(
            top: topEdge ? 0 : null,
            bottom: topEdge ? null : 0,
            left: 0,
            right: 0,
            height: fade,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(begin: topEdge ? Alignment.topCenter : Alignment.bottomCenter, end: topEdge ? Alignment.bottomCenter : Alignment.topCenter, colors: [mapBg, mapBg.withValues(alpha: 0)])),
              ),
            ),
          );

      Widget roundBtn(Widget icon, String label, VoidCallback onTap, {double size = 44}) => Tap(
            onTap: onTap,
            label: label,
            child: Container(width: size, height: size, decoration: BoxDecoration(color: c.card, shape: BoxShape.circle, boxShadow: softShadow(dark)), child: Center(child: icon)),
          );

      Widget listCard(List<Widget> rows) => Container(
            margin: const EdgeInsets.only(top: 8),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x293B2A14), blurRadius: 18, offset: Offset(0, 8))]),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          );

      Widget listRow(String name, String sub, VoidCallback onTap) => Tap(
            onTap: onTap,
            label: name,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line, width: 0.5))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
                Padding(padding: const EdgeInsets.only(top: 1), child: Text(sub, style: TextStyle(fontSize: 12, color: c.sub))),
              ]),
            ),
          );

      final listOpen = _nearOpen || (_searchOpen && q.isNotEmpty);
      final fakeLocation = context.watch<LocationState>().fakeLocation;
      final locationBanner = !locationReal && (!_bannerDismissed || fakeLocation); // a fake location is always worth saying

      return Container(
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(color: mapBg),
        child: Stack(fit: StackFit.expand, children: [
          RotatableViewer(
            controller: _view,
            constrain: _constrain,
            minScale: minScale,
            maxScale: maxScale,
            onInteract: () => _viewAnim.stop(),
            child: canvas,
          ),
          // Edge-fade vignette, only at the default view (hidden once the guest zooms in or turns the map).
          if (mapImageUrl != null && !_rotated && _zoom <= (cfg?.initialZoom ?? 2) + 0.001) ...[edgeFade(true), edgeFade(false)],
          if (locationBanner)
            Positioned(
              top: top + 78,
              left: 14,
              right: 66,
              child: LocationNotice(
                awayFromPark: gps != null,
                fake: context.watch<LocationState>().fakeLocation,
                onEnable: () => context.read<LocationState>().enable(),
                onClose: () => setState(() {
                  _outsideBannerDismissed = true;
                  _bannerDismissed = true;
                }),
              ),
            ),
          if (_cats.contains(Cat.soon) && !_cats.contains(Cat.shows) && !pins.any((p) => p.kind == PinKind.show || p.kind == PinKind.evening))
            Positioned(
              bottom: 300,
              left: 24,
              right: 24,
              child: IgnorePointer(
                child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: const Color(0xF7FFFFFF), borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 8, offset: Offset(0, 3))]), child: Text(tr('Nothing is on or starting within the hour.'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF2B2118), fontWeight: FontWeight.w600, fontSize: 13))),
              ),
            ),
          // While a list is open, a tap anywhere outside it closes it.
          if (listOpen)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _nearOpen = false;
                  _searchOpen = false;
                }),
                child: Semantics(label: tr('Close the list'), button: true, child: const SizedBox.expand()),
              ),
            ),
          // Floating controls: menu, search and scan sit straight on the map, so nothing covers it.
          Positioned(
            top: top + 10,
            left: 12,
            right: 12,
            child: Column(children: [
              Row(children: [
                if (sideMenuEnabled) ...[
                  roundBtn(Icon(Ph.list, color: c.text, size: 24), tr('Open menu'), () => context.push('/menu'), size: 54),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: SearchPill(
                    placeholder: tr('Find attractions'),
                    controller: _searchCtl,
                    onChanged: (t) => setState(() {
                      _searchOpen = true;
                      if (t.isNotEmpty) _nearOpen = false;
                    }),
                    onFilter: () => setState(() {
                      _searchCtl.clear();
                      _nearOpen = !_nearOpen;
                    }),
                    filterIcon: Ph.compass,
                    filterLabel: _nearOpen ? tr('Hide places near you') : tr('Show places near you'),
                  ),
                ),
                const SizedBox(width: 10),
                roundBtn(Icon(Ph.scan, color: c.text, size: 22), tr('Scan a QR code'), () => context.push('/scan'), size: 54),
              ]),
              if (_nearOpen && q.isEmpty)
                listCard([
                  if (quick.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final n in quick)
                          Tap(
                            onTap: () {
                              setState(() => _nearOpen = false);
                              goToResult(n.id, n.kind);
                            },
                            label: tr('Nearest {place}, {distance}', args: {'place': tr(n.label), 'distance': fmtDist(n.dist)}),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(999)),
                              child: Text('${n.emoji} ${tr(n.label)} · ${fmtDist(n.dist)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c.link)),
                            ),
                          ),
                      ]),
                    ),
                  Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 4), child: Text(locationReal ? tr('NEAR YOU') : tr('AROUND THE PARK'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: c.sub))),
                  if (nearList.isEmpty)
                    Padding(padding: const EdgeInsets.all(16), child: Text(tr('Nothing to show yet'), style: TextStyle(fontSize: 13, color: c.sub)))
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 330),
                      child: ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: [
                          for (final n in nearList)
                            listRow(n.title, n.dist != null ? fmtDist(n.dist!) : (n.zone ?? 'Kynren'), () {
                              setState(() => _nearOpen = false);
                              goToResult(n.id, n.kind);
                            }),
                        ],
                      ),
                    ),
                ]),
              if (_searchOpen && q.isNotEmpty)
                listCard([
                  if (searchResults.isEmpty)
                    Padding(padding: const EdgeInsets.all(16), child: Text(tr('No matches'), style: TextStyle(fontSize: 13, color: c.sub)))
                  else
                    for (final r in searchResults) listRow(r.name, r.sub, () => goToResult(r.id, r.kind)),
                ]),
            ]),
          ),
          // Zoom + locate controls
          Positioned(
            // higher on a short phone, so the buttons stay clear of the bar at the foot
            top: top + (vp.height < 720 ? 76 : 150),
            right: 16,
            child: Column(children: [
              // appears once the map is turned; tap to point it north again
              AnimatedBuilder(
                animation: _view,
                builder: (_, _) {
                  final a = _angle;
                  if (a.abs() < 0.005) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: roundBtn(Transform.rotate(angle: a, child: const Icon(Ph.navigationArrowFill, color: Tokens.accent, size: 22)), tr('Point the map north'), () => _goTo(viewToContent(_view.value, Offset(_vp.width / 2, _vp.height / 2)), _scale, maxScale, angle: 0)),
                  );
                },
              ),
              roundBtn(Text('＋', style: TextStyle(fontFamily: Tokens.display, fontSize: 17.5, fontWeight: FontWeight.w700, color: c.text)), tr('Zoom in'), () => zoomBy(_scale + 0.4)),
              const SizedBox(height: 10),
              roundBtn(Text('－', style: TextStyle(fontFamily: Tokens.display, fontSize: 17.5, fontWeight: FontWeight.w700, color: c.text)), tr('Zoom out'), () => zoomBy(_scale - 0.4)),
              const SizedBox(height: 10),
              roundBtn(Icon(Ph.mapTrifold, color: c.link, size: 20), tr('Show the whole park'), () => _goTo(Offset(fit.width / 2, fit.height / 2), 1, maxScale, angle: 0)),
              const SizedBox(height: 10),
              roundBtn(Icon(Ph.crosshair, color: c.link, size: 20), tr('Centre on my location'), () => _goTo(youAreHere, 2, maxScale)),
              const SizedBox(height: 10),
              roundBtn(Icon(favsOn ? Ph.heartFill : Ph.heart, color: favsOn ? Tokens.accent : c.link, size: 21), tr('Favourites'), favouritesTap),
              // saving where you parked only makes sense once you are at the park
              if (locationReal) ...[
                const SizedBox(height: 10),
                roundBtn(Icon(Ph.car, color: _car != null ? const Color(0xFF1F7A5C) : c.link, size: 22), _car != null ? tr('Take me to my car') : tr('Save where I parked'), parkingTap),
              ],
            ]),
          ),
          // "Tap the map to explore" hint, until the guest opens something
          if (_selected == null && !_hintDismissed && _hintVisible)
            Positioned(
              top: top + 78,
              left: 0,
              right: 0,
              child: Center(
                child: Tap(
                  onTap: () => setState(() => _hintDismissed = true),
                  child: Container(padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 16), decoration: BoxDecoration(color: const Color(0xE6111111), borderRadius: BorderRadius.circular(8)), child: Text(tr('TAP THE MAP TO EXPLORE'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6))),
                ),
              ),
            ),
          // The place card: rises from the bottom, above the tab bar, and takes the layer pills' place while it is up.
          if (_displayPin != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: _popupIn,
                builder: (_, child) {
                  final t = Curves.easeOutCubic.transform(_popupIn.value);
                  return IgnorePointer(ignoring: _selected == null, child: Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 60), child: child)));
                },
                child: PlaceSheet(key: ValueKey(_displayPin!.id), pin: selPin!, distance: selectedDist, bottomInset: MediaQuery.paddingOf(context).bottom - 6, onClose: _dismissPopup, onOpen: openDetail, onGoTo: goToSelected),
              ),
            ),
          // While a section's outlets are out: its name, its own page and a way to put them away.
          if (openPin != null && _displayPin == null)
            Positioned(
              key: const ValueKey('section-bar'),
              left: 14,
              right: 14,
              bottom: barTop + 16 + mapGroupsHeight,
              child: SectionBar(name: openPin.title, count: fan.length, onAbout: () => context.push('/facility/${openPin.id}'), onClose: _closeSection),
            ),
          // Narrowing the services: their kinds, and the sensory map.
          if (_cats.contains(Cat.services) && _displayPin == null && openPin == null)
            Positioned(
              key: const ValueKey('facility-chips'),
              left: 0,
              right: 0,
              bottom: barTop + 16 + mapGroupsHeight,
              child: SizedBox(
                height: mapChipHeight,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final k in kinds)
                      if (k.visible && facilityGroup(k.key) == Cat.services && pois.any((p) => p.type == k.key))
                        // the symbol the park chose for this kind of facility in the admin
                        narrower(tr(k.label), _facilityPicked.contains(k.key), Color(k.color), (_) => Text(k.emoji, style: const TextStyle(fontSize: 15)), () => _facilityPicked.contains(k.key) ? _facilityPicked.remove(k.key) : _facilityPicked.add(k.key)),
                    narrower(tr('Calm'), _calm, Tokens.ok, (colour) => Icon(Ph.speakerLow, size: 17, color: colour), () => _calm = !_calm),
                  ],
                ),
              ),
            ),
          // The Calm layer's key, so the marks read without guessing.
          if (calm && _displayPin == null)
            Positioned(
              key: const ValueKey('calm-key'),
              left: 12,
              right: 12,
              bottom: barTop + 16 + mapGroupsHeight + mapChipHeight + 8,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(999), boxShadow: softShadow(dark)),
                  child: Text('🌿 ${tr('Calm')}   🎶 ${tr('Lively')}   🔊 ${tr('Loud moments')}   🤫 ${tr('Quiet space')}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.text)),
                ),
              ),
            ),
          // Bottom: the marker groups
          if (_displayPin == null)
            Positioned(
              key: const ValueKey('layer-pills'),
              left: 12,
              right: 12,
              bottom: barTop + 8,
              child: MapGroups(groups: [
                for (final p in pills)
                  (
                    label: tr(p.label),
                    on: _cats.contains(p.key),
                    colour: _layerColour[p.key]!,
                    symbol: (colour) => switch (p.key) {
                      Cat.soon => Icon(Ph.clock, size: 20, color: colour),
                      Cat.shows => ShowIcon(size: 21, color: colour),
                      Cat.restaurants => Icon(Ph.forkKnife, size: 20, color: colour),
                      Cat.toilets => Icon(Icons.wc_rounded, size: 21, color: colour),
                      Cat.services => Icon(Ph.info, size: 20, color: colour),
                    },
                    onTap: () {
                      setState(() => _cats.contains(p.key) ? _cats.remove(p.key) : _cats.add(p.key));
                      if (!_cats.contains(Cat.shows)) _favsOnly = false;
                      _dismissPopup();
                    },
                  ),
              ]),
            ),
        ]),
      );
    });
  }

  Offset? _lastDoubleTap;
  String? _routeKey; // which walk _route is the answer for
  WalkRoute? _route;
}
