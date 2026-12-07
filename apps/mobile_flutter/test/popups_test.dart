import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/search_logic.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/ui/ph.dart';
import 'package:storiedlands/ui/popups.dart';

void main() {
  test('a kind of show is written with a capital', () {
    expect([for (final k in ['BIRDS', 'HORSE', 'LAKE', 'VIKINGS', 'MAZE', 'EVENING_SHOW']) categoryLine(k)], ['Birds', 'Horse', 'Lake', 'Vikings', 'Maze', 'Evening show']);
  });

  testWidgets('a notification arrives as a card whose button opens it and puts it away', (tester) async {
    var opened = 0;
    final messenger = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(MaterialApp(theme: buildTheme(false), scaffoldMessengerKey: messenger, home: const Scaffold(body: SizedBox.expand())));
    messenger.currentState!.showSnackBar(noticeSnackBar(title: 'Your order is ready', body: 'Collect from Pizza Shop when you’re ready.', onOpen: () => opened++));
    await tester.pumpAndSettle();
    expect(find.text('Your order is ready'), findsOneWidget);
    expect(find.byIcon(Ph.bell), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Your order is ready'), findsNothing);
  });

  testWidgets('a dialog puts the main choice first and answers with it', (tester) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => answer = await showDialog<bool>(
              context: context,
              builder: (ctx) => KDialog(
                icon: Ph.car,
                title: 'Forget your parking spot?',
                message: 'The car marker comes off the map.',
                primary: (label: 'Forget', onPressed: () => Navigator.pop(ctx, true)),
                others: [(label: 'Keep it', onPressed: () => Navigator.pop(ctx, false))],
              ),
            ),
            child: const Text('ask'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Forget')).dy, lessThan(tester.getTopLeft(find.text('Keep it')).dy));
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });
}
