import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import '../core/theme.dart';
import 'cover.dart';
import 'tap.dart';

/// A small card about one thing: a coloured rounded square with its symbol, then its name and a line about it, on a
/// card washed with the same colour. [compact] is the narrower kind, three to a row.
class FeatureTile extends StatelessWidget {
  final Color color;
  final IconData? icon;

  /// Shown in the square in place of an icon (the weather).
  final String? emoji;
  final String title, sub;
  final VoidCallback? onTap;
  final bool compact;
  const FeatureTile({super.key, required this.color, this.icon, this.emoji, required this.title, required this.sub, this.onTap, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final size = compact ? 38.0 : 44.0;
    final shape = BorderRadius.circular(size * 0.32);
    final badge = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: shape,
        // an emoji needs a pale square to show against; an icon is white on the full colour
        color: emoji != null ? color.withValues(alpha: context.isDark ? 0.28 : 0.18) : null,
        gradient: emoji != null ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [shade(color, 0.14), shade(color, -0.18)]),
        boxShadow: emoji != null ? null : [BoxShadow(color: color.withValues(alpha: 0.32), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: emoji != null ? Text(emoji!, style: TextStyle(fontSize: size * 0.52)) : Icon(icon, size: size * 0.5, color: Colors.white),
    );

    return Tap(
      onTap: onTap,
      label: '$title, $sub',
      child: Container(
        padding: EdgeInsets.all(compact ? 12 : 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.alphaBlend(color.withValues(alpha: context.isDark ? 0.22 : 0.11), c.card), c.card],
          ),
          border: Border.all(color: c.line.withValues(alpha: 0.7)),
          boxShadow: softShadow(context.isDark),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            badge,
            const Spacer(),
            if (onTap != null && !compact) Icon(CupertinoIcons.chevron_forward, size: 20, color: c.placeholder),
          ]),
          SizedBox(height: compact ? 10 : 14),
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: Tokens.display, fontSize: compact ? 14 : 16, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: c.text)),
          const SizedBox(height: 2),
          Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 11.5 : 12.5, height: 1.3, fontWeight: FontWeight.w600, color: c.sub)),
        ]),
      ),
    );
  }
}
