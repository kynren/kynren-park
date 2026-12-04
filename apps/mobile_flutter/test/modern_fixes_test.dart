import 'dart:typed_data';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:storiedlands/core/format.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/programme_logic.dart';
import 'package:storiedlands/core/sync.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/screens/home_screen.dart';
import 'package:storiedlands/ui/cover.dart';
import 'package:storiedlands/ui/feature_tile.dart';
import 'package:storiedlands/ui/flat_art.dart';
import 'package:storiedlands/ui/next_day.dart';
import 'package:storiedlands/ui/restaurant_card.dart';
import 'package:storiedlands/ui/thumb_row.dart';

const _green = [76, 107, 51, 255], _black = [0, 0, 0, 255], _white = [255, 255, 255, 255], _clear = [0, 0, 0, 0];

/// A 64 x 40 picture whose pixels come from [at].
Uint8List _picture(List<int> Function(int x, int y) at, {int w = 64, int h = 40}) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      out.setAll((y * w + x) * 4, at(x, y));
    }
  }
  return out;
}

Attraction _show(String id, String name, int order, {String category = 'VIKINGS'}) =>
    Attraction.fromJson({'id': id, 'slug': id, 'name': name, 'category': category, 'synopsis': 'x', 'durationMins': 20, 'sortOrder': order});

Session _time(String id, String show, String start, {String status = 'SCHEDULED'}) => Session.fromJson({
      'id': id,
      'attractionId': show,
      'startTime': '2026-12-04T$start:00.000Z',
      'endTime': '2026-12-04T23:00:00.000Z',
      'status': status,
      'attraction': {'id': show, 'slug': show, 'name': show, 'category': 'VIKINGS'},
    });

Widget _host(Widget child) => MaterialApp(theme: buildTheme(false), home: Scaffold(body: SingleChildScrollView(child: child)));

void main() {
  group('telling a logo from a photo by its border', () {
    test('a logo on one colour gives that colour, however it is shaped inside', () {
      final logo = _picture((x, y) => x > 8 && x < 56 && y > 8 && y < 32 ? _white : _green);
      expect(flatBackdrop(logo, 64, 40), const Color(0xFF4C6B33));
    });

    test('a round badge that touches the sides but leaves the corners clean is a logo too', () {
      final badge = _picture((x, y) => (x - 31.5) * (x - 31.5) + (y - 31.5) * (y - 31.5) < 32.5 * 32.5 ? _white : _black, w: 64, h: 64);
      expect(flatBackdrop(badge, 64, 64), const Color(0xFF000000));
    });

    test('a picture on nothing is artwork', () {
      expect(flatBackdrop(_picture((x, y) => x > 20 && x < 40 && y > 8 && y < 32 ? _white : _clear), 64, 40)?.a, 0);
    });

    test('a photo is neither, even with a dark sky above', () {
      expect(flatBackdrop(_picture((x, y) => [(x * 4) % 256, (y * 6) % 256, (x + y) % 256, 255]), 64, 40), isNull);
      expect(flatBackdrop(_picture((x, y) => y < 22 ? _black : [90 + x * 2, 60 + y, 40, 255]), 64, 40), isNull);
    });

    testWidgets('a logo picture is read and recognised, from the file as the app loads it', (tester) async {
      // 64 x 40: white lettering block on the Lost Feather's green
      const logo = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAEAAAAAoCAIAAADBrGu+AAAAR0lEQVR42u3XQQ0AMAgEQTzVBk7w/249ED6kc1kD87zIOqsLAAAAAAAAAACAdndiAAAAAAAAAAAAAH8CHBoAAAAAAACAzYAHTmvwQYv6jPIAAAAASUVORK5CYII=';
      await tester.runAsync(() async => expect(await lookAtPicture(logo), const Color(0xFF4C6B33)));
    });

    test('something too small to judge is left alone', () {
      expect(flatBackdrop(_picture((x, y) => _black, w: 1, h: 1), 1, 1), isNull);
    });
  });

  test('the next day reads as a day, and says when it is tomorrow', () {
    expect(dayHeading('2026-12-04', '2026-12-03'), 'Tomorrow · Friday 4 December');
    expect(dayHeading('2026-12-08', '2026-12-03'), 'Tuesday 8 December');
    expect(shortDay('2026-12-03'), 'Thu 3 Dec');
  });

  group('after today’s shows', () {
    testWidgets('the next day’s shows are listed soonest first with their times, and a time can be added', (tester) async {
      final added = <String>[];
      await tester.pumpWidget(_host(NextDayProgramme(
        date: '2026-12-04',
        today: '2026-12-03',
        hadShowsToday: true,
        attractions: [_show('night', 'Evening Show', 0, category: 'EVENING_SHOW'), _show('b', 'Second', 2), _show('a', 'First', 1)],
        onCalendar: (s) => added.add(s.id),
        load: (_) async => [_time('n', 'night', '19:00'), _time('b1', 'b', '12:00'), _time('a2', 'a', '14:00'), _time('a1', 'a', '10:00'), _time('b2', 'b', '15:00', status: 'CANCELLED')],
      )));
      await tester.pump();
      expect(find.text('That’s all for today'), findsOneWidget);
      expect(find.text('Tomorrow · Friday 4 December'), findsOneWidget);
      final y = [for (final n in ['First', 'Second', 'Evening Show']) tester.getTopLeft(find.text(n)).dy];
      expect(y[0] < y[1] && y[1] < y[2], isTrue);
      expect(tester.getTopLeft(find.text('10:00')).dx < tester.getTopLeft(find.text('14:00')).dx, isTrue);
      expect(find.text('15:00 cancelled'), findsOneWidget);
      await tester.tap(find.text('10:00'));
      expect(added, ['a1']);
    });

    testWidgets('with no connection it says so and can try again', (tester) async {
      var tries = 0;
      await tester.pumpWidget(_host(NextDayProgramme(
        date: '2026-12-08',
        today: '2026-12-03',
        hadShowsToday: false,
        attractions: [_show('a', 'First', 1)],
        onCalendar: (_) {},
        load: (_) async => ++tries == 1 ? throw Exception('offline') : [_time('a1', 'a', '10:00')],
      )));
      await tester.pump();
      expect(find.text('No shows today'), findsOneWidget);
      expect(find.text('Tuesday 8 December'), findsOneWidget);
      expect(find.textContaining('couldn’t be loaded'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(find.text('10:00'), findsOneWidget);
    });
  });

  group('upcoming shows at the top', () {
    final now = DateTime.utc(2026, 12, 4, 12, 0);
    Session at(String id, String start, String end, {String status = 'SCHEDULED'}) => Session.fromJson({
          'id': id,
          'attractionId': id,
          'startTime': '2026-12-04T$start:00.000Z',
          'endTime': '2026-12-04T$end:00.000Z',
          'status': status,
          'attraction': {'id': id, 'slug': id, 'name': id, 'category': 'VIKINGS'},
        });

    test('the programme puts what is on now first, then what starts soonest, and cancelled last', () {
      final shows = {
        'evening': [at('evening', '19:00', '20:00')],
        'off': [at('off', '12:10', '12:40', status: 'CANCELLED')],
        'soon': [at('soon', '12:30', '13:00'), at('soon', '16:00', '16:30')],
        'on': [at('on', '11:45', '12:15')],
        'later': [at('later', '14:00', '14:30')],
      };
      expect(soonestFirst(shows.keys.toList(), (id) => shows[id]!, now), ['on', 'soon', 'later', 'evening', 'off']);
    });

    test('Home leads with the greeting, then the next show, and the shows to come while there are any', () {
      const admin = ['actions', 'welcome', 'info', 'services', 'alerts', 'comingUp', 'favourites'];
      expect(homeOrder([...admin], hasUpcoming: true), ['welcome', 'offline', 'search', 'nextUp', 'quick', 'alerts', 'comingUp', 'rightNow', 'today', 'actions', 'info', 'services', 'favourites']);
      expect(homeOrder([...admin], hasUpcoming: false), ['welcome', 'offline', 'search', 'nextUp', 'quick', 'alerts', 'rightNow', 'today', 'actions', 'info', 'services', 'comingUp', 'favourites']);
      expect(homeOrder(['services'], hasUpcoming: true), ['offline', 'search', 'nextUp', 'quick', 'rightNow', 'today', 'services'], reason: 'a section staff hid stays hidden');
    });
  });

  group('Home’s small cards', () {
    test('the weather is said in words', () {
      expect(weatherWords(0), 'Clear');
      expect(weatherWords(63), 'Rain');
      expect(weatherWords(81), 'Showers');
      expect(weatherWords(null), 'In the park');
    });

    testWidgets('a tile opens its page, and one with nothing to open is not a button', (tester) async {
      var opened = 0;
      await tester.pumpWidget(_host(Column(children: [
        FeatureTile(color: Tokens.accent, icon: CupertinoIcons.headphones, title: 'Need help?', sub: 'Staff and first aid', onTap: () => opened++),
        const FeatureTile(compact: true, color: Tokens.gold, emoji: '☀️', title: '1°C', sub: 'Clear'),
      ])));
      await tester.tap(find.text('Need help?'));
      await tester.tap(find.text('1°C'));
      expect(opened, 1);
      expect(find.byIcon(CupertinoIcons.chevron_forward), findsOneWidget);
    });
  });

  group('rows with a small picture', () {
    testWidgets('a row is short with a picture or without, and both squares are the same size', (tester) async {
      const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
      ThumbRow row(String title, String? image) => ThumbRow(title: title, text: 'x', image: image, color: Tokens.brand, icon: CupertinoIcons.bag_fill, onTap: () {});
      await tester.pumpWidget(_host(Column(children: [row('Shops', null), row('Shows', png)])));
      for (final r in find.byType(ThumbRow).evaluate()) {
        expect(r.size!.height, lessThan(90));
      }
      expect(tester.getSize(find.byType(IconSquare)), const Size(thumbSize, thumbSize));
      expect(tester.getSize(find.byType(Cover)), const Size(thumbSize, thumbSize));
    });

    testWidgets('a restaurant without a picture gets a short card', (tester) async {
      final r = Restaurant.fromJson({'id': 'r', 'slug': 'r', 'name': 'Fire Bar'});
      await tester.pumpWidget(ChangeNotifierProvider<SyncState>(
        create: (_) => SyncState()..loading = false,
        child: _host(RestaurantCard(r: r, faved: false, onFav: () {})),
      ));
      expect(find.text('Fire Bar'), findsOneWidget);
      expect(tester.getSize(find.byType(RestaurantCard)).height, lessThan(170));
    });
  });
}
