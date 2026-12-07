import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:storiedlands/app/offline_bar.dart';
import 'package:storiedlands/core/sync.dart';

void main() {
  testWidgets('a strip appears over every screen while offline, takes the status bar, and goes when the signal returns', (tester) async {
    var signal = true;
    final sync = SyncState()..reach = (() async => signal);
    double? topSeen;
    await tester.pumpWidget(ChangeNotifierProvider<SyncState>.value(
      value: sync,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 40)),
          child: OfflineFrame(child: child!),
        ),
        home: Builder(builder: (context) {
          topSeen = MediaQuery.paddingOf(context).top;
          return const Scaffold(body: Text('a screen'));
        }),
      ),
    ));
    expect(find.textContaining('offline'), findsNothing);
    expect(topSeen, 40);

    signal = false;
    await sync.checkSignal();
    await tester.pumpAndSettle();
    expect(find.text('You’re offline · showing what’s saved'), findsOneWidget);
    expect(find.text('a screen'), findsOneWidget);
    expect(topSeen, 0, reason: 'the strip has taken the room under the status bar');

    sync.online = true; // what a working connection sets
    sync.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.textContaining('offline'), findsNothing);
    expect(topSeen, 40);
  });
}
