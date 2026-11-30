import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/widgets.dart' show Matrix4;
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/screens/map/map_logic.dart';

void main() {
  const canvas = Size(1000, 800), vp = Size(400, 600);

  test('composeView puts the chosen map point under the chosen screen point, at any turn', () {
    for (final angle in [0.0, 0.7, -1.9, math.pi]) {
      final m = composeView(scale: 2.5, angle: angle, content: const Offset(300, 120), screen: const Offset(200, 300));
      final on = viewToScreen(m, const Offset(300, 120));
      expect(on.dx, closeTo(200, 1e-6));
      expect(on.dy, closeTo(300, 1e-6));
      expect(viewAngle(m), closeTo(math.atan2(math.sin(angle), math.cos(angle)), 1e-9));
      expect(m.getMaxScaleOnAxis(), closeTo(2.5, 1e-9));
      final back = viewToContent(m, on);
      expect(back.dx, closeTo(300, 1e-6));
      expect(back.dy, closeTo(120, 1e-6));
    }
  });

  test('unrotated, the map cannot be dragged off its edges', () {
    final far = composeView(scale: 1.5, angle: 0, content: const Offset(0, 0), screen: const Offset(300, 200));
    final m = clampView(far, canvas, vp);
    expect(m.storage[12], 0);
    expect(m.storage[13], 0);
  });

  test('with room under a card, the bottom edge may come up by that much and no more', () {
    // scale 1.5: the map is 1200 tall on a 600 screen, so its bottom edge sits at 600 when it is dragged as far up as it goes
    final far = composeView(scale: 1.5, angle: 0, content: const Offset(0, 1200), screen: const Offset(0, 0));
    expect(clampView(far, canvas, vp).storage[13], -600);
    expect(clampView(far, canvas, vp, slackBottom: 250).storage[13], -850);
  });

  // The four corners of the part of the screen that must show the picture, read back in picture units.
  List<Offset> cornersOnPicture(Matrix4 m, {double slack = 0}) => [
        viewToContent(m, Offset.zero),
        viewToContent(m, Offset(vp.width, 0)),
        viewToContent(m, Offset(0, vp.height - slack)),
        viewToContent(m, Offset(vp.width, vp.height - slack)),
      ];
  void expectFilled(Matrix4 m, {double slack = 0}) {
    for (final c in cornersOnPicture(m, slack: slack)) {
      expect(c.dx, inInclusiveRange(-1e-6, canvas.width + 1e-6));
      expect(c.dy, inInclusiveRange(-1e-6, canvas.height + 1e-6));
    }
  }

  test('turned, the whole screen stays on the picture: no background shows at the corners', () {
    for (final angle in [0.2, 0.8, -0.8, math.pi / 4, math.pi / 2, 2.5, math.pi]) {
      for (final spot in const [Offset(-900, -900), Offset(500, 400), Offset(2000, 50), Offset(30, 1500)]) {
        final far = composeView(scale: 1.0, angle: angle, content: spot, screen: const Offset(200, 300));
        final m = clampView(far, canvas, vp);
        expectFilled(m);
        expect(viewAngle(m), closeTo(math.atan2(math.sin(angle), math.cos(angle)), 1e-9));
      }
    }
  });

  test('turning zooms in only as far as needed, and never zooms out', () {
    // a phone-shaped picture exactly as wide as the screen: turned 45 degrees, the screen needs more width than that
    const phone = Size(400, 1300);
    final m = clampView(composeView(scale: 1.0, angle: math.pi / 4, content: const Offset(200, 650), screen: const Offset(200, 300)), phone, vp);
    final need = (vp.width + vp.height) * math.cos(math.pi / 4) / phone.width;
    expect(m.getMaxScaleOnAxis(), closeTo(need, 1e-9));
    // a picture with room to spare needs no zoom at that angle
    final wide = clampView(composeView(scale: 1.0, angle: math.pi / 4, content: const Offset(500, 400), screen: const Offset(200, 300)), canvas, vp);
    expect(wide.getMaxScaleOnAxis(), closeTo(1.0, 1e-9));
    final zoomed = clampView(composeView(scale: 4.0, angle: math.pi / 4, content: const Offset(500, 400), screen: const Offset(200, 300)), canvas, vp);
    expect(zoomed.getMaxScaleOnAxis(), closeTo(4.0, 1e-9));
  });

  test('a view that already shows only the picture is left exactly as it is', () {
    final ok = composeView(scale: 3.0, angle: 0.6, content: const Offset(500, 400), screen: Offset(vp.width / 2, vp.height / 2));
    expect(clampView(ok, canvas, vp), ok);
  });

  test('turned with a card up, the strip under the card may run off the picture', () {
    final far = composeView(scale: 2.0, angle: 0.5, content: const Offset(500, 2000), screen: const Offset(200, 300));
    final m = clampView(far, canvas, vp, slackBottom: 250);
    expectFilled(m, slack: 250);
  });

  test('angleDelta takes the short way round', () {
    expect(angleDelta(3.0, -3.0), closeTo(2 * math.pi - 6.0, 1e-9));
    expect(angleDelta(0, 0.5), closeTo(0.5, 1e-9));
  });
}
