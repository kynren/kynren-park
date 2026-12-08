import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// A clip at the top of a page: silent, round and round, over [still], which is all that shows until it is ready, with
/// no connection, or when the phone asks for less movement. It does not stop music the guest has playing.
class HeaderVideo extends StatefulWidget {
  final String url;
  final Widget still;
  const HeaderVideo({super.key, required this.url, required this.still});

  @override
  State<HeaderVideo> createState() => _HeaderVideoState();
}

class _HeaderVideoState extends State<HeaderVideo> {
  VideoPlayerController? _video;
  String? _url;

  Future<void> _start(VideoPlayerController v) async {
    try {
      await v.initialize();
      await v.setVolume(0);
      await v.setLooping(true);
      if (!mounted || _video != v) return;
      setState(() {});
      _playOrPause();
    } catch (_) {} // no connection, or a file the phone cannot play: the still stays
  }

  /// Plays only while this page is the one on top.
  void _playOrPause() {
    final v = _video;
    if (v == null || !v.value.isInitialized) return;
    (ModalRoute.of(context)?.isCurrent ?? true) ? v.play() : v.pause();
  }

  void _sync() {
    final url = MediaQuery.disableAnimationsOf(context) ? null : widget.url;
    if (url == _url) return _playOrPause();
    _video?.dispose();
    _url = url;
    final v = url == null ? null : VideoPlayerController.networkUrl(Uri.parse(url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _video = v;
    if (v != null) _start(v);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant HeaderVideo old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    final ready = v != null && v.value.isInitialized;
    return Stack(fit: StackFit.expand, children: [
      widget.still,
      AnimatedOpacity(
        opacity: ready ? 1 : 0,
        duration: const Duration(milliseconds: 400),
        child: ready
            ? ExcludeSemantics(child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v))))
            : const SizedBox.shrink(),
      ),
    ]);
  }
}
