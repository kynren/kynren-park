import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../l10n/tr.dart';
import '../../ui/cover.dart';
import '../../ui/kimage.dart';
import '../../ui/tap.dart';
import 'map_logic.dart';
import '../../ui/ph.dart';
import '../../ui/show_icon.dart';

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
    final glyph = pin.spread != null && pin.emoji != '🎭' ? Text(pin.emoji ?? '•', style: const TextStyle(fontSize: 16)) : switch (pin.kind) {
      PinKind.restaurant => const Icon(Ph.forkKnife, color: Colors.white, size: 19),
      PinKind.evening => const ShowIcon(size: 21, color: Colors.white),
      PinKind.facility => Text(pin.emoji ?? '•', style: const TextStyle(fontSize: 15)),
      PinKind.show => const ShowIcon(size: 21, color: Colors.white),
    };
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
            child: RoundPin(url: (pin.image ?? '').trim(), tint: pinTint(pin), symbol: glyph),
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

/// Every marker's shape: a circle in a white ring, with a point in the pin's colour touching the spot (the bottom
/// middle). The circle holds the place's picture when it has one; otherwise, and until the picture has loaded or if it
/// cannot, the pin's colour and symbol.
class RoundPin extends StatelessWidget {
  final String url;
  final Color tint;
  final Widget symbol;
  const RoundPin({super.key, required this.url, required this.tint, required this.symbol});

  @override
  Widget build(BuildContext context) {
    final plain = ColoredBox(color: tint, child: Center(child: symbol));
    return Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
      Positioned(bottom: 0, child: CustomPaint(size: const Size(14, 10), painter: _PointPainter(tint))),
      Positioned(
        top: 0,
        child: Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 1.5))]),
          padding: const EdgeInsets.all(2.5),
          child: ClipOval(child: url.isEmpty ? SizedBox.expand(child: plain) : KImage(url, fit: BoxFit.cover, cacheWidth: 160, placeholder: (_) => plain, error: (_) => plain)),
        ),
      ),
    ]);
  }
}

/// The small downward point under a pin.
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

/// The marker at a small size, for headings: the same shape, colour and symbol the map shows.
class MiniPin extends StatelessWidget {
  final Pin pin;
  final double height;
  const MiniPin({super.key, required this.pin, this.height = 30});

  @override
  Widget build(BuildContext context) {
    final symbol = pin.spread != null && pin.emoji != '🎭' ? Text(pin.emoji ?? '•', style: const TextStyle(fontSize: 16)) : switch (pin.kind) {
      PinKind.restaurant => const Icon(Ph.forkKnife, color: Colors.white, size: 19),
      PinKind.facility => Text(pin.emoji ?? '•', style: const TextStyle(fontSize: 15)),
      PinKind.show || PinKind.evening => const ShowIcon(size: 21, color: Colors.white),
    };
    return SizedBox(
      width: height * 38 / 46,
      height: height,
      child: FittedBox(child: SizedBox(width: 38, height: 46, child: RoundPin(url: '', tint: pinTint(pin), symbol: symbol))),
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
        Container(width: 38, height: 38, decoration: BoxDecoration(color: c.tint, shape: BoxShape.circle), child: Icon(fake ? Ph.gpsSlashFill : awayFromPark ? Ph.mapTrifold : Ph.gpsSlash, color: c.link, size: 20)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fake ? tr('A fake location is switched on') : awayFromPark ? tr('You seem to be outside the park') : tr('Location is off'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, height: 18 / 14, color: c.text)),
            Text(fake ? tr('Turn off the mock-location app in your phone settings to see where you really are.') : awayFromPark ? tr('Distances and walking directions work once you arrive.') : tr('Turn it on to see where you are and how far things are.'), style: TextStyle(fontSize: 12.5, height: 17 / 12.5, color: c.sub)),
          ]),
        ),
        if (!awayFromPark && !fake) ...[
          const SizedBox(width: 8),
          Tap(
            onTap: onEnable,
            label: tr('Turn on location'),
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(999)), child: Text(tr('Turn on'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white))),
          ),
        ],
        Tap(onTap: onClose, label: tr('Dismiss'), child: Padding(padding: const EdgeInsets.all(8), child: Icon(Ph.x, size: 18, color: c.sub))),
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
        ? tr('{distance} away · ~{n} min walk', args: {'distance': fmtDist(distance!), 'n': walkMins(distance!)})
        : pin.nextTime != null
            ? tr('Next show {time}', args: {'time': fmtTime(pin.nextTime!)})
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
                    icon: pin.kind == PinKind.restaurant ? Ph.forkKnife : Ph.calendarBlank,
                    castle: pin.kind != PinKind.restaurant,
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
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(pin.hint ?? (pin.kind == PinKind.restaurant ? tr('See the menu') : tr('More information')), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, decoration: TextDecoration.underline, color: ink))),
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

/// The height of a map filter, and so of the rows that hold them.
const mapChipHeight = 40.0;

/// The height of the bar of marker groups.
const mapGroupsHeight = 62.0;

/// The marker groups in one bar, all in view: each is a symbol over its name, solid in the theme colour when on.
class MapGroups extends StatelessWidget {
  final List<({String label, bool on, Color colour, Widget Function(Color colour) symbol, VoidCallback onTap})> groups;
  const MapGroups({super.key, required this.groups});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dark = context.isDark;
    return Container(
      height: mapGroupsHeight,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.line.withValues(alpha: dark ? 0.55 : 1)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.16), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Row(children: [
        for (final g in groups)
          Expanded(
            child: Semantics(
              selected: g.on,
              child: Tap(
                onTap: g.onTap,
                label: g.label,
                child: ExcludeSemantics(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(color: g.on ? c.primary : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      SizedBox(height: 22, child: Center(child: g.symbol(g.on ? Colors.white : (dark ? Color.lerp(g.colour, Colors.white, 0.35)! : g.colour)))),
                      const SizedBox(height: 3),
                      // a long word in another language is made smaller rather than cut off
                      FittedBox(fit: BoxFit.scaleDown, child: Text(g.label, maxLines: 1, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5, color: g.on ? Colors.white : c.text))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// One of the filters floating over the map: its symbol in a small round badge, then its name. Solid in the theme colour
/// when on. The shadow is kept small: these sit in rows that scroll, and a wide one is cut off by the row into a grey band.
class MapChip extends StatelessWidget {
  final String label;
  final bool on;

  /// Draws the symbol in the colour that suits the badge.
  final Widget Function(Color colour) symbol;

  /// The badge's colour while the filter is off.
  final Color colour;
  final VoidCallback onTap;
  const MapChip({super.key, required this.label, required this.on, required this.symbol, required this.colour, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dark = context.isDark;
    // mid tones are lifted on the night theme, where they would sink into the card
    final ink = dark ? Color.lerp(colour, Colors.white, 0.35)! : colour;
    return Tap(
      onTap: onTap,
      label: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: mapChipHeight,
        padding: const EdgeInsets.fromLTRB(5, 0, 15, 0),
        decoration: BoxDecoration(
          color: on ? c.primary : c.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: on ? Colors.white.withValues(alpha: 0.35) : c.line.withValues(alpha: dark ? 0.55 : 1)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.16), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: on ? Colors.white.withValues(alpha: 0.2) : colour.withValues(alpha: dark ? 0.28 : 0.13)),
            child: ExcludeSemantics(child: symbol(on ? Colors.white : ink)),
          ),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: on ? Colors.white : c.text)),
        ]),
      ),
    );
  }
}
