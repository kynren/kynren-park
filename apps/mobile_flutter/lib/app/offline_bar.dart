/// A strip across the top of every screen while the phone cannot reach the park, saying so and how old the saved park is.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/offline.dart';
import '../core/sync.dart';
import '../ui/ph.dart';
import '../ui/status_bar.dart';

const offlineColor = Color(0xFFD0102E); // a strong red: it is meant to be noticed

/// Puts the strip above [child] when offline. The screens below are told there is no status bar left to clear, so their
/// own top bars sit straight under the strip. The widgets keep their places, so nothing on screen is lost as it comes
/// and goes.
class OfflineFrame extends StatelessWidget {
  final Widget child;
  const OfflineFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncState>();
    final media = MediaQuery.of(context);
    final off = !sync.online;
    return Column(children: [
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        alignment: Alignment.topCenter,
        child: !off
            ? const SizedBox(width: double.infinity)
            : StatusBarIcons(
                light: true,
                child: Material(
                  color: offlineColor,
                  child: Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(14, media.padding.top + 9, 14, 10),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: const Icon(Ph.wifiSlash, size: 17, color: offlineColor),
                        ),
                        const SizedBox(width: 10),
                        Flexible(child: Text(offlineNote(sync.lastSynced, DateTime.now()), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w800))),
                      ]),
                    ),
                  ),
                ),
              ),
      ),
      Expanded(child: MediaQuery(data: off ? media.removePadding(removeTop: true).removeViewPadding(removeTop: true) : media, child: child)),
    ]);
  }
}
