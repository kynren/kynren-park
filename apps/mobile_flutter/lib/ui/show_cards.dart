/// The shows as picture cards: a row to slide through on Home, and the picture itself, which sits well whether the park
/// has given a photograph (filling the space) or a logo (whole, on its own background colour).
library;

import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'cover.dart' show shade;
import 'kimage.dart';
import 'skeleton.dart';
import 'square_picture.dart';
import 'tap.dart';
import 'show_icon.dart';

/// What a show is pictured by: the first photograph in its gallery, otherwise its featured picture.
String? showPicture(Attraction a) => a.images.isNotEmpty ? a.images.first : a.heroImage;

DateTime _start(Session s) => DateTime.parse(s.revisedStart ?? s.startTime);

enum ShowMood { onNow, next, over, off }

/// What a show's card says about today, or nothing when it is not on today's programme.
({String text, ShowMood mood})? showWhen(Iterable<Session> sessions, String attractionId, DateTime now) {
  final mine = [for (final s in sessions) if (s.attractionId == attractionId) s];
  if (mine.isEmpty) return null;
  final left = mine.where((s) => s.status != 'CANCELLED' && DateTime.parse(s.endTime).isAfter(now)).toList()..sort((a, b) => _start(a).compareTo(_start(b)));
  if (left.isEmpty) {
    return mine.every((s) => s.status == 'CANCELLED') ? (text: tr('Cancelled today'), mood: ShowMood.off) : (text: tr('Finished for today'), mood: ShowMood.over);
  }
  final s = left.first;
  if (!_start(s).isAfter(now)) return (text: tr('On now'), mood: ShowMood.onNow);
  final time = fmtTime(s.revisedStart ?? s.startTime);
  return (text: s.status == 'DELAYED' ? tr('Delayed to {time}', args: {'time': time}) : tr('Next {time}', args: {'time': time}), mood: ShowMood.next);
}

/// The shows in the order their cards stand: the ones still to come today first, soonest leading, then the rest as the
/// park lists them.
List<Attraction> showOrder(List<Attraction> attractions, Iterable<Session> sessions, DateTime now) {
  DateTime? nextOf(String id) {
    DateTime? best;
    for (final s in sessions) {
      if (s.attractionId != id || s.status == 'CANCELLED' || !DateTime.parse(s.endTime).isAfter(now)) continue;
      if (best == null || _start(s).isBefore(best)) best = _start(s);
    }
    return best;
  }

  final next = {for (final a in attractions) a.id: nextOf(a.id)};
  return [...attractions]..sort((a, b) {
      final x = next[a.id], y = next[b.id];
      if (x != null && y != null && x != y) return x.compareTo(y);
      if ((x == null) != (y == null)) return x == null ? 1 : -1;
      return a.sortOrder.compareTo(b.sortOrder);
    });
}

/// A show's picture filling a space of the given [height] and whatever width it is given.
class ShowArt extends StatefulWidget {
  final String? url;
  final Color color;
  final double height;
  const ShowArt({super.key, required this.url, required this.color, required this.height});

  @override
  State<ShowArt> createState() => _ShowArtState();
}

class _ShowArtState extends State<ShowArt> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  bool _ready = false, _failed = false;
  Color? _behind; // set when the picture is a logo: the colour it stands on

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(ShowArt old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _ready = false;
      _failed = false;
      _behind = null;
      _resolve();
    }
  }

  void _resolve() {
    _stop();
    final url = widget.url;
    if (url == null || url.isEmpty) return;
    final stream = kImageProvider(url, cacheWidth: 720).resolve(ImageConfiguration.empty);
    _listener = ImageStreamListener((info, _) async {
      final image = info.image;
      Color? behind;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        if (data != null) {
          final pixels = data.buffer.asUint8List();
          final edge = edgeColorOf(pixels, image.width, image.height);
          if (flatEdge(pixels, image.width, image.height, edge)) behind = edge;
        }
      } catch (_) {
        // a picture whose pixels cannot be read is shown as a photograph
      }
      if (mounted) {
        setState(() {
          _ready = true;
          _behind = behind;
        });
      }
    }, onError: (_, _) {
      if (mounted) setState(() => _failed = true);
    });
    _stream = stream..addListener(_listener!);
  }

  void _stop() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    _listener = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    final behind = _behind;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: url == null || url.isEmpty || _failed
          ? DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [shade(widget.color, -0.3), shade(widget.color, 0.12)])),
              child: const Center(child: ShowIcon(size: 52, color: Colors.white)),
            )
          : !_ready
              ? const Skeleton(radius: 0)
              : behind != null
                  ? ColoredBox(color: behind, child: Padding(padding: const EdgeInsets.all(14), child: KImage(url, fit: BoxFit.contain, cacheWidth: 720)))
                  : KImage(url, fit: BoxFit.cover, cacheWidth: 720),
    );
  }
}

/// One show: its picture, name and line, and when it is next on.
class ShowCard extends StatelessWidget {
  final Attraction attraction;
  final ({String text, ShowMood mood})? when;
  final VoidCallback onTap;
  const ShowCard({super.key, required this.attraction, required this.when, required this.onTap});

  static const width = 228.0, pictureHeight = 138.0;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final w = when;
    final line = attraction.tagline ?? (attraction.category == 'EVENING_SHOW' ? tr('The evening show') : null);
    return Tap(
      onTap: onTap,
      label: [attraction.name, ?w?.text].join(', '),
      child: Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(Tokens.radiusCard),
          border: Border.all(color: c.line.withValues(alpha: context.isDark ? 0.8 : 0.6)),
          boxShadow: softShadow(context.isDark),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ShowArt(url: showPicture(attraction), color: categoryColor[attraction.category] ?? Tokens.brand, height: pictureHeight),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(attraction.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: c.text)),
              if (line != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.35, color: c.sub))),
              if (w != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: switch (w.mood) { ShowMood.onNow => Tokens.ok, ShowMood.next => const Color(0xFFE8861A), ShowMood.off => Tokens.danger, ShowMood.over => c.soft },
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(w.text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: w.mood == ShowMood.over ? c.sub : Colors.white)),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The cards side by side, to slide through. They are all as tall as the tallest, whatever size the phone's text is set to.
class ShowCarousel extends StatelessWidget {
  final List<Widget> cards;
  const ShowCarousel({super.key, required this.cards});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none, // or the cards' shadows are cut off in a straight line
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(width: 12), cards[i]],
          ]),
        ),
      );
}
