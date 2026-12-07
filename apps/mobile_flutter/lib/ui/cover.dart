import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'flat_art.dart';
import 'header_art.dart';
import 'kimage.dart';
import 'skeleton.dart';
import 'ph.dart';
import 'show_icon.dart';

/// Mix a colour with black (amount < 0) or white (amount > 0).
Color shade(Color c, double amount) => amount < 0 ? Color.lerp(c, Colors.black, -amount)! : Color.lerp(c, Colors.white, amount)!;

/// Parse "#rrggbb"; anything else falls back to [fallback].
Color parseHex(String? hex, Color fallback) {
  if (hex == null) return fallback;
  final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(hex);
  return m == null ? fallback : Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// The size and corners of the small square picture that leads every row in the app.
const thumbSize = 52.0;
const thumbRadius = 13.0;

/// A small square in the thing's colour with its symbol: stands in for a picture where there is none.
class IconSquare extends StatelessWidget {
  final IconData icon;
  final Color color;

  /// A show or attraction: the castle is drawn instead of [icon].
  final bool castle;
  const IconSquare({super.key, required this.icon, required this.color, this.castle = false});

  @override
  Widget build(BuildContext context) => Container(
        width: thumbSize,
        height: thumbSize,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(thumbRadius),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [shade(color, -0.3), shade(color, 0.12)]),
        ),
        child: Center(child: castle ? const ShowIcon(size: 28, color: Colors.white) : Icon(icon, color: Colors.white, size: 24)),
      );
}

/// The small square picture beside the words: a photo fills it, a logo sits whole on its own colour, and without a
/// picture it shows the thing's symbol.
class RowPicture extends StatelessWidget {
  final String? image;
  final Color color;
  final IconData icon;
  final bool castle;
  const RowPicture({super.key, this.image, required this.color, required this.icon, this.castle = false});

  @override
  Widget build(BuildContext context) => (image ?? '').isEmpty
      ? IconSquare(icon: icon, color: color, castle: castle)
      : Cover(image: image, color: color, icon: icon, castle: castle, width: thumbSize, height: thumbSize, radius: thumbRadius, fit: BoxFit.cover);
}

/// The picture at the top of a card or the left of a row: the photo when there is one, otherwise an
/// illustrated panel in the thing's own colour with the park's hills along the bottom.
///
/// A photo is shown whole: it is fitted inside the box and the space left over is filled with a soft, dimmed copy of
/// itself, so there are no bare bars. With [fit] set to [BoxFit.cover] a photo instead fills the box edge to edge (the
/// edges that do not fit are trimmed). A logo on a flat colour is always shown whole, on that colour.
class Cover extends StatelessWidget {
  final String? image;
  final Color color;
  final IconData icon;
  final bool castle;
  final double? height, width;
  final double radius;
  final bool art;
  final BoxFit fit;

  /// With a fitted picture ([BoxFit.contain]), whether the space round it is filled with a blurred copy. Without it, the picture is just drawn.
  final bool underlay;
  final Widget? child;
  const Cover({
    super.key,
    this.image,
    this.color = const Color(0xFF1B2B4B),
    this.icon = Ph.starFill,
    this.castle = false,
    this.height = 150,
    this.width,
    this.radius = 0,
    this.art = true,
    this.fit = BoxFit.contain,
    this.underlay = true,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final h = height;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        height: h,
        width: width,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (image != null && image!.isNotEmpty && !underlay)
              KImage(image!, fit: fit, cacheWidth: 900, placeholder: (_) => const Skeleton(radius: 0))
            else if (image != null && image!.isNotEmpty)
              ByPictureKind(
                url: image!,
                builder: (_, flat) => Stack(fit: StackFit.expand, children: [
                  if (flat != null) ...[
                    // a logo: whole, on its own colour (or the thing's colour when it sits on nothing)
                    ColoredBox(color: flat.a == 0 ? shade(color, -0.2) : flat),
                    KImage(image!, fit: BoxFit.contain, cacheWidth: 900),
                  ] else if (fit != BoxFit.contain)
                    KImage(image!, fit: fit, cacheWidth: 900, placeholder: (_) => const Skeleton(radius: 0))
                  else ...[
                    ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                      child: KImage(image!, cacheWidth: 120),
                    ),
                    const ColoredBox(color: Color(0x47000000)),
                    KImage(image!, fit: BoxFit.contain, cacheWidth: 900, placeholder: (_) => const Skeleton(radius: 0)),
                  ],
                ]),
              )
            else ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [shade(color, -0.35), shade(color, 0.12)]),
                ),
              ),
              if (art && (h ?? 0) >= 90) const HeaderArt(),
              Padding(
                padding: EdgeInsets.only(bottom: (h ?? 0) >= 160 ? h! * 0.34 : 14),
                child: Center(
                  child: castle
                      ? ShowIcon(color: Colors.white.withValues(alpha: 0.65), size: ((h ?? 150) * 0.44).clamp(0, 64).toDouble())
                      : Icon(icon, color: Colors.white.withValues(alpha: 0.55), size: ((h ?? 150) * 0.38).clamp(0, 54).toDouble()),
                ),
              ),
            ],
            ?child,
          ],
        ),
      ),
    );
  }
}
