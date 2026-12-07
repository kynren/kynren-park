import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/theme.dart';
import '../core/tickets.dart';
import 'controls.dart';
import 'grouped_list.dart';
import 'ph.dart';
import '../l10n/tr.dart';

/// What the guest is told after confirming an email with a code: bookings found, gifts collected, or both.
String foundText(int bookings, int gifts) {
  if (gifts <= 0) {
    return trn(bookings, 'Added {n} booking to your account. They’re on your Tickets tab.', 'Added {n} bookings to your account. They’re on your Tickets tab.');
  }
  if (bookings <= 0) {
    return trn(gifts, 'Added {n} gifted ticket to your account. It’s on your Tickets tab.', 'Added {n} gifted tickets to your account. They’re on your Tickets tab.');
  }
  return tr('Added {bookings} and {gifts} to your account. They’re on your Tickets tab.', args: {
    'bookings': trn(bookings, '{n} booking', '{n} bookings'),
    'gifts': trn(gifts, '{n} gifted ticket', '{n} gifted tickets'),
  });
}

/// Who a ticket came from. The server says "a friend" for a giver with no name.
String giftedByText(String from) => from == 'a friend' ? tr('Gifted by a friend') : tr('Gifted by {name}', args: {'name': from});

String _what(TicketItem t) => [ticketDay(t.date), t.priceName].where((x) => x != null && x.isNotEmpty).join(' · ');

/// A small line with the present beside it: "Gifted by Jaden", "Gifted to Christine".
class GiftLine extends StatelessWidget {
  final String text;
  const GiftLine(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Ph.gift, size: 14, color: c.accent),
      const SizedBox(width: 5),
      Flexible(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c.accent))),
    ]);
  }
}

/// Someone has gifted the guest a ticket and they have not yet confirmed their address.
class GiftWaitingCard extends StatelessWidget {
  final int count;
  final VoidCallback onCollect;
  const GiftWaitingCard({super.key, required this.count, required this.onCollect});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return KCard(
      onTap: onCollect,
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        ListSymbol(icon: Ph.gift, color: c.accent),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(trn(count, 'A ticket is waiting for you', '{n} tickets are waiting for you'), style: listTitleStyle(context)),
            const SizedBox(height: 2),
            Text(tr('Confirm your email with a code to collect.'), style: listSubStyle(context)),
          ]),
        ),
        const SizedBox(width: 8),
        Icon(Ph.caretRight, color: c.placeholder, size: 20),
      ]),
    );
  }
}

/// The tickets the guest has gifted away, each with who has it and the way to take it back.
class GiftedList extends StatelessWidget {
  final List<TicketItem> tickets;
  final Future<void> Function(String giftId)? onTakeBack;
  const GiftedList({super.key, required this.tickets, this.onTakeBack});

  @override
  Widget build(BuildContext context) {
    return GroupedList(indent: symbolIndent, rows: [
      for (final t in tickets)
        ListLine(
          alignTop: true,
          chevron: false,
          leading: const ListSymbol(icon: Ph.ticket),
          title: t.title,
          sub: _what(t),
          lines: [
            Padding(padding: const EdgeInsets.only(top: 4), child: GiftLine(t.giftedTo == null ? tr('Gifted') : tr('Gifted to {name}', args: {'name': t.giftedTo}))),
            if (t.giftedTo != null && !t.collected) Padding(padding: const EdgeInsets.only(top: 2), child: Text(tr('Waiting for them to collect it'), style: listSubStyle(context))),
            if (t.giftId != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: KButton(tr('Take back'), small: true, variant: ButtonVariant.soft, onPressed: () => confirmTakeBack(context, t, onTakeBack)),
              ),
          ],
        ),
    ]);
  }
}

/// Asks before taking a gift back: it leaves the other person's app.
Future<void> confirmTakeBack(BuildContext context, TicketItem t, Future<void> Function(String giftId)? takeBack) async {
  final messenger = ScaffoldMessenger.of(context);
  final run = takeBack ?? context.read<TicketsState>().takeBack;
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Take back this ticket?')),
      content: Text(t.giftedTo == null ? tr('It will leave their app and its QR code will return to yours.') : tr('It will leave {name}’s app and its QR code will return to yours.', args: {'name': t.giftedTo})),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Take back'))),
      ],
    ),
  );
  if (yes != true) return;
  try {
    await run(t.giftId!);
    messenger.showSnackBar(SnackBar(content: Text(tr('The ticket is yours again'))));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(giftError(e))));
  }
}

/// The server's own words where it gave them (they are written for guests), otherwise a plain apology.
String giftError(Object e) => tr(_giftErrorEnglish(e));

String _giftErrorEnglish(Object e) {
  if (e is ApiError && e.status >= 400 && e.status < 500 && e.status != 401 && e.serverMessage != null) return e.serverMessage!;
  return 'That didn’t work. Check your connection and try again.';
}

/// The Gift Ticket sheet: whose email, and what will happen. Answers who it went to, or null if closed.
Future<String?> showGiftSheet(BuildContext context, TicketsState state, TicketItem ticket) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: context.ui.screen,
      builder: (_) => GiftSheet(ticket: ticket, onGift: (email) => state.gift(ticket, email)),
    );

class GiftSheet extends StatefulWidget {
  final TicketItem ticket;
  final Future<String> Function(String email) onGift;
  const GiftSheet({super.key, required this.ticket, required this.onGift});

  @override
  State<GiftSheet> createState() => _GiftSheetState();
}

class _GiftSheetState extends State<GiftSheet> {
  final _email = TextEditingController();
  String _error = '';
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(email)) {
      setState(() => _error = 'Enter their email address.'); // kept in English, translated where shown
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final to = await widget.onGift(email);
      if (mounted) Navigator.pop(context, to);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _giftErrorEnglish(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final what = _what(widget.ticket);
    return SafeArea(
      child: SingleChildScrollView(
        // clear of the keyboard while the email is typed
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Gift Ticket'), style: TextStyle(fontFamily: Tokens.display, fontSize: 21, fontWeight: FontWeight.w800, color: c.text)),
          const SizedBox(height: 4),
          Text([widget.ticket.title, what].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.sub)),
          const SizedBox(height: 12),
          Text(tr('It moves to their app, and its QR code leaves yours until you take it back. They confirm their email with a code we send them.'), style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub)),
          const SizedBox(height: 14),
          KTextField(hint: tr('Their email address'), controller: _email, keyboardType: TextInputType.emailAddress),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr(_error), style: const TextStyle(color: Tokens.danger, fontSize: 13.5, fontWeight: FontWeight.w600))),
          const SizedBox(height: 14),
          KButton(tr('Gift Ticket'), full: true, icon: Ph.gift, loading: _busy, onPressed: _send),
        ]),
      ),
    );
  }
}
