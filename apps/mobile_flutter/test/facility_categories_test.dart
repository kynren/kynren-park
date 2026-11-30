import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/essentials.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/screens/map/map_logic.dart';

FacilityCategory _cat(String key, String label, {String emoji = '📍', String? color, bool visible = true, int order = 0}) =>
    FacilityCategory.fromJson({'key': key, 'label': label, 'emoji': emoji, 'color': color, 'visible': visible, 'sortOrder': order});

Poi _poi(String id, String type) => Poi.fromJson({'id': id, 'type': type, 'name': id, 'lat': 54.67, 'lng': -1.68});

void main() {
  tearDown(() => useFacilityCategories(const []));

  group('facility kinds on the map', () {
    test('without categories from the park, the standard ones are used, all shown', () {
      final kinds = facilityKinds(const []);
      expect(kinds.map((k) => k.key), containsAll(['RESTROOM', 'FIRST_AID', 'PARKING', 'INFO']));
      expect(kinds.firstWhere((k) => k.key == 'RESTROOM').label, 'Toilets');
      expect(kinds.every((k) => k.visible), isTrue);
    });

    test('the park\'s categories come in its order, with its names, symbols and colours', () {
      final kinds = facilityKinds([
        _cat('RESTROOM', 'Loos', emoji: '🚽', color: '#123456', order: 1),
        _cat('WATER_REFILL', 'Water refill', emoji: '🚰', color: '#2f6fbf', order: 0),
      ]);
      expect(kinds.map((k) => k.key), ['WATER_REFILL', 'RESTROOM']);
      expect(kinds[1].label, 'Loos');
      expect(kinds[1].emoji, '🚽');
      expect(kinds[1].color, 0xFF123456);
      expect(kinds[0].color, 0xFF2F6FBF);
    });

    test('a hidden category is marked hidden', () {
      final kinds = facilityKinds([_cat('PICNIC', 'Picnic', visible: false)]);
      expect(kinds.single.visible, isFalse);
    });

    test('a missing or odd colour falls back to the standard one, or grey', () {
      expect(facilityKinds([_cat('RESTROOM', 'Toilets', color: 'blue')]).single.color, 0xFF3A86C8);
      expect(facilityKinds([_cat('NEW_ONE', 'New')]).single.color, 0xFF6B6460);
      expect(parseHexColor('#ABCDEF'), 0xFFABCDEF);
      expect(parseHexColor('nope'), isNull);
    });
  });

  group('park essentials follow the park\'s categories', () {
    test('names and symbols set in the admin are used', () {
      useFacilityCategories([_cat('RESTROOM', 'Loos', emoji: '🚽'), _cat('WATER_REFILL', 'Water refill', emoji: '🚰')]);
      expect(facilityLabel('RESTROOM'), 'Loos');
      expect(facilityEmoji('RESTROOM'), '🚽');
      expect(facilityLabel('WATER_REFILL'), 'Water refill');
      expect(facilityEmoji('WATER_REFILL'), '🚰');
    });

    test('without categories the built-in names stay', () {
      expect(facilityLabel('RESTROOM'), 'Toilets');
      expect(facilityLabel('WATER_POINT'), 'Water point');
    });

    test('hidden categories are left out, and added ones follow the admin order', () {
      useFacilityCategories([
        _cat('PICNIC', 'Picnic', visible: false, order: 0),
        _cat('LOCKERS', 'Lockers', order: 5),
        _cat('WATER_REFILL', 'Water refill', order: 2),
      ]);
      final groups = essentialGroups([_poi('a', 'PICNIC'), _poi('b', 'LOCKERS'), _poi('c', 'WATER_REFILL'), _poi('d', 'RESTROOM')], null);
      expect(groups.map((g) => g.type), ['RESTROOM', 'WATER_REFILL', 'LOCKERS']);
      expect(groups[1].label, 'Water refill');
    });
  });

  test('the bundle reads the categories, and older data without them still loads', () {
    final withCats = Bundle.fromJson({'date': '2026-11-30', 'facilityCategories': [{'key': 'RESTROOM', 'label': 'Toilets', 'emoji': '🚻', 'color': '#3a86c8', 'visible': true, 'sortOrder': 0}]});
    expect(withCats.facilityCategories.single.label, 'Toilets');
    final old = Bundle.fromJson({'date': '2026-11-30'});
    expect(old.facilityCategories, isEmpty);
    expect(old.withSessions(const []).facilityCategories, isEmpty);
  });
}
