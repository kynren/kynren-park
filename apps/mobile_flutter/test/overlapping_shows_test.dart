import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/programme_logic.dart';

Session show(String id, String start, String end, {bool canOverlap = false}) => Session.fromJson({
      'id': id,
      'attractionId': id,
      'startTime': '2026-12-03T$start:00.000Z',
      'endTime': '2026-12-03T$end:00.000Z',
      'attraction': {'name': 'Show $id', 'slug': id, 'category': 'OTHER', 'canOverlap': canOverlap},
    });

void main() {
  test('an overlapping show is never a clash, and the shows around it are still checked', () {
    final plan = planMyDay([show('birds', '11:00', '11:30'), show('maze', '11:10', '13:00', canOverlap: true), show('vikings', '11:20', '11:50')]);
    expect(plan.ordered.map((s) => s.id), ['birds', 'maze', 'vikings']);
    expect(plan.notes.single.first.id, 'birds');
    expect(plan.notes.single.second.id, 'vikings');
    expect(planMyDay([show('birds', '11:00', '11:30'), show('maze', '11:00', '11:30', canOverlap: true)]).notes, isEmpty);
  });

  test('the setting survives being stored and a live change', () {
    final s = show('maze', '11:00', '12:00', canOverlap: true);
    expect(Session.fromJson(s.toJson()).canOverlap, isTrue);
    expect(s.patched(status: 'DELAYED').canOverlap, isTrue);
    expect(show('birds', '11:00', '12:00').canOverlap, isFalse);
  });
}
