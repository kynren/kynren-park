import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:storiedlands/core/i18n.dart';
import 'package:storiedlands/core/format.dart';
import 'package:storiedlands/l10n/strings.dart';
import 'package:storiedlands/l10n/tr.dart';

Set<String> _holes(String s) => {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m.group(1)!};

// a quoted string, single or double quoted
final _literal = RegExp(r"""'((?:[^'\\\n]|\\.)*)'""" r'|"((?:[^"\\\n]|\\.)*)"');
String _read(Match m) => (m.group(1) ?? m.group(2)!).replaceAllMapped(RegExp(r'\\(.)'), (e) => e.group(1) == 'n' ? '\n' : e.group(1)!);

/// Every phrase written out in a tr() or trn() call.
Map<String, String> _asked() {
  final found = <String, String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    final path = f.path.replaceAll('\\', '/');
    if (!path.endsWith('.dart') || path.startsWith('lib/l10n/')) continue;
    final text = f.readAsStringSync();
    for (final m in RegExp(r'(?<![\w.])tr\(\s*').allMatches(text)) {
      final s = _literal.matchAsPrefix(text, m.end);
      if (s != null) found[_read(s)] = path;
    }
    for (final m in RegExp(r'(?<![\w.])trn\(').allMatches(text)) {
      final rest = text.substring(m.end, (m.end + 400).clamp(0, text.length));
      for (final s in _literal.allMatches(rest).take(2)) {
        found[_read(s)] = path;
      }
    }
  }
  return found;
}

void main() {
  tearDown(() => setAppLanguage('en-GB'));

  test('every phrase the app asks for has all four languages', () {
    final missing = [
      for (final e in _asked().entries)
        if (!allStrings.containsKey(e.key) && !allStrings.keys.any((k) => k.endsWith('|${e.key}'))) '${e.value}: ${e.key}',
    ];
    expect(missing, isEmpty, reason: 'add these to lib/l10n/strings/');
    expect(_asked().length, greaterThan(300), reason: 'the scan has stopped finding the calls');
  });

  test('each translation is complete and keeps the same blanks as the English', () {
    final wrong = <String>[];
    for (final file in stringFiles.entries) {
      for (final e in file.value.entries) {
        final english = e.key.contains('|') ? e.key.substring(e.key.indexOf('|') + 1) : e.key;
        if (e.value.length != translated.length || e.value.any((t) => t.trim().isEmpty)) wrong.add('${file.key}: ${e.key} (missing)');
        for (final t in e.value) {
          if (!_holes(english).containsAll(_holes(t)) || !_holes(t).containsAll(_holes(english))) wrong.add('${file.key}: ${e.key} -> $t (blanks differ)');
          if (t.contains('Smeetz')) wrong.add('${file.key}: ${e.key} names the ticketing supplier');
        }
      }
    }
    expect(wrong, isEmpty);
  });

  test('a phrase listed in two files is translated the same way in both', () {
    final seen = <String, (String, List<String>)>{};
    final clashes = <String>[];
    for (final file in stringFiles.entries) {
      for (final e in file.value.entries) {
        final before = seen[e.key];
        if (before != null && before.$2.join('|') != e.value.join('|')) clashes.add('${e.key}: ${before.$1} ${before.$2} / ${file.key} ${e.value}');
        seen[e.key] = (file.key, e.value);
      }
    }
    expect(clashes, isEmpty);
  });

  test('English is unchanged, and another language fills the blanks and counts properly', () {
    expect(tr('Starts in {n} min', args: {'n': 5}), 'Starts in 5 min');
    setAppLanguage('fr');
    expect(tr('Starts in {n} min', args: {'n': 5}), 'Commence dans 5 min');
    expect(trn(1, 'My day · {n} show', 'My day · {n} shows'), 'Ma journée · 1 spectacle');
    expect(trn(0, 'My day · {n} show', 'My day · {n} shows'), 'Ma journée · 0 spectacle');
    expect(tr('a phrase nobody has translated'), 'a phrase nobody has translated');
    expect(longDay('2026-12-08'), 'Mardi 8 décembre');
    setAppLanguage('de');
    expect(longDay('2026-12-08'), 'Dienstag 8 Dezember');
    setAppLanguage('en-GB');
    expect(longDay('2026-12-08'), 'Tuesday 8 December');
  });

  testWidgets('picking a language changes what is already on screen, even fixed widgets', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final i18n = I18nState();
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: _Words())));
    expect(find.text('Try again'), findsOneWidget);
    i18n.setLocale('es');
    await tester.pump();
    expect(find.text('Reintentar'), findsOneWidget);
    i18n.setLocale('en-GB');
    await tester.pump();
    expect(find.text('Try again'), findsOneWidget);
  });
  testWidgets('until the guest picks a language, the app follows the phone', (tester) async {
    expect(phoneLanguage(const [Locale('fr', 'FR')]), 'fr');
    expect(phoneLanguage(const [Locale('it'), Locale('de', 'AT'), Locale('fr')]), 'de');
    expect(phoneLanguage(const [Locale('en', 'US'), Locale('es')]), 'en-GB');
    expect(phoneLanguage(const [Locale('ja')]), 'en-GB');

    tester.platformDispatcher.localesTestValue = const [Locale('nl', 'NL')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    SharedPreferences.setMockInitialValues({});
    final i18n = I18nState();
    await i18n.load();
    expect(i18n.locale, 'nl');
    expect(tr('Try again'), 'Opnieuw proberen');

    // a choice made in the app wins over the phone, from then on
    SharedPreferences.setMockInitialValues({'kynren_locale': 'en-GB'});
    final chosen = I18nState();
    setAppLanguage('en-GB');
    await chosen.load();
    expect(chosen.locale, 'en-GB');
  });
}

class _Words extends StatelessWidget {
  const _Words();
  @override
  Widget build(BuildContext context) => Text(tr('Try again'));
}
