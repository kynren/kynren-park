import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/screens/map/map_logic.dart';

void main() {
  group('markerImage: which picture a map pin shows', () {
    test('uses the attraction picture when no pin picture was set', () {
      expect(markerImage(null, 'https://x/attraction.jpg'), 'https://x/attraction.jpg');
      expect(markerImage('', 'https://x/attraction.jpg'), 'https://x/attraction.jpg');
      expect(markerImage('   ', 'https://x/attraction.jpg'), 'https://x/attraction.jpg');
    });

    test('a picture an admin set on the pin wins over the attraction picture', () {
      expect(markerImage('https://x/pin.png', 'https://x/attraction.jpg'), 'https://x/pin.png');
    });

    test('uses the pin picture when the attraction has none', () {
      expect(markerImage('https://x/pin.png', null), 'https://x/pin.png');
    });

    test('no picture at all leaves the pin to draw its number or emoji', () {
      expect(markerImage(null, null), isNull);
      expect(markerImage('', ''), isNull);
    });
  });
}
