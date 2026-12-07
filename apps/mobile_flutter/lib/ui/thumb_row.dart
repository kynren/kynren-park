import 'package:flutter/material.dart';
import 'cover.dart';
import 'grouped_list.dart';

/// A way into a part of the park, as a row of a [GroupedList]: its small picture (or symbol), its name and a line about it.
class ThumbRow extends StatelessWidget {
  final String title, text;
  final String? image, label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  final bool castle;
  const ThumbRow({super.key, required this.title, required this.text, this.image, this.label, required this.color, required this.icon, required this.onTap, this.castle = false});

  @override
  Widget build(BuildContext context) => ListLine(onTap: onTap, label: label ?? title, leading: RowPicture(image: image, color: color, icon: icon, castle: castle), title: title, sub: text);
}
