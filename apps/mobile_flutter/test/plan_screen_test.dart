import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:storiedlands/app/router.dart';
import 'package:storiedlands/core/format.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/sync.dart';
import 'package:storiedlands/main.dart';
import 'package:storiedlands/screens/plan/plan_parts.dart';
import 'package:storiedlands/screens/plan/plan_result.dart';

class _FakePathProvider extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  final String dir;
  _FakePathProvider(this.dir);
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

String _iso(DateTime d) => '${d.toIso8601String().split('.').first}.000Z';

/// Scrolls the page until [what] is on it, then presses it.
Future<void> _press(WidgetTester tester, String what) async {
  final found = find.text(what).first; // "Plan the rest again" is both on the warning and under the plan
  await tester.scrollUntilVisible(find.text(what).first, 250, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(found);
  await tester.pump();
  await tester.tap(found);
  await _settle(tester);
}

void main() {
  final now = ukNow();

  testWidgets('a day is planned and saved, and the plan says when a show in it is cancelled', (tester) async {
    final original = FlutterError.onError!;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return; // the test font is square, so overflow here says nothing
      original(d);
    };
    addTearDown(() => FlutterError.onError = original);

    // The saved park data, with its show times moved to the hours ahead.
    final bundle = jsonDecode(File('test/fixtures/bundle.json').readAsStringSync()) as Map<String, dynamic>;
    final sessions = (bundle['sessions'] as List).cast<Map<String, dynamic>>();
    for (var i = 0; i < sessions.length; i++) {
      final start = now.add(Duration(minutes: 40 + i * 20));
      sessions[i]
        ..['startTime'] = _iso(start)
        ..['endTime'] = _iso(start.add(const Duration(minutes: 15)))
        ..['revisedStart'] = null
        ..['status'] = 'SCHEDULED';
      (sessions[i]['attraction'] as Map<String, dynamic>)['canOverlap'] = false;
    }
    bundle['date'] = ukTodayStr();
    final dir = Directory.systemTemp.createTempSync('kynren_plan_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/kynren_bundle_${ukTodayStr()}.json').writeAsStringSync(jsonEncode(bundle));
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    SharedPreferences.setMockInitialValues({});

    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    await tester.runAsync(() async {
      await tester.pumpWidget(const KynrenApp());
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await _settle(tester, 40);
    router.go('/plan');
    await _settle(tester, 20);

    // no planning assistant is offered unless the server says it has one
    expect(find.text('Tell us about your visit'), findsNothing);

    await _press(tester, 'Whole day');
    // the choices are drop-downs: ticking in the sheet shows on the field
    expect(find.text('Nothing to note'), findsOneWidget);
    await _press(tester, 'Who’s coming?');
    await tester.tap(find.text('Children'));
    await _settle(tester, 4);
    await tester.tap(find.text('Done'));
    await _settle(tester);
    expect(find.text('Children'), findsOneWidget);
    expect(find.text('Nothing to note'), findsNothing);
    await _press(tester, 'Plan my day');
    // the result is a page of its own, with a way back to the choices
    expect(find.byType(PlanResultScreen), findsOneWidget);
    expect(find.byType(PlanTimeline), findsOneWidget);
    await _press(tester, 'Change my choices');
    expect(find.byType(PlanResultScreen), findsNothing);
    expect(find.byType(PlanTimeline), findsNothing);
    await _press(tester, 'Plan my day');
    await _press(tester, 'Save my plan');
    expect(find.text('Your plan for today'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('kynren_day_plan')!) as Map<String, dynamic>;
    final shows = [for (final s in saved['stops'] as List) if ((s as Map)['s'] != null) s['s'] as String];
    expect(shows, isNotEmpty);
    expect((jsonDecode(prefs.getString('kynren_my_day')!)['ids'] as List).toSet(), shows.toSet(), reason: 'the plan is the day’s picks');

    // staff cancel the first show in the plan
    for (final s in sessions) {
      if (s['id'] == shows.first) s['status'] = 'CANCELLED';
    }
    final sync = tester.element(find.byType(PlanTimeline)).read<SyncState>();
    sync.bundle = Bundle.fromJson(bundle);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    sync.notifyListeners();
    await _settle(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 4000));
    await _settle(tester);
    expect(find.text('Your plan needs a change'), findsOneWidget);
    expect(find.textContaining('has been cancelled'), findsOneWidget);

    await _press(tester, 'Plan the rest again');
    expect(find.text('Your plan needs a change'), findsNothing);
    final after = jsonDecode((await SharedPreferences.getInstance()).getString('kynren_day_plan')!) as Map<String, dynamic>;
    expect([for (final s in after['stops'] as List) (s as Map)['s']], isNot(contains(shows.first)));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }, skip: now.hour >= 20); // the shows ahead would run past midnight
}
