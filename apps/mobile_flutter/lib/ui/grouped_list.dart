import 'package:flutter/material.dart';
import '../core/theme.dart';
import 'cover.dart';
import 'tap.dart';
import 'ph.dart';
import 'show_icon.dart';

/// Where the dividing lines start, so they run under the words and not under what leads the row.
const pictureIndent = 12 + thumbSize + 14;
const symbolIndent = 12 + symbolSize + 14;
const symbolSize = 40.0;

/// A list as one rounded panel: its rows joined, each set apart by a thin line.
class GroupedList extends StatelessWidget {
  final List<Widget> rows;
  final double indent;
  const GroupedList({super.key, required this.rows, this.indent = pictureIndent});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final c = context.ui;
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(Tokens.radiusCard),
        border: Border.all(color: c.line.withValues(alpha: context.isDark ? 0.8 : 0.6)),
        boxShadow: softShadow(context.isDark),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, indent: indent, color: c.line.withValues(alpha: 0.7)),
          rows[i],
        ],
      ]),
    );
  }
}

/// A symbol in a pale circle, leading a row that has no picture.
class ListSymbol extends StatelessWidget {
  final IconData? icon;
  final String? emoji;
  final Color? color;
  const ListSymbol({super.key, this.icon, this.emoji, this.color});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      width: symbolSize,
      height: symbolSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color?.withValues(alpha: 0.14) ?? c.tint, shape: BoxShape.circle),
      // the theatre masks stand for a show or attraction, which the park draws as its own castle
      child: emoji == '🎭' ? ShowIcon(size: 22, color: color ?? c.link) : (emoji != null ? Text(emoji!, style: const TextStyle(fontSize: 19)) : Icon(icon, color: color ?? c.link, size: 20)),
    );
  }
}

/// A small button at the end of a row (save, show on the map): just the symbol, with room round it for a thumb.
class ListAction extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String label;
  final VoidCallback onTap;
  const ListAction({super.key, required this.icon, required this.label, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        label: label,
        scaleTo: 0.88,
        child: SizedBox(width: 40, height: 44, child: Icon(icon, size: 21, color: color ?? context.ui.link)),
      );
}

/// The name of a row.
TextStyle listTitleStyle(BuildContext context) => TextStyle(fontFamily: Tokens.display, fontSize: 15.5, fontWeight: FontWeight.w700, height: 20 / 15.5, color: context.ui.text);

/// The quieter lines under it.
TextStyle listSubStyle(BuildContext context) => TextStyle(fontSize: 12.5, height: 17 / 12.5, color: context.ui.sub);

/// One row of a [GroupedList]: what leads it (a picture or a symbol), its name and a few lines about it, then small
/// actions and the way in. Tapping anywhere else on the row opens it.
class ListLine extends StatelessWidget {
  final Widget? leading;
  final String title;

  /// Drawn in place of the plain [title], for a name with a mark beside it or search words picked out.
  final Widget? heading;
  final String? sub;
  final List<Widget> lines;
  final List<Widget> actions;
  final bool chevron;

  /// Keep the leading picture level with the name, for a row that runs long.
  final bool alignTop;
  final Color? color;
  final VoidCallback? onTap;
  final String? label;
  const ListLine({super.key, this.leading, required this.title, this.heading, this.sub, this.lines = const [], this.actions = const [], this.chevron = true, this.alignTop = false, this.color, this.onTap, this.label});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final row = Container(
      color: color,
      padding: EdgeInsets.fromLTRB(12, 11, actions.isEmpty ? 10 : 4, 11),
      child: Row(crossAxisAlignment: alignTop ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
        if (leading != null) ...[leading!, const SizedBox(width: 14)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            heading ?? Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: listTitleStyle(context)),
            if ((sub ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, maxLines: 2, overflow: TextOverflow.ellipsis, style: listSubStyle(context))),
            ...lines,
          ]),
        ),
        if (actions.isNotEmpty) const SizedBox(width: 4),
        ...actions,
        // the same height as an action, so the two stay level in a row that is aligned to its top
        if (chevron && onTap != null) ...[const SizedBox(width: 2), SizedBox(height: 44, child: Icon(Ph.caretRight, color: c.placeholder, size: 20))],
      ]),
    );
    return onTap == null ? row : Tap(onTap: onTap, scaleTo: 0.985, label: label, child: row);
  }
}
