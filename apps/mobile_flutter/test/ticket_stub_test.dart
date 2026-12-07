import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/core/tickets.dart';
import 'package:storiedlands/ui/ticket_stub.dart';

TicketItem ticket(String title, {String? band, String? date}) => TicketItem(id: title, isPark: false, title: title, priceName: band, date: date, reference: 'R1', code: 'c');

void main() {
  test('a parking ticket is told apart, and a park ticket is not taken for one', () {
    expect(isParkingTicket(ticket('Car Parking - 4th of July', band: 'Green Car Park - DL14 7SB')), isTrue);
    expect(isParkingTicket(ticket('Weekend', band: 'Blue car park')), isTrue);
    expect(isParkingTicket(ticket('Park Day Ticket', band: 'Adult')), isFalse);
    expect(isParkingTicket(ticket('Complimentary', band: 'Complimentary Pass Night (Volunteer)')), isFalse);
  });

  testWidgets('the card shows the date on its stub, whose it is and its state, and opens', (tester) async {
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 340,
            child: TicketStub(ticket: ticket('Complimentary', band: 'Complimentary Pass Night (Volunteer)', date: '2026-07-04'), holder: 'Father', chip: (text: 'In 12 days', back: Colors.black, ink: Colors.white), onTap: () => opened++),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    for (final text in ['JUL', '4', '2026', 'Complimentary', 'Complimentary Pass Night (Volunteer)', 'Father', 'In 12 days']) {
      expect(find.text(text), findsOneWidget);
    }
    await tester.tap(find.text('Father'));
    expect(opened, 1);
  });

  testWidgets('a ticket with no date and a long name still fits', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(false),
      home: Scaffold(body: SizedBox(width: 280, child: TicketStub(ticket: ticket('A very long ticket name that goes on and on and on for a while'), holder: 'Someone with a very long name indeed', onTap: () {}))),
    ));
    expect(tester.takeException(), isNull);
  });
}
