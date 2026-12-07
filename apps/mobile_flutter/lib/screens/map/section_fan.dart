/// A park section on the map: its outlets stay hidden behind its one pin, and pressing it brings a marker out for each
/// of them, around the pin. They have no spot of their own, so they stand at fixed places on the screen around it and
/// keep them at any zoom or turn of the map.
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/sections.dart';
import '../../core/theme.dart';
import '../../l10n/tr.dart';
import '../../ui/ph.dart';
import '../../ui/tap.dart';
import 'map_logic.dart';
import 'map_widgets.dart';

/// The room one marker and its name take up.
const fanItemWidth = 92.0, fanItemHeight = 80.0;

/// Where each of [n] markers stands: the middle of its pin, as a screen offset from the section's spot. Up to eight make a
/// ring around the section's pin; more than that go in rows of three above and below it.
List<Offset> fanOffsets(int n) {
  const middle = Offset(0, -23); // the middle of the section's own pin, whose point is on the spot
  if (n <= 8) {
    final r = n <= 6 ? 112.0 : 132.0;
    return [
      for (var i = 0; i < n; i++) middle + Offset(math.cos(-math.pi / 2 + 2 * math.pi * i / n) * r, math.sin(-math.pi / 2 + 2 * math.pi * i / n) * r),
    ];
  }
  final rows = (n / 3).ceil(), above = (rows / 2).ceil();
  return [
    for (var i = 0; i < n; i++)
      () {
        final row = i ~/ 3, inRow = math.min(3, n - row * 3);
        final y = row < above ? -107.0 - (above - 1 - row) * 86 : 70.0 + (row - above) * 86;
        return Offset((i % 3 - (inRow - 1) / 2) * 100, y);
      }(),
  ];
}

/// The markers that come out of the section pin [section]: one for each place inside it.
List<Pin> fanPins(Bundle bundle, Pin section, int nowMin, Map<String, String> nextBy) {
  final inside = placesInside(bundle, section.id, nowMin);
  final at = fanOffsets(inside.length);
  Pin make(InsidePlace p, Offset spread) {
    final restaurant = p.kind == InsideKind.restaurant ? bundle.restaurants.where((r) => r.id == p.id).firstOrNull : null;
    final shop = p.kind == InsideKind.shop ? bundle.shops.where((s) => s.id == p.id).firstOrNull : null;
    final attraction = p.kind == InsideKind.attraction ? bundle.attractions.where((a) => a.id == p.id).firstOrNull : null;
    return Pin(
      id: p.id,
      attractionId: attraction?.id,
      x: section.x,
      y: section.y,
      lat: section.lat,
      lng: section.lng,
      slug: restaurant?.slug ?? shop?.slug ?? attraction?.slug,
      image: markerImage(null, restaurant?.heroImage ?? shop?.heroImage ?? attraction?.heroImage),
      kind: switch (p.kind) { InsideKind.restaurant => PinKind.restaurant, InsideKind.shop => PinKind.facility, InsideKind.attraction => PinKind.show },
      emoji: p.emoji,
      color: p.kind == InsideKind.shop ? section.color : null,
      title: p.name,
      subtitle: restaurant?.cuisine ?? shop?.category ?? attraction?.tagline ?? tr('In {name}', args: {'name': section.title}),
      nextTime: attraction == null ? null : nextBy[attraction.id],
      spread: spread,
      route: p.route,
    );
  }

  return [for (var i = 0; i < inside.length; i++) make(inside[i], at[i])];
}

/// The markers of an open section, drawn in one box centred on the section's spot. They slide out from the pin.
class SectionFan extends StatelessWidget {
  final List<Pin> pins;
  final String? selectedId;
  final ValueChanged<Pin> onTap;
  const SectionFan({super.key, required this.pins, required this.selectedId, required this.onTap});

  /// Half the width and height of the box that holds every marker.
  static Size half(List<Pin> pins) {
    var w = fanItemWidth, h = fanItemHeight;
    for (final p in pins) {
      final o = p.spread ?? Offset.zero;
      w = math.max(w, o.dx.abs() + fanItemWidth / 2 + 6);
      h = math.max(h, o.dy.abs() + fanItemHeight + 6);
    }
    return Size(w, h);
  }

  @override
  Widget build(BuildContext context) {
    final mid = half(pins);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutBack,
      builder: (_, t, _) => Stack(clipBehavior: Clip.none, children: [
        for (final p in pins)
          () {
            final at = Offset.lerp(const Offset(0, -23), p.spread, t)!;
            return Positioned(
              key: ValueKey('fan-${p.id}'),
              left: mid.width + at.dx - fanItemWidth / 2,
              top: mid.height + at.dy - 23,
              width: fanItemWidth,
              height: fanItemHeight,
              child: Opacity(opacity: t.clamp(0.0, 1.0), child: _FanMarker(pin: p, selected: p.id == selectedId, onTap: () => onTap(p))),
            );
          }(),
      ]),
    );
  }
}

class _FanMarker extends StatelessWidget {
  final Pin pin;
  final bool selected;
  final VoidCallback onTap;
  const _FanMarker({required this.pin, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: pin.title,
      excludeSemantics: true,
      onTap: onTap,
      child: Column(children: [
        SizedBox(width: 60, height: 46, child: PinMarker(pin: pin, selected: selected, onTap: onTap)),
        GestureDetector(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: selected ? const Color(0xFF141B3C) : Colors.white, borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))]),
            child: Text(pin.title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w800, color: selected ? Colors.white : const Color(0xFF16161D))),
          ),
        ),
      ]),
    );
  }
}

/// The strip at the bottom while a section is open: its name, the way to its own page, and a close button.
class SectionBar extends StatelessWidget {
  final String name;
  final int count;
  final VoidCallback onAbout, onClose;
  const SectionBar({super.key, required this.name, required this.count, required this.onAbout, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18), boxShadow: softShadow(context.isDark, level: 2)),
      child: Row(children: [
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.text)),
            Text(trn(count, '{n} place inside', '{n} places inside'), style: TextStyle(fontSize: 12.5, color: c.sub)),
          ]),
        ),
        Tap(
          onTap: onAbout,
          label: tr('About {name}', args: {'name': name}),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(children: [
              Text(tr('About', ctx: 'section'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.link)),
              Icon(Ph.caretRight, size: 18, color: c.link),
            ]),
          ),
        ),
        Tap(
          onTap: onClose,
          label: tr('Close {name}', args: {'name': name}),
          child: Container(width: 34, height: 34, decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle), child: Icon(Ph.x, size: 18, color: c.text)),
        ),
      ]),
    );
  }
}
