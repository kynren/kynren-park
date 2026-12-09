import 'dart:async';
import 'package:flutter/material.dart';
import 'package:screen_brightness/screen_brightness.dart';

/// Turns the screen right up, or hands it back to what the guest had. The phone's own, unless a test stands in.
Future<void> Function(bool full) setScreenFull = _viaPhone;

Future<void> _viaPhone(bool full) => full ? ScreenBrightness.instance.setApplicationScreenBrightness(1) : ScreenBrightness.instance.resetApplicationScreenBrightness();

/// How many ticket codes are on screen (the ticket page stays underneath the full-screen view), and what was last asked.
int _showing = 0;
bool _full = false;

void _apply() => scheduleMicrotask(() async {
      final want = _showing > 0;
      if (want == _full) return;
      _full = want;
      try {
        await setScreenFull(want);
      } catch (_) {} // a phone that will not have it: the code still shows
    });

/// The screen at full brightness while [child], a ticket's code, is the thing on show, so a gate scanner can read it.
class BrightScreen extends StatefulWidget {
  final Widget child;
  const BrightScreen({super.key, required this.child});
  @override
  State<BrightScreen> createState() => _BrightScreenState();
}

class _BrightScreenState extends State<BrightScreen> {
  bool _on = false;

  void _set(bool on) {
    if (on == _on) return;
    _on = on;
    _showing += on ? 1 : -1;
    _apply();
  }

  // called again when another page is put over this one, or taken off it
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _set(ModalRoute.of(context)?.isCurrent ?? true);
  }

  @override
  void dispose() {
    _set(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
