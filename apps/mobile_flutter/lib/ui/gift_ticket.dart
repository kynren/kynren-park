import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/theme.dart';
import '../core/tickets.dart';
import 'controls.dart';
import 'grouped_list.dart';
import 'ph.dart';

/// What the guest is told after confirming an email with a code: bookings found, gifts collected, or both.
String foundText(int bookings, int gifts) {
  final found = [
    if (bookings > 0 || gifts == 0) bookings == 1 ? '1 booking' : '$bookings bookings',
    if (gifts > 0) gifts == 1 ? '1 gifted ticket' : '$gifts gifted tickets',
  ].join(' and ');
  return 'Added $found to your account. ${bookings + gifts == 1 && gifts == 1 ? 'It’s' : 'They’re'} on your Tickets tab.';
}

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
            Text(count == 1 ? 'A ticket is waiting for you' : '$count tickets are waiting for you', style: listTitleStyle(context)),
            const SizedBox(height: 2),
            Text('Confirm your email with a code to collect.', style: listSubStyle(context)),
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
            Padding(padding: const EdgeInsets.only(top: 4), child: GiftLine(t.giftedTo == null ? 'Gifted' : 'Gifted to ${t.giftedTo}')),
            if (t.giftedTo != null && !t.collected) Padding(padding: const EdgeInsets.only(top: 2), child: Text('Waiting for them to collect it', style: listSubStyle(context))),
            if (t.giftId != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: KButton('Take back', small: true, variant: ButtonVariant.soft, onPressed: () => confirmTakeBack(context, t, onTakeBack)),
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
      title: const Text('Take back this ticket?'),
      content: Text('It will leave ${t.giftedTo ?? 'their'}${t.giftedTo == null ? '' : '’s'} app and its QR code will return to yours.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Take back')),
      ],
    ),
  );
  if (yes != true) return;
  try {
    await run(t.giftId!);
    messenger.showSnackBar(const SnackBar(content: Text('The ticket is yours again')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(giftError(e))));
  }
}

/// The server's own words where it gave them (they are written for guests), otherwise a plain apology.
String giftError(Object e) {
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
      setState(() => _error = 'Enter their email address.');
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
          _error = giftError(e);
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
          Text('Gift Ticket', style: TextStyle(fontFamily: Tokens.display, fontSize: 21, fontWeight: FontWeight.w800, color: c.text)),
          const SizedBox(height: 4),
          Text([widget.ticket.title, what].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.sub)),
          const SizedBox(height: 12),
          Text('It moves to their app, and its QR code leaves yours until you take it back. They confirm their email with a code we send them.', style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub)),
          const SizedBox(height: 14),
          KTextField(hint: 'Their email address', controller: _email, keyboardType: TextInputType.emailAddress),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: const TextStyle(color: Tokens.danger, fontSize: 13.5, fontWeight: FontWeight.w600))),
          const SizedBox(height: 14),
          KButton('Gift Ticket', full: true, icon: Ph.gift, loading: _busy, onPressed: _send),
        ]),
      ),
    );
  }
}
