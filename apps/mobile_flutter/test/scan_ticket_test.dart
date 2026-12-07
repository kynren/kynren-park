import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:storiedlands/core/api.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/core/tickets.dart';
import 'package:storiedlands/ui/add_booking_card.dart';
import 'package:storiedlands/ui/tap.dart';

void main() {
  test('a web address or a Wi-Fi code is not asked about', () {
    for (final yes in ['1234567890', 'BU52ZRMW', 'Zx9_fake-token-for-tests-0123456789abcdefgh']) {
      expect(couldBeTicketCode(yes), isTrue, reason: yes);
    }
    for (final no in ['hi', 'https://example.com/x', 'kynren://spot/poi/abc', 'WIFI:S:park;T:WPA;P:secret;;', 'www.example.com', 'two words']) {
      expect(couldBeTicketCode(no), isFalse, reason: no);
    }
  });

  testWidgets('scanned codes and ticket numbers go to the park, references are linked, and its answers are shown', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = TicketsState();
    final scanned = <String>[], linked = <String>[];
    var answer = () async => true;
    final card = GlobalKey<AddBookingCardState>();
    Widget app(bool signedIn) => ChangeNotifierProvider<TicketsState>.value(
          value: state,
          child: MaterialApp(
            theme: buildTheme(false),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AddBookingCard(
                  key: card,
                  signedIn: signedIn,
                  link: (r) async => linked.add(r),
                  scan: (code) {
                    scanned.add(code);
                    return answer();
                  },
                ),
              ),
            ),
          ),
        );
    final scanIcon = find.byWidgetPredicate((w) => w is Tap && w.label == 'Scan a ticket’s QR code');
    Future<void> type(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      await tester.tap(find.text('Add Booking'));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(app(false));
    expect(find.text('Can’t See a Booking?'), findsOneWidget);
    expect(scanIcon, findsOneWidget);
    await tester.tap(scanIcon);
    await tester.pump();
    expect(find.text('Sign in to add a booking.'), findsOneWidget);
    await type('BU52ZRMW');
    expect(linked, isEmpty);

    await tester.pumpWidget(app(true));
    await type('BU52ZRMW');
    expect(linked, ['BU52ZRMW']);
    expect(find.text('Added to your tickets.'), findsOneWidget);
    await type('1234567890');
    expect(scanned, ['1234567890']);

    answer = () async => false;
    await card.currentState!.add('a-long-qr-token-0123456789', scanned: true);
    await tester.pump();
    expect(find.text('That ticket is already in your tickets.'), findsOneWidget);

    const refusal = 'That ticket isn’t in a booking made with your email. If you bought it with another email, add it below, then scan again.';
    answer = () async => throw ApiError(400, refusal);
    await card.currentState!.add('9999999999', scanned: true);
    await tester.pump();
    expect(find.text(refusal), findsOneWidget);
  });
}
