import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'kimage.dart';
import 'tap.dart';

/// The player's symbols. Drawn here: a new symbol from the icon font could not reach phones in a quick update.
enum Glyph { play, pause, again, back10, forward10, sound, muted, expand, shrink }

class GlyphIcon extends StatelessWidget {
  final Glyph glyph;
  final double size;
  const GlyphIcon(this.glyph, {super.key, required this.size});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _GlyphPainter(glyph));
}

class _GlyphPainter extends CustomPainter {
  final Glyph glyph;
  const _GlyphPainter(this.glyph);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final fill = Paint()..color = Colors.white;
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2, s * 0.08)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path shape(List<(double, double)> points) => Path()..addPolygon([for (final p in points) Offset(p.$1 * s, p.$2 * s)], true);
    void stroke(List<(double, double)> points) => canvas.drawPath(Path()..addPolygon([for (final p in points) Offset(p.$1 * s, p.$2 * s)], false), line);

    // an open ring ending in an arrow head at the top
    void turn({required bool backwards}) {
      canvas.save();
      if (backwards) {
        canvas.translate(s, 0);
        canvas.scale(-1, 1);
      }
      canvas.drawArc(Rect.fromCircle(center: Offset(s / 2, s / 2), radius: s * 0.38), -math.pi / 2 + 0.95, math.pi * 2 - 0.95, false, line);
      canvas.drawPath(shape(const [(0.47, 0.0), (0.66, 0.12), (0.47, 0.24)]), fill);
      canvas.restore();
    }

    void speaker() => canvas.drawPath(shape(const [(0.12, 0.36), (0.28, 0.36), (0.50, 0.17), (0.50, 0.83), (0.28, 0.64), (0.12, 0.64)]), fill);

    switch (glyph) {
      case Glyph.play:
        final triangle = shape(const [(0.30, 0.20), (0.80, 0.50), (0.30, 0.80)]);
        canvas.drawPath(triangle, fill);
        canvas.drawPath(triangle, line); // softens the corners
      case Glyph.pause:
        for (final x in const [0.24, 0.58]) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * s, s * 0.19, s * 0.18, s * 0.62), Radius.circular(s * 0.06)), fill);
        }
      case Glyph.again:
        turn(backwards: true);
      case Glyph.back10 || Glyph.forward10:
        turn(backwards: glyph == Glyph.back10);
        final ten = TextPainter(text: TextSpan(text: '10', style: TextStyle(color: Colors.white, fontSize: s * 0.30, fontWeight: FontWeight.w800, height: 1)), textDirection: TextDirection.ltr)..layout();
        ten.paint(canvas, Offset((s - ten.width) / 2, (s - ten.height) / 2 + s * 0.02));
        ten.dispose();
      case Glyph.sound:
        speaker();
        for (final r in const [0.14, 0.30]) {
          canvas.drawArc(Rect.fromCircle(center: Offset(s * 0.55, s * 0.5), radius: r * s), -0.8, 1.6, false, line);
        }
      case Glyph.muted:
        speaker();
        stroke(const [(0.64, 0.38), (0.88, 0.62)]);
        stroke(const [(0.88, 0.38), (0.64, 0.62)]);
      case Glyph.expand:
        stroke(const [(0.16, 0.36), (0.16, 0.16), (0.36, 0.16)]);
        stroke(const [(0.64, 0.16), (0.84, 0.16), (0.84, 0.36)]);
        stroke(const [(0.84, 0.64), (0.84, 0.84), (0.64, 0.84)]);
        stroke(const [(0.36, 0.84), (0.16, 0.84), (0.16, 0.64)]);
      case Glyph.shrink:
        stroke(const [(0.16, 0.36), (0.36, 0.36), (0.36, 0.16)]);
        stroke(const [(0.64, 0.16), (0.64, 0.36), (0.84, 0.36)]);
        stroke(const [(0.84, 0.64), (0.64, 0.64), (0.64, 0.84)]);
        stroke(const [(0.36, 0.84), (0.36, 0.64), (0.16, 0.64)]);
    }
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) => old.glyph != glyph;
}

/// The round button in the theme colour that plays and pauses.
class PlayDisc extends StatelessWidget {
  final double size;
  final Glyph glyph;
  const PlayDisc({super.key, required this.size, this.glyph = Glyph.play});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.ui.accent,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xD9FFFFFF), width: math.max(1.5, size * 0.03)),
          boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: GlyphIcon(glyph, size: size * 0.42),
      );
}

String _clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// One show video with the app's own controls: it starts, with its sound, when it is the page on show, and is let go when
/// the guest swipes on. A press shows or hides the controls; two presses at either side jump ten seconds.
class ShowPlayer extends StatefulWidget {
  final String url;
  final String? poster, title;
  final bool active;

  /// Told when the video goes full screen or comes back.
  final void Function(bool turned)? onTurned;
  const ShowPlayer({super.key, required this.url, this.poster, this.title, this.active = true, this.onTurned});

  @override
  State<ShowPlayer> createState() => _ShowPlayerState();
}

class _ShowPlayerState extends State<ShowPlayer> {
  /// Kept from one video to the next while the app is open.
  static bool _muted = false;

  VideoPlayerController? _video;
  bool _failed = false;

  /// Turned on its side to fill the screen, controls and all (the app itself stays upright).
  bool _turned = false;

  /// Controls on show while playing; they are always there when paused.
  bool _shown = true;
  Timer? _hide;

  /// Where the finger is on the bar, 0 to 1, while it is being dragged.
  double? _drag;

  /// The side of the last press, to spot a second one; and the jump just made, to say so on screen.
  int _side = 0, _jumped = 0;
  Timer? _again, _flash;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant ShowPlayer old) {
    super.didUpdateWidget(old);
    if (widget.active && _video == null) _start();
    if (!widget.active && _video != null) {
      _video!.dispose();
      _video = null;
      _turned = false;
      _drag = null;
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    _again?.cancel();
    _flash?.cancel();
    _video?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final v = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _video = v;
    _failed = false;
    _shown = true;
    try {
      await v.initialize();
      if (!mounted || _video != v) return;
      v.addListener(() {
        if (v.value.hasError && !_failed && mounted && _video == v) setState(() => _failed = true);
      });
      if (_muted) await v.setVolume(0);
      if (!mounted || _video != v) return;
      setState(() {});
      await v.play();
      _wait();
    } catch (_) {
      if (mounted && _video == v) setState(() => _failed = true);
    }
  }

  void _retry() {
    if (!_failed) return;
    _video?.dispose();
    setState(_start);
  }

  /// Puts the controls up and takes them away again after a few seconds. They stay for someone using a screen reader.
  void _show() {
    setState(() => _shown = true);
    _wait();
  }

  void _wait() {
    _hide?.cancel();
    if (!mounted) return;
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _drag == null && !MediaQuery.accessibleNavigationOf(context)) setState(() => _shown = false);
    });
  }

  bool _ended(VideoPlayerValue v) => v.isCompleted || (v.duration > Duration.zero && v.position >= v.duration);

  Future<void> _playOrPause() async {
    final v = _video!;
    if (v.value.isPlaying) {
      await v.pause();
    } else {
      if (_ended(v.value)) await v.seekTo(Duration.zero);
      await v.play();
    }
    if (mounted) _show();
  }

  void _jump(int seconds) {
    final v = _video!;
    var to = v.value.position + Duration(seconds: seconds);
    if (to < Duration.zero) to = Duration.zero;
    if (to > v.value.duration) to = v.value.duration;
    v.seekTo(to);
    _show();
  }

  void _press(Offset at, double width) {
    final side = at.dx < width / 3 ? -1 : (at.dx > width * 2 / 3 ? 1 : 0);
    final second = side != 0 && side == _side;
    _side = side;
    _again?.cancel();
    _again = Timer(const Duration(milliseconds: 300), () => _side = 0);
    if (second) {
      _jump(side * 10);
      _flash?.cancel();
      setState(() => _jumped = side);
      _flash = Timer(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _jumped = 0);
      });
    } else if (_shown && _video!.value.isPlaying) {
      _hide?.cancel();
      setState(() => _shown = false);
    } else {
      _show();
    }
  }

  void _mute() {
    _muted = !_muted;
    _video!.setVolume(_muted ? 0 : 1);
    _show();
  }

  void _turn(bool turned) {
    setState(() => _turned = turned);
    widget.onTurned?.call(turned);
    _show();
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    if (v == null || _failed || !v.value.isInitialized) return _waiting();
    final player = LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _press(d.localPosition, box.maxWidth),
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: v,
          builder: (context, value, _) {
            final visible = _shown || !value.isPlaying || _drag != null;
            return Stack(fit: StackFit.expand, children: [
              Center(child: AspectRatio(aspectRatio: value.aspectRatio, child: VideoPlayer(v))),
              if (value.isPlaying && value.isBuffering && !visible) Center(child: CircularProgressIndicator(color: context.ui.accent)),
              if (_jumped != 0)
                Align(
                  alignment: Alignment(_jumped * 0.75, 0),
                  child: IgnorePointer(child: Text(_jumped > 0 ? '+10' : '−10', style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, shadows: [Shadow(color: Colors.black, blurRadius: 10)]))),
                ),
              if (!visible)
                Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: _fraction(value), minHeight: 3, color: context.ui.accent, backgroundColor: const Color(0x33FFFFFF))),
              IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(opacity: visible ? 1 : 0, duration: const Duration(milliseconds: 200), child: _controls(context, value)),
              ),
            ]);
          },
        ),
      ),
    );
    return PopScope(
      canPop: !_turned, // the phone's back button leaves full screen first
      onPopInvokedWithResult: (didPop, _) => didPop ? null : _turn(false),
      child: _turned ? RotatedBox(quarterTurns: 1, child: player) : player,
    );
  }

  /// Before the video is ready, or when it could not be fetched.
  Widget _waiting() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _retry,
        child: Stack(fit: StackFit.expand, children: [
          if (widget.poster != null) KImage(widget.poster!, fit: BoxFit.contain, cacheWidth: 1200),
          Center(
            child: _failed
                ? Container(
                    margin: const EdgeInsets.all(32),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(14)),
                    child: Text(tr('This video needs a connection. Press to try again.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
                  )
                : (widget.active ? CircularProgressIndicator(color: context.ui.accent) : const PlayDisc(size: 64)),
          ),
        ]),
      );

  double _fraction(VideoPlayerValue v) => v.duration == Duration.zero ? 0 : (v.position.inMilliseconds / v.duration.inMilliseconds).clamp(0.0, 1.0);

  Widget _controls(BuildContext context, VideoPlayerValue value) {
    final ended = _ended(value);
    final (glyph, label) = value.isPlaying ? (Glyph.pause, tr('Pause')) : (ended ? (Glyph.again, tr('Replay')) : (Glyph.play, tr('Play')));
    final at = _drag == null ? value.position : value.duration * _drag!;
    return Stack(fit: StackFit.expand, children: [
      // darker towards the foot, so the bar and times read over a bright picture
      const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)])))),
      Center(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _Round(glyph: Glyph.back10, label: tr('Back 10 seconds'), onTap: () => _jump(-10)),
          const SizedBox(width: 26),
          Tap(onTap: _playOrPause, scaleTo: 0.92, label: label, child: PlayDisc(size: 72, glyph: glyph)),
          const SizedBox(width: 26),
          _Round(glyph: Glyph.forward10, label: tr('Forward 10 seconds'), onTap: () => _jump(10)),
        ]),
      ),
      Positioned(
        left: 16,
        right: 16,
        bottom: 12,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.title != null) Text(widget.title!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          _SeekBar(
            played: _drag ?? _fraction(value),
            loaded: value.duration == Duration.zero || value.buffered.isEmpty ? 0 : (value.buffered.last.end.inMilliseconds / value.duration.inMilliseconds).clamp(0.0, 1.0),
            held: _drag != null,
            says: '${_clock(at)} / ${_clock(value.duration)}',
            onDrag: (f) => setState(() => _drag = f),
            onLet: () async {
              final f = _drag;
              if (f == null) return;
              await _video?.seekTo(value.duration * f);
              if (!mounted) return;
              _drag = null;
              _show();
            },
            onStep: (by) => _jump(by * 10),
          ),
          Row(children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: _clock(at), style: const TextStyle(color: Colors.white)),
                TextSpan(text: ' / ${_clock(value.duration)}', style: const TextStyle(color: Colors.white60)),
              ]),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
            ),
            const Spacer(),
            _Round(glyph: _muted ? Glyph.muted : Glyph.sound, label: _muted ? tr('Unmute') : tr('Mute'), small: true, onTap: _mute),
            if (value.aspectRatio > 1.2) ...[
              const SizedBox(width: 10),
              _Round(glyph: _turned ? Glyph.shrink : Glyph.expand, label: _turned ? tr('Exit full screen') : tr('Full screen'), small: true, onTap: () => _turn(!_turned)),
            ],
          ]),
        ]),
      ),
    ]);
  }
}

/// A see-through round button.
class _Round extends StatelessWidget {
  final Glyph glyph;
  final String label;
  final bool small;
  final VoidCallback onTap;
  const _Round({required this.glyph, required this.label, required this.onTap, this.small = false});

  @override
  Widget build(BuildContext context) {
    final size = small ? 40.0 : 52.0;
    return Tap(
      onTap: onTap,
      scaleTo: 0.9,
      label: label,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle),
        child: GlyphIcon(glyph, size: small ? 20 : 28),
      ),
    );
  }
}

/// How far the video has got: press or drag anywhere along it.
class _SeekBar extends StatelessWidget {
  final double played, loaded;
  final bool held;
  final String says;
  final void Function(double fraction) onDrag;
  final VoidCallback onLet;
  final void Function(int steps) onStep;
  const _SeekBar({required this.played, required this.loaded, required this.held, required this.says, required this.onDrag, required this.onLet, required this.onStep});

  @override
  Widget build(BuildContext context) {
    final colour = context.ui.accent;
    return Semantics(
      slider: true,
      label: tr('Video position'),
      value: says,
      increasedValue: says,
      decreasedValue: says,
      onIncrease: () => onStep(1),
      onDecrease: () => onStep(-1),
      child: LayoutBuilder(builder: (context, box) {
        void to(Offset at) => onDrag((at.dx / box.maxWidth).clamp(0.0, 1.0));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            to(d.localPosition);
            WidgetsBinding.instance.addPostFrameCallback((_) => onLet());
          },
          onHorizontalDragStart: (d) => to(d.localPosition),
          onHorizontalDragUpdate: (d) => to(d.localPosition),
          onHorizontalDragEnd: (_) => onLet(),
          onHorizontalDragCancel: onLet,
          child: SizedBox(
            key: const ValueKey('seek'),
            width: box.maxWidth,
            height: 30,
            child: CustomPaint(painter: _BarPainter(played: played, loaded: loaded, held: held, colour: colour)),
          ),
        );
      }),
    );
  }
}

class _BarPainter extends CustomPainter {
  final double played, loaded;
  final bool held;
  final Color colour;
  const _BarPainter({required this.played, required this.loaded, required this.held, required this.colour});

  @override
  void paint(Canvas canvas, Size size) {
    final high = held ? 7.0 : 5.0;
    final top = (size.height - high) / 2;
    void bar(double fraction, Color c) => canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, top, size.width * fraction, high), Radius.circular(high)), Paint()..color = c);
    bar(1, const Color(0x40FFFFFF));
    bar(loaded, const Color(0x66FFFFFF));
    bar(played, colour);
    final thumb = Offset(size.width * played, size.height / 2);
    canvas.drawCircle(thumb, held ? 10 : 7, Paint()..color = Colors.white);
    canvas.drawCircle(thumb, held ? 4 : 3, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) => old.played != played || old.loaded != loaded || old.held != held || old.colour != colour;
}
