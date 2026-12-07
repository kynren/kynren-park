import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/ui/show_cards.dart';
import 'package:storiedlands/ui/square_picture.dart';

Attraction show(String id, int order, {String? tagline, List<String> images = const [], String? hero}) =>
    Attraction.fromJson({'id': id, 'slug': id, 'name': 'Show $id', 'category': 'LAKE', 'sortOrder': order, 'tagline': tagline, 'images': images, 'heroImage': hero});

Session at(String show, String from, String to, {String status = 'SCHEDULED'}) => Session.fromJson({
      'id': '$show$from',
      'attractionId': show,
      'startTime': '2026-12-08T$from:00.000Z',
      'endTime': '2026-12-08T$to:00.000Z',
      'status': status,
      'attraction': {'id': show, 'slug': show, 'name': 'Show $show', 'category': 'LAKE'},
    });

void main() {
  final now = DateTime.parse('2026-12-08T12:00:00.000Z');

  test('a card says what the show is doing today', () {
    final day = [at('a', '10:00', '10:30'), at('b', '11:45', '12:15'), at('c', '14:30', '15:00'), at('d', '13:00', '13:30', status: 'CANCELLED')];
    expect(showWhen(day, 'a', now)?.text, 'Finished for today');
    expect(showWhen(day, 'b', now)?.text, 'On now');
    expect(showWhen(day, 'c', now)?.text, 'Next 14:30');
    expect(showWhen(day, 'd', now)?.text, 'Cancelled today');
    expect(showWhen(day, 'e', now), isNull); // not on today: nothing is claimed
  });

  test('the shows still to come lead, soonest first, then the others as the park lists them', () {
    final day = [at('a', '10:00', '10:30'), at('b', '15:00', '15:30'), at('c', '13:00', '13:30')];
    final shows = [show('d', 4), show('a', 1), show('b', 2), show('c', 3)];
    expect(showOrder(shows, day, now).map((a) => a.id), ['c', 'b', 'a', 'd']);
    expect(showOrder(shows, const [], now).map((a) => a.id), ['a', 'b', 'c', 'd']);
  });

  test('a gallery photograph is used before the featured picture', () {
    expect(showPicture(show('a', 1, images: ['photo.jpg'], hero: 'logo.png')), 'photo.jpg');
    expect(showPicture(show('a', 1, hero: 'logo.png')), 'logo.png');
    expect(showPicture(show('a', 1)), isNull);
  });

  test('a logo has a flat edge and a photograph does not', () {
    Uint8List picture(int Function(int x, int y) grey) {
      final b = Uint8List(40 * 40 * 4);
      for (var y = 0; y < 40; y++) {
        for (var x = 0; x < 40; x++) {
          final i = (y * 40 + x) * 4, v = grey(x, y);
          b.setAll(i, [v, v, v, 255]);
        }
      }
      return b;
    }

    final logo = picture((x, y) => x > 10 && x < 30 && y > 10 && y < 30 ? 255 : 0);
    expect(flatEdge(logo, 40, 40, edgeColorOf(logo, 40, 40)), isTrue);
    final photo = picture((x, y) => (x * 6 + y * 3) % 256);
    expect(flatEdge(photo, 40, 40, edgeColorOf(photo, 40, 40)), isFalse);
  });

  testWidgets('the cards name each show, say when it is next on and can be pressed', (tester) async {
    var pressed = '';
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Scaffold(
        body: ShowCarousel(cards: [
          ShowCard(attraction: show('a', 1, tagline: 'The worm rises'), when: (text: 'Next 14:30', mood: ShowMood.next), onTap: () => pressed = 'a'),
          ShowCard(attraction: show('b', 2), when: null, onTap: () => pressed = 'b'),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('Show a'), findsOneWidget);
    expect(find.text('The worm rises'), findsOneWidget);
    expect(find.text('Next 14:30'), findsOneWidget);
    await tester.tap(find.text('Show b'));
    expect(pressed, 'b');
  });
}
