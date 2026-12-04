import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../core/sync.dart';
import '../core/sections.dart';
import 'package:provider/provider.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/eat_logic.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'controls.dart';
import 'cover.dart';
import 'grouped_list.dart';

/// One restaurant, as a row of a list: its small picture (or the fork-and-knife square), name, cuisine and hours, whether it
/// is open now, how far it is to walk, the dietary choices on its menu, and a heart. The row opens its page (menu and map
/// are there). Ordering ahead is offered only once it is open.
class RestaurantCard extends StatelessWidget {
  final Restaurant r;
  final bool faved;
  final VoidCallback onFav;

  /// Open or shut right now, when the hours are known.
  final OpenState? state;

  /// Minutes to walk there, when the guest is in the park.
  final int? walk;
  const RestaurantCard({super.key, required this.r, required this.faved, required this.onFav, this.state, this.walk});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final canOrder = onlineOrderingOpen && r.clickCollect != false && r.menuItems.isNotEmpty;
    void open() => context.push('/restaurant/${r.slug}');
    final hours = parseHours(r.openingHours);
    final sub = [inSection(context.watch<SyncState>().bundle, r.insidePoiId), r.cuisine, hours != null ? hoursText(hours) : r.openingHours].where((x) => x != null && x.isNotEmpty).join(' · ');
    final diets = dietsOnMenu(r.menuItems);
    final stateColor = switch (state?.kind) {
      OpenKind.open => Tokens.ok,
      OpenKind.closingSoon => Tokens.warn,
      OpenKind.closed => Tokens.danger,
      _ => c.sub,
    };

    return ListLine(
      onTap: open,
      label: r.name,
      alignTop: true,
      leading: RowPicture(image: r.heroImage, color: featureGradient['restaurants']![0], icon: Icons.restaurant_rounded),
      title: r.name,
      sub: sub,
      lines: [
        if (state != null || walk != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              if (state != null) ...[
                Container(width: 7, height: 7, decoration: BoxDecoration(color: stateColor, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Flexible(child: Text(state!.text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: stateColor))),
              ],
              if (walk != null) Text('${state != null ? ' · ' : ''}$walk min walk', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.sub)),
            ]),
          ),
        if (diets.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 5, runSpacing: 5, children: [
              for (final d in diets)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999)),
                  child: Text(d, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Tokens.ok)),
                ),
            ]),
          ),
        if (canOrder) Padding(padding: const EdgeInsets.only(top: 8), child: KButton('Order now', small: true, onPressed: open)),
      ],
      actions: [ListAction(icon: faved ? CupertinoIcons.heart_fill : CupertinoIcons.heart, color: faved ? c.accent : c.link, label: faved ? 'Remove from favourites' : 'Add to favourites', onTap: onFav)],
    );
  }
}
