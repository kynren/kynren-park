/// A ticket in the list, drawn as a ticket: the date on a coloured stub, a torn line, then what it is and whose.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/theme.dart';
import '../core/tickets.dart';
import '../l10n/tr.dart';
import 'gift_ticket.dart';
import 'ph.dart';
import 'tap.dart';

const _stub = 78.0;
const _notch = 8.0;
const _radius = 18.0;

/// A parking ticket is drawn apart from the ones that let people in.
bool isParkingTicket(TicketItem t) => RegExp(r'\bparking\b|\bcar park\b', caseSensitive: false).hasMatch('${t.title} ${t.priceName ?? ''}');

class TicketStub extends StatelessWidget {
  final TicketItem ticket;
  final String? holder;

  /// Its night has gone, or it has been used: drawn faded.
  final bool spent;

  /// "Today", "In 12 days" or "Used".
  final ({String text, Color back, Color ink})? chip;
  final VoidCallback onTap;
  const TicketStub({super.key, required this.ticket, required this.holder, required this.onTap, this.spent = false, this.chip});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final parking = isParkingTicket(ticket);
    final day = DateTime.tryParse((ticket.date ?? '').length >= 10 ? ticket.date!.substring(0, 10) : '');
    final colours = spent
        ? const [Color(0xFF7C8294), Color(0xFF9AA0B1)]
        : parking
            ? const [Color(0xFF1F7A5C), Color(0xFF2F9A76)]
            : [Tokens.brand, const Color(0xFF33477C)];
    final state = chip;
    final who = holder ?? '';
    final band = ticket.priceName ?? '';
    return Tap(
      onTap: onTap,
      label: [ticket.title, ?ticketDay(ticket.date), if (band.isNotEmpty) band, if (who.isNotEmpty) who].join(', '),
      scaleTo: 0.98,
      child: PhysicalShape(
        clipper: const _TicketShape(),
        color: c.card,
        elevation: 2.5,
        shadowColor: const Color(0x33101828),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: _stub,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colours)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (parking) const Padding(padding: EdgeInsets.only(bottom: 2), child: Text('🚗', style: TextStyle(fontSize: 17))),
                  if (day == null)
                    const Icon(Ph.ticket, color: Colors.white, size: 28)
                  else ...[
                    Text(DateFormat('MMM', dateLocale).format(day).toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Color(0xCCFFFFFF))),
                    Text('${day.day}', style: const TextStyle(fontFamily: Tokens.display, fontSize: 30, height: 1.1, fontWeight: FontWeight.w800, color: Colors.white)),
                    Text('${day.year}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xB3FFFFFF))),
                  ],
                ]),
              ),
            ),
            CustomPaint(size: const Size(1, double.infinity), painter: _TearPainter(c.line)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(15, 13, 8, 13),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ticket.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: 16, height: 1.25, fontWeight: FontWeight.w800, color: spent ? c.sub : c.text)),
                  if (band.isNotEmpty && band != ticket.title) Padding(padding: const EdgeInsets.only(top: 3), child: Text(band, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.35, color: c.sub))),
                  if (who.isNotEmpty || state != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 6, runSpacing: 6, children: [
                        if (state != null) _Chip(text: state.text, back: state.back, ink: state.ink),
                        if (who.isNotEmpty) _Chip(text: who, back: c.soft, ink: c.text, person: true),
                      ]),
                    ),
                  if (ticket.giftedBy != null) Padding(padding: const EdgeInsets.only(top: 6), child: GiftLine(giftedByText(ticket.giftedBy!))),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(width: 38, height: 38, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(Ph.qrCode, size: 20, color: spent ? c.sub : c.link)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;
  final Color back, ink;
  final bool person;
  const _Chip({required this.text, required this.back, required this.ink, this.person = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (person) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Ph.user, size: 12, color: ink)),
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: ink))),
        ]),
      );
}

/// A rounded card with a bite out of the top and bottom edges where the stub tears off.
class _TicketShape extends CustomClipper<Path> {
  const _TicketShape();

  @override
  Path getClip(Size size) {
    final card = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(_radius)));
    final bites = Path()
      ..addOval(Rect.fromCircle(center: const Offset(_stub, 0), radius: _notch))
      ..addOval(Rect.fromCircle(center: Offset(_stub, size.height), radius: _notch));
    return Path.combine(PathOperation.difference, card, bites);
  }

  @override
  bool shouldReclip(_TicketShape old) => false;
}

/// The dashed line the stub tears along.
class _TearPainter extends CustomPainter {
  final Color color;
  const _TearPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var y = _notch + 4; y < size.height - _notch - 4; y += 9) {
      canvas.drawLine(Offset(0.5, y), Offset(0.5, y + 5), paint);
    }
  }

  @override
  bool shouldRepaint(_TearPainter old) => old.color != color;
}
