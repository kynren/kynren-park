/// "Can't See a Booking?": type the booking reference, or tap the scan icon in the box and a camera opens in the card to
/// read a ticket's QR code. The park finds the booking and adds it, when it was bought with one of the guest's emails.
library;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/theme.dart';
import '../core/tickets.dart';
import '../l10n/tr.dart';
import 'controls.dart';
import 'ph.dart';
import 'tap.dart';

/// Whether what the camera read could be a ticket at all: a web address or a Wi-Fi code is not worth asking about.
bool couldBeTicketCode(String text) => RegExp(r'^[A-Za-z0-9._~+=-]{5,500}$').hasMatch(text.trim()) && !text.trim().toLowerCase().startsWith('www.');

/// Asks the park for the booking a code is on; true when it is newly added.
Future<bool> scanBooking(String code) async => ((await api('/smeetz/scan', method: 'POST', body: {'code': code})) as Map)['added'] == true;

class AddBookingCard extends StatefulWidget {
  /// Bookings are added to an account.
  final bool signedIn;

  /// How a booking is added by its reference and by a ticket's code; the park's server unless given.
  final Future<void> Function(String reference) link;
  final Future<bool> Function(String code) scan;
  const AddBookingCard({super.key, required this.signedIn, this.link = linkBooking, this.scan = scanBooking});

  @override
  State<AddBookingCard> createState() => AddBookingCardState();
}

class AddBookingCardState extends State<AddBookingCard> {
  final _ref = TextEditingController();
  MobileScannerController? _camera;
  bool _busy = false, _good = false;
  String? _message;

  /// The last code read and when: the camera sees the same one many times a second.
  String? _last;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _camera?.dispose();
    _ref.dispose();
    super.dispose();
  }

  void _toggleCamera() {
    if (_camera != null) {
      _close();
      return;
    }
    if (!widget.signedIn) {
      _say('Sign in to add a booking.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode, BarcodeFormat.code128, BarcodeFormat.aztec, BarcodeFormat.dataMatrix, BarcodeFormat.pdf417]);
      _message = null;
      _last = null;
    });
    // bring the whole camera into view: the card sits low on the page
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 300), alignment: 0.1);
    });
  }

  void _close() {
    final camera = _camera;
    setState(() => _camera = null);
    camera?.dispose();
  }

  void _say(String message, {bool good = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _good = good;
    });
  }

  void _seen(BarcodeCapture capture) {
    final data = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull?.trim();
    if (data == null || data.isEmpty || _busy) return;
    final now = DateTime.now();
    // not the same code again and again while it is still in view
    if (data == _last && now.difference(_lastAt) < const Duration(seconds: 3)) return;
    _last = data;
    _lastAt = now;
    add(data, scanned: true);
  }

  /// Adds what was typed or scanned, and says what happened. Public so that a test can stand in for the camera.
  Future<void> add(String text, {bool scanned = false}) async {
    final code = text.trim();
    if (!couldBeTicketCode(code)) {
      _say('That isn’t a ticket code.');
      return;
    }
    if (!widget.signedIn) {
      _say('Sign in to add a booking.');
      return;
    }
    final tickets = context.read<TicketsState>();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // a ticket's printed number is ten digits; anything else typed is a booking reference
      var added = true;
      if (scanned || RegExp(r'^\d{10}$').hasMatch(code)) {
        added = await widget.scan(code);
      } else {
        await widget.link(code.toUpperCase());
      }
      await tickets.reload();
      if (!mounted) return;
      if (_camera != null) _close();
      _ref.clear();
      _say(added ? 'Added to your tickets.' : 'That ticket is already in your tickets.', good: true);
    } on ApiError catch (e) {
      final said = e.serverMessage ?? '';
      if (e.status == 429 && said.startsWith('ThrottlerException')) {
        _say('Too many tries. Please wait a little and try again.');
      } else if (scanned || RegExp(r'^\d{10}$').hasMatch(code)) {
        _say(said.isEmpty ? 'That did not work. Check and try again.' : said); // the park says why
      } else {
        _say('Couldn’t link that booking. Check the reference and try again.');
      }
    } catch (_) {
      _say('Couldn’t reach the park. Check your connection and try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final camera = _camera;
    final ready = _ref.text.trim().length >= 5 && !_busy;
    OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(Tokens.radiusField), borderSide: BorderSide(color: color, width: width));
    return KCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Ph.magnifyingGlass, size: 20, color: c.link),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('Can’t See a Booking?'), style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: c.text))),
        ]),
        const SizedBox(height: 10),
        Text(tr('Type the booking reference from your confirmation email, or tap the scan icon to scan a ticket’s QR code. It’s added straight away.'), style: TextStyle(fontSize: 14, height: 1.4, color: c.sub)),
        if (camera != null) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(height: 300, child: _Camera(camera: camera, busy: _busy, onSeen: _seen, onClose: _close)),
          ),
        ],
        const SizedBox(height: 16),
        Text(tr('Booking reference'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
        const SizedBox(height: 8),
        TextField(
          controller: _ref,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() => _message = null),
          onSubmitted: (_) {
            if (_ref.text.trim().length >= 5 && !_busy) add(_ref.text);
          },
          style: TextStyle(fontSize: 16.5, color: c.text),
          decoration: InputDecoration(
            filled: true,
            fillColor: c.card,
            hintText: tr('e.g. {ref}', args: {'ref': 'BU52ZRMW'}),
            hintStyle: TextStyle(color: c.placeholder),
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            enabledBorder: border(c.line),
            focusedBorder: border(c.primary, 1.5),
            suffixIcon: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                widthFactor: 1,
                child: Tap(
                  onTap: _toggleCamera,
                  label: tr('Scan a ticket’s QR code'),
                  child: Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: camera == null ? null : c.tint, shape: BoxShape.circle),
                    child: CustomPaint(size: const Size(23, 23), painter: _ScanIcon(c.link)),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(liveRegion: true, child: Text(tr(_message!), style: TextStyle(fontSize: 13.5, height: 1.35, fontWeight: FontWeight.w700, color: _good ? Tokens.ok : Tokens.danger))),
          ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: Tap(
            onTap: ready ? () => add(_ref.text) : null,
            label: tr('Add Booking'),
            child: Container(
              constraints: const BoxConstraints(minWidth: 168, minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
              decoration: BoxDecoration(color: ready ? c.primary : const Color(0xFF8F96A5), borderRadius: BorderRadius.circular(999)),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : Text(tr('Add Booking'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: ready ? Colors.white : const Color(0xB3FFFFFF))),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// The camera inside the card: white corners to aim with, what to do along the bottom, and a way to put it away.
class _Camera extends StatelessWidget {
  final MobileScannerController camera;
  final bool busy;
  final void Function(BarcodeCapture) onSeen;
  final VoidCallback onClose;
  const _Camera({required this.camera, required this.busy, required this.onSeen, required this.onClose});

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        MobileScanner(
          controller: camera,
          onDetect: onSeen,
          errorBuilder: (context, error) => ColoredBox(
            color: Colors.black,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Allow camera access to scan your ticket.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
                  const SizedBox(height: 14),
                  KButton(tr('Allow camera'), small: true, onPressed: () => camera.start()),
                ]),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: camera,
          builder: (_, state, aim) => state.error == null ? aim! : const SizedBox.shrink(),
          child: IgnorePointer(
            child: Stack(fit: StackFit.expand, children: [
              const CustomPaint(painter: _CornersPainter(inset: 0.2, arm: 38, radius: 14, width: 4, color: Colors.white)),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(999)),
                    child: Text(busy ? tr('Looking it up…') : tr('Point at the QR code on the ticket'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ]),
          ),
        ),
        Positioned(
          top: 10,
          right: 10,
          child: Tap(
            onTap: onClose,
            label: tr('Close the camera'),
            child: Container(width: 36, height: 36, decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle), child: const Icon(Ph.x, color: Colors.white, size: 18)),
          ),
        ),
      ]);
}

/// Four rounded corners, [inset] of the way in from each edge.
class _CornersPainter extends CustomPainter {
  final double inset, arm, radius, width;
  final Color color;
  const _CornersPainter({required this.inset, required this.arm, required this.radius, required this.width, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final box = Rect.fromLTRB(size.width * inset, size.height * inset, size.width * (1 - inset), size.height * (1 - inset));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    for (final (x, y, dx, dy) in [(box.left, box.top, 1.0, 1.0), (box.right, box.top, -1.0, 1.0), (box.left, box.bottom, 1.0, -1.0), (box.right, box.bottom, -1.0, -1.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * arm)
          ..lineTo(x, y + dy * radius)
          ..arcToPoint(Offset(x + dx * radius, y), radius: Radius.circular(radius), clockwise: dx == dy)
          ..lineTo(x + dx * arm, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_CornersPainter old) => old.color != color;
}

/// The scan symbol: four corners with a line across the middle. Drawn here, as a patch cannot add icons to the font.
class _ScanIcon extends CustomPainter {
  final Color color;
  const _ScanIcon(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    _CornersPainter(inset: 0.06, arm: size.width * 0.26, radius: size.width * 0.17, width: 2.4, color: color).paint(canvas, size);
    canvas.drawLine(
      Offset(size.width * 0.31, size.height / 2),
      Offset(size.width * 0.69, size.height / 2),
      Paint()
        ..color = color
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_ScanIcon old) => old.color != color;
}
