/// The park's own symbol for a show or an attraction: a castle tower with its gate and a flag flying. Drawn in code, so it
/// needs no picture and no icon font, and takes any colour and size.
library;

import 'package:flutter/material.dart';

class ShowIcon extends StatelessWidget {
  final double? size;
  final Color? color;
  const ShowIcon({super.key, this.size, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    return SizedBox(width: side, height: side, child: CustomPaint(painter: _Castle(color ?? theme.color ?? const Color(0xFF1B2B4B))));
  }
}

class _Castle extends CustomPainter {
  final Color color;
  const _Castle(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24); // drawn on a 24 by 24 grid
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      // a little heavier when small, so it holds up beside the icon font
      ..strokeWidth = size.width < 20 ? 2.0 : 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // the tower and its battlements
    canvas.drawPath(
      Path()
        ..moveTo(5, 21)
        ..lineTo(5, 8)
        ..lineTo(7.8, 8)
        ..lineTo(7.8, 10.5)
        ..lineTo(10.6, 10.5)
        ..lineTo(10.6, 8)
        ..lineTo(13.4, 8)
        ..lineTo(13.4, 10.5)
        ..lineTo(16.2, 10.5)
        ..lineTo(16.2, 8)
        ..lineTo(19, 8)
        ..lineTo(19, 21),
      line,
    );
    // the ground, the arched gate and the flagpole
    canvas.drawPath(
      Path()
        ..moveTo(3, 21)
        ..lineTo(21, 21)
        ..moveTo(9.5, 21)
        ..lineTo(9.5, 17)
        ..arcToPoint(const Offset(14.5, 17), radius: const Radius.circular(2.5))
        ..lineTo(14.5, 21)
        ..moveTo(12, 8)
        ..lineTo(12, 2),
      line,
    );
    final flag = Path()
      ..moveTo(12, 2.3)
      ..lineTo(16.5, 3.7)
      ..lineTo(12, 5.1)
      ..close();
    canvas.drawPath(flag, Paint()..color = color);
    canvas.drawPath(flag, line..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_Castle old) => old.color != color;
}
