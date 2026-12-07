import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';

/// What the sky is doing, as far as the picture on Home needs to know.
enum Sky { sun, moon, partly, cloud, fog, rain, snow, storm }

/// From an Open-Meteo weather code. [night] turns a clear sky into a moon.
Sky skyOf(int? code, {bool night = false}) => switch (code) {
      null => Sky.cloud,
      0 || 1 => night ? Sky.moon : Sky.sun,
      2 => night ? Sky.cloud : Sky.partly,
      45 || 48 => Sky.fog,
      >= 51 && <= 67 || >= 80 && <= 82 => Sky.rain,
      >= 71 && <= 77 || 85 || 86 => Sky.snow,
      >= 95 => Sky.storm,
      _ => Sky.cloud,
    };

/// The card's colours for that sky, deep enough for white words on them.
List<Color> skyColors(Sky sky, {bool night = false}) {
  if (night) return const [Color(0xFF16213F), Color(0xFF34466F)];
  return switch (sky) {
    Sky.sun => const [Color(0xFF1F5FC4), Color(0xFF3F8BE0)],
    Sky.moon => const [Color(0xFF16213F), Color(0xFF34466F)],
    Sky.partly => const [Color(0xFF2F63A8), Color(0xFF5688C2)],
    Sky.cloud => const [Color(0xFF46587C), Color(0xFF6A7DA0)],
    Sky.fog => const [Color(0xFF47556C), Color(0xFF6E7E97)],
    Sky.rain => const [Color(0xFF27406A), Color(0xFF47648F)],
    Sky.snow => const [Color(0xFF3F669A), Color(0xFF6C90BE)],
    Sky.storm => const [Color(0xFF2B2E52), Color(0xFF50547D)],
  };
}

/// The top of Home: the welcome and today's opening line, with the weather drawn beside them on a sky of its own colour.
class SkyCard extends StatelessWidget {
  final String greeting, line;
  final double temperature;
  final String words;
  final int? code;

  /// The chance of rain this hour, said only when it is worth saying.
  final int? rain;
  final bool night;
  const SkyCard({super.key, required this.greeting, required this.line, required this.temperature, required this.words, this.code, this.rain, this.night = false});

  @override
  Widget build(BuildContext context) {
    final sky = skyOf(code, night: night);
    final colours = skyColors(sky, night: night);
    final wet = rain != null && rain! >= 30;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Tokens.radiusCard),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colours),
        boxShadow: [BoxShadow(color: colours.first.withValues(alpha: 0.28), blurRadius: 14, offset: const Offset(0, 6))],
      ),
      child: Stack(children: [
        // two soft rings of light behind the weather
        Positioned(right: -34, top: -46, child: _Glow(size: 150, alpha: 0.08)),
        Positioned(right: 2, top: -12, child: _Glow(size: 84, alpha: 0.07)),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 15, 14, 15),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(greeting, style: const TextStyle(fontFamily: Tokens.display, fontSize: 21, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: Colors.white)),
                const SizedBox(height: 7),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF6EE7A0), shape: BoxShape.circle)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(line, style: const TextStyle(fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w500, color: Color(0xEBFFFFFF)))),
                ]),
              ]),
            ),
            const SizedBox(width: 10),
            Semantics(
              label: wet
                  ? tr('{temp} degrees, {words}, {rain} percent chance of rain', args: {'temp': temperature.round(), 'words': words, 'rain': rain})
                  : tr('{temp} degrees, {words}', args: {'temp': temperature.round(), 'words': words}),
              excludeSemantics: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 82, maxWidth: 110),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SkyArt(sky: sky, size: 52),
                  Text('${temperature.round()}°', style: const TextStyle(fontFamily: Tokens.display, fontSize: 26, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white)),
                  Text(wet ? '$words · $rain%' : words, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, height: 15 / 11.5, fontWeight: FontWeight.w600, color: Color(0xDBFFFFFF))),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Glow extends StatelessWidget {
  final double size, alpha;
  const _Glow({required this.size, required this.alpha});
  @override
  Widget build(BuildContext context) => IgnorePointer(child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: alpha))));
}

/// The weather, drawn: sun, moon, cloud and what falls from it. Drawn rather than taken from an icon font, so it has its
/// own colours.
class SkyArt extends StatelessWidget {
  final Sky sky;
  final double size;
  const SkyArt({super.key, required this.sky, this.size = 52});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _SkyPainter(sky));
}

class _SkyPainter extends CustomPainter {
  final Sky sky;
  const _SkyPainter(this.sky);

  static const _gold = Color(0xFFFFCB45);
  static const _moonlight = Color(0xFFF6EBB9);
  static const _white = Color(0xFFFFFFFF);
  static const _shade = Color(0xFFC9D6EA);
  static const _water = Color(0xFFA9D6FF);

  Paint _fill(Color c) => Paint()..color = c;
  Paint _line(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  void _sun(Canvas canvas, Offset at, double r) {
    canvas.drawCircle(at, r, _fill(_gold));
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(at + d * (r + 4.5), at + d * (r + 8.5), _line(_gold, 3.2));
    }
  }

  /// A cloud whose flat bottom sits at [base], centred on [x].
  void _cloud(Canvas canvas, double x, double base, double scale, Color colour) {
    canvas.save();
    canvas.translate(x, base);
    canvas.scale(scale);
    final p = _fill(colour);
    canvas.drawCircle(const Offset(-13, -9), 9, p);
    canvas.drawCircle(const Offset(0, -15), 13, p);
    canvas.drawCircle(const Offset(13, -9), 9, p);
    canvas.drawRRect(RRect.fromLTRBR(-22, -12, 22, 0, const Radius.circular(6)), p);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    switch (sky) {
      case Sky.sun:
        _sun(canvas, const Offset(32, 32), 14);
      case Sky.moon:
        final whole = Path()..addOval(Rect.fromCircle(center: const Offset(31, 32), radius: 18));
        final bite = Path()..addOval(Rect.fromCircle(center: const Offset(41, 25), radius: 15));
        canvas.drawPath(Path.combine(PathOperation.difference, whole, bite), _fill(_moonlight));
        canvas.drawCircle(const Offset(50, 14), 1.8, _fill(_white));
        canvas.drawCircle(const Offset(55, 30), 1.3, _fill(_white));
      case Sky.partly:
        _sun(canvas, const Offset(41, 23), 10);
        _cloud(canvas, 28, 52, 1, _white);
      case Sky.cloud:
        _cloud(canvas, 40, 40, 0.82, _shade);
        _cloud(canvas, 28, 52, 1, _white);
      case Sky.fog:
        _cloud(canvas, 32, 34, 0.98, _white);
        canvas.drawLine(const Offset(12, 42), const Offset(46, 42), _line(_shade, 3.6));
        canvas.drawLine(const Offset(20, 50), const Offset(54, 50), _line(_white, 3.6));
        canvas.drawLine(const Offset(15, 58), const Offset(40, 58), _line(_shade, 3.6));
      case Sky.rain:
        _cloud(canvas, 32, 40, 1.05, _white);
        for (final x in const [21.0, 33.0, 45.0]) {
          canvas.drawLine(Offset(x, 47), Offset(x - 4, 57), _line(_water, 3.6));
        }
      case Sky.snow:
        _cloud(canvas, 32, 40, 1.05, _white);
        for (final o in const [Offset(20, 49), Offset(33, 56), Offset(45, 48)]) {
          canvas.drawCircle(o, 3.2, _fill(_white));
        }
      case Sky.storm:
        _cloud(canvas, 32, 38, 1.05, _shade);
        final bolt = Path()
          ..moveTo(34, 36)
          ..lineTo(24, 51)
          ..lineTo(31, 51)
          ..lineTo(27, 63)
          ..lineTo(42, 45)
          ..lineTo(34, 45)
          ..lineTo(39, 36)
          ..close();
        canvas.drawPath(bolt, _fill(_gold));
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => old.sky != sky;
}
