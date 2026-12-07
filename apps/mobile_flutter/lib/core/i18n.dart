import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'safe_notify.dart';
import '../l10n/tr.dart';

/// The languages the guest can pick. The words themselves are in lib/l10n/ and work fully offline.
const locales = [
  (code: 'en-GB', label: 'English', flag: '🇬🇧'),
  (code: 'fr', label: 'Français', flag: '🇫🇷'),
  (code: 'es', label: 'Español', flag: '🇪🇸'),
  (code: 'de', label: 'Deutsch', flag: '🇩🇪'),
  (code: 'nl', label: 'Nederlands', flag: '🇳🇱'),
];

const _storageKey = 'kynren_locale';

/// The first of the phone's languages that the app speaks; English when it speaks none of them.
String phoneLanguage(Iterable<Locale> preferred) {
  for (final p in preferred) {
    for (final l in locales) {
      if (l.code.split('-').first == p.languageCode) return l.code;
    }
  }
  return 'en-GB';
}

class I18nState extends ChangeNotifier with SafeNotify {
  String locale = 'en-GB';

  /// The language the guest picked in the app; until they pick one, the phone's.
  Future<void> load() async {
    final v = (await SharedPreferences.getInstance()).getString(_storageKey);
    final next = v != null && locales.any((l) => l.code == v) ? v : phoneLanguage(WidgetsBinding.instance.platformDispatcher.locales);
    if (next != locale) {
      locale = next;
      _apply();
    }
  }

  void setLocale(String l) {
    locale = l;
    _apply();
    SharedPreferences.getInstance().then((p) => p.setString(_storageKey, l));
  }

  void _apply() {
    setAppLanguage(locale);
    notifyListeners();
    redrawEverything();
  }
}
