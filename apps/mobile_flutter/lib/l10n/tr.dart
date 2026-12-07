/// The app's words in the guest's language. Code is written in English and wrapped in [tr]; the other languages sit side
/// by side in lib/l10n/strings/, built into the app so they work offline. Anything with no translation shows in English.
library;

import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'strings.dart';

/// The languages a translation lists, in this order.
const translated = ['fr', 'es', 'de', 'nl'];

String _language = 'en';

/// The two-letter code of the language on screen.
String get appLanguage => _language;

/// The locale to format dates in, or null for English (which needs nothing loading).
String? get dateLocale => _language == 'en' ? null : _language;

/// Called when the guest picks a language ("en-GB", "fr", ...).
void setAppLanguage(String code) {
  final short = code.split('-').first;
  _language = translated.contains(short) ? short : 'en';
  if (_language != 'en') initializeDateFormatting(_language); // the data is built in: ready at once
}

/// [english] in the guest's language, with each {name} replaced from [args]. Give [ctx] when the same English word needs
/// different translations in different places (its entry is then filed under "ctx|English").
String tr(String english, {Map<String, Object?> args = const {}, String? ctx}) {
  var text = english;
  final i = translated.indexOf(_language);
  if (i >= 0) {
    final found = allStrings[ctx == null ? english : '$ctx|$english'] ?? allStrings[english];
    if (found != null) text = found[i];
  }
  for (final e in args.entries) {
    text = text.replaceAll('{${e.key}}', '${e.value}');
  }
  return text;
}

const _voices = {'fr': 'fr-FR', 'es': 'es-ES', 'de': 'de-DE', 'nl': 'nl-NL'};
final _spoken = <String, Set<String>>{};

/// The voice to read [text] aloud in: the app's language when the text is one of its translations, otherwise English
/// (words staff wrote that have no translation yet).
String voiceFor(String text) {
  final i = translated.indexOf(_language);
  if (i < 0) return 'en-GB';
  final ours = _spoken[_language] ??= {for (final t in allStrings.values) t[i]};
  return ours.contains(text) ? _voices[_language]! : 'en-GB';
}

/// The wording for [n] of something: [one] or [other], each of which may use {n}.
String trn(int n, String one, String other, {Map<String, Object?> args = const {}}) {
  final single = n == 1 || (n == 0 && _language == 'fr'); // French counts nought as one
  return tr(single ? one : other, args: {'n': n, ...args});
}

/// Redraws every widget on screen, so a new language takes hold without losing the guest's place.
void redrawEverything() {
  void visit(Element e) {
    e.markNeedsBuild();
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
}
