import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/screens/map/map_logic.dart';

Pin pin(String id, double x, [double y = 0]) => Pin(id: id, x: x, y: y, kind: PinKind.facility, title: id);

List<List<String>> ids(List<Cluster> groups) => [for (final g in groups) [for (final p in g.pins) p.id]..sort()]..sort((a, b) => a.first.compareTo(b.first));

void main() {
  final pins = [pin('a', 100), pin('b', 110), pin('c', 125), pin('d', 400)];

  test('markers covering each other are gathered, and part as the map comes in', () {
    expect(ids(clusterPins(pins, 1)), [
      ['a', 'b', 'c'],
      ['d'],
    ]);
    // at seven times the size, a and b are 70 apart on screen: clear of each other
    expect(ids(clusterPins(pins, 7)), [
      ['a'],
      ['b'],
      ['c'],
      ['d'],
    ]);
  });

  test('what is left on the map never overlaps', () {
    final many = [for (var i = 0; i < 40; i++) pin('p$i', (i * 17) % 190.0, (i * 29) % 140.0)];
    final groups = clusterPins(many, 1);
    expect(groups.fold(0, (n, g) => n + g.pins.length), 40);
    for (var i = 0; i < groups.length; i++) {
      for (var j = i + 1; j < groups.length; j++) {
        final dx = groups[i].x - groups[j].x, dy = groups[i].y - groups[j].y;
        expect(dx * dx + dy * dy, greaterThanOrEqualTo(overlapPx * overlapPx - 0.001));
      }
    }
  });

  test('the chosen place is never gathered', () {
    expect(ids(clusterPins(pins, 1, alone: {'b'})), [
      ['a', 'c'],
      ['b'],
      ['d'],
    ]);
  });

  test('pressing a number brings the map close enough to part them all', () {
    final group = clusterPins(pins, 1).firstWhere((g) => g.pins.length == 3);
    final zoom = declusterZoom(group, 1, 12);
    expect(zoom, closeTo(overlapPx * 1.15 / 10, 0.001));
    expect(clusterPins(group.pins, zoom), hasLength(3));
    // never past the zoom where grouping stops
    expect(declusterZoom(group, 1, declusterScale), declusterScale);
    // two on the very same spot: as close as grouping goes, where each is shown
    expect(declusterZoom(Cluster(0, 0, [pin('x', 5), pin('y', 5)]), 1, declusterScale), declusterScale);
  });

  test('zoomed right in, markers on one spot stand side by side', () {
    final moved = sideBySide([pin('x', 5), pin('y', 5), pin('z', 300)], declusterScale);
    expect(moved.keys, unorderedEquals(['x', 'y']));
    expect(moved.values, unorderedEquals([-17, 17]));
  });
}
