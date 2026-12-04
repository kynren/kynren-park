import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/screens/map/map_logic.dart';
import 'package:storiedlands/screens/map/section_fan.dart';

Bundle bundle() => Bundle.fromJson({
      'date': '2026-12-04',
      'pois': [
        {'id': 'fruma', 'type': 'AREA', 'name': 'Fruma', 'lat': 54.671, 'lng': -1.679},
      ],
      'restaurants': [
        {'id': 'r1', 'slug': 'ice', 'name': 'Ice Cream', 'insidePoiId': 'fruma'},
        {'id': 'r2', 'slug': 'pizza', 'name': 'Pizza Shop', 'cuisine': 'Pizza', 'insidePoiId': 'fruma'},
      ],
      'shops': [
        {'id': 's1', 'slug': 'gifts', 'name': 'Gift Hut', 'category': 'Gifts', 'insidePoiId': 'fruma'},
      ],
      'attractions': [
        {'id': 'a1', 'slug': 'play', 'name': 'Play Park', 'category': 'OTHER', 'insidePoiId': 'fruma'},
      ],
    });

const section = Pin(id: 'fruma', x: 400, y: 300, lat: 54.671, lng: -1.679, kind: PinKind.facility, title: 'Fruma', color: Color(0xFF2E7D5B));

void main() {
  test('markers around a section never sit on each other or on its pin, and fit across a phone', () {
    const ownPin = Rect.fromLTRB(-19, -46, 19, 0);
    for (var n = 1; n <= 15; n++) {
      final boxes = [for (final o in fanOffsets(n)) Rect.fromLTWH(o.dx - fanItemWidth / 2, o.dy - 23, fanItemWidth, 76)];
      expect(boxes, hasLength(n));
      for (var i = 0; i < n; i++) {
        expect(boxes[i].overlaps(ownPin), isFalse, reason: '$n places: marker $i covers the section pin');
        expect(boxes[i].left >= -180 && boxes[i].right <= 180, isTrue, reason: '$n places: marker $i is too far to the side');
        for (var j = i + 1; j < n; j++) {
          expect(boxes[i].overlaps(boxes[j]), isFalse, reason: '$n places: markers $i and $j overlap');
        }
      }
    }
  });

  test('each place inside gets a marker on the section spot that opens its own page', () {
    final pins = fanPins(bundle(), section, 12 * 60, const {});
    expect(pins.map((p) => p.title), ['Ice Cream', 'Pizza Shop', 'Gift Hut', 'Play Park']);
    expect(pins.map((p) => p.route), ['/restaurant/ice', '/restaurant/pizza', '/shop/gifts', '/attraction/play']);
    expect(pins.map((p) => p.kind), [PinKind.restaurant, PinKind.restaurant, PinKind.facility, PinKind.show]);
    expect(pins.map((p) => p.emoji), ['🍦', '🍕', '🛍️', '🛝']);
    expect(pins.every((p) => p.x == 400 && p.y == 300 && p.lat == 54.671 && p.spread != null), isTrue);
    expect(pins.last.attractionId, 'a1');
    expect(pins.first.subtitle, 'In Fruma');
  });

  testWidgets('the markers name each place and can be pressed', (tester) async {
    final pins = fanPins(bundle(), section, 12 * 60, const {});
    final half = SectionFan.half(pins);
    Pin? pressed;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Scaffold(body: Center(child: SizedBox(width: half.width * 2, height: half.height * 2, child: SectionFan(pins: pins, selectedId: null, onTap: (p) => pressed = p)))),
    ));
    await tester.pumpAndSettle();
    for (final name in ['Ice Cream', 'Pizza Shop', 'Gift Hut', 'Play Park']) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(find.text('Gift Hut'));
    expect(pressed?.id, 's1');
    await tester.tap(find.text('🍕'));
    expect(pressed?.id, 'r2');
  });

  testWidgets('the strip under an open section leads to its page and closes it', (tester) async {
    var about = 0, closed = 0;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(false), home: Scaffold(body: SectionBar(name: 'Fruma', count: 6, onAbout: () => about++, onClose: () => closed++))));
    expect(find.text('6 places inside'), findsOneWidget);
    await tester.tap(find.text('About'));
    await tester.tap(find.bySemanticsLabel('Close Fruma'));
    expect((about, closed), (1, 1));
  });
}
