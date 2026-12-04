import 'dart:async';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../app/shell.dart' show navClearance, navHomeRise;
import '../core/api.dart';
import '../core/auth.dart';
import '../core/favorites.dart';
import '../core/eat_logic.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/my_day.dart';
import '../core/parking.dart';
import '../core/tickets.dart';
import '../core/visit.dart';
import '../screens/map/map_logic.dart' show walkMinsToPoi;
import '../core/models.dart';
import '../core/offline.dart';
import '../core/right_now_logic.dart';
import '../core/shuttle_logic.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../ui/controls.dart';
import '../ui/hero_art.dart';
import '../ui/kimage.dart';
import '../ui/thumb_row.dart';
import '../ui/reveal.dart';
import '../ui/skeleton.dart';
import '../ui/status_bar.dart';
import '../ui/screen.dart';
import '../ui/show_widgets.dart';
import '../ui/tap.dart';
import '../ui/today_panel.dart';
import '../ui/top_bar.dart';
import '../ui/grouped_list.dart';
import '../ui/screen_header.dart' show bannerHeaders;

// Open-Meteo WMO weather codes, grouped to a small icon set.
const _weatherIcon = {
  0: '☀️', 1: '🌤️', 2: '⛅', 3: '☁️', 45: '🌫️', 48: '🌫️',
  51: '🌦️', 53: '🌦️', 55: '🌦️', 61: '🌧️', 63: '🌧️', 65: '🌧️',
  71: '🌨️', 73: '🌨️', 75: '🌨️', 80: '🌦️', 81: '🌧️', 82: '⛈️',
  95: '⛈️', 96: '⛈️', 99: '⛈️',
};

/// The sky in a word or two, for the weather tile; what the park is doing today when the forecast is not in.
String weatherWords(int? code) => switch (code) {
      null => 'In the park',
      0 => 'Clear',
      1 => 'Mostly clear',
      2 => 'Partly cloudy',
      3 => 'Cloudy',
      45 || 48 => 'Fog',
      >= 51 && <= 57 => 'Drizzle',
      >= 61 && <= 67 => 'Rain',
      >= 71 && <= 77 => 'Snow',
      >= 80 && <= 82 => 'Showers',
      85 || 86 => 'Snow showers',
      >= 95 => 'Thunder',
      _ => 'In the park',
    };

// What Home shows when no layout has been saved in admin. A saved layout is honoured as it is;
// the sections it does not mention ('info', 'services') are added at the end, since an older layout predates them.
const _defaultSections = ['welcome', 'actions', 'info', 'services', 'announcement', 'alerts', 'visit', 'comingUp', 'favourites'];
const _newSections = ['info', 'services'];

DateTime _start(Session s) => DateTime.parse(s.revisedStart ?? s.startTime);

/// Every show of the day that has not finished, soonest first (the ones on now included): none are left off.
List<Session> upcomingShows(Iterable<Session> sessions, DateTime now) =>
    sessions.where((s) => DateTime.parse(s.endTime).isAfter(now)).toList()..sort((a, b) => _start(a).compareTo(_start(b)));

/// The order of Home's parts. The greeting leads, then the search, the next show, the shortcuts and today's changes; while
/// shows are still to come the rest of them follow. Below that, what staff arranged in the admin keeps their order. A part
/// staff hid stays hidden ([admin] lists only what is visible).
List<String> homeOrder(List<String> admin, {required bool hasUpcoming}) {
  final head = [
    if (admin.contains('welcome')) 'welcome',
    'offline',
    'search',
    'nextUp',
    'quick',
    if (admin.contains('alerts')) 'alerts',
    if (hasUpcoming && admin.contains('comingUp')) 'comingUp',
  ];
  return [...head, 'rightNow', 'today', ...admin.where((k) => !head.contains(k))];
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  double _offset = 0; // scroll position (stops counting past where the top bar is solid), for the shared top bar
  Map<String, dynamic>? _weather;
  List<dynamic>? _shuttles;
  ParkedSpot? _car;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final o = _scroll.offset.clamp(0.0, 160.0);
      if (o != _offset) setState(() => _offset = o);
    });
    // Re-check which sessions have finished once a minute, so a show drops off "Coming up" on its own.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    api('/weather').then((w) {
      if (mounted) setState(() => _weather = w as Map<String, dynamic>?);
    }).catchError((_) {});
    api('/shuttles').then((r) {
      if (mounted) setState(() => _shuttles = r as List<dynamic>?);
    }).catchError((_) {});
    loadParkedSpot().then((s) => mounted && s != null ? setState(() => _car = s) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  DateTime _reference(SyncState sync) =>
      sync.date == ukTodayStr() ? ukNow() : DateTime.parse('${sync.date}T00:00:00.000Z');

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final sync = context.watch<SyncState>();
    final user = context.watch<AuthState>().user;
    final favs = context.watch<FavoritesState>();
    final bundle = sync.bundle;
    final top = MediaQuery.paddingOf(context).top;

    final reference = _reference(sync);
    final sessions = bundle?.sessions ?? const <Session>[];
    final day = context.watch<MyDayState>();
    final gps = context.watch<LocationState>().gps;
    final tickets = context.watch<TicketsState>();
    final isToday = sync.date == ukTodayStr();
    final visiting = isToday && isVisitDay(tickets: [...tickets.booking, ...tickets.park], here: gps, today: ukTodayStr());
    final upcoming = upcomingShows(sessions, reference);
    final alerts = sessions.where((s) => s.status == 'DELAYED' || s.status == 'CANCELLED').toList();

    // "Your favourites": the soonest still-to-come session for each starred show, one row per attraction.
    final soonest = <String, Session>{};
    for (final s in sessions) {
      if (!favs.ids.contains(s.attractionId)) continue;
      if (!DateTime.parse(s.endTime).isAfter(reference)) continue;
      final cur = soonest[s.attractionId];
      if (cur == null || _start(s).isBefore(_start(cur))) soonest[s.attractionId] = s;
    }
    final favouriteUpcoming = soonest.values.toList()..sort((a, b) => _start(a).compareTo(_start(b)));

    String? hoursOpen, hoursClose;
    if (sessions.isNotEmpty) {
      var lo = sessions.first.startTime, hi = sessions.first.endTime;
      for (final s in sessions) {
        if (DateTime.parse(s.startTime).isBefore(DateTime.parse(lo))) lo = s.startTime;
        if (DateTime.parse(s.endTime).isAfter(DateTime.parse(hi))) hi = s.endTime;
      }
      hoursOpen = fmtTime(lo);
      hoursClose = fmtTime(hi);
    }

    final home = bundle?.home;
    final tagline = (home?.tagline?.isNotEmpty ?? false) ? home!.tagline! : 'An epic tale\nof England';
    final greeting = (home?.greeting?.isNotEmpty ?? false) ? home!.greeting! : 'Welcome';
    final saved = (home?.sections.isNotEmpty ?? false) ? home!.sections : null;
    final order = saved != null
        ? [...saved.where((s) => s.visible).map((s) => s.key), ..._newSections.where((k) => !saved.any((s) => s.key == k))]
        : _defaultSections;
    final parts = homeOrder(order, hasUpcoming: upcoming.isNotEmpty);
    // Pictures for the promo cards come from the park's own content, so they stay current.
    String? firstImage(Iterable<String?> xs) => xs.firstWhere((x) => x != null && x.isNotEmpty, orElse: () => null);
    final showImage = firstImage((bundle?.attractions ?? []).where((a) => a.category == 'EVENING_SHOW').map((a) => a.heroImage));
    final foodImage = firstImage((bundle?.restaurants ?? []).map((r) => r.heroImage));
    final attractionImage = firstImage((bundle?.attractions ?? []).where((a) => a.category != 'EVENING_SHOW').map((a) => a.heroImage));
    final shopImage = firstImage((bundle?.shops ?? []).map((x) => x.heroImage));
    final imageById = {for (final a in bundle?.attractions ?? <Attraction>[]) a.id: a.heroImage};

    void go(String to) => context.push(to);

    Widget showList(List<Session> list) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GroupedList(rows: [for (final s in list) ShowRow(session: s, image: imageById[s.attractionId], onTap: () => go('/attraction/${s.attractionSlug}'))]),
        );

    Widget? section(String key) {
      switch (key) {
        case 'quick':
          const actions = [
            (label: 'Tickets', icon: CupertinoIcons.ticket_fill, to: '/tickets', tab: false),
            (label: 'Map', icon: CupertinoIcons.map_fill, to: '/map', tab: true),
            (label: 'Eat', icon: Icons.restaurant_rounded, to: '/food', tab: true),
            (label: 'My day', icon: CupertinoIcons.calendar_badge_plus, to: '/plan', tab: false),
            (label: 'Essentials', icon: Icons.wc_rounded, to: '/essentials', tab: false),
            (label: 'Shuttle', icon: CupertinoIcons.bus, to: '/shuttle', tab: false),
            (label: 'Access', icon: Icons.accessible_rounded, to: '/accessibility', tab: false),
            (label: 'Help', icon: CupertinoIcons.headphones, to: '/help', tab: false),
          ];
          // Four to a row, so every shortcut is in view without sliding.
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: KCard(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
              child: LayoutBuilder(builder: (context, box) {
                return Wrap(runSpacing: 16, children: [
                  for (final a in actions)
                    SizedBox(
                      width: (box.maxWidth / 4).floorToDouble(),
                      child: Tap(
                        onTap: () => a.tab ? context.go(a.to) : go(a.to),
                        label: a.label,
                        child: Column(children: [
                          Container(width: 50, height: 50, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(a.icon, color: c.link, size: 23)),
                          const SizedBox(height: 7),
                          // shrinks rather than being cut off when the phone's text is set large
                          FittedBox(fit: BoxFit.scaleDown, child: Text(a.label, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.text))),
                        ]),
                      ),
                    ),
                ]);
              }),
            ),
          );
        case 'search':
          return Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 0), child: SearchPill(placeholder: 'Find everything here', onTap: () => context.go('/search')));
        case 'offline':
          if (sync.online) return null;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
              child: Row(children: [
                Icon(CupertinoIcons.wifi_slash, size: 19, color: c.sub),
                const SizedBox(width: 10),
                Expanded(child: Text(offlineNote(sync.lastSynced, DateTime.now())!, style: TextStyle(fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w600, color: c.sub))),
              ]),
            ),
          );
        case 'nextUp':
          // The guest's own next pick when they have picked shows, else the next show of the day.
          final mine = isToday ? nextPick(sessions, day.ids, ukNow()) : null;
          if (mine == null && upcoming.isEmpty) return null;
          final next = mine ?? upcoming.first;
          final startsIn = _start(next).difference(ukNow()).inMinutes;
          final attraction = (bundle?.attractions ?? const <Attraction>[]).where((a) => a.id == next.attractionId).firstOrNull;
          final leave = isToday ? leaveInfo(next, walkMinsToPoi(gps, attraction?.placeId, bundle?.pois ?? const []), ukNow()) : null;
          final crowd = crowdLabel(next.crowd);
          final countdown = startsIn <= 0 ? 'On now' : startsIn < 60 ? '$startsIn min' : '${startsIn ~/ 60} h ${(startsIn % 60).toString().padLeft(2, '0')} min';
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Tap(
              onTap: () => go('/attraction/${next.attractionSlug}'),
              label: '${next.attractionName}, ${startsIn <= 0 ? 'on now' : 'in $countdown'}',
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 15, 14, 15),
                decoration: BoxDecoration(color: Tokens.brand, borderRadius: BorderRadius.circular(Tokens.radiusCard), border: context.isDark ? Border.all(color: c.line) : null),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Text(startsIn <= 0 ? 'HAPPENING NOW' : mine != null ? 'YOUR NEXT SHOW' : 'NEXT UP', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: Color(0xB3FFFFFF))),
                        if (crowd != null && next.status != 'FULL') ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(999)),
                            child: Text(crowd, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 5),
                      Text(next.attractionName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: Tokens.display, fontSize: 20, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white)),
                      const SizedBox(height: 3),
                      Text(startsIn <= 0 ? 'Started at ${fmtTime(next.revisedStart ?? next.startTime)}' : 'In $countdown · ${fmtTime(next.revisedStart ?? next.startTime)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xCCFFFFFF))),
                      if (leave != null && startsIn > 0) ...[
                        const SizedBox(height: 7),
                        Row(children: [
                          Icon(Icons.directions_walk_rounded, size: 17, color: leave.now ? Tokens.gold : const Color(0xE6FFFFFF)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${leave.text} · ${leave.walk} min walk',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: leave.now ? Tokens.gold : const Color(0xE6FFFFFF)),
                            ),
                          ),
                        ]),
                      ],
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Container(width: 42, height: 42, decoration: const BoxDecoration(color: Tokens.accent, shape: BoxShape.circle), child: const Icon(CupertinoIcons.chevron_forward, color: Colors.white, size: 26)),
                ]),
              ),
            ),
          );
        case 'rightNow':
          // The next shuttle and how many places are open: only said when we know, so a missing timetable or unreadable hours show nothing.
          final nowPark = ukNow();
          final bus = soonestShuttle(_shuttles ?? const [], nowPark);
          final open = openNowCount(bundle?.restaurants ?? const [], bundle?.shops ?? const [], nowPark.hour * 60 + nowPark.minute);
          if (bus == null && open == 0) return null;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (bus != null) Expanded(child: _NowTile(icon: CupertinoIcons.bus, label: 'Next shuttle', big: untilText(bus.minutes), sub: '${bus.stop} · ${bus.time}', onTap: () => go('/shuttle'))),
                if (bus != null && open > 0) const SizedBox(width: 12),
                if (open > 0) Expanded(child: _NowTile(icon: CupertinoIcons.bag_fill, label: 'Open now', big: '$open ${open == 1 ? 'place' : 'places'}', sub: 'Food and shops', onTap: () => context.go('/food'))),
              ]),
            ),
          );
        case 'today':
          if (!isToday) return null;
          return TodayPanel(
            sessions: sessions,
            attractions: bundle?.attractions ?? const [],
            passport: bundle?.passport,
            weather: _weather,
            shuttles: _shuttles,
            car: _car,
            visiting: visiting,
            now: ukNow(),
            onCar: (s) => setState(() => _car = s),
          );
        case 'welcome':
          final temp = (_weather?['current'] as Map?)?['temperature_2m'] as num?;
          final code = (_weather?['current'] as Map?)?['weather_code'] as num?;
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 20, 0),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(greeting, style: TextStyle(fontFamily: Tokens.display, fontSize: 26, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text)),
                  const SizedBox(height: 6),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Tokens.ok, shape: BoxShape.circle)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        (home?.greetingSub?.isNotEmpty ?? false)
                            ? home!.greetingSub!
                            : hoursOpen != null
                                ? 'Today, the park will be open from $hoursOpen to $hoursClose'
                                : 'Plan your day at Kynren – The Storied Lands',
                        style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub),
                      ),
                    ),
                  ]),
                ]),
              ),
              // the sky, when the forecast is in and staff have the weather switched on
              if (temp != null && order.contains('info')) ...[
                const SizedBox(width: 12),
                Semantics(
                  label: '${temp.round()} degrees, ${weatherWords(code?.toInt())}',
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18), boxShadow: softShadow(context.isDark)),
                    child: Column(children: [
                      Text('${_weatherIcon[code?.toInt() ?? 0] ?? '🌤️'} ${temp.round()}°C', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
                      const SizedBox(height: 1),
                      Text(weatherWords(code?.toInt()), style: TextStyle(fontSize: 11, color: c.sub)),
                    ]),
                  ),
                ),
              ],
            ]),
          );
        case 'actions':
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: GroupedList(rows: [
              user != null
                  ? ThumbRow(image: showImage, icon: CupertinoIcons.ticket_fill, color: featureGradient['tickets']![1], title: 'My tickets', text: 'Your QR codes and bookings, ready for the gate.', onTap: () => go('/tickets'))
                  : ThumbRow(image: showImage, icon: CupertinoIcons.person_fill, color: Tokens.brand, title: 'Your tickets', text: 'Sign in to bring your bookings into the app, with reminders before each show.', onTap: () => go('/auth')),
              // the services list below has its own way to the food, so it is only offered here without that list
              if (!order.contains('services'))
                ThumbRow(image: foodImage, icon: Icons.restaurant_rounded, color: featureGradient['restaurants']![0], title: onlineOrderingOpen ? 'Order food' : 'Eat and drink', text: onlineOrderingOpen ? 'Order ahead and collect without the queue.' : 'See the menus, what is open now and the dietary choices.', onTap: () => context.go('/food')),
            ]),
          );
        case 'services':
          Widget tile(String title, String text, String? image, Color color, IconData icon, VoidCallback onTap) =>
              ThumbRow(title: title, text: text, image: image, color: color, icon: icon, onTap: onTap);
          return Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Column(children: [
              const SectionHeader('Theme park services'),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GroupedList(rows: [
                  tile('Shows', upcoming.isNotEmpty ? '${upcoming.length} coming up today' : 'The full programme', showImage, featureGradient['programme']![0], CupertinoIcons.calendar, () => go('/shows')),
                  tile('Attractions', 'Find your way around', attractionImage, Tokens.brand, CupertinoIcons.placemark_fill, () => context.go('/map')),
                  tile('Restaurants', onlineOrderingOpen ? 'Menus and order ahead' : 'Menus and opening times', foodImage, featureGradient['restaurants']![0], Icons.restaurant_rounded, () => context.go('/food')),
                  tile('Shops', 'Gifts and souvenirs', shopImage, const Color(0xFF4B5D73), CupertinoIcons.bag_fill, () => context.push('/shops')),
                ]),
              ),
            ]),
          );
        case 'visit':
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: GroupedList(indent: symbolIndent, rows: [
              ListLine(onTap: () => go('/plan'), leading: const ListSymbol(icon: CupertinoIcons.calendar), title: 'Plan your perfect visit', sub: 'Pick the shows you don’t want to miss'),
            ]),
          );
        case 'announcement':
          final a = bundle?.announcements.isEmpty ?? true ? null : bundle!.announcements.first;
          if (a == null) return null;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: GroupedList(indent: symbolIndent, rows: [
              ListLine(
                onTap: () => go('/notifications'),
                alignTop: true,
                leading: const ListSymbol(icon: CupertinoIcons.bell_fill),
                title: a.title,
                lines: [Padding(padding: const EdgeInsets.only(top: 2), child: Text(a.body, style: listSubStyle(context)))],
              ),
            ]),
          );
        case 'alerts':
          if (alerts.isEmpty) return null;
          return Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Column(children: [
              const SectionHeader('Today’s changes'),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GroupedList(indent: symbolIndent, rows: [
                  for (final s in alerts)
                    ListLine(
                      onTap: () => go('/attraction/${s.attractionSlug}'),
                      leading: ListSymbol(icon: CupertinoIcons.exclamationmark_triangle, color: statusColor[s.status] ?? c.sub),
                      title: s.attractionName,
                      sub: '${s.status == 'CANCELLED' ? 'Cancelled' : 'Delayed to ${fmtTime(s.revisedStart ?? s.startTime)}'}${s.note != null ? ' · ${s.note}' : ''}',
                    ),
                ]),
              ),
            ]),
          );
        case 'comingUp':
          return Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SectionHeader('Coming up', action: 'See All', onAction: () => go('/shows')),
              const SizedBox(height: 12),
              if (bundle == null)
                const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Column(children: [SkeletonRow(), SkeletonRow(), SkeletonRow()]))
              else if (upcoming.isEmpty)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('No more shows today.', style: TextStyle(color: c.sub, fontSize: 13)))
              else
                showList(upcoming),
            ]),
          );
        case 'favourites':
          // Signed-out guests have no favourites, so the section is hidden rather than an empty state.
          if (favouriteUpcoming.isEmpty) return null;
          return Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SectionHeader('Your favourites', action: 'See All', onAction: () => go('/favorites')),
              const SizedBox(height: 12),
              showList(favouriteUpcoming),
            ]),
          );
      }
      return null;
    }

    final bandHeight = top + 270;
    final barHeight = top + KTitleBar.height;

    return StatusBarIcons(
      light: true,
      child: Scaffold(
      backgroundColor: c.screen,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (bannerHeaders) const PageBackdrop('home'),
          Positioned.fill(
            top: bannerHeaders ? 0 : barHeight,
            child: RefreshIndicator(
              onRefresh: sync.refresh,
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.only(bottom: navClearance + navHomeRise),
                children: [
                  // With the pictures switched on: admin media (image / GIF / video) or the built-in illustration
                  if (bannerHeaders)
                    SizedBox(
                      height: bandHeight,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
                        child: Stack(fit: StackFit.expand, children: [
                          const ColoredBox(color: Tokens.bandTo),
                          _Hero(home: home),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC0B1428), Color(0x000B1428), Color(0x00000000), Color(0xB30A1226)], stops: [0, 0.5, 0.5, 1]),
                            ),
                          ),
                          Positioned(
                            left: 22,
                            right: 22,
                            bottom: 24,
                            child: Text(tagline, style: const TextStyle(fontFamily: Tokens.display, color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 32 / 28, shadows: [Shadow(color: Color(0x59000000), blurRadius: 8)])),
                          ),
                        ]),
                      ),
                    ),
                  for (var i = 0; i < parts.length; i++) ...[
                    if (section(parts[i]) case final w?) Reveal(key: ValueKey(parts[i]), index: i, child: w),
                  ],
                ],
              ),
            ),
          ),
          if (bannerHeaders)
            KTopBar(title: 'Kynren', offset: _offset, titleAtStart: true)
          else
            const Positioned(top: 0, left: 0, right: 0, child: KTitleBar(title: 'Kynren')),
        ],
      ),
      ),
    );
  }
}

/// The hero: admin media (image, GIF or video) when set, otherwise the built-in illustration.
class _Hero extends StatefulWidget {
  final HomeConfig? home;
  const _Hero({required this.home});
  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  VideoPlayerController? _video;
  String? _videoUrl;

  void _sync() {
    final h = widget.home;
    final url = (h != null && h.heroType == 'video') ? h.heroMediaUrl : null;
    if (url == _videoUrl) return;
    _video?.dispose();
    _video = null;
    _videoUrl = url;
    if (url == null || url.isEmpty) return;
    final v = VideoPlayerController.networkUrl(Uri.parse(url));
    _video = v;
    v.initialize().then((_) {
      if (!mounted || _video != v) return;
      v.setVolume(0);
      v.setLooping(true);
      v.play();
      setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Hero old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.home;
    if (h == null || h.heroType == 'none' || (h.heroMediaUrl ?? '').isEmpty) return const HeroArt();
    if (h.heroType == 'video') {
      final v = _video;
      if (v == null || !v.value.isInitialized) return const HeroArt();
      return FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v)));
    }
    return KImage(h.heroMediaUrl!, cacheWidth: 1200, placeholder: (_) => const HeroArt(), error: (_) => const HeroArt());
  }
}

class _NowTile extends StatelessWidget {
  final IconData icon;
  final String label, big, sub;
  final VoidCallback onTap;
  const _NowTile({required this.icon, required this.label, required this.big, required this.sub, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return KCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 18, color: c.link),
          const SizedBox(width: 6),
          Expanded(child: Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: c.sub))),
        ]),
        const SizedBox(height: 6),
        Text(big, style: TextStyle(fontFamily: Tokens.display, fontSize: 19, fontWeight: FontWeight.w800, color: c.text)),
        const SizedBox(height: 2),
        Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.sub)),
      ]),
    );
  }
}
