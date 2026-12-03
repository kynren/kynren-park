import 'package:flutter/material.dart';
import '../core/theme.dart';
import 'controls.dart';
import 'cover.dart';
import 'tap.dart';

/// A way into a part of the park: its small picture (or symbol), its name and a line about it.
class ThumbRow extends StatelessWidget {
  final String title, text;
  final String? image, label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  const ThumbRow({super.key, required this.title, required this.text, this.image, this.label, required this.color, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tap(
      onTap: onTap,
      scaleTo: 1.02,
      label: label ?? title,
      child: KCard(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          RowPicture(image: image, color: color, icon: icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontFamily: Tokens.display, fontSize: 15.5, fontWeight: FontWeight.w700, color: c.text)),
              const SizedBox(height: 2),
              Text(text, style: TextStyle(fontSize: 12.5, height: 17 / 12.5, color: c.sub)),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: c.placeholder, size: 20),
        ]),
      ),
    );
  }
}
