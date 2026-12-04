import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/ui/dish_picture.dart';

void main() {
  test('a dish keeps the picture staff gave it, and has none otherwise', () {
    expect(MenuItem.fromJson({'id': 'm', 'name': 'Pie', 'priceCents': 900, 'image': 'https://example.test/pie.jpg'}).image, 'https://example.test/pie.jpg');
    expect(MenuItem.fromJson({'id': 'm', 'name': 'Pie', 'priceCents': 900, 'image': null}).image, isNull);
    expect(MenuItem.fromJson({'id': 'm', 'name': 'Pie', 'priceCents': 900, 'image': ''}).image, isNull);
  });

  testWidgets('a dish picture opens larger and closes again', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(false), home: const Scaffold(body: Center(child: DishPicture(url: 'broken', name: 'Pie')))));
    await tester.tap(find.byType(DishPicture));
    await tester.pumpAndSettle();
    expect(find.text('Pie'), findsOneWidget);
    await tester.tap(find.text('Pie'));
    await tester.pumpAndSettle();
    expect(find.text('Pie'), findsNothing);
  });
}
