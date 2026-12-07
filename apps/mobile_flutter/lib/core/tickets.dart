import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/tr.dart';
import 'api.dart';
import 'auth.dart';
import 'format.dart';
import 'safe_notify.dart';

const _parkKey = 'kynren_tickets';
const _bookingKey = 'kynren_booking_tickets';
const _bookingAtKey = 'kynren_booking_tickets_at';
const _labelsKey = 'kynren_ticket_labels';
final _dead = RegExp('CANCEL|REFUND|VOID|EXPIRE', caseSensitive: false);

/// One ticket the guest can show at the gate, whichever way it was bought.
class TicketItem {
  /// The code in the QR; unique, so it doubles as the ticket's id in the app.
  final String id;
  final bool isPark;
  final String title;
  /// The price band, e.g. "Adult".
  final String? priceName;
  /// The day it is for, as given (an ISO date or a yyyy-mm-dd).
  final String? date;
  final String? holder;
  /// The booking reference it belongs to.
  final String reference;
  /// What the QR code holds: Smeetz's own QR payload for the ticket where the booking has one, else its barcode.
  final String code;

  /// The short code printed with the ticket (Smeetz's barcode), for the gate to key in if a QR will not scan.
  final String? shortCode;
  final String? status, bookedOn;

  /// The booking system's word that this ticket is for a night that has gone, for tickets that carry no night of their own.
  final bool over;
  /// Other things in the same booking, e.g. "2 × Parking".
  final List<String> extras;

  /// Gift Ticket. A ticket the guest has gifted away carries no code: [given] is true, [giftedTo] says to whom (nobody
  /// is named to someone else on the same booking), [giftId] takes it back and [collected] says they have it. A ticket
  /// gifted to the guest has [giftedBy]. [canGift]: it is theirs to give, being in a booking made with their email.
  final bool given, collected, canGift;
  final String? giftId, giftedTo, giftedBy;

  /// The booking reference to show or pass on: a gifted ticket has none of its own.
  String get bookingRef => giftedBy == null ? reference : '';

  const TicketItem({
    required this.id,
    required this.isPark,
    required this.title,
    this.priceName,
    this.date,
    this.holder,
    required this.reference,
    required this.code,
    this.shortCode,
    this.status,
    this.over = false,
    this.bookedOn,
    this.extras = const [],
    this.given = false,
    this.collected = false,
    this.canGift = false,
    this.giftId,
    this.giftedTo,
    this.giftedBy,
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'isPark': isPark, 'title': title, 'priceName': priceName, 'date': date, 'holder': holder,
        'reference': reference, 'code': code, 'shortCode': shortCode, 'status': status, 'over': over, 'bookedOn': bookedOn, 'extras': extras,
        'given': given, 'collected': collected, 'canGift': canGift, 'giftId': giftId, 'giftedTo': giftedTo, 'giftedBy': giftedBy,
      };

  factory TicketItem.fromJson(Map<String, dynamic> j) => TicketItem(
        id: j['id'] as String,
        isPark: j['isPark'] == true,
        title: j['title'] as String,
        priceName: j['priceName'] as String?,
        date: j['date'] as String?,
        holder: j['holder'] as String?,
        reference: j['reference'] as String? ?? '',
        code: j['code'] as String,
        shortCode: j['shortCode'] as String?,
        status: j['status'] as String?,
        over: j['over'] == true,
        bookedOn: j['bookedOn'] as String?,
        extras: (j['extras'] as List?)?.cast<String>() ?? const [],
        given: j['given'] == true,
        collected: j['collected'] == true,
        canGift: j['canGift'] == true,
        giftId: j['giftId'] as String?,
        giftedTo: j['giftedTo'] as String?,
        giftedBy: j['giftedBy'] as String?,
      );
}

/// The tickets in a guest's linked bookings, as the API sends them (`/smeetz/my-orders`).
List<TicketItem> ticketsFromBookings(List orders) {
  final out = <TicketItem>[];
  for (final o in orders) {
    final order = (o as Map)['order'] as Map?;
    final lines = (order?['lines'] as List?) ?? const [];
    final extras = [for (final l in lines) if ((l as Map)['kind'] != 'TICKET') '${l['quantity']} × ${l['name']}'];
    // A ticket whose own night is not known takes the latest night its booking is known to be for: one booking is nearly
    // always for one night, and this keeps an old booking's tickets from showing as still to come.
    final nights = [for (final n in (order?['nights'] as List?) ?? const []) '$n']..sort();
    final bookingNight = nights.isEmpty ? null : nights.last;
    final giftedBy = (o['gift'] as Map?)?['from'] as String?;
    final mine = o['source'] == 'email';
    for (final l in lines) {
      final line = l as Map;
      if (line['kind'] != 'TICKET') continue;
      for (final t in (line['tickets'] as List?) ?? const []) {
        final tk = t as Map;
        final barcode = tk['barcode'] as String?;
        if (_dead.hasMatch((tk['status'] as String?) ?? '')) continue;
        final gift = tk['gift'] as Map?;
        if (gift != null) {
          // gifted away: the server sends a note in place of the code
          out.add(TicketItem(
            id: 'gift:${gift['id'] ?? '${o['reference']}-${out.length}'}',
            isPark: false,
            title: line['name'] as String,
            priceName: line['priceName'] as String?,
            date: (tk['night'] as String?) ?? bookingNight,
            reference: o['reference'] as String,
            code: '',
            status: (tk['status'] as String?)?.toLowerCase(),
            over: tk['over'] == true,
            given: true,
            collected: gift['claimed'] == true,
            giftId: gift['id'] as String?,
            giftedTo: gift['to'] as String?,
          ));
          continue;
        }
        if (barcode == null || barcode.isEmpty) continue;
        // the QR carries Smeetz's own payload for the ticket; a booking that has none yet falls back to the barcode
        final qr = tk['qr'] as String?;
        out.add(TicketItem(
          id: barcode,
          isPark: false,
          title: line['name'] as String,
          priceName: line['priceName'] as String?,
          date: (tk['night'] as String?) ?? bookingNight,
          holder: tk['holder'] as String?,
          reference: o['reference'] as String,
          code: qr != null && qr.isNotEmpty ? qr : barcode,
          shortCode: barcode,
          status: (tk['status'] as String?)?.toLowerCase(),
          over: tk['over'] == true,
          bookedOn: order?['placedAt'] as String?,
          extras: giftedBy == null ? extras : const [],
          giftedBy: giftedBy,
          canGift: mine,
        ));
      }
    }
  }
  return out;
}

List<TicketItem> _fromPark(List tickets) => [
      for (final t in tickets)
        TicketItem(
          id: (t as Map)['id'] as String,
          isPark: true,
          title: t['ticketType'] as String,
          date: t['visitDate'] as String?,
          reference: t['reference'] as String? ?? '',
          code: t['qrToken'] as String,
        ),
    ];

/// "24 Oct 2026" for an ISO date; anything else is shown as it came.
String? ticketDay(String? date) {
  if (date == null) return null;
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(date)) return date;
  return DateFormat('d MMM yyyy', dateLocale).format(DateTime.parse(date.substring(0, 10)));
}

/// Whether the ticket's day has gone, by the park's calendar (tickets with no usable date are not judged here: see [ticketIsOver]).
bool ticketIsPast(String? date, {String? today}) {
  if (date == null || !RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(date)) return false;
  return date.substring(0, 10).compareTo(today ?? ukTodayStr()) < 0;
}

/// Whether a ticket belongs under Past: its day has gone, or its day is unknown and the booking system has already scanned it.
/// The park only learns a ticket's night while the night is still ahead, so a ticket for a night that has gone by can come
/// with no date at all; without this it would sit under Upcoming forever.
bool ticketIsOver(TicketItem t, {String? today}) => ticketHasDate(t) ? ticketIsPast(t.date, today: today) : (t.over || ticketIsUsed(t));

/// Whether the booking system has given this ticket a night we can read. Many tickets for nights already gone have none.
bool ticketHasDate(TicketItem t) => t.date != null && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(t.date!);

/// How far off a ticket's day is, by the park's calendar: 0 is today. Null for a ticket with no usable date.
int? ticketDaysAway(String? date, {String? today}) {
  if (date == null || !RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(date)) return null;
  final t = today ?? ukTodayStr();
  final a = DateTime.utc(int.parse(date.substring(0, 4)), int.parse(date.substring(5, 7)), int.parse(date.substring(8, 10)));
  final b = DateTime.utc(int.parse(t.substring(0, 4)), int.parse(t.substring(5, 7)), int.parse(t.substring(8, 10)));
  return a.difference(b).inDays;
}

/// "Today", "Tomorrow", "In 5 days", "Yesterday", "3 days ago".
String ticketCountdown(int days) => switch (days) {
      0 => tr('Today'),
      1 => tr('Tomorrow'),
      -1 => tr('Yesterday'),
      > 1 => tr('In {n} days', args: {'n': days}),
      _ => tr('{n} days ago', args: {'n': -days}),
    };

/// Whether the booking system has marked the ticket as already scanned.
bool ticketIsUsed(TicketItem t) => t.status != null && RegExp('used|redeem|scanned').hasMatch(t.status!);

/// Something the guest should know before holding a ticket up: it has been scanned, or it is for another day.
class TicketNotice {
  final String text;

  /// true when the ticket will not get them in as it is (already scanned), false for a heads-up (another day).
  final bool serious;
  const TicketNotice(this.text, {required this.serious});
}

TicketNotice? ticketNotice(TicketItem t, {String? today}) {
  if (ticketIsUsed(t)) return TicketNotice(tr('This ticket has already been scanned.'), serious: true);
  final days = ticketDaysAway(t.date, today: today);
  if (days == null || days == 0) return null;
  final day = ticketDay(t.date);
  return days > 0
      ? TicketNotice(tr('This ticket is for {day}, not today.', args: {'day': day}), serious: false)
      : TicketNotice(tr('This ticket was for {day}. That day has passed.', args: {'day': day}), serious: true);
}

/// The tickets in the same booking as [t] (including it), in the order they are held. A ticket with no booking
/// reference is on its own.
List<TicketItem> ticketsInBooking(List<TicketItem> all, TicketItem t) =>
    t.reference.isEmpty ? [t] : [for (final x in all) if (x.reference == t.reference && x.isPark == t.isPark) x];

/// An iCalendar all-day event for the day of a ticket, with a reminder the evening before. Null when the ticket has no date.
String? ticketIcs(TicketItem t, {String place = 'Kynren – The Storied Lands'}) {
  final day = t.date;
  if (day == null || !RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(day)) return null;
  final d = DateTime.utc(int.parse(day.substring(0, 4)), int.parse(day.substring(5, 7)), int.parse(day.substring(8, 10)));
  String two(int n) => n.toString().padLeft(2, '0');
  String ymd(DateTime x) => '${x.year.toString().padLeft(4, '0')}${two(x.month)}${two(x.day)}';
  String esc(String s) => s.replaceAll('\\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll('\n', r'\n');
  final stamp = DateTime.now().toUtc();
  final what = t.priceName == null || t.priceName!.isEmpty ? t.title : '${t.title} (${t.priceName})';
  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Kynren//Park app//EN',
    'CALSCALE:GREGORIAN',
    'BEGIN:VEVENT',
    'UID:ticket-${t.id}@kynren.com',
    'DTSTAMP:${ymd(stamp)}T${two(stamp.hour)}${two(stamp.minute)}${two(stamp.second)}Z',
    'DTSTART;VALUE=DATE:${ymd(d)}',
    'DTEND;VALUE=DATE:${ymd(d.add(const Duration(days: 1)))}',
    'SUMMARY:${esc('Kynren – $what')}',
    'LOCATION:${esc(place)}',
    'DESCRIPTION:${esc(t.bookingRef.isEmpty ? tr('Show the QR code in the Kynren app at the gate.') : tr('Booking {ref}. Show the QR code in the Kynren app at the gate.', args: {'ref': t.bookingRef}))}',
    'BEGIN:VALARM',
    'TRIGGER:-PT15H',
    'ACTION:DISPLAY',
    'DESCRIPTION:${esc(tr('Kynren is tomorrow: your tickets are in the app'))}',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
    '',
  ].join('\r\n');
}

/// Every ticket the guest holds: those saved on this phone, and the tickets in any bookings linked to their
/// account. The linked ones are kept on the phone too, so the list and each ticket still open with no signal.
class TicketsState extends ChangeNotifier with SafeNotify {
  List<TicketItem> park = [], booking = [];

  /// Tickets the guest has gifted to someone else. They are kept apart: they cannot be shown at the gate or shared.
  List<TicketItem> given = [];

  /// Gifts waiting for the address on the account until it is confirmed with a code, and that address.
  int giftsWaiting = 0;
  String? giftsEmail;
  bool loading = true;

  /// Names the guest has given tickets on this phone ("Mum", "Jack"), by ticket id: bookings often have no holder name.
  Map<String, String> labels = {};

  /// Who a ticket is for: the guest's own name for it, else the holder on the booking.
  String? holderFor(TicketItem t) {
    final own = labels[t.id];
    return own != null && own.isNotEmpty ? own : t.holder;
  }

  /// Gives a ticket a name of the guest's own, kept on the phone; an empty name takes it away again.
  Future<void> setLabel(String id, String name) async {
    final n = name.trim();
    if (n.isEmpty) {
      labels = {...labels}..remove(id);
    } else {
      labels = {...labels, id: n.length > 40 ? n.substring(0, 40) : n};
    }
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(_labelsKey, jsonEncode(labels));
    } catch (_) {}
  }

  /// When the bookings were last fetched from the server (kept on the phone with them), so the guest can see how fresh the list is.
  DateTime? updatedAt;
  AuthUser? _user;

  List<TicketItem> get tickets => [...booking, ...park];

  Future<void> _loadBookings() async {
    final orders = await api('/smeetz/my-orders') as List;
    final all = ticketsFromBookings(orders);
    _sort(all);
    updatedAt = DateTime.now();
    notifyListeners();
    unawaited(_loadWaiting());
    final p = await SharedPreferences.getInstance();
    await p.setString(_bookingKey, jsonEncode([for (final t in all) t.toJson()]));
    await p.setString(_bookingAtKey, updatedAt!.toIso8601String());
  }

  void _sort(List<TicketItem> all) {
    booking = [for (final t in all) if (!t.given) t];
    given = [for (final t in all) if (t.given) t];
  }

  Future<void> _loadWaiting() async {
    try {
      final w = await api('/smeetz/gifts/waiting') as Map;
      final n = (w['waiting'] as num?)?.toInt() ?? 0;
      if (n == giftsWaiting && w['email'] == giftsEmail) return;
      giftsWaiting = n;
      giftsEmail = w['email'] as String?;
      notifyListeners();
    } catch (_) {} // an older server, or no signal: nothing to say
  }

  /// Gifts a ticket to [email]; answers who it went to, as the server names them. Throws what the server says.
  Future<String> gift(TicketItem t, String email) async {
    final res = await api('/smeetz/gifts', method: 'POST', body: {'reference': t.reference, 'ticket': t.id, 'email': email.trim()}) as Map;
    await reload();
    return res['to'] as String? ?? email.trim();
  }

  Future<void> takeBack(String giftId) async {
    await api('/smeetz/gifts/$giftId', method: 'DELETE');
    await reload();
  }

  /// Asks the booking system for anything new, then reads the bookings again (pull to refresh).
  Future<void> refresh() async {
    if (_user == null) return;
    try {
      await api('/smeetz/refresh', method: 'POST');
    } catch (_) {}
    await reload();
  }

  Future<void> reload() async {
    if (_user == null) return;
    try {
      await _loadBookings();
    } catch (_) {}
  }

  /// Show what is stored at once, then look again for bookings made since.
  Future<void> load(AuthUser? user) async {
    _user = user;
    final p = await SharedPreferences.getInstance();
    try {
      labels = {for (final e in (jsonDecode(p.getString(_labelsKey) ?? '{}') as Map).entries) e.key as String: e.value as String};
    } catch (_) {
      labels = {};
    }
    try {
      final raw = p.getString(_parkKey);
      park = _fromPark(raw == null ? [] : jsonDecode(raw) as List);
    } catch (_) {
      park = [];
    }
    if (user == null) {
      booking = [];
      given = [];
      giftsWaiting = 0;
      loading = false;
      notifyListeners();
      await p.remove(_bookingKey);
      await p.remove(_bookingAtKey);
      updatedAt = null;
      return;
    }
    try {
      final cached = p.getString(_bookingKey);
      if (cached != null) _sort([for (final j in jsonDecode(cached) as List) TicketItem.fromJson(j as Map<String, dynamic>)]);
      updatedAt = DateTime.tryParse(p.getString(_bookingAtKey) ?? '');
    } catch (_) {}
    loading = false;
    notifyListeners();
    await reload();
    api('/smeetz/refresh', method: 'POST').then((_) => _loadBookings()).catchError((_) {});
  }
}

/// Link a booking by its reference. Throws if it can't be found.
Future<void> linkBooking(String reference) => api('/smeetz/link', method: 'POST', body: {'reference': reference});
