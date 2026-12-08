import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/screens/map/map_logic.dart';
import 'package:storiedlands/screens/map/map_widgets.dart';

void main() {
  test('markers are grouped into Soon, Shows, Food, Toilets and Services', () {
    expect(pills.map((p) => p.label), ['Soon', 'Shows', 'Food', 'Toilets', 'Services']);
    for (final kind in ['RESTROOM', 'BABY_CHANGING']) {
      expect(facilityGroup(kind), Cat.toilets);
    }
    for (final kind in ['FIRST_AID', 'SHOP', 'PARKING', 'INFO', 'ENTRANCE', 'SOMETHING_THE_PARK_ADDS']) {
      expect(facilityGroup(kind), Cat.services);
    }
  });

  testWidgets('all five fit across a small phone, long words included', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pressed = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Scaffold(
        body: MapGroups(groups: [
          for (final label in ['Bientôt', 'Spectacles', 'Restauration', 'Toilettes', 'Services'])
            (label: label, on: label == 'Spectacles', colour: Colors.teal, symbol: (colour) => Icon(Icons.wc_rounded, color: colour), onTap: () => pressed.add(label)),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    for (final label in ['Bientôt', 'Restauration', 'Services']) {
      final box = tester.getRect(find.text(label));
      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.right, lessThanOrEqualTo(320));
    }
    await tester.tap(find.text('Services'));
    expect(pressed, ['Services']);
  });
}
