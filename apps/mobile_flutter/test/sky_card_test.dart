import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/ui/sky_card.dart';

void main() {
  test('each kind of weather gets its own picture, and a clear night gets the moon', () {
    expect(skyOf(0), Sky.sun);
    expect(skyOf(1, night: true), Sky.moon);
    expect(skyOf(2), Sky.partly);
    expect(skyOf(3), Sky.cloud);
    expect(skyOf(45), Sky.fog);
    expect(skyOf(55), Sky.rain);
    expect(skyOf(81), Sky.rain);
    expect(skyOf(73), Sky.snow);
    expect(skyOf(86), Sky.snow);
    expect(skyOf(96), Sky.storm);
    expect(skyOf(null), Sky.cloud);
  });

  testWidgets('the card says the welcome, the opening line and the weather, with rain only when it is likely', (tester) async {
    tester.view.physicalSize = const Size(640, 1200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Widget card(int rain, {double scale = 1}) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(body: ListView(children: [SkyCard(greeting: 'Welcome', line: 'Today, the park will be open from 10:00 to 16:45', temperature: 6.5, words: 'Partly cloudy', code: 2, rain: rain)])),
          ),
        );
    await tester.pumpWidget(card(10));
    expect(find.text('Welcome'), findsOneWidget);
    expect(find.text('7°'), findsOneWidget);
    expect(find.text('Partly cloudy'), findsOneWidget);
    expect(find.byType(SkyArt), findsOneWidget);
    await tester.pumpWidget(card(60));
    expect(find.text('Partly cloudy · 60%'), findsOneWidget);
    // a narrow phone with large text still fits
    await tester.pumpWidget(card(60, scale: 1.4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('every sky can be drawn', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Wrap(children: [for (final s in Sky.values) SkyArt(sky: s)])));
    expect(find.byType(SkyArt), findsNWidgets(Sky.values.length));
    expect(tester.takeException(), isNull);
  });
}
