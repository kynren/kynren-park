/// The app's camera screen for reading codes: the camera behind, dimmed all but a framed square with a line sweeping it,
/// a bar on top (close, what this is for, torch) and a panel underneath saying what to do.
library;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'ph.dart';
import 'tap.dart';

const _night = Color(0xFF0B1224);

class ScannerView extends StatefulWidget {
  final MobileScannerController controller;
  final void Function(BarcodeCapture capture) onDetect;
  final VoidCallback onClose;

  /// All already in the guest's language.
  final String title, hint, needCamera;
  final String? error;

  /// What sits in the panel under the hint (a button, or what can be scanned).
  final Widget? footer;

  const ScannerView({super.key, required this.controller, required this.onDetect, required this.onClose, required this.title, required this.hint, required this.needCamera, this.error, this.footer});

  @override
  State<ScannerView> createState() => _ScannerViewState();
}

class _ScannerViewState extends State<ScannerView> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))..repeat(reverse: true);

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final media = MediaQuery.of(context);
    final problem = (widget.error ?? '').isEmpty ? null : widget.error;
    return Scaffold(
      backgroundColor: _night,
      body: Column(children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            MobileScanner(
              controller: widget.controller,
              onDetect: widget.onDetect,
              errorBuilder: (context, error) => _NeedCamera(text: widget.needCamera, onAllow: () => widget.controller.start()),
            ),
            // the frame is put away when there is no camera to aim: it would lie over the words asking for one
            ValueListenableBuilder(
              valueListenable: widget.controller,
              builder: (_, state, _) => state.error != null
                  ? const SizedBox.shrink()
                  : IgnorePointer(
                      child: LayoutBuilder(builder: (context, box) {
                        final side = (box.maxWidth * 0.72).clamp(0.0, box.maxHeight * 0.62).clamp(0.0, 300.0);
                        final frame = Rect.fromCenter(center: Offset(box.maxWidth / 2, box.maxHeight * 0.52), width: side, height: side);
                        return AnimatedBuilder(animation: _sweep, builder: (_, _) => CustomPaint(size: Size.infinite, painter: _FramePainter(frame, Curves.easeInOut.transform(_sweep.value))));
                      }),
                    ),
            ),
            Positioned(
              left: 14,
              right: 14,
              top: media.padding.top + 10,
              child: Row(children: [
                _Round(label: tr('Close'), onTap: widget.onClose, child: const Icon(Ph.x, color: Colors.white, size: 22)),
                Expanded(
                  child: Text(widget.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: Tokens.display, color: Colors.white, fontSize: 18, height: 1.2, fontWeight: FontWeight.w800, shadows: [Shadow(color: Color(0x99000000), blurRadius: 8)])),
                ),
                ValueListenableBuilder(
                  valueListenable: widget.controller,
                  builder: (_, state, _) {
                    // a phone with no torch (or no camera yet) keeps the title centred with an empty space
                    if (state.error != null || state.torchState == TorchState.unavailable) return const SizedBox(width: 44);
                    final on = state.torchState == TorchState.on;
                    return _Round(
                      label: on ? tr('Turn the torch off') : tr('Turn the torch on'),
                      onTap: () => widget.controller.toggleTorch(),
                      back: on ? Colors.white : null,
                      child: const Text('🔦', style: TextStyle(fontSize: 19)), // an emoji: a patch cannot add icons
                    );
                  },
                ),
              ]),
            ),
            if (problem != null)
              Positioned(
                left: 24,
                right: 24,
                bottom: 18,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    decoration: BoxDecoration(color: Tokens.accent, borderRadius: BorderRadius.circular(999)),
                    child: Text(problem, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
                  ),
                ),
              ),
          ]),
        ),
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(22, 18, 22, 18 + media.padding.bottom),
          decoration: BoxDecoration(color: c.card, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(widget.hint, textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, height: 1.35, fontWeight: FontWeight.w800, color: c.text)),
            if (widget.footer != null) Padding(padding: const EdgeInsets.only(top: 14), child: widget.footer),
          ]),
        ),
      ]),
    );
  }
}

class _Round extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final Color? back;
  const _Round({required this.label, required this.onTap, required this.child, this.back});

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: label,
        child: Container(width: 44, height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: back ?? const Color(0x80000000), shape: BoxShape.circle), child: child),
      );
}

/// Asking for the camera, in place of its picture.
class _NeedCamera extends StatelessWidget {
  final String text;
  final VoidCallback onAllow;
  const _NeedCamera({required this.text, required this.onAllow});

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: _night,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 80, 32, 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 84, height: 84, decoration: const BoxDecoration(color: Color(0x1FFFFFFF), shape: BoxShape.circle), child: const Icon(Ph.qrCode, color: Colors.white, size: 40)),
              const SizedBox(height: 18),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 15, height: 1.45)),
              const SizedBox(height: 22),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Tokens.accent, padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 34), shape: const StadiumBorder()),
                onPressed: onAllow,
                child: Text(tr('Allow camera'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            ]),
          ),
        ),
      );
}

/// Dims everything outside [frame], marks its corners and draws the sweeping line [at] 0 (top) to 1 (bottom).
class _FramePainter extends CustomPainter {
  final Rect frame;
  final double at;
  const _FramePainter(this.frame, this.at);

  @override
  void paint(Canvas canvas, Size size) {
    const radius = Radius.circular(26);
    final window = RRect.fromRectAndRadius(frame, radius);
    // everything but the window: the even-odd rule leaves the inner shape unpainted
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(window),
      Paint()..color = const Color(0x99060B18),
    );
    canvas.drawRRect(window, Paint()..color = const Color(0x40FFFFFF)..style = PaintingStyle.stroke..strokeWidth = 1.5);

    // the four corners, in the park's red
    final corner = Paint()
      ..color = Tokens.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    const arm = 34.0, r = 26.0;
    for (final (x, y, dx, dy) in [(frame.left, frame.top, 1.0, 1.0), (frame.right, frame.top, -1.0, 1.0), (frame.left, frame.bottom, 1.0, -1.0), (frame.right, frame.bottom, -1.0, -1.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * (r + arm))
          ..lineTo(x, y + dy * r)
          ..arcToPoint(Offset(x + dx * r, y), radius: const Radius.circular(r), clockwise: dx == dy)
          ..lineTo(x + dx * (r + arm), y),
        corner,
      );
    }

    final lineY = frame.top + 18 + (frame.height - 36) * at;
    final line = Rect.fromLTRB(frame.left + 16, lineY - 1.5, frame.right - 16, lineY + 1.5);
    canvas.drawRect(line, Paint()..shader = const LinearGradient(colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)]).createShader(line));
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.at != at || old.frame != frame;
}
