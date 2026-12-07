import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/api.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/core/ticket_share.dart';
import 'package:storiedlands/core/tickets.dart';
import 'package:storiedlands/ui/gift_ticket.dart';

// what /smeetz/my-orders answers: the booker's order with one ticket gifted away, and a ticket gifted to them
const _orders = [
  {
    'reference': 'AB12',
    'source': 'email',
    'order': {
      'nights': ['2099-09-12'],
      'lines': [
        {
          'kind': 'TICKET', 'name': 'Day Ticket', 'priceName': 'Adult',
          'tickets': [
            {'barcode': 'BC1', 'qr': 'qr-1', 'status': 'VALID', 'night': '2099-09-12'},
            {'barcode': null, 'qr': null, 'status': 'VALID', 'night': '2099-09-12', 'gift': {'id': 'g1', 'to': 'Christine', 'claimed': false}},
          ],
        },
      ],
    },
  },
  {
    'reference': 'gift-g9',
    'source': 'gift',
    'gift': {'from': 'Jaden'},
    'order': {
      'nights': ['2099-09-12'],
      'lines': [
        {'kind': 'TICKET', 'name': 'Day Ticket', 'priceName': 'Child', 'tickets': [{'barcode': 'BC9', 'qr': 'qr-9', 'status': 'VALID', 'night': '2099-09-12'}]},
      ],
    },
  },
];

Widget _host(Widget child) => MaterialApp(theme: buildTheme(false), home: Scaffold(body: SingleChildScrollView(child: child)));

void main() {
  test('a gifted ticket has no code; a received one says who from and carries no booking reference', () {
    final all = ticketsFromBookings(_orders);
    expect(all.length, 3);
    final mine = all.firstWhere((t) => t.id == 'BC1');
    expect((mine.canGift, mine.given, mine.giftedBy), (true, false, null));
    final away = all.firstWhere((t) => t.given);
    expect((away.code, away.giftedTo, away.giftId, away.collected, away.canGift), ('', 'Christine', 'g1', false, false));
    final got = all.firstWhere((t) => t.id == 'BC9');
    expect((got.code, got.giftedBy, got.canGift, got.bookingRef), ('qr-9', 'Jaden', false, ''));
    expect(ticketShareText(got), isNot(contains('gift-g9')));
    expect(ticketIcs(got), isNot(contains('gift-g9')));
    // it all survives being kept on the phone
    final kept = TicketItem.fromJson(away.toJson());
    expect((kept.given, kept.giftedTo, kept.giftId), (true, 'Christine', 'g1'));
  });

  test('what was found with a code is said plainly', () {
    expect(foundText(1, 0), 'Added 1 booking to your account. They’re on your Tickets tab.');
    expect(foundText(0, 1), 'Added 1 gifted ticket to your account. It’s on your Tickets tab.');
    expect(foundText(2, 3), 'Added 2 bookings and 3 gifted tickets to your account. They’re on your Tickets tab.');
    expect(foundText(0, 0), 'Added 0 bookings to your account. They’re on your Tickets tab.');
  });

  testWidgets('the Gift Ticket sheet checks the email, shows the server’s reason, and answers who it went to', (tester) async {
    final ticket = ticketsFromBookings(_orders).firstWhere((t) => t.id == 'BC1');
    final asked = <String>[];
    var refuse = true;
    String? result;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              builder: (_) => GiftSheet(ticket: ticket, onGift: (email) async {
                asked.add(email);
                if (refuse) throw ApiError(400, 'That is your own email address.');
                return 'Christine';
              }),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gift Ticket').last);
    await tester.pump();
    expect(find.text('Enter their email address.'), findsOneWidget);
    expect(asked, isEmpty);

    await tester.enterText(find.byType(TextField), 'me@example.com ');
    await tester.tap(find.text('Gift Ticket').last);
    await tester.pumpAndSettle();
    expect(find.text('That is your own email address.'), findsOneWidget);

    refuse = false;
    await tester.enterText(find.byType(TextField), 'christine@example.com');
    await tester.tap(find.text('Gift Ticket').last);
    await tester.pumpAndSettle();
    expect(asked, ['me@example.com', 'christine@example.com']);
    expect(result, 'Christine');
  });

  testWidgets('a gifted ticket is listed with who has it, and taking it back asks first', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final away = ticketsFromBookings(_orders).where((t) => t.given).toList();
    final taken = <String>[];
    await tester.pumpWidget(_host(GiftedList(tickets: away, onTakeBack: (id) async => taken.add(id))));
    expect(find.text('Gifted to Christine'), findsOneWidget);
    expect(find.text('Waiting for them to collect it'), findsOneWidget);
    await tester.tap(find.text('Take back'));
    await tester.pumpAndSettle();
    expect(find.text('Take back this ticket?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(taken, isEmpty);
    await tester.tap(find.text('Take back'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.text('Take back')));
    await tester.pumpAndSettle();
    expect(taken, ['g1']);
    expect(find.text('The ticket is yours again'), findsOneWidget);
  });
}
