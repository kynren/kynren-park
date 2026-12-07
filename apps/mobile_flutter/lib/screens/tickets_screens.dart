import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/auth.dart';
import '../core/calendar.dart';
import '../core/format.dart';
import '../core/sync.dart';
import '../core/theme.dart';
import '../core/ticket_share.dart';
import '../core/tickets.dart';
import '../ui/controls.dart';
import '../ui/gift_ticket.dart';
import '../ui/pass_card.dart';
import '../ui/reveal.dart';
import '../ui/screen.dart';
import '../ui/tap.dart';
import '../ui/wallet_button.dart';
import 'ticket_gate.dart';
import '../ui/ph.dart';
import '../l10n/tr.dart';

/// Loads the tickets for the signed-in guest when a ticket screen opens and when they sign in or out.
mixin _TicketsLoader<T extends StatefulWidget> on State<T> {
  String? _loadedFor = '';

  void ensureTickets(AuthUser? user) {
    if (_loadedFor == user?.id) return;
    _loadedFor = user?.id;
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? context.read<TicketsState>().load(user) : null);
  }
}

/// Asks what to call a ticket ("Mum", "Jack"): bookings often carry no holder name, and a name makes a family's tickets easy to tell apart.
Future<void> _editName(BuildContext context, TicketsState state, TicketItem t) async {
  final saved = await showDialog<String>(context: context, builder: (_) => _NameDialog(initial: state.labels[t.id] ?? ''));
  if (saved != null) await state.setLabel(t.id, saved);
}

/// The dialog owns its text box, so the box lives exactly as long as the dialog does (including while it fades away).
class _NameDialog extends StatefulWidget {
  final String initial;
  const _NameDialog({required this.initial});
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _ctl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Who is this ticket for?')),
        content: TextField(controller: _ctl, autofocus: true, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: InputDecoration(hintText: tr('For example Mum, or Jack'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          if (widget.initial.isNotEmpty) TextButton(onPressed: () => Navigator.pop(context, ''), child: Text(tr('Remove name'))),
          TextButton(onPressed: () => Navigator.pop(context, _ctl.text), child: Text(tr('Save'))),
        ],
      );
}

/// A warning above a ticket: already scanned (red), or for another day (amber).
class _NoticeBanner extends StatelessWidget {
  final TicketNotice notice;
  const _NoticeBanner(this.notice);

  @override
  Widget build(BuildContext context) {
    final colour = notice.serious ? const Color(0xFFB3261E) : const Color(0xFF8A5A00);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: colour.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: colour.withValues(alpha: 0.4))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(notice.serious ? Ph.warningCircle : Ph.info, size: 19, color: colour),
        const SizedBox(width: 10),
        Expanded(child: Text(notice.text, style: TextStyle(fontSize: 13.5, height: 19 / 13.5, fontWeight: FontWeight.w700, color: colour))),
      ]),
    );
  }
}

/// One ticket in the list: what it is, when, and whose; tapping opens the ticket itself.
class _TicketRow extends StatelessWidget {
  final TicketItem ticket;
  final String? holder;
  final VoidCallback onTap;
  const _TicketRow({required this.ticket, required this.holder, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final meta = [ticketDay(ticket.date), ticket.priceName, holder].where((x) => x != null && x.isNotEmpty).join(' · ');
    final used = ticketIsUsed(ticket);
    final days = ticketDaysAway(ticket.date);
    final soon = !used && days != null && days >= 0 && days <= 30;
    return KCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Container(width: 46, height: 46, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(Ph.ticket, color: c.link, size: 22)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ticket.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: 16, fontWeight: FontWeight.w700, height: 21 / 16, color: c.text)),
            if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 18 / 13, color: c.sub))),
            if (ticket.giftedBy != null) Padding(padding: const EdgeInsets.only(top: 4), child: GiftLine(giftedByText(ticket.giftedBy!))),
          ]),
        ),
        if (used) ...[
          const SizedBox(width: 8),
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(999)), child: Text(tr('Used', ctx: 'ticket status'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c.sub))),
        ] else if (soon) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: days == 0 ? c.primary : c.tint, borderRadius: BorderRadius.circular(999)),
            child: Text(ticketCountdown(days), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: days == 0 ? Colors.white : c.link)),
          ),
        ],
        const SizedBox(width: 8),
        Icon(Ph.caretRight, color: c.placeholder, size: 20),
      ]),
    );
  }
}

class TicketsScreen extends StatefulWidget {
  const TicketsScreen({super.key});
  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> with _TicketsLoader {
  final _ref = TextEditingController();
  bool _linking = false, _showPast = false;

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  Future<void> _link() async {
    final reference = _ref.text.trim();
    if (reference.isEmpty) return;
    final tickets = context.read<TicketsState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _linking = true);
    try {
      await linkBooking(reference);
      _ref.clear();
      await tickets.reload();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Couldn’t link that booking. Check the reference and try again.'))));
    }
    if (mounted) setState(() => _linking = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final auth = context.watch<AuthState>();
    final user = auth.user;
    final state = context.watch<TicketsState>();
    final tickets = state.tickets;
    ensureTickets(user);

    // Tickets for days still to come first (soonest first), then the ones whose day has passed (latest first).
    int when(TicketItem x) => x.date == null ? 0 : (DateTime.tryParse(x.date!)?.millisecondsSinceEpoch ?? 0);
    // Tickets with no date are not called upcoming: the park can't tell whether their night has gone, so they sit apart.
    final upcoming = tickets.where((x) => ticketHasDate(x) && !ticketIsOver(x)).toList()..sort((a, b) => when(a).compareTo(when(b)));
    final undated = tickets.where((x) => !ticketHasDate(x) && !ticketIsOver(x)).toList();
    final past = tickets.where(ticketIsOver).toList()..sort((a, b) => when(b).compareTo(when(a)));
    void open(TicketItem x) => context.push('/ticket/${Uri.encodeComponent(x.id)}');

    // Tickets for today that have not been used: the ones the guest is about to hold up at the gate.
    final today = tickets.where((x) => ticketDaysAway(x.date) == 0 && !ticketIsUsed(x)).toList();

    // A booking with several tickets gets a caption over its first one, so a family's tickets read as a set.
    Widget list(List<TicketItem> items, {bool reveal = false}) {
      final perBooking = <String, int>{};
      for (final x in items) {
        if (x.reference.isNotEmpty) perBooking[x.reference] = (perBooking[x.reference] ?? 0) + 1;
      }
      final captioned = <String>{};
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(children: [
          for (var i = 0; i < items.length; i++) ...[
            if ((perBooking[items[i].reference] ?? 0) > 1 && captioned.add(items[i].reference))
              Padding(
                padding: EdgeInsets.only(bottom: 8, top: i == 0 ? 0 : 4),
                child: Align(alignment: Alignment.centerLeft, child: Text(tr('BOOKING {ref} · {n} TICKETS', args: {'ref': items[i].reference, 'n': perBooking[items[i].reference]}), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: c.sub))),
              ),
            Padding(padding: const EdgeInsets.only(bottom: 12), child: reveal ? Reveal(index: i, child: _TicketRow(ticket: items[i], holder: state.holderFor(items[i]), onTap: () => open(items[i]))) : _TicketRow(ticket: items[i], holder: state.holderFor(items[i]), onTap: () => open(items[i]))),
          ],
        ]),
      );
    }

    return KScreen(
      title: tr('My Tickets'),
      subtitle: tr('Tap a ticket to show it at the gate'),
      page: 'tickets',
      back: false,
      padded: false,
      colors: featureGradient['tickets'],
      onRefresh: user == null ? null : () => context.read<TicketsState>().refresh(),
      children: [
        if (today.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: featureGradient['tickets']!), borderRadius: BorderRadius.circular(24)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('TODAY'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 2, color: Color(0xCCFFFFFF))),
                const SizedBox(height: 6),
                Text(today.length == 1 ? today.first.title : tr('{n} tickets for today', args: {'n': today.length}), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: Tokens.display, fontSize: 21, fontWeight: FontWeight.w800, height: 1.2, color: Colors.white)),
                const SizedBox(height: 14),
                Tap(
                  onTap: () => openGateMode(context, today, 0),
                  label: tr('Show today’s tickets at the gate'),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Ph.qrCode, color: featureGradient['tickets']![0], size: 20),
                      const SizedBox(width: 8),
                      Flexible(child: Text(tr('Show at the gate'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: featureGradient['tickets']![0]))),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, today.isNotEmpty ? 14 : 20, 20, 0),
          child: KCard(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(Ph.user, color: c.link, size: 20)),
              const SizedBox(width: 12),
              Expanded(child: Text(user != null ? ((user.name?.isNotEmpty ?? false) ? user.name! : (user.email ?? '')) : tr('Sign in to see your tickets.'), maxLines: 2, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: c.text))),
              Tap(
                onTap: user != null ? () => context.read<AuthState>().logout() : () => context.push('/auth'),
                child: Text(user != null ? tr('Sign out') : tr('Sign in'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.link)),
              ),
            ]),
          ),
        ),
        if (user != null && state.giftsWaiting > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: GiftWaitingCard(count: state.giftsWaiting, onCollect: () => context.push('/find-bookings?email=${Uri.encodeQueryComponent(state.giftsEmail ?? '')}')),
          ),
        if (tickets.isEmpty && state.given.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: KCard(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Container(width: 60, height: 60, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(Ph.ticket, color: c.link, size: 28)),
                const SizedBox(height: 12),
                Text(tr('No tickets on this device yet'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: c.text)),
                const SizedBox(height: 8),
                Text(tr('Once your bookings are added, your tickets appear here as a list, and each opens as a scannable QR code that works even with no signal — so entry is never blocked by patchy Wi-Fi.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 18 / 13, color: c.sub)),
              ]),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
            child: Row(children: [
              Icon(Ph.arrowCircleDownFill, size: 15, color: c.sub),
              const SizedBox(width: 6),
              Expanded(child: Text(state.updatedAt == null ? tr('Saved on this phone: opens without signal') : tr('Saved on this phone: opens without signal · updated {when}', args: {'when': fmtRelative(state.updatedAt)}), style: TextStyle(fontSize: 12, color: c.sub))),
            ]),
          ),
          if (upcoming.isNotEmpty) ...[
            const SizedBox(height: 26),
            SectionHeader(tr('Upcoming · {n}', args: {'n': upcoming.length})),
            const SizedBox(height: 12),
            list(upcoming, reveal: true),
          ],
          if (undated.isNotEmpty) ...[
            const SizedBox(height: 26),
            SectionHeader(tr('Date not confirmed · {n}', args: {'n': undated.length})),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
              child: Text(tr('The booking system hasn’t given a night for these. Check the date on your booking confirmation.'), style: TextStyle(fontSize: 13, height: 18 / 13, color: c.sub)),
            ),
            const SizedBox(height: 12),
            list(undated),
          ],
          if (past.isNotEmpty) ...[
            const SizedBox(height: 26),
            SectionHeader(tr('Past · {n}', args: {'n': past.length}), action: _showPast ? tr('Hide', ctx: 'verb') : tr('Show', ctx: 'verb'), onAction: () => setState(() => _showPast = !_showPast)),
            const SizedBox(height: 12),
            if (_showPast) list(past),
          ],
        ],
        if (user != null && state.given.any((x) => !ticketIsOver(x))) ...[
          const SizedBox(height: 26),
          SectionHeader(tr('Gifted · {n}', args: {'n': state.given.where((x) => !ticketIsOver(x)).length})),
          const SizedBox(height: 12),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: GiftedList(tickets: [for (final x in state.given) if (!ticketIsOver(x)) x])),
        ],
        if (user != null) ...[
          const SizedBox(height: 28),
          SectionHeader(tr('Already booked?')),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              KButton(tr('Find my bookings by email'), full: true, variant: ButtonVariant.soft, icon: Ph.magnifyingGlass, onPressed: () => context.push('/find-bookings')),
              Padding(padding: const EdgeInsets.only(top: 14, bottom: 8), child: Text(tr('Or enter a booking reference:'), style: TextStyle(fontSize: 13, height: 18 / 13, color: c.sub))),
              Row(children: [
                Expanded(child: KTextField(hint: tr('Your booking reference'), controller: _ref, capitalization: TextCapitalization.characters)),
                const SizedBox(width: 10),
                KButton(tr('Link', ctx: 'verb'), small: true, loading: _linking, onPressed: _link),
              ]),
            ]),
          ),
        ],
      ],
    );
  }
}

/// One ticket on its own: the big QR to hold up at the gate, and everything about it underneath.
class TicketScreen extends StatefulWidget {
  final String id;
  const TicketScreen({super.key, required this.id});
  @override
  State<TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends State<TicketScreen> with _TicketsLoader {
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final user = context.watch<AuthState>().user;
    final state = context.watch<TicketsState>();
    ensureTickets(user);
    final ticket = state.tickets.where((x) => x.id == widget.id).firstOrNull;
    final siblings = ticket == null ? <TicketItem>[] : ticketsInBooking(state.tickets, ticket);
    final entrance = context.watch<SyncState>().bundle?.pois.where((p) => p.type == 'ENTRANCE').firstOrNull;
    final days = ticket == null ? null : ticketDaysAway(ticket.date);
    final notice = ticket == null ? null : ticketNotice(ticket);
    final parking = context.watch<SyncState>().bundle?.pois.where((p) => p.type == 'PARKING').firstOrNull;
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    final rows = ticket == null
        ? <(String, String?)>[]
        : [
            ('Ticket', ticket.title),
            ('Type', ticket.priceName),
            ('Date', ticketDay(ticket.date)),
            ('Name', state.holderFor(ticket) ?? tr('Add a name')),
            ('Booking', ticket.bookingRef),
            ('Ticket code', ticket.shortCode),
            ('Status', tr(ticket.status != null && ticket.status!.isNotEmpty ? ticket.status![0].toUpperCase() + ticket.status!.substring(1) : 'Valid', ctx: 'ticket status')),
            ('Booked on', ticketDay(ticket.bookedOn)),
          ].where((r) => r.$2 != null && r.$2!.isNotEmpty).toList();

    return KScreen(
      title: tr('Your ticket'),
      subtitle: ticket?.title,
      page: 'tickets',
      colors: featureGradient['tickets'],
      children: [
        if (ticket != null) ...[
          if (notice != null) _NoticeBanner(notice),
          if (ticket.giftedBy != null) Center(child: GiftLine(giftedByText(ticket.giftedBy!))),
          PassCard(
            title: ticket.title,
            subtitle: [ticketDay(ticket.date), ticket.priceName].where((x) => x != null && x.isNotEmpty).join(' · '),
            code: ticket.code,
            footer: state.holderFor(ticket),
            qrSize: 200,
            child: ticket.isPark
                ? Tap(
                    onTap: () => showDialog(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(tr('Add to Wallet')),
                        content: Text(tr('Apple/Google Wallet passes require signing certificates and are configured server-side (coming in a later release). Your offline QR above already works for entry.')),
                        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK')))],
                      ),
                    ),
                    child: Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('Add to Apple / Google Wallet'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.link))),
                  )
                : null,
          ),
          if (days != null && days >= 0)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: days == 0 ? c.primary : c.tint, borderRadius: BorderRadius.circular(999)),
                child: Text(
                    days == 0
                        ? tr('Your visit is today')
                        : days == 1
                            ? tr('Your visit is tomorrow')
                            : tr('Your visit is in {n} days', args: {'n': days}),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: days == 0 ? Colors.white : c.link)),
              ),
            ),
          Text(tr('Hold this up at the gate. It works with no signal.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.sub)),
          Column(children: [
            Row(children: [
            Expanded(child: KButton(tr('Full screen'), small: true, full: true, icon: Ph.cornersOut, onPressed: () => openGateMode(context, siblings, siblings.indexWhere((x) => x.id == ticket.id)))),
            const SizedBox(width: 10),
            Expanded(
              child: KButton(tr('Share'), small: true, full: true, variant: ButtonVariant.soft, icon: Ph.export, onPressed: () async {
                try {
                  await shareTicket(ticket, holder: state.holderFor(ticket));
                } catch (_) {
                  say(tr('Couldn’t open the share sheet. Try again.'));
                }
              }),
            ),
            ]),
            // shown only when the park has set up this phone's wallet; nothing (and no gap) otherwise
            WalletButton(ticket: ticket),
          ]),
          if (ticket.canGift && !ticketIsOver(ticket) && !ticketIsUsed(ticket))
            KButton(tr('Gift Ticket'), full: true, variant: ButtonVariant.soft, icon: Ph.gift, onPressed: () async {
              final router = GoRouter.of(context);
              final to = await showGiftSheet(context, state, ticket);
              if (to == null) return;
              say(tr('Gifted to {name}', args: {'name': to}));
              router.go('/tickets');
            }),
          if (siblings.length > 1)
            KButton(tr('Share all {n} tickets', args: {'n': siblings.length}), small: true, full: true, variant: ButtonVariant.soft, icon: Ph.users, onPressed: () async {
              try {
                await shareTickets(siblings, holderFor: state.holderFor);
              } catch (_) {
                say(tr('Couldn’t open the share sheet. Try again.'));
              }
            }),
          Row(children: [
            if (ticketIcs(ticket) != null && (days == null || days >= 0)) ...[
              Expanded(
                child: KButton(tr('Add to calendar', ctx: 'ticket button'), small: true, full: true, variant: ButtonVariant.soft, icon: Ph.calendarPlus, onPressed: () async {
                  try {
                    await shareIcs(ticketIcs(ticket)!, fileName: 'kynren-${ticket.date}', title: ticket.title);
                  } catch (_) {
                    say(tr('Couldn’t open your calendar. Try again.'));
                  }
                }),
              ),
              const SizedBox(width: 10),
            ],
            if (entrance != null) Expanded(child: KButton(tr('Find the entrance'), small: true, full: true, variant: ButtonVariant.soft, icon: Ph.mapPin, onPressed: () => context.go('/map?focus=${entrance.id}'))),
          ]),
          KCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(children: [
              for (var i = 0; i < rows.length; i++)
                Tap(
                  // the booking reference is what the box office asks for: one tap copies it
                  onTap: rows[i].$1 == 'Booking'
                      ? () {
                          Clipboard.setData(ClipboardData(text: rows[i].$2!));
                          say(tr('Booking reference copied'));
                        }
                      : rows[i].$1 == 'Name'
                          ? () => _editName(context, state, ticket)
                          : null,
                  scaleTo: 0.99,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(border: i < rows.length - 1 ? Border(bottom: BorderSide(color: c.line, width: 0.5)) : null),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 92, child: Text(tr(rows[i].$1, ctx: 'ticket field'), style: TextStyle(fontSize: 13.5, color: c.sub))),
                      if (rows[i].$1 == 'Booking') Padding(padding: const EdgeInsets.only(right: 6, top: 2), child: Icon(Ph.copy, size: 14, color: c.link)),
                      if (rows[i].$1 == 'Name') Padding(padding: const EdgeInsets.only(right: 6, top: 2), child: Icon(Ph.pencilSimple, size: 14, color: c.link)),
                      Expanded(child: Text(rows[i].$2!, textAlign: TextAlign.right, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: c.text))),
                    ]),
                  ),
                ),
            ]),
          ),
          if (siblings.length > 1)
            KCard(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Tickets in this booking · {n}', args: {'n': siblings.length}), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
                const SizedBox(height: 4),
                for (final s in siblings)
                  Tap(
                    onTap: s.id == ticket.id ? null : () => context.pushReplacement('/ticket/${Uri.encodeComponent(s.id)}'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(children: [
                        Icon(s.id == ticket.id ? Ph.radioButtonFill : Ph.circle, size: 18, color: s.id == ticket.id ? c.link : c.placeholder),
                        const SizedBox(width: 10),
                        Expanded(child: Text([state.holderFor(s), s.priceName].where((x) => x != null && x.isNotEmpty).join(' · ').isEmpty ? s.title : [state.holderFor(s), s.priceName].where((x) => x != null && x.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: s.id == ticket.id ? FontWeight.w800 : FontWeight.w600, color: c.text))),
                        if (s.id != ticket.id) Icon(Ph.caretRight, size: 18, color: c.placeholder),
                      ]),
                    ),
                  ),
              ]),
            ),
          if (days != null && days >= 0)
            KCard(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Before you go'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final g in [
                    (label: 'Getting here', icon: Ph.bus, go: () => context.push('/shuttle')),
                    if (parking != null) (label: 'Parking', icon: Ph.car, go: () => context.go('/map?focus=${parking.id}')),
                    (label: 'Accessibility', icon: Ph.wheelchair, go: () => context.push('/accessibility')),
                    (label: 'Programme', icon: Ph.calendarBlank, go: () => context.push('/shows')),
                    (label: 'Plan my day', icon: Ph.path, go: () => context.push('/plan')),
                  ])
                    Tap(
                      onTap: g.go,
                      label: tr(g.label),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(color: c.tint, borderRadius: BorderRadius.circular(999)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(g.icon, size: 16, color: c.link),
                          const SizedBox(width: 6),
                          Flexible(child: Text(tr(g.label), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.link))),
                        ]),
                      ),
                    ),
                ]),
              ]),
            ),
          if (ticket.extras.isNotEmpty)
            KCard(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Also in this booking'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
                for (final e in ticket.extras) Padding(padding: const EdgeInsets.only(top: 4), child: Text(e, style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub))),
              ]),
            ),
        ] else if (state.loading)
          Text(tr('Loading your ticket…'), style: TextStyle(color: c.sub))
        else
          KCard(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('We can’t find that ticket'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(height: 4),
              Text(tr('It may have been cancelled, or belong to a different account.'), style: TextStyle(fontSize: 14, height: 20 / 14, color: c.sub)),
              const SizedBox(height: 14),
              KButton(tr('Back to my tickets'), onPressed: () => context.go('/tickets')),
            ]),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------- Find bookings

const _resendSeconds = 60;

/// What went wrong, in English (or in the server's words): translated where it is shown.
String _describe(Object error) {
  if (error is ApiError) {
    if (error.status == 429) return error.serverMessage ?? 'Too many tries. Please wait a little and try again.';
    if (error.status == 400) return error.serverMessage ?? 'That did not work. Check and try again.';
    if (error.status == 503) return 'Booking lookup is unavailable right now. Please try again shortly.';
  }
  return 'Something went wrong. Please try again.';
}

/// Pulls a guest's bookings into their account: they give the address they booked with, we email a code to it, and
/// entering the code proves it is theirs. Reached straight after sign-up (`setup`) and from the Tickets screen.
class FindBookingsScreen extends StatefulWidget {
  final String? email;
  final bool setup;
  const FindBookingsScreen({super.key, this.email, this.setup = false});
  @override
  State<FindBookingsScreen> createState() => _FindBookingsScreenState();
}

class _FindBookingsScreenState extends State<FindBookingsScreen> {
  String _step = 'email';
  late final TextEditingController _email = TextEditingController(text: widget.email ?? '');
  final _code = TextEditingController();
  String _error = '';
  bool _busy = false;
  int _wait = 0, _linked = 0, _gifts = 0;
  Timer? _timer;
  bool _prefilled = false;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  void _startWait() {
    _wait = _resendSeconds;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_wait <= 1) t.cancel();
      if (mounted) setState(() => _wait = _wait > 0 ? _wait - 1 : 0);
    });
  }

  void _leave() {
    if (widget.setup) {
      context.go('/');
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/tickets');
    }
  }

  Future<void> _sendCode() async {
    setState(() => _error = '');
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) {
      setState(() => _error = 'Enter the email address you booked with.');
      return;
    }
    setState(() => _busy = true);
    try {
      await api('/smeetz/email/request', method: 'POST', body: {'email': _email.text.trim()});
      _step = 'code';
      _startWait();
    } catch (e) {
      _error = _describe(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _verify() async {
    setState(() {
      _error = '';
      _busy = true;
    });
    try {
      final res = await api('/smeetz/email/verify', method: 'POST', body: {'email': _email.text.trim(), 'code': _code.text}) as Map<String, dynamic>;
      _linked = (res['linked'] as num).toInt();
      _gifts = (res['gifts'] as num?)?.toInt() ?? 0;
      _step = 'done';
      if (mounted) context.read<TicketsState>().reload();
    } catch (e) {
      _error = _describe(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final user = context.watch<AuthState>().user;
    if (!_prefilled && _email.text.isEmpty && user?.email != null) {
      _prefilled = true;
      _email.text = user!.email!;
    }
    TextStyle body(Color color) => TextStyle(fontSize: 15, height: 22 / 15, color: color);
    Widget link(String text, VoidCallback? onTap, {Color? color, double opacity = 1}) =>
        Tap(onTap: onTap, child: Opacity(opacity: opacity, child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Center(child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: color ?? c.link))))));

    return KScreen(
      title: tr('Find my bookings'),
      subtitle: tr('Bring your tickets into the app'),
      page: 'bookings',
      colors: featureGradient['tickets'],
      onBack: _leave,
      children: [
        if (_step == 'email') ...[
          Text(tr('Booked your tickets online, or been gifted one? Enter that email address. If there are tickets under it, we’ll email you a 6-digit code to add them to your account.'), style: body(c.sub)),
          KTextField(hint: tr('you@example.com'), controller: _email, keyboardType: TextInputType.emailAddress),
          KButton(tr('Send code'), full: true, loading: _busy, onPressed: _sendCode),
        ],
        if (_step == 'code') ...[
          Text(tr('If there are tickets under {email}, we’ve emailed it a code. It works for 10 minutes. Nothing arrived? Check your spam folder — or there may be no tickets under that address.', args: {'email': _email.text.trim()}), style: body(c.sub)),
          TextField(
            controller: _code,
            autofocus: true,
            maxLength: 6,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontFamily: Tokens.display, fontSize: 23, letterSpacing: 8, fontWeight: FontWeight.w700, color: c.text),
            decoration: InputDecoration(
              counterText: '',
              hintText: '123456',
              filled: true,
              fillColor: c.card,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Tokens.radiusField), borderSide: BorderSide(color: c.line)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Tokens.radiusField), borderSide: BorderSide(color: c.line)),
            ),
          ),
          KButton(tr('Add my bookings'), full: true, loading: _busy, onPressed: _code.text.length == 6 ? _verify : null),
          link(_wait > 0 ? tr('Send a new code in {n}s', args: {'n': _wait}) : tr('Send a new code'), (_busy || _wait > 0) ? null : _sendCode, opacity: _wait > 0 ? 0.5 : 1),
          link(tr('Use a different email'), () => setState(() {
                _step = 'email';
                _code.clear();
                _error = '';
              })),
        ],
        if (_step == 'done') ...[
          Text(foundText(_linked, _gifts), style: body(c.text)),
          KButton(widget.setup ? tr('Continue') : tr('See my tickets'), full: true, onPressed: () => widget.setup ? context.go('/') : context.go('/tickets')),
        ],
        if (_error.isNotEmpty) Text(tr(_error), style: const TextStyle(color: Tokens.danger, fontSize: 14, fontWeight: FontWeight.w600)),
        if (_step != 'done') link(widget.setup ? tr('Skip for now') : tr('Cancel'), _leave, color: c.sub),
      ],
    );
  }
}
