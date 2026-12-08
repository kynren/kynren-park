import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/sections.dart';
import 'package:storiedlands/core/shop_logic.dart';
import 'package:storiedlands/l10n/tr.dart';

Bundle _bundle() => Bundle.fromJson({
      'date': '2026-12-07',
      'pois': [
        {'id': 'fruma', 'type': 'AREA', 'name': 'Fruma', 'lat': 54.671, 'lng': -1.679},
      ],
      'attractions': [
        {'id': 'a1', 'slug': 'lost-feather', 'name': 'The Lost Feather', 'category': 'BIRDS', 'tagline': 'Magnificent birds soar overhead', 'synopsis': 'Something staff wrote after the app was translated.'},
      ],
      'restaurants': [
        {'id': 'r1', 'slug': 'ice', 'name': 'Ice Cream', 'insidePoiId': 'fruma'},
      ],
      'shops': [
        {'id': 's1', 'slug': 'viking', 'name': 'Viking Shop', 'items': [{'id': 'i1', 'name': 'Viking Sword', 'priceCents': 1200}]},
      ],
      'sessions': [
        {'id': 'x', 'attractionId': 'a1', 'startTime': '2026-12-07T10:00:00.000Z', 'endTime': '2026-12-07T10:30:00.000Z', 'attraction': {'id': 'a1', 'slug': 'lost-feather', 'name': 'The Lost Feather', 'category': 'BIRDS'}},
      ],
    });

void main() {
  tearDown(() => setAppLanguage('en-GB'));

  test('the park’s words are read in the guest’s language; show names and anything new stay as written', () {
    final b = _bundle();
    expect(b.attractions.single.name, 'The Lost Feather');
    setAppLanguage('fr');
    final show = b.attractions.single;
    expect(show.name, 'The Lost Feather');
    expect(show.sourceName, 'The Lost Feather');
    expect(show.tagline, 'De magnifiques oiseaux planent au-dessus de vous');
    expect(show.synopsis, 'Something staff wrote after the app was translated.');
    expect(b.sessions.single.attractionName, 'The Lost Feather');
    // a map pin or heading carrying a show's name keeps it too
    for (final n in ['The Lost Feather', 'The Trusty Steed', 'Legend of the Wear', 'Land of the Vikings', 'Victorian Imaginariums', 'Kynren – An Epic Tale of England']) {
      expect(tr(n), n);
    }
    // what is kept on the phone and sent to the server stays English
    expect((b.sessions.single.toJson()['attraction'] as Map)['name'], 'The Lost Feather');
    expect(voiceFor(show.tagline!), 'fr-FR');
    expect(voiceFor(show.synopsis), 'en-GB', reason: 'English words are read by an English voice');
  });

  test('symbols and searches still work from either language', () {
    final b = _bundle();
    setAppLanguage('fr');
    expect(placesInside(b, 'fruma', 12 * 60).single.emoji, '🍦', reason: 'chosen from the English "Ice Cream"');
    expect(placesInside(b, 'fruma', 12 * 60).single.name, 'Glaces');
    for (final typed in ['sword', 'épée', 'epee viking']) {
      expect(findProducts(b.shops, typed).map((h) => h.product.name), ['Épée viking'], reason: typed);
    }
    expect(findShops(b.shops, 'boutique viking'), hasLength(1));
    expect(findShops(b.shops, 'viking shop'), hasLength(1));
  });
}
