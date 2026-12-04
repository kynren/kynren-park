import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../core/theme.dart';

/// Set by the map while a place card is up: the bar slides away so the card can start from the very bottom of the screen.
final navHiddenByMap = ValueNotifier<bool>(false);

/// How much room a scrolling screen leaves at its foot so its last item clears the bottom bar.
const navClearance = 84.0;

/// The bar's own height (not counting the phone's bottom inset), and how far the Home button stands above it.
const navBarHeight = 60.0;
const navHomeRise = 18.0;
const _homeSize = 56.0;

/// Home is the app's base: it opens there, and the phone's back button returns there from the other tabs.
const _homeBranch = 0;

// The five tabs, left to right, with Home in the middle, and the branch each one opens (the shell's branches are Home,
// Search, Map, Eat, More).
const _tabs = [
  (label: 'Search', icon: CupertinoIcons.search, active: CupertinoIcons.search, branch: 1),
  (label: 'Map', icon: CupertinoIcons.map, active: CupertinoIcons.map_fill, branch: 2),
  (label: 'Home', icon: CupertinoIcons.house, active: CupertinoIcons.house_fill, branch: _homeBranch),
  (label: 'Eat', icon: Icons.restaurant_outlined, active: Icons.restaurant_rounded, branch: 3),
  (label: 'More', icon: CupertinoIcons.square_grid_2x2, active: CupertinoIcons.square_grid_2x2_fill, branch: 4),
];

/// The bottom bar: a flat white bar with five icons, the open one in Kynren red with a small dot under it, and Home in the
/// middle as a red button standing a little above the bar. Each icon has a spoken label for screen readers. More, the last
/// tab, holds everything the park app offers beyond the others.
class AppShell extends StatelessWidget {
  final StatefulNavigationShell shell;
  const AppShell({super.key, required this.shell});

  void _open(int branch) {
    if (branch != shell.currentIndex) HapticFeedback.selectionClick();
    shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dark = context.isDark;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final barTotal = navBarHeight + bottom;

    return PopScope(
      canPop: shell.currentIndex == _homeBranch,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _open(_homeBranch);
      },
      child: Scaffold(
        backgroundColor: c.screen,
        body: Stack(children: [
          Positioned.fill(child: shell),
          // Hidden while the keyboard is up, so it never rides over what is being typed.
          if (!keyboard)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: barTotal + navHomeRise,
              child: ValueListenableBuilder<bool>(
                valueListenable: navHiddenByMap,
                builder: (context, mapWantsItGone, child) {
                  final hidden = mapWantsItGone && shell.currentIndex == 2; // only while the Map tab is the one showing
                  return IgnorePointer(
                    ignoring: hidden,
                    child: AnimatedSlide(offset: Offset(0, hidden ? 1.15 : 0), duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, child: child),
                  );
                },
                child: Stack(children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: barTotal,
                    child: Container(
                      padding: EdgeInsets.only(bottom: bottom),
                      decoration: BoxDecoration(
                        color: c.tabBar,
                        border: dark ? Border(top: BorderSide(color: c.line)) : null,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.4 : 0.07), blurRadius: 14, offset: const Offset(0, -2))],
                      ),
                      child: Row(children: [
                        for (final t in _tabs)
                          Expanded(
                            child: t.branch == _homeBranch
                                ? const SizedBox.shrink() // the raised button sits here
                                : _NavItem(
                                    label: t.label,
                                    icon: shell.currentIndex == t.branch ? t.active : t.icon,
                                    selected: shell.currentIndex == t.branch,
                                    onTap: () => _open(t.branch),
                                  ),
                          ),
                      ]),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: navHomeRise + navBarHeight,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: _HomeButton(selected: shell.currentIndex == _homeBranch, onTap: () => _open(_homeBranch)),
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Home, in the middle of the bar: a round red button, with the same small dot under it when it is the open tab.
class _HomeButton extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  const _HomeButton({required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Home',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: _homeSize + 8,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: _homeSize,
              height: _homeSize,
              decoration: BoxDecoration(
                color: c.accent,
                shape: BoxShape.circle,
                border: Border.all(color: c.tabBar, width: 4),
                boxShadow: [BoxShadow(color: c.accent.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4))],
              ),
              child: const Icon(CupertinoIcons.house_fill, size: 27, color: Colors.white),
            ),
            const SizedBox(height: 5),
            AnimatedContainer(duration: const Duration(milliseconds: 200), width: selected ? 5 : 0, height: 5, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle)),
          ]),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({required this.label, required this.icon, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final colour = selected ? c.accent : c.placeholder;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AnimatedScale(duration: const Duration(milliseconds: 200), scale: selected ? 1.1 : 1, child: Icon(icon, size: 26, color: colour)),
          const SizedBox(height: 4),
          AnimatedContainer(duration: const Duration(milliseconds: 200), width: selected ? 5 : 0, height: 5, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle)),
        ]),
      ),
    );
  }
}
