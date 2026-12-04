import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:storiedlands/app/shell.dart';
import 'package:storiedlands/core/theme.dart';

GoRouter _router() => GoRouter(initialLocation: '/', routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          for (final p in ['/', '/search', '/map', '/food', '/more'])
            StatefulShellBranch(routes: [GoRoute(path: p, builder: (_, _) => Center(child: Text('page $p')))]),
        ],
      ),
    ]);

void main() {
  testWidgets('Home sits in the middle of the bar and the back button returns to it from another tab', (tester) async {
    final router = _router();
    await tester.pumpWidget(MaterialApp.router(theme: buildTheme(false), routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('page /'), findsOneWidget, reason: 'the app opens on Home');

    double x(String label) => tester.getCenter(find.bySemanticsLabel(label)).dx;
    final order = ['Search', 'Map', 'Home', 'Eat', 'More'];
    final xs = [for (final l in order) x(l)];
    expect(xs, [...xs]..sort());
    expect(x('Home'), closeTo(tester.getSize(find.byType(MaterialApp)).width / 2, 1));

    await tester.tap(find.bySemanticsLabel('Eat'));
    await tester.pumpAndSettle();
    expect(find.text('page /food'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('page /'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Home'));
    await tester.pumpAndSettle();
    expect(find.text('page /'), findsOneWidget);
  });
}
