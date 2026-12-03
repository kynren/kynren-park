import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'kimage.dart';

// The park's show pictures are mostly logos on a flat colour. Cropping one to fill a box cuts the name in half, so
// those are shown whole, with their own colour carried on to the edges of the box. Photos still fill it.

/// What the border of a picture says about it. [rgba] holds [width] x [height] pixels. Returns the flat colour a logo
/// or piece of artwork sits on (fully transparent for one that sits on nothing), or null for a photo.
Color? flatBackdrop(Uint8List rgba, int width, int height) {
  if (width < 8 || height < 8 || rgba.length < width * height * 4) return null;
  final edge = <int>[]; // where each pixel of the two-deep border starts
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (x < 2 || y < 2 || x >= width - 2 || y >= height - 2) edge.add((y * width + x) * 4);
    }
  }
  if (edge.where((o) => rgba[o + 3] < 20).length >= edge.length * 0.9) return const Color(0x00000000);

  final solid = edge.where((o) => rgba[o + 3] >= 235).toList();
  if (solid.isEmpty) return null;
  int middle(int channel) => (solid.map((o) => rgba[o + channel]).toList()..sort())[solid.length ~/ 2];
  final r = middle(0), g = middle(1), b = middle(2);
  bool near(int o, int within) => rgba[o + 3] >= 235 && (rgba[o] - r).abs() + (rgba[o + 1] - g).abs() + (rgba[o + 2] - b).abs() <= within;

  final share = edge.where((o) => near(o, 30)).length / edge.length;
  final flat = Color.fromARGB(255, r, g, b);
  if (share >= 0.9) return flat;
  if (share < 0.6) return null;
  // A round badge touches the middle of each side but leaves all four corners clean.
  final cw = (width * 0.12).ceil(), ch = (height * 0.12).ceil();
  for (final (cx, cy) in [(0, 0), (width - cw, 0), (0, height - ch), (width - cw, height - ch)]) {
    var clean = 0;
    for (var y = cy; y < cy + ch; y++) {
      for (var x = cx; x < cx + cw; x++) {
        if (near((y * width + x) * 4, 18)) clean++;
      }
    }
    if (clean < cw * ch * 0.97) return null;
  }
  return flat;
}

final _known = <String, Color?>{};

String _key(String url) => url.length > 400 ? '${url.length}:${url.hashCode}' : url; // embedded pictures are huge

/// Looks at a small copy of the picture. Null for a photo, and for a picture that could not be read.
@visibleForTesting
Future<Color?> lookAtPicture(String url) async {
  final loaded = Completer<ui.Image?>();
  try {
    // the web build (used for previews) can only read the pixels of a picture it fetched as bytes
    final small = kIsWeb && !isDataUri(url) ? ResizeImage(NetworkImage(url), width: 64, policy: ResizeImagePolicy.fit) : kImageProvider(url, cacheWidth: 64);
    final stream = small.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      if (!loaded.isCompleted) loaded.complete(info.image.clone());
      info.dispose();
      stream.removeListener(listener);
    }, onError: (_, _) {
      if (!loaded.isCompleted) loaded.complete(null);
      stream.removeListener(listener);
    });
    stream.addListener(listener);
    final image = await loaded.future;
    if (image == null) return null;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    final result = bytes == null ? null : flatBackdrop(bytes.buffer.asUint8List(), image.width, image.height);
    image.dispose();
    return _known[_key(url)] = result;
  } catch (_) {
    return null;
  }
}

/// Draws a picture once it is known what kind it is: [builder] gets the flat colour of a logo (show it whole), or null
/// for a photo (draw it as usual). The picture fades in then, so a logo is never seen cropped first.
class ByPictureKind extends StatefulWidget {
  final String url;
  final Widget Function(BuildContext context, Color? flat) builder;
  const ByPictureKind({super.key, required this.url, required this.builder});

  @override
  State<ByPictureKind> createState() => _ByPictureKindState();
}

class _ByPictureKindState extends State<ByPictureKind> {
  Color? _flat;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(covariant ByPictureKind old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _find();
  }

  void _find() {
    final url = widget.url;
    if (_known.containsKey(_key(url))) {
      _flat = _known[_key(url)];
      _ready = true;
      return;
    }
    _flat = null;
    _ready = false;
    lookAtPicture(url).then((flat) {
      if (mounted && widget.url == url) {
        setState(() {
          _flat = flat;
          _ready = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: _ready ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: widget.builder(context, _flat),
      );
}
