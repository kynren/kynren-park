import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/essentials.dart';
import 'package:storiedlands/core/location.dart';
import 'package:storiedlands/core/park_geo.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/sections.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/screens/map/map_logic.dart';
import 'package:storiedlands/ui/inside_list.dart';

Bundle bundle() => Bundle.fromJson({
      'date': '2026-12-03',
      'pois': [
        {'id': 'fruma', 'type': 'AREA', 'name': 'Fruma', 'lat': 54.671, 'lng': -1.679, 'description': 'The heart of the park.'},
        {'id': 'own', 'type': 'RESTAURANT', 'name': 'Feast', 'lat': 54.672, 'lng': -1.678},
      ],
      'restaurants': [
        {'id': 'r2', 'slug': 'pizza', 'name': 'Pizza shop', 'description': 'Wood-fired pizza. Eat in or take away.', 'insidePoiId': 'fruma', 'openingHours': '00:00–23:59'},
        {'id': 'r1', 'slug': 'ice', 'name': 'Ice cream', 'insidePoiId': 'fruma'},
        {'id': 'r3', 'slug': 'feast', 'name': 'Feast', 'poiId': 'own'},
      ],
      'shops': [
        {'id': 's1', 'slug': 'gifts', 'name': 'Gift hut', 'category': 'Gifts', 'insidePoiId': 'fruma'},
      ],
      'attractions': [
        {'id': 'a1', 'slug': 'play', 'name': 'Neolithic Play Park', 'category': 'OTHER', 'insidePoiId': 'fruma'},
      ],
    });

void main() {
  test('a section lists its food, shops and things to do, and counts them', () {
    final b = bundle();
    final inside = placesInside(b, 'fruma', 12 * 60);
    // the open one leads; the rest, with no hours given, keep food, shops, things to do
    expect(inside.map((p) => p.name), ['Pizza shop', 'Ice cream', 'Gift hut', 'Neolithic Play Park']);
    expect(inside.map((p) => p.emoji), ['🍕', '🍦', '🛍️', '🛝']);
    expect(inside[0].line, 'Wood-fired pizza.');
    expect(inside[0].state!.isOpen, isTrue);
    expect(inside[1].state, isNull); // hours not given: nothing is claimed
    expect(inside[0].route, '/restaurant/pizza');
    expect(insideCount(b, 'fruma'), '4 places inside');
    expect(insideCount(b, 'own'), isNull);
    expect(sectionIds(b), {'fruma'});
  });

  test('inside a section the open places come first, then those opening later, then those finished', () {
    Map<String, Object?> place(String name, String hours) => {'id': name, 'slug': name, 'name': name, 'insidePoiId': 'fruma', 'openingHours': hours};
    final b = Bundle.fromJson({
      'date': '2026-12-08',
      'restaurants': [place('finished', '08:00–10:00'), place('later', '13:00–18:00'), place('waffles', '10:30–18:00'), place('coffee', '10:30–18:00')],
      'shops': [place('gifts', '10:00–18:00')],
    });
    // open ones keep the order they came in, food before shops, not by name
    expect(placesInside(b, 'fruma', 12 * 60).map((p) => p.name), ['waffles', 'coffee', 'gifts', 'later', 'finished']);
  });

  test('a place inside a section uses the section for the map, the walk and its label', () {
    final b = bundle();
    expect(mapTargetOf(b, 'r2'), 'fruma');
    expect(mapTargetOf(b, 's1'), 'fruma');
    expect(mapTargetOf(b, 'a1'), 'fruma');
    expect(mapTargetOf(b, 'r3'), 'r3'); // its own pin: shown as itself
    expect(mapTargetOf(b, 'fruma'), 'fruma');
    expect(inSection(b, 'fruma'), 'In Fruma');
    expect(inSection(b, null), isNull);
    final pizza = b.restaurants.first;
    expect(pizza.poiId, isNull); // no pin of its own, so the map draws none
    expect(pizza.placeId, 'fruma');
    final here = groundOfMapFrame(const Geo(54.6712, -1.6791));
    expect(walkMinsToPoi(here, pizza.placeId, b.pois), isNotNull);
    expect(facilityLabel('AREA'), 'Park section');
  });

  testWidgets('the list under a section names each place', (tester) async {
    final b = bundle();
    await tester.pumpWidget(MaterialApp(theme: buildTheme(false), home: Scaffold(body: SingleChildScrollView(child: InsideList(bundle: b, section: b.pois.first)))));
    expect(find.text('INSIDE FRUMA'), findsOneWidget);
    expect(find.text('Pizza shop'), findsOneWidget);
    expect(find.text('Neolithic Play Park'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(false), home: Scaffold(body: InsideList(bundle: b, section: b.pois.last))));
    expect(find.textContaining('INSIDE'), findsNothing);
  });
}
