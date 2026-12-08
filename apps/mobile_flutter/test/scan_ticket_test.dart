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

  testWidgets('codes, numbers and references go to the park, and its answers are shown', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = TicketsState();
    final scanned = <String>[], confirmed = <(String, String)>[];
    var answer = () async => const ScanAnswer(added: true);
    var confirm = () async {};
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
                  confirm: (request, code) {
                    confirmed.add((request, code));
                    return confirm();
                  },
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
    expect(scanned, isEmpty);

    await tester.pumpWidget(app(true));
    await type('  bU52zRmw ');
    expect(scanned, ['bU52zRmw'], reason: 'sent as typed: references are case-sensitive');
    expect(find.text('Added to your tickets.'), findsOneWidget);
    await type('1234567890');
    expect(scanned.last, '1234567890');

    answer = () async => const ScanAnswer();
    await card.currentState!.add('a-long-qr-token-0123456789', scanned: true);
    await tester.pump();
    expect(find.text('That ticket is already in your tickets.'), findsOneWidget);

    const refusal = 'We can’t find a booking for that. Check it, or type the booking reference or ticket number instead.';
    answer = () async => throw ApiError(400, refusal);
    await card.currentState!.add('9999999999', scanned: true);
    await tester.pump();
    expect(find.text(refusal), findsOneWidget);

    // somebody else's booking: the box gives way to the code that was emailed to whoever booked
    answer = () async => const ScanAnswer(request: 'req-1', sentTo: 's•••@g•••.com');
    await card.currentState!.add('someone-elses-qr-token-123', scanned: true);
    await tester.pump();
    expect(find.text('Ask the person who booked'), findsOneWidget);
    expect(find.textContaining('s•••@g•••.com'), findsOneWidget);
    expect(find.text('Booking reference'), findsNothing);
    expect(find.text('Send a new code in 60s'), findsOneWidget);

    confirm = () async => throw ApiError(400, 'That code is not right.');
    await tester.enterText(find.byType(TextField), '111111');
    await tester.pump();
    await tester.tap(find.text('Add the tickets'));
    await tester.pump();
    expect(confirmed, [('req-1', '111111')]);
    expect(find.text('That code is not right.'), findsOneWidget);
    expect(find.text('Ask the person who booked'), findsOneWidget);

    confirm = () async {};
    await tester.enterText(find.byType(TextField), '222222');
    await tester.pump();
    await tester.tap(find.text('Add the tickets'));
    await tester.pumpAndSettle();
    expect(confirmed.last, ('req-1', '222222'));
    expect(find.text('Added to your tickets.'), findsOneWidget);
    expect(find.text('Booking reference'), findsOneWidget);
  });
}
