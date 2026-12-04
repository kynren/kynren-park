import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/format.dart';

void main() {
  test('messages are cut into the park’s days, newest first', () {
    final sent = [
      '2026-12-04T14:00:00.000Z',
      '2026-12-04T09:00:00.000Z',
      '2026-12-03T18:30:00.000Z',
      '2026-11-30T12:00:00.000Z',
    ].map(DateTime.parse).toList();
    final days = byDay(sent, (d) => d);
    expect([for (final d in days) d.day], ['2026-12-04', '2026-12-03', '2026-11-30']);
    expect([for (final d in days) d.items.length], [2, 1, 1]);
  });

  test('a message sent just before midnight in summer belongs to the next day in the park', () {
    expect(ukDayOf(DateTime.parse('2026-07-10T23:30:00.000Z')), '2026-07-11', reason: 'British Summer Time');
    expect(ukDayOf(DateTime.parse('2026-12-10T23:30:00.000Z')), '2026-12-10');
  });

  test('the heading says today and yesterday, then the date, with the year once it is an older one', () {
    expect(sentHeading('2026-12-04', '2026-12-04'), 'Today');
    expect(sentHeading('2026-12-03', '2026-12-04'), 'Yesterday');
    expect(sentHeading('2026-11-30', '2026-12-04'), 'Monday 30 November');
    expect(sentHeading('2025-11-30', '2026-12-04'), 'Sunday 30 November 2025');
    expect(sentHeading('2026-12-31', '2027-01-01'), 'Yesterday');
  });
}
