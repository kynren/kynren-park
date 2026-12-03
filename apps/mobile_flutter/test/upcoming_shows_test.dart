import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/screens/home_screen.dart';

Session show(String id, String start, String end) => Session.fromJson({
      'id': id,
      'attractionId': id,
      'startTime': '2026-12-03T$start:00.000Z',
      'endTime': '2026-12-03T$end:00.000Z',
      'attraction': {'name': id, 'slug': id},
    });

void main() {
  // the park's programme of 3 December 2026
  final day = [
    show('g', '15:45', '16:45'), show('a', '10:00', '11:20'), show('b', '10:30', '10:50'), show('c', '11:30', '12:20'),
    show('d', '12:45', '13:55'), show('e', '13:55', '14:25'), show('f', '15:00', '15:30'), show('h', '16:00', '16:20'),
  ];
  DateTime at(String t) => DateTime.parse('2026-12-03T$t:00.000Z');

  test('coming up lists every show not yet finished, with no limit', () {
    expect(upcomingShows(day, at('09:00')).map((s) => s.id), ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']);
    expect(upcomingShows(day, at('11:45')).map((s) => s.id), ['c', 'd', 'e', 'f', 'g', 'h']); // two have finished, one is on now
    expect(upcomingShows(day, at('17:00')), isEmpty);
  });
}
