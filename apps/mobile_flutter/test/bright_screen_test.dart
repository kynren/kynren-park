import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/ui/bright_screen.dart';
import 'package:storiedlands/ui/pass_card.dart';

void main() {
  testWidgets('the screen is turned up while a ticket code shows, and handed back after', (tester) async {
    final asked = <bool>[];
    setScreenFull = (full) async => asked.add(full);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, theme: buildTheme(false), home: const Scaffold(body: Text('Tickets'))));
    expect(asked, isEmpty);

    // the ticket page
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: SingleChildScrollView(child: PassCard(title: 'Park day', code: 'ABC123')))));
    await tester.pumpAndSettle();
    expect(asked, [true]);

    // another page over it: the code is out of sight
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Help'))));
    await tester.pumpAndSettle();
    expect(asked, [true, false]);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(asked, [true, false, true]);

    // full screen over the ticket page: stays up throughout, and comes down only when no code is left
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const BrightScreen(child: Scaffold(body: Text('Gate')))));
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(asked.last, true);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(asked.last, false);
  });
}
