/// A show on the Programme: its picture, what it is doing, and every one of its times as a button.
library;

import 'package:flutter/material.dart';
import '../core/theme.dart';
import 'show_cards.dart';
import 'tap.dart';

class ProgrammeCard extends StatelessWidget {
  final String name;
  final String? picture, meta;
  final Color color;

  /// "ON NOW" or "UP NEXT" over the name of the show at the head of the list, which also gets a taller picture.
  final String? eyebrow;

  /// What it is doing, laid over the picture.
  final ({String text, Color color})? badge;

  /// Small round buttons over the picture (favourite, map).
  final List<Widget> actions;
  final List<Widget> times;
  final VoidCallback onOpen;
  const ProgrammeCard({super.key, required this.name, required this.picture, required this.color, required this.times, required this.onOpen, this.meta, this.eyebrow, this.badge, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final eye = eyebrow;
    final state = badge;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(Tokens.radiusCard),
        border: Border.all(color: c.line.withValues(alpha: context.isDark ? 0.8 : 0.6)),
        boxShadow: softShadow(context.isDark),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(children: [
          Tap(onTap: onOpen, label: name, child: ShowArt(url: picture, color: color, height: eye == null ? 128 : 178)),
          if (state != null)
            Positioned(
              left: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: state.color, borderRadius: BorderRadius.circular(999), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2))]),
                child: Text(state.text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
              ),
            ),
          if (actions.isNotEmpty) Positioned(right: 10, top: 10, child: Row(children: [for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 8), actions[i]]])),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tap(
              onTap: onOpen,
              label: name,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (eye != null) Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(eye, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: c.link))),
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: eye == null ? 17 : 19, height: 1.25, fontWeight: FontWeight.w800, color: c.text)),
                if ((meta ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(meta!, style: TextStyle(fontSize: 12.5, color: c.sub))),
              ]),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: times),
          ]),
        ),
      ]),
    );
  }
}

/// A round button that reads on any picture.
class PictureButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback onTap;
  const PictureButton({super.key, required this.icon, required this.label, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: label,
        scaleTo: 0.88,
        child: Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(color: Color(0xF2FFFFFF), shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))]),
          child: Icon(icon, size: 19, color: color ?? Tokens.brand),
        ),
      );
}

enum TimeKind { next, later, picked, cancelled }

/// One show time.
class TimeButton extends StatelessWidget {
  final String text;
  final TimeKind kind;
  final String? label;
  final VoidCallback? onTap;
  const TimeButton({super.key, required this.text, required this.kind, this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final (back, ink) = switch (kind) {
      TimeKind.next => (c.primary, Colors.white),
      TimeKind.picked => (Tokens.gold, const Color(0xFF3A2C00)),
      TimeKind.later => (c.tint, c.link),
      TimeKind.cancelled => (c.soft, Tokens.danger),
    };
    final chip = Container(
      constraints: const BoxConstraints(minWidth: 64),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(12)),
      child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ink)),
    );
    return onTap == null ? chip : Tap(onTap: onTap, label: label, scaleTo: 0.93, child: chip);
  }
}
