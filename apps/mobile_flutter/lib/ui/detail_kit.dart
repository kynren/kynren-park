import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'controls.dart';
import 'flat_art.dart';
import 'header_art.dart';
import 'header_video.dart';
import 'kimage.dart';
import 'tap.dart';
import 'screen_header.dart' show bannerHeaders;
import 'status_bar.dart';
import 'top_bar.dart';
import 'ph.dart';

// Shared visual language for the show / restaurant / shop / facility detail pages: a full-bleed photo
// (or the feature's own gradient when there is none) with a rounded sheet rising over it.

const detailHeroHeight = 340.0;

/// A swipeable hero gallery: one image just fills the space; two or more page horizontally with dot indicators.
class ImageCarousel extends StatefulWidget {
  final List<String> images;
  final double height;
  const ImageCarousel({super.key, required this.images, required this.height});
  @override
  State<ImageCarousel> createState() => _ImageCarouselState();
}

class _ImageCarouselState extends State<ImageCarousel> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    const dark = Color(0xFF0E1013);
    final top = MediaQuery.paddingOf(context).top;
    // A photo fills the space. A logo is shown whole on its own colour, clear of the buttons above and the sheet below.
    Widget img(String url) => ByPictureKind(
          url: url,
          builder: (_, flat) => flat == null
              ? SizedBox.expand(child: KImage(url, cacheWidth: 1200, error: (_) => const ColoredBox(color: dark)))
              : ColoredBox(
                  color: flat.a == 0 ? dark : flat,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, top + 56, 12, 44),
                    child: SizedBox.expand(child: KImage(url, fit: BoxFit.contain, cacheWidth: 1200)),
                  ),
                ),
        );
    if (widget.images.length == 1) return SizedBox(height: widget.height, width: double.infinity, child: img(widget.images.first));
    return SizedBox(
      height: widget.height,
      child: Stack(children: [
        PageView(onPageChanged: (p) => setState(() => _page = p), children: [for (final u in widget.images) img(u)]),
        Positioned(
          left: 0,
          right: 0,
          bottom: 14,
          child: IgnorePointer(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < widget.images.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(color: i == _page ? Colors.white : Colors.white54, borderRadius: BorderRadius.circular(3)),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// The frame of a detail page: the hero, a sheet over it holding [children], the shared top bar (back, the [title] once
/// you scroll, the bell), and an optional bottom bar.
class DetailPage extends StatefulWidget {
  final List<String> images;
  final List<Color> colors;
  final String title;
  final List<Widget> children;
  final Widget? bottom;
  final double bottomPadding;
  final ScrollController? controller;

  /// A clip for the header, shown in place of the pictures; the first of them is its still.
  final String? video;
  const DetailPage({super.key, required this.images, required this.colors, this.title = '', required this.children, this.bottom, this.bottomPadding = 40, this.controller, this.video});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  late final ScrollController _scroll = widget.controller ?? ScrollController();
  double _offset = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final o = _scroll.hasClients ? _scroll.offset.clamp(0.0, 600.0) : 0.0;
      if (o != _offset) setState(() => _offset = o);
    });
  }

  @override
  void dispose() {
    if (widget.controller == null) _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final top = MediaQuery.paddingOf(context).top;
    final images = widget.images, colors = widget.colors;
    final video = widget.video;
    final hasPhoto = images.isNotEmpty || video != null;
    final heroH = hasPhoto ? detailHeroHeight : top + 230;
    // a page with no photo has nothing to show above its name, so it gets the regular title bar
    if (!hasPhoto && !bannerHeaders) {
      return StatusBarIcons(
        light: true,
        child: Scaffold(
          backgroundColor: c.screen,
          body: Stack(fit: StackFit.expand, children: [
            Positioned.fill(
              top: top + KTitleBar.height,
              child: ListView(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(20, 20, 20, widget.bottomPadding),
                children: [Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children)],
              ),
            ),
            Positioned(top: 0, left: 0, right: 0, child: KTitleBar(title: widget.title, back: true, titleOpacity: ((_offset - 30) / 40).clamp(0.0, 1.0))),
            if (widget.bottom != null) Positioned(left: 16, right: 16, bottom: MediaQuery.paddingOf(context).bottom + 12, child: widget.bottom!),
          ]),
        ),
      );
    }
    return StatusBarIcons(
      light: true,
      child: Scaffold(
      backgroundColor: c.screen,
      body: Stack(fit: StackFit.expand, children: [
        ListView(
          controller: _scroll,
          padding: EdgeInsets.zero,
          children: [
            // The hero drifts at half speed as the sheet slides up over it.
            SizedBox(
              height: heroH,
              child: ClipRect(
                child: Transform.translate(
                  offset: Offset(0, _offset * 0.5),
                  child: Container(
                    height: heroH,
                    color: colors.first,
                    child: hasPhoto
                        ? (video == null
                            ? ImageCarousel(images: images, height: detailHeroHeight)
                            : HeaderVideo(url: video, still: images.isEmpty ? ColoredBox(color: colors.first) : ImageCarousel(images: [images.first], height: detailHeroHeight)))
                        : Stack(fit: StackFit.expand, children: [
                            DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors))),
                            const HeaderArt(),
                          ]),
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -32),
              child: Container(
                padding: EdgeInsets.fromLTRB(20, 12, 20, widget.bottomPadding),
                decoration: BoxDecoration(color: c.screen, borderRadius: const BorderRadius.vertical(top: Radius.circular(32))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 18), decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(2)))),
                  ...widget.children,
                ]),
              ),
            ),
          ],
        ),
        // a soft fade under the status bar, so its white icons read on a bright picture
        Positioned(top: 0, left: 0, right: 0, height: top + 56, child: const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x73000000), Color(0x00000000)]))))),
        // the hero is tall, so the bar only turns solid once the sheet has covered most of it
        KTopBar(title: widget.title, offset: _offset + 140 - (heroH - top - 80), back: true),
        if (widget.bottom != null) Positioned(left: 16, right: 16, bottom: MediaQuery.paddingOf(context).bottom + 12, child: widget.bottom!),
      ]),
      ),
    );
  }
}

class CloseButton extends StatelessWidget {
  const CloseButton({super.key});
  @override
  Widget build(BuildContext context) => Tap(
        label: tr('Close'),
        onTap: () => context.canPop() ? context.pop() : context.go('/'),
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(color: Color(0x55000000), shape: BoxShape.circle),
              child: const Icon(Ph.x, color: Colors.white, size: 22),
            ),
          ),
        ),
      );
}

/// The name of the place, at the top of the sheet under the picture.
class SheetTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  const SheetTitle(this.title, {super.key, this.subtitle});
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(title, style: TextStyle(fontFamily: Tokens.display, color: c.text, fontSize: 21, fontWeight: FontWeight.w800, height: 26 / 21, letterSpacing: -0.4))),
        if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(subtitle!, style: TextStyle(color: c.sub, fontSize: 14))),
      ]),
    );
  }
}

/// One thing to know about a place: a symbol, the answer, and what it is the answer to.
typedef Fact = ({IconData icon, String value, String caption});

/// One thing a place offers ("Step-free access").
typedef Feature = ({IconData icon, String label});

/// What a guest needs to know about a place, in one quiet panel: the facts side by side (three to a row), and under them
/// what it offers, two to a row.
class FactCard extends StatelessWidget {
  final List<Fact> facts;
  final List<Feature> features;
  const FactCard({super.key, this.facts = const [], this.features = const []});

  @override
  Widget build(BuildContext context) {
    if (facts.isEmpty && features.isEmpty) return const SizedBox.shrink();
    final c = context.ui;
    final line = c.line.withValues(alpha: 0.8);

    Widget fact(Fact f) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
            child: Column(children: [
              Icon(f.icon, size: 20, color: c.link),
              const SizedBox(height: 7),
              // shrinks rather than being cut off: a price range is long
              FittedBox(fit: BoxFit.scaleDown, child: Text(f.value, maxLines: 1, style: TextStyle(fontFamily: Tokens.display, fontSize: 14.5, fontWeight: FontWeight.w800, color: c.text))),
              const SizedBox(height: 1),
              Text(f.caption, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.sub)),
            ]),
          ),
        );

    return KCard(
      child: Column(children: [
        for (var start = 0; start < facts.length; start += 3) ...[
          if (start > 0) Divider(height: 1, thickness: 1, color: line),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = start; i < start + 3 && i < facts.length; i++) ...[
                if (i > start) VerticalDivider(width: 1, thickness: 1, indent: 12, endIndent: 12, color: line),
                fact(facts[i]),
              ],
            ]),
          ),
        ],
        if (features.isNotEmpty) ...[
          if (facts.isNotEmpty) Divider(height: 1, thickness: 1, color: line),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: LayoutBuilder(builder: (context, box) {
              // one to a row on a narrow phone or with large text, otherwise two
              final two = box.maxWidth >= 280 && MediaQuery.textScalerOf(context).scale(13) <= 15;
              return Wrap(children: [
                for (final f in features)
                  SizedBox(
                    width: two ? (box.maxWidth / 2).floorToDouble() : box.maxWidth,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(children: [
                        Icon(f.icon, size: 18, color: Tokens.ok),
                        const SizedBox(width: 8),
                        Expanded(child: Text(f.label, style: TextStyle(fontSize: 13, height: 17 / 13, fontWeight: FontWeight.w600, color: c.text))),
                      ]),
                    ),
                  ),
              ]);
            }),
          ),
        ],
      ]),
    );
  }
}

/// Something a guest can do with a place. [primary] is the main thing (the way there); [on] shows it is already done
/// (saved, rated). [spoken] is read out instead of the short label, where that says too little.
class PlaceAction {
  final IconData icon;
  final String label;
  final String? spoken;
  final bool primary, on;
  final VoidCallback onTap;
  const PlaceAction({required this.icon, required this.label, required this.onTap, this.spoken, this.primary = false, this.on = false});
}

/// The things to do with a place, side by side in one panel: round buttons with their names beneath. A single action is
/// one wide button.
class ActionBar extends StatelessWidget {
  final List<PlaceAction> actions;
  const ActionBar({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    final c = context.ui;
    if (actions.length == 1) {
      final a = actions.first;
      return KButton(a.label, full: true, icon: a.icon, onPressed: a.onTap);
    }
    return KCard(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final a in actions)
          Expanded(
            child: Tap(
              onTap: a.onTap,
              scaleTo: 0.92,
              label: a.spoken ?? a.label,
              child: Column(children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: a.primary ? Tokens.accent : a.on ? c.accent.withValues(alpha: 0.13) : c.tint,
                    boxShadow: a.primary ? [BoxShadow(color: Tokens.accent.withValues(alpha: 0.32), blurRadius: 10, offset: const Offset(0, 4))] : null,
                  ),
                  child: Icon(a.icon, size: 23, color: a.primary ? Colors.white : a.on ? c.accent : c.link),
                ),
                const SizedBox(height: 7),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(a.label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 15 / 12, fontWeight: FontWeight.w700, color: a.on ? c.accent : c.text)),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Semantics(header: true, child: Text(text, style: TextStyle(fontFamily: Tokens.display, fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: context.ui.text))),
      );
}

/// A line of quiet body text.
class Muted extends StatelessWidget {
  final String text;
  const Muted(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(color: context.ui.sub, fontSize: 13));
}

/// A screen's "not found" state.
class NotFound extends StatelessWidget {
  final String text;
  /// Show a spinner instead: the park data is still loading, so the place may yet turn up.
  final bool loading;
  const NotFound(this.text, {super.key, this.loading = false});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.ui.screen,
        body: Stack(children: [
          Center(child: loading ? const CircularProgressIndicator() : Muted(text)),
          Positioned(top: MediaQuery.paddingOf(context).top + 8, right: 14, child: const CloseButton()),
        ]),
      );
}
