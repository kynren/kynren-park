import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../ui/cover.dart';
import '../../ui/kimage.dart';
import '../../ui/tap.dart';
import 'map_logic.dart';

/// Pins keep a constant screen size, and stay upright, inside the zoomed and turned canvas: each marker is a real-sized
/// box positioned at its map coordinate and counter-scaled and counter-rotated around its anchor point, so it tracks
/// the map while looking the same on screen.
class Anchored extends StatelessWidget {
  final TransformationController controller;
  final double x, y, width, height, anchorX, anchorY;
  final Widget child;
  const Anchored({super.key, required this.controller, required this.x, required this.y, required this.width, required this.height, required this.anchorX, required this.anchorY, required this.child});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: x - anchorX,
      top: y - anchorY,
      width: width,
      height: height,
      child: AnimatedBuilder(
        animation: controller,
        child: child,
        builder: (_, child) {
          final s = 1 / controller.value.getMaxScaleOnAxis();
          return Transform(
            transform: Matrix4.identity()
              ..scaleByDouble(s, s, 1, 1)
              ..rotateZ(-viewAngle(controller.value)),
            alignment: Alignment(anchorX / width * 2 - 1, anchorY / height * 2 - 1),
            child: child,
          );
        },
      ),
    );
  }
}

/// The shield-shaped marker body: a coloured shield with a white outline.
class _ShieldPainter extends CustomPainter {
  final Color color;
  const _ShieldPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 38, size.height / 46);
    final path = Path()
      ..moveTo(19, 1.5)
      ..lineTo(34.5, 6.8)
      ..lineTo(34.5, 22)
      ..cubicTo(34.5, 32.5, 27, 40.5, 19, 44.5)
      ..cubicTo(11, 40.5, 3.5, 32.5, 3.5, 22)
      ..lineTo(3.5, 6.8)
      ..close();
    canvas.drawShadow(path, Colors.black, 3, false);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2.4..strokeJoin = StrokeJoin.round);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShieldPainter old) => old.color != color;
}

Color pinTint(Pin pin) => switch (pin.kind) {
      PinKind.evening => Tokens.brand,
      PinKind.restaurant => const Color(0xFFB4650F),
      PinKind.facility => pin.color ?? const Color(0xFF6B6460),
      PinKind.show => Tokens.accent,
    };

class PinMarker extends StatelessWidget {
  final Pin pin;
  final bool selected;
  final VoidCallback onTap;
  const PinMarker({super.key, required this.pin, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final glyph = switch (pin.kind) {
      PinKind.restaurant => const Icon(Icons.restaurant_rounded, color: Colors.white, size: 19),
      PinKind.evening => const Icon(Icons.star_rounded, color: Colors.white, size: 19),
      PinKind.facility => Text(pin.emoji ?? '•', style: const TextStyle(fontSize: 15)),
      PinKind.show => Text('${pin.number}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
    };
    final photo = (pin.image ?? '').trim();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(children: [
        Transform.scale(
          scale: selected ? 1.2 : 1,
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: 38,
            height: 46,
            child: photo.isNotEmpty
                ? PhotoPin(
                    url: photo,
                    tint: pinTint(pin),
                    // while the picture loads (or if it cannot), a show pin shows a show symbol: its number is already on the badge
                    // (an emoji, not an icon: a patch cannot add icons to the font already on phones)
                    fallback: pin.kind == PinKind.show ? const Text('🎭', style: TextStyle(fontSize: 16)) : glyph,
                    number: pin.kind == PinKind.show ? pin.number : null,
                  )
                : Stack(alignment: Alignment.topCenter, children: [
                    Positioned.fill(child: CustomPaint(painter: _ShieldPainter(pinTint(pin)))),
                    Positioned(top: 6, left: 0, right: 0, height: 26, child: Center(child: glyph)),
                  ]),
          ),
        ),
        if (pin.nextTime != null && (pin.kind == PinKind.show || pin.kind == PinKind.evening))
          Container(
            margin: const EdgeInsets.only(top: 1),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: const Color(0xFFE8861A), borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(color: Color(0x38000000), blurRadius: 2, offset: Offset(0, 1))]),
            child: Text(fmtTime(pin.nextTime!), maxLines: 1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
          ),
      ]),
    );
  }
}

/// A pin showing the place's picture: a round photo in a white ring, with a point in the pin's colour touching the
/// spot (the bottom middle, like the shield), and the show's number on a small badge. Until the picture has loaded, or if
/// it cannot, the ring shows the pin's colour and symbol instead.
class PhotoPin extends StatelessWidget {
  final String url;
  final Color tint;
  final Widget fallback;
  final int? number;
  const PhotoPin({super.key, required this.url, required this.tint, required this.fallback, this.number});

  @override
  Widget build(BuildContext context) {
    final plain = ColoredBox(color: tint, child: Center(child: fallback));
    return Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
      Positioned(bottom: 0, child: CustomPaint(size: const Size(14, 10), painter: _PointPainter(tint))),
      Positioned(
        top: 0,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 1.5))]),
          padding: const EdgeInsets.all(2.5),
          child: ClipOval(child: KImage(url, fit: BoxFit.cover, cacheWidth: 160, placeholder: (_) => plain, error: (_) => plain)),
        ),
      ),
      if (number != null)
        Positioned(
          top: -5,
          right: -7,
          child: Container(
            constraints: const BoxConstraints(minWidth: 19),
            height: 19,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.6)),
            child: Text('$number', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11, height: 1.1)),
          ),
        ),
    ]);
  }
}

/// The small downward point under a photo pin.
class _PointPainter extends CustomPainter {
  final Color color;
  const _PointPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PointPainter old) => old.color != color;
}

/// The marker's shield at a small size, for headings: the same colour and number or symbol the map shows.
class MiniPin extends StatelessWidget {
  final Pin pin;
  final double height;
  const MiniPin({super.key, required this.pin, this.height = 30});

  @override
  Widget build(BuildContext context) {
    final w = height * 38 / 46, k = height / 46;
    final glyph = switch (pin.kind) {
      PinKind.restaurant => Icon(Icons.restaurant_rounded, color: Colors.white, size: 19 * k),
      PinKind.evening => Icon(Icons.star_rounded, color: Colors.white, size: 19 * k),
      PinKind.facility => Text(pin.emoji ?? '•', style: TextStyle(fontSize: 15 * k)),
      PinKind.show => Text('${pin.number}', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16 * k)),
    };
    return SizedBox(
      width: w,
      height: height,
      child: Stack(alignment: Alignment.topCenter, children: [
        Positioned.fill(child: CustomPaint(painter: _ShieldPainter(pinTint(pin)))),
        Positioned(top: 6 * k, left: 0, right: 0, height: 26 * k, child: Center(child: glyph)),
      ]),
    );
  }
}

class CountBubble extends StatelessWidget {
  final int count;
  final VoidCallback onTap;
  const CountBubble({super.key, required this.count, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: Tokens.brand, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 3, offset: Offset(0, 2))]),
          child: Center(child: Text('$count', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15))),
        ),
      );
}

class AreaBubble extends StatelessWidget {
  final int count;
  final String zone;
  final VoidCallback onTap;
  const AreaBubble({super.key, required this.count, required this.zone, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: Tokens.brand, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 4, offset: Offset(0, 2))]),
            child: Center(child: Text('$count', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17))),
          ),
          const SizedBox(height: 4),
          Container(
            constraints: const BoxConstraints(maxWidth: 130),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(color: const Color(0xD1141414), borderRadius: BorderRadius.circular(999)),
            child: Text(zone, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.2)),
          ),
        ]),
      );
}

/// "You are here": a glowing, pulsing location beacon.
class Beacon extends StatelessWidget {
  final Animation<double> pulse;
  final Color color;
  const Beacon({super.key, required this.pulse, required this.color});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 60,
        height: 60,
        child: Stack(alignment: Alignment.center, children: [
          Container(width: 46, height: 46, decoration: BoxDecoration(color: color.withValues(alpha: 0.18), shape: BoxShape.circle)),
          AnimatedBuilder(
            animation: pulse,
            builder: (_, _) => Transform.scale(
              scale: 0.6 + pulse.value * 2.0,
              child: Container(width: 22, height: 22, decoration: BoxDecoration(color: color.withValues(alpha: 0.45 * (1 - pulse.value)), shape: BoxShape.circle)),
            ),
          ),
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3.5), boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 5, offset: const Offset(0, 1))]),
          ),
        ]),
      );
}

/// The walking route as footprints: a left and a right foot alternating along the path, each pointing the way you walk.
/// The map is drawn zoomed, so sizes and spacing are divided by [scale] to stay the same on the guest's screen at every zoom.
class RoutePainter extends CustomPainter {
  final List<Offset> points;
  final double scale;
  const RoutePainter(this.points, {this.scale = 1});

  static const _stepPx = 21.0; // distance between footprints along the path, on screen
  static const _sidePx = 4.2; // how far each foot sits to the side of the path
  static const _colour = Color(0xFF2B7FFF);

  /// One footprint pointing up, about 8 by 18 px: a broad sole joined to a narrower heel, like a shoe print.
  static Path _foot() {
    final sole = Path()..addOval(Rect.fromCenter(center: const Offset(0, -3.3), width: 8, height: 12));
    final heel = Path()..addOval(Rect.fromCenter(center: const Offset(0, 4.6), width: 5.3, height: 6.6));
    return Path.combine(PathOperation.union, sole, heel);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || scale <= 0) return;
    final foot = _foot();
    final step = _stepPx / scale;
    final side = _sidePx / scale;
    // stop a little short of the destination so the last foot is not hidden under its pin
    final lead = 14 / scale;

    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += (points[i] - points[i - 1]).distance;
    }
    if (total <= lead) return;

    final fill = Paint()..color = _colour;
    final casing = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round;

    var walked = 0.0; // distance along the whole path at the start of the current segment
    var next = step / 2; // where the next footprint goes
    var left = true;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final len = (b - a).distance;
      if (len == 0) continue;
      final dir = (b - a) / len;
      final normal = Offset(-dir.dy, dir.dx);
      final heading = dir.direction + 1.5707963267948966; // the footprint is drawn pointing up
      while (next <= walked + len && next < total - lead) {
        final centre = a + dir * (next - walked) + normal * (left ? -side : side);
        canvas.save();
        canvas.translate(centre.dx, centre.dy);
        canvas.rotate(heading);
        canvas.scale(left ? 1 / scale : -1 / scale, 1 / scale); // a right foot is a left foot mirrored
        canvas.drawPath(foot, casing);
        canvas.drawPath(foot, fill);
        canvas.restore();
        left = !left;
        next += step;
      }
      walked += len;
    }
  }

  @override
  bool shouldRepaint(RoutePainter old) => old.points != points || old.scale != scale;
}

class _ArrowPainter extends CustomPainter {
  final Color color;
  final bool up;
  const _ArrowPainter(this.color, this.up);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    if (up) {
      path
        ..moveTo(0, size.height)
        ..lineTo(size.width / 2, 0)
        ..lineTo(size.width, size.height);
    } else {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width / 2, size.height)
        ..lineTo(size.width, 0);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.color != color;
}

/// The callout over a selected pin: picture, name, distance or next show time, and a link through to the detail page.
/// What the card needs to know about a picture to lay it out: its shape, and the flat colour round its edge if it has one.
class _Look {
  final double aspect;
  final Color? edge;
  const _Look(this.aspect, this.edge);
}

final _looks = <String, _Look>{}; // each picture's look, once known

/// Reads a picture's shape and edge colour once it has loaded (and remembers them), so the card can be laid out to suit it.
class _PictureShape extends StatefulWidget {
  final String? url;
  final Widget Function(double? aspect, Color? edge) builder;
  const _PictureShape({required this.url, required this.builder});
  @override
  State<_PictureShape> createState() => _PictureShapeState();
}

class _PictureShapeState extends State<_PictureShape> {
  _Look? _look;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(_PictureShape old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _measure();
  }

  void _stop() {
    if (_listener != null) _stream?.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  void _measure() {
    _stop();
    final url = widget.url;
    _look = url == null || url.isEmpty ? null : _looks[url];
    if (url == null || url.isEmpty || _look != null) return;
    // a small copy is enough to tell the shape, and spares decoding a big picture twice
    final stream = kImageProvider(url, cacheWidth: 120).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) async {
      _stop();
      final image = info.image;
      Color? edge;
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bytes != null) edge = uniformEdgeColour(bytes.buffer.asUint8List(), image.width, image.height);
      } catch (_) {/* no colour: the card falls back to a box of the picture's own shape */}
      final look = _Look(image.width / image.height, edge);
      _looks[url] = look;
      if (mounted && widget.url == url) setState(() => _look = look);
    }, onError: (_, _) => _stop());
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_look?.aspect, _look?.edge);
}

/// The notice at the top of the map when the guest's position is not known: location is off, or they are away from the park.
class LocationNotice extends StatelessWidget {
  final bool awayFromPark;

  /// The phone reports a fake location: say so, rather than "location is off".
  final bool fake;
  final VoidCallback onEnable, onClose;
  const LocationNotice({super.key, required this.awayFromPark, this.fake = false, required this.onEnable, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dark = context.isDark;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18), boxShadow: softShadow(dark)),
      child: Row(children: [
        Container(width: 38, height: 38, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(fake ? Icons.wrong_location_rounded : awayFromPark ? Icons.map_outlined : Icons.location_off_rounded, color: c.link, size: 20)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fake ? 'A fake location is switched on' : awayFromPark ? 'You seem to be outside the park' : 'Location is off', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, height: 18 / 14, color: c.text)),
            Text(fake ? 'Turn off the mock-location app in your phone settings to see where you really are.' : awayFromPark ? 'Distances and walking directions work once you arrive.' : 'Turn it on to see where you are and how far things are.', style: TextStyle(fontSize: 12.5, height: 17 / 12.5, color: c.sub)),
          ]),
        ),
        if (!awayFromPark && !fake) ...[
          const SizedBox(width: 8),
          Tap(
            onTap: onEnable,
            label: 'Turn on location',
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(999)), child: const Text('Turn on', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white))),
          ),
        ],
        Tap(onTap: onClose, label: 'Dismiss', child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.close_rounded, size: 18, color: c.sub))),
      ]),
    );
  }
}

class Callout extends StatelessWidget {
  final Pin pin;
  final double? distance;
  final bool flipDown;

  /// How far the pointer sits from the middle of the card, sideways: the card may have slid along to stay on the screen.
  final double arrowOffset;
  final Color card, ink, muted;
  final VoidCallback onOpen, onClose;
  const Callout({super.key, required this.pin, required this.distance, required this.flipDown, this.arrowOffset = 0, required this.card, required this.ink, required this.muted, required this.onOpen, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final sub = distance != null
        ? '${fmtDist(distance!)} away · ~${walkMins(distance!)} min walk'
        : pin.nextTime != null
            ? 'Next show ${fmtTime(pin.nextTime!)}'
            : (pin.subtitle ?? pin.zone ?? 'Kynren — The Storied Lands');
    final body = GestureDetector(
      onTap: onOpen,
      child: Container(
        width: calloutW,
        height: calloutH,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Color(0x3D000000), blurRadius: 16, offset: Offset(0, 8))]),
        child: Row(children: [
          // the whole picture is shown: edge to edge when it is about the slot's shape, otherwise in a box of its own shape
          SizedBox(
            width: calloutSlotW,
            height: calloutH,
            child: _PictureShape(
              url: pin.image,
              builder: (aspect, edge) {
                final box = calloutPictureBox(aspect);
                // a logo on a flat background: the whole slot takes the background's colour and the whole logo sits on it,
                // so the picture fills the slot with nothing showing round it
                if (!box.bleed && edge != null && pin.image != null) {
                  return ColoredBox(color: edge, child: KImage(pin.image!, fit: BoxFit.contain, cacheWidth: 900));
                }
                return Center(
                  child: Cover(
                    image: pin.image,
                    color: pinTint(pin),
                    icon: pin.kind == PinKind.restaurant ? Icons.restaurant_rounded : Icons.calendar_month_rounded,
                    height: box.h,
                    width: box.w,
                    radius: box.bleed ? 0 : 12,
                    fit: box.bleed ? BoxFit.cover : BoxFit.contain,
                    underlay: false,
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: Stack(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 30, 8),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(pin.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontWeight: FontWeight.w700, fontSize: 14.5, height: 18 / 14.5, color: ink)),
                  Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 16 / 12, color: muted))),
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(pin.hint ?? (pin.kind == PinKind.restaurant ? 'See the menu' : 'More information'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, decoration: TextDecoration.underline, color: ink))),
                ]),
              ),
              Positioned(
                top: 6,
                right: 8,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onClose,
                  child: SizedBox(width: 24, height: 24, child: Center(child: Text('✕', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: muted)))),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
    // kept on the card (clear of its rounded corners), however far the card has slid
    final reach = calloutW / 2 - 28;
    final arrow = Transform.translate(offset: Offset(arrowOffset.clamp(-reach, reach).toDouble(), 0), child: CustomPaint(size: const Size(18, 11), painter: _ArrowPainter(card, flipDown)));
    return Column(mainAxisSize: MainAxisSize.min, children: flipDown ? [arrow, body] : [body, arrow]);
  }
}
