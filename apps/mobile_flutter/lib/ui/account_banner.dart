import 'package:flutter/material.dart';
import '../core/theme.dart';
import 'ph.dart';

/// The panel that carries the guest's name, in the app's theme colour: the navy of the title bar (or the brand colour the
/// admin has set) by day, and a gold-edged night card in the dark theme.
BoxDecoration accountBanner(BuildContext context) {
  final c = context.ui;
  final dark = context.isDark;
  return BoxDecoration(
    color: dark ? c.card : c.primary,
    borderRadius: BorderRadius.circular(Tokens.radiusCard),
    // the same gold edge as the lists below it
    border: dark ? Border.all(color: c.line.withValues(alpha: 0.8)) : null,
    boxShadow: softShadow(dark),
  );
}

/// The guest's picture in a gold ring: their own photo, else [fallback], else their initial, else a plain figure.
class GuestAvatar extends StatelessWidget {
  final ImageProvider? photo;
  final String name;
  final double size;
  final Widget? fallback;
  const GuestAvatar({super.key, required this.photo, required this.name, this.size = 56, this.fallback});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.12),
          image: photo == null ? null : DecorationImage(image: photo!, fit: BoxFit.cover),
        ),
        foregroundDecoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Tokens.gold, width: 2)),
        child: photo != null
            ? null
            : fallback ??
                (name.isNotEmpty
                    ? Text(name.characters.first.toUpperCase(), style: TextStyle(color: Colors.white, fontSize: size * 0.4, fontWeight: FontWeight.w800))
                    : Icon(Ph.user, color: Colors.white, size: size * 0.46)),
      );
}
