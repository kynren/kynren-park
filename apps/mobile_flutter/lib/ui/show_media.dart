import 'package:flutter/material.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'flat_art.dart';
import 'kimage.dart';
import 'ph.dart';
import 'show_player.dart';
import 'tap.dart';

const _dark = Color(0xFF0E1013);

/// A photo or a clip of a show.
class MediaItem {
  final String url;
  final bool video;

  /// A still from a clip, and its caption.
  final String? poster, title;
  const MediaItem(this.url, {this.video = false, this.poster, this.title});
}

/// What to showcase for a show: its videos, then its photos. Empty when there is only the one photo already at the head
/// of the page.
List<MediaItem> showMedia(Attraction a) {
  final photos = a.images.isNotEmpty ? a.images : [?a.heroImage];
  if (a.videos.isEmpty && photos.length < 2) return const [];
  return [
    for (final v in a.videos) MediaItem(v.url, video: true, poster: v.poster, title: v.title),
    for (final p in photos) MediaItem(p),
  ];
}

/// The photos and videos as a row of tiles to swipe along; pressing one opens it full screen.
class MediaStrip extends StatelessWidget {
  final List<MediaItem> items;
  const MediaStrip({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none, // tiles slide off the edge of the screen, not off the page's margin
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) => _Tile(item: items[i], onTap: () => showMediaViewer(context, items, i)),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final MediaItem item;
  final VoidCallback onTap;
  const _Tile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final picture = item.video ? item.poster : item.url;
    return Tap(
      onTap: onTap,
      label: item.video ? [tr('Play video'), ?item.title].join(': ') : tr('Open photo'),
      child: Container(
        width: item.video ? 214 : 150,
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: cardEdge(context),
        decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(Tokens.radiusCard)),
        child: Stack(fit: StackFit.expand, children: [
          if (picture != null)
            item.video
                ? KImage(picture, cacheWidth: 600, error: (_) => const ColoredBox(color: _dark))
                // a logo is shown whole on its own colour, as at the head of the page
                : ByPictureKind(
                    url: picture,
                    builder: (_, flat) => flat == null
                        ? KImage(picture, cacheWidth: 600, error: (_) => const ColoredBox(color: _dark))
                        : ColoredBox(color: flat.a == 0 ? _dark : flat, child: Padding(padding: const EdgeInsets.all(12), child: KImage(picture, fit: BoxFit.contain, cacheWidth: 600))),
                  ),
          if (item.video) ...[
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3000000)]))),
            const Center(child: PlayDisc(size: 46)),
            if (item.title != null)
              Positioned(left: 12, right: 12, bottom: 9, child: Text(item.title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700))),
          ],
        ]),
      ),
    );
  }
}

Future<void> showMediaViewer(BuildContext context, List<MediaItem> items, int start) => Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      pageBuilder: (_, animation, _) => FadeTransition(opacity: animation, child: MediaViewer(items: items, start: start)),
    ));

/// Full screen on black: swipe between the photos and videos, pinch a photo, use the player's controls on a video.
class MediaViewer extends StatefulWidget {
  final List<MediaItem> items;
  final int start;
  const MediaViewer({super.key, required this.items, required this.start});

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  late final PageController _pages = PageController(initialPage: widget.start);
  late int _at = widget.start;

  /// While a photo is zoomed in, a drag moves around it instead of turning the page.
  bool _zoomed = false;

  /// A video is filling the screen: nothing else shows, and swiping is off.
  bool _full = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(children: [
          PageView.builder(
            controller: _pages,
            physics: _zoomed || _full ? const NeverScrollableScrollPhysics() : null,
            itemCount: items.length,
            onPageChanged: (p) => setState(() {
              _at = p;
              _zoomed = false;
            }),
            itemBuilder: (_, i) => items[i].video
                ? ShowPlayer(url: items[i].url, poster: items[i].poster, title: items[i].title, active: i == _at, onTurned: (t) => setState(() => _full = t))
                : _Photo(url: items[i].url, onZoom: (z) => z == _zoomed ? null : setState(() => _zoomed = z)),
          ),
          if (!_full) Positioned(
            left: 8,
            top: 8,
            child: Tap(
              onTap: () => Navigator.of(context).pop(),
              label: tr('Close'),
              child: Container(width: 42, height: 42, decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle), child: const Icon(Ph.x, color: Colors.white, size: 22)),
            ),
          ),
          if (items.length > 1 && !_full)
            Positioned(
              right: 16,
              top: 20,
              child: Text('${_at + 1} / ${items.length}', style: const TextStyle(color: Colors.white70, fontSize: 13.5, fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
    );
  }
}

class _Photo extends StatefulWidget {
  final String url;
  final void Function(bool zoomed) onZoom;
  const _Photo({required this.url, required this.onZoom});

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  final _view = TransformationController();

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
        transformationController: _view,
        maxScale: 4,
        onInteractionEnd: (_) => widget.onZoom(_view.value.getMaxScaleOnAxis() > 1.01),
        child: SizedBox.expand(child: KImage(widget.url, fit: BoxFit.contain, cacheWidth: 1600)),
      );
}
