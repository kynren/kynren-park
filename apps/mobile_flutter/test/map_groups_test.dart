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

  Future<List<String>> pumpBar(WidgetTester tester, double width, List<String> labels) async {
    tester.view.physicalSize = Size(width, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pressed = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Scaffold(
        body: MapGroups(groups: [
          for (final label in labels)
            (label: label, on: label == labels[1], colour: Colors.teal, symbol: (colour) => Icon(Icons.wc_rounded, color: colour), onTap: () => pressed.add(label)),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    return pressed;
  }

  testWidgets('each symbol sits to the left of its name, and the five share a wide bar', (tester) async {
    await pumpBar(tester, 900, ['Soon', 'Shows', 'Food', 'Toilets', 'Services']);
    final icon = tester.getRect(find.byIcon(Icons.wc_rounded).first);
    final name = tester.getRect(find.text('Soon'));
    expect(icon.right, lessThan(name.left));
    expect((icon.center.dy - name.center.dy).abs(), lessThan(2));
    expect(tester.getRect(find.text('Services')).right, greaterThan(850));
  });

  testWidgets('on a small phone with long words the bar slides to the last one', (tester) async {
    final pressed = await pumpBar(tester, 320, ['Bientôt', 'Spectacles', 'Restauration', 'Toilettes', 'Services']);
    await tester.ensureVisible(find.text('Services'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Services')).right, lessThanOrEqualTo(320));
    await tester.tap(find.text('Services'));
    expect(pressed, ['Services']);
  });
}
