import 'dart:async';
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
import '../core/weather_tips.dart' show hourly;
import '../screens/map/map_logic.dart' show walkMinsToPoi;
import '../core/models.dart';
import '../core/offline.dart';
import '../core/right_now_logic.dart';
import '../core/shuttle_logic.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import '../ui/controls.dart';
import '../ui/hero_art.dart';
import '../ui/kimage.dart';
import '../ui/thumb_row.dart';
import '../ui/reveal.dart';
import '../ui/skeleton.dart';
import '../ui/sky_card.dart';
import '../ui/status_bar.dart';
import '../ui/screen.dart';
import '../ui/show_widgets.dart';
import '../ui/show_cards.dart';
import '../ui/tap.dart';
import '../ui/today_panel.dart';
import '../ui/top_bar.dart';
import '../ui/grouped_list.dart';
import '../ui/screen_header.dart' show bannerHeaders;
import '../ui/ph.dart';

/// The sky in a word or two, for the weather tile; what the park is doing today when the forecast is not in.
String weatherWords(int? code) => switch (code) {
      null => tr('In the park'),
      0 => tr('Clear', ctx: 'weather'),
      1 => tr('Mostly clear'),
      2 => tr('Partly cloudy'),
      3 => tr('Cloudy'),
      45 || 48 => tr('Fog'),
      >= 51 && <= 57 => tr('Drizzle'),
      >= 61 && <= 67 => tr('Rain'),
      >= 71 && <= 77 => tr('Snow'),
      >= 80 && <= 82 => tr('Showers'),
      85 || 86 => tr('Snow showers'),
      >= 95 => tr('Thunder'),
      _ => tr('In the park'),
    };

// What Home shows when no layout has been saved in admin. A saved layout is honoured as it is;
// the sections it does not mention ('info', 'services') are added at the end, since an older layout predates them.
const _defaultSections = ['welcome', 'actions', 'info', 'services', 'announcement', 'alerts', 'visit', 'comingUp', 'favourites'];
const _newSections = ['info', 'services'];

DateTime _start(Session s) => DateTime.parse(s.revisedStart ?? s.startTime);

/// Every show of the day that has not finished, soonest first (the ones on now included): none are left off.
List<Session> upcomingShows(Iterable<Session> sessions, DateTime now) =>
    sessions.where((s) => DateTime.parse(s.endTime).isAfter(now)).toList()..sort((a, b) => _start(a).compareTo(_start(b)));

/// The order of Home's parts. The greeting leads, then the search, the next show, the shows' picture cards, the shortcuts and today's changes; while
/// shows are still to come the rest of them follow. Below that, what staff arranged in the admin keeps their order. A part
/// staff hid stays hidden ([admin] lists only what is visible).
List<String> homeOrder(List<String> admin, {required bool hasUpcoming}) {
  final head = [
    if (admin.contains('welcome')) 'welcome',
    'offline',
    'search',
    'nextUp',
    'shows',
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
    // the standard wording is translated; anything else staff wrote shows as written
    final tagline = tr((home?.tagline?.isNotEmpty ?? false) ? home!.tagline! : 'An epic tale\nof England');
    final greeting = tr((home?.greeting?.isNotEmpty ?? false) ? home!.greeting! : 'Welcome');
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

    // The next show: the guest's own pick when they have picked shows, else the next of the day.
    final mine = isToday ? nextPick(sessions, day.ids, ukNow()) : null;
    final next = mine ?? upcoming.firstOrNull;

    void go(String to) => context.push(to);

    Widget showList(List<Session> list) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GroupedList(rows: [for (final s in list) ShowRow(session: s, image: imageById[s.attractionId], onTap: () => go('/attraction/${s.attractionSlug}'))]),
        );

    Widget? section(String key) {
      switch (key) {
        case 'quick':
          const actions = [
            (label: 'Tickets', icon: Ph.ticket, to: '/tickets', tab: false),
            (label: 'Map', icon: Ph.mapTrifoldFill, to: '/map', tab: true),
            (label: 'Eat', icon: Ph.forkKnife, to: '/food', tab: true),
            (label: 'My day', icon: Ph.calendarPlus, to: '/plan', tab: false),
            (label: 'Essentials', icon: Icons.wc_rounded, to: '/essentials', tab: false),
            (label: 'Shuttle', icon: Ph.bus, to: '/shuttle', tab: false),
            (label: 'Access', icon: Ph.wheelchair, to: '/accessibility', tab: false),
            (label: 'Help', icon: Ph.headset, to: '/help', tab: false),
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
                        label: tr(a.label, ctx: 'shortcut'),
                        child: Column(children: [
                          Container(width: 50, height: 50, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(a.icon, color: c.link, size: 23)),
                          const SizedBox(height: 7),
                          // shrinks rather than being cut off when the phone's text is set large
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(a.label, ctx: 'shortcut'), maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.text)))),
                        ]),
                      ),
                    ),
                ]);
              }),
            ),
          );
        case 'search':
          return Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 0), child: SearchPill(placeholder: tr('Find everything here'), onTap: () => context.go('/search')));
        case 'offline':
          if (sync.online) return null;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
              child: Row(children: [
                Icon(Ph.wifiSlash, size: 19, color: c.sub),
                const SizedBox(width: 10),
                Expanded(child: Text(offlineNote(sync.lastSynced, DateTime.now())!, style: TextStyle(fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w600, color: c.sub))),
              ]),
            ),
          );
        case 'nextUp':
          if (next == null) return null;
          final startsIn = _start(next).difference(ukNow()).inMinutes;
          final attraction = (bundle?.attractions ?? const <Attraction>[]).where((a) => a.id == next.attractionId).firstOrNull;
          final leave = isToday ? leaveInfo(next, walkMinsToPoi(gps, attraction?.placeId, bundle?.pois ?? const []), ukNow()) : null;
          final crowd = crowdLabel(next.crowd);
          final countdown = startsIn <= 0 ? tr('On now') : durationText(startsIn);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Tap(
              onTap: () => go('/attraction/${next.attractionSlug}'),
              label: startsIn <= 0 ? tr('{name}, on now', args: {'name': next.attractionName}) : tr('{name}, in {time}', args: {'name': next.attractionName, 'time': countdown}),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Tokens.brand, borderRadius: BorderRadius.circular(Tokens.radiusCard), border: context.isDark ? Border.all(color: c.line) : null),
                child: Column(children: [
                  ShowArt(url: attraction == null ? null : showPicture(attraction), color: categoryColor[next.attractionCategory] ?? Tokens.brand, height: 160),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 13, 14, 15),
                    child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(startsIn <= 0 ? tr('HAPPENING NOW') : mine != null ? tr('YOUR NEXT SHOW') : tr('NEXT UP'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: Color(0xB3FFFFFF)))),
                        if (crowd != null && next.status != 'FULL') ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(999)),
                              child: Text(crowd, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                            ),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 5),
                      Text(next.attractionName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: Tokens.display, fontSize: 18, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white)),
                      const SizedBox(height: 3),
                      Text(startsIn <= 0 ? tr('Started at {time}', args: {'time': fmtTime(next.revisedStart ?? next.startTime)}) : tr('In {time} · {at}', args: {'time': countdown, 'at': fmtTime(next.revisedStart ?? next.startTime)}), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xCCFFFFFF))),
                      if (leave != null && startsIn > 0) ...[
                        const SizedBox(height: 7),
                        Row(children: [
                          Icon(Ph.personSimpleWalk, size: 17, color: leave.now ? Tokens.gold : const Color(0xE6FFFFFF)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${leave.text} · ${tr('{n} min walk', args: {'n': leave.walk})}',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: leave.now ? Tokens.gold : const Color(0xE6FFFFFF)),
                            ),
                          ),
                        ]),
                      ],
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Container(width: 42, height: 42, decoration: const BoxDecoration(color: Tokens.accent, shape: BoxShape.circle), child: const Icon(Ph.caretRight, color: Colors.white, size: 26)),
                    ]),
                  ),
                ]),
              ),
            ),
          );
        case 'shows':
          final shows = showOrder(bundle?.attractions ?? const [], sessions, reference);
          if (shows.isEmpty) return null;
          // the show in the big card above goes to the end of the row, so the same picture is not shown twice running
          final above = shows.indexWhere((a) => a.id == next?.attractionId);
          if (above >= 0) shows.add(shows.removeAt(above));
          // with nothing on today, say when the park next has shows
          final back = sessions.isEmpty && (bundle?.nextProgramDate?.compareTo(ukTodayStr()) ?? 0) > 0 ? bundle!.nextProgramDate : null;
          return Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SectionHeader(tr('Our shows'), action: tr('See All'), onAction: () => go('/shows')),
              if (back != null) Padding(padding: const EdgeInsets.fromLTRB(20, 3, 20, 0), child: Text(tr('Next show day: {day}', args: {'day': longDay(back)}), style: TextStyle(color: c.sub, fontSize: 13))),
              const SizedBox(height: 10),
              ShowCarousel(cards: [
                for (final a in shows) ShowCard(attraction: a, when: showWhen(sessions, a.id, reference), onTap: () => go('/attraction/${a.slug}')),
              ]),
            ]),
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
                if (bus != null) Expanded(child: _NowTile(icon: Ph.bus, label: tr('Next shuttle'), big: untilText(bus.minutes), sub: '${bus.stop} · ${bus.time}', onTap: () => go('/shuttle'))),
                if (bus != null && open > 0) const SizedBox(width: 12),
                if (open > 0) Expanded(child: _NowTile(icon: Ph.storefront, label: tr('Open now'), big: trn(open, '{n} place', '{n} places'), sub: tr('Food and shops'), onTap: () => context.go('/food'))),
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
          final opening = (home?.greetingSub?.isNotEmpty ?? false)
              ? home!.greetingSub!
              : hoursOpen != null
                  ? tr('Today, the park will be open from {from} to {to}', args: {'from': hoursOpen, 'to': hoursClose})
                  : tr('Plan your day at Kynren – The Storied Lands');
          final clock = ukNow();
          final rainNow = hourly(_weather).where((h) => h.at.hour == clock.hour).firstOrNull?.rain;
          // the welcome and the sky in one card, when the forecast is in and staff have the weather switched on
          if (temp != null && order.contains('info')) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: SkyCard(greeting: greeting, line: opening, temperature: temp.toDouble(), words: weatherWords(code?.toInt()), code: code?.toInt(), rain: rainNow, night: clock.hour < 7 || clock.hour >= 18),
            );
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(greeting, style: TextStyle(fontFamily: Tokens.display, fontSize: 21, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: c.text)),
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Tokens.ok, shape: BoxShape.circle)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(opening, style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub))),
              ]),
            ]),
          );
        case 'actions':
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: GroupedList(rows: [
              user != null
                  ? ThumbRow(image: showImage, icon: Ph.ticket, color: featureGradient['tickets']![1], title: tr('My tickets'), text: tr('Your QR codes and bookings, ready for the gate.'), onTap: () => go('/tickets'))
                  : ThumbRow(image: showImage, icon: Ph.user, color: Tokens.brand, title: tr('Your tickets'), text: tr('Sign in to bring your bookings into the app, with reminders before each show.'), onTap: () => go('/auth')),
              // the services list below has its own way to the food, so it is only offered here without that list
              if (!order.contains('services'))
                ThumbRow(image: foodImage, icon: Ph.forkKnife, color: featureGradient['restaurants']![0], title: onlineOrderingOpen ? tr('Order food') : tr('Eat and drink'), text: onlineOrderingOpen ? tr('Order ahead and collect without the queue.') : tr('See the menus, what is open now and the dietary choices.'), onTap: () => context.go('/food')),
            ]),
          );
        case 'services':
          Widget tile(String title, String text, String? image, Color color, IconData icon, VoidCallback onTap) =>
              ThumbRow(title: title, text: text, image: image, color: color, icon: icon, onTap: onTap);
          return Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Column(children: [
              SectionHeader(tr('Theme park services')),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GroupedList(rows: [
                  tile(tr('Shows'), upcoming.isNotEmpty ? tr('{n} coming up today', args: {'n': upcoming.length}) : tr('The full programme'), showImage, featureGradient['programme']![0], Ph.calendarBlank, () => go('/shows')),
                  tile(tr('Attractions'), tr('Find your way around'), attractionImage, Tokens.brand, Ph.mapPinFill, () => context.go('/map')),
                  tile(tr('Restaurants'), onlineOrderingOpen ? tr('Menus and order ahead') : tr('Menus and opening times'), foodImage, featureGradient['restaurants']![0], Ph.forkKnife, () => context.go('/food')),
                  tile(tr('Shops'), tr('Gifts and souvenirs'), shopImage, const Color(0xFF4B5D73), Ph.storefront, () => context.push('/shops')),
                ]),
              ),
            ]),
          );
        case 'visit':
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: GroupedList(indent: symbolIndent, rows: [
              ListLine(onTap: () => go('/plan'), leading: const ListSymbol(icon: Ph.calendarBlank), title: tr('Plan your perfect visit'), sub: tr('Pick the shows you don’t want to miss')),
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
                leading: const ListSymbol(icon: Ph.bell),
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
              SectionHeader(tr('Today’s changes')),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GroupedList(indent: symbolIndent, rows: [
                  for (final s in alerts)
                    ListLine(
                      onTap: () => go('/attraction/${s.attractionSlug}'),
                      leading: ListSymbol(icon: Ph.warning, color: statusColor[s.status] ?? c.sub),
                      title: s.attractionName,
                      sub: '${s.status == 'CANCELLED' ? tr('Cancelled') : tr('Delayed to {time}', args: {'time': fmtTime(s.revisedStart ?? s.startTime)})}${s.note != null ? ' · ${s.note}' : ''}',
                    ),
                ]),
              ),
            ]),
          );
        case 'comingUp':
          return Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SectionHeader(tr('Coming up'), action: tr('See All'), onAction: () => go('/shows')),
              const SizedBox(height: 12),
              if (bundle == null)
                const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Column(children: [SkeletonRow(), SkeletonRow(), SkeletonRow()]))
              else if (upcoming.isEmpty)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(tr('No more shows today.'), style: TextStyle(color: c.sub, fontSize: 13)))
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
              SectionHeader(tr('Your favourites'), action: tr('See All'), onAction: () => go('/favorites')),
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
