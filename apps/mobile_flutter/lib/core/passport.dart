import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';
import 'safe_notify.dart';

const _key = 'kynren_passport';

/// A scanned poster's code: "kynren://stamp/ABCDEF2345" or the code typed on its own. Null when it is not one.
String? stampCodeFrom(String raw) {
  final m = RegExp(r'stamp/([A-Za-z2-9]{10})\b').firstMatch(raw);
  final c = (m?.group(1) ?? raw).trim().toUpperCase();
  return RegExp(r'^[A-Z2-9]{10}$').hasMatch(c) ? c : null;
}

/// The hash the bundle carries for a stamp (the same as the API's stampHash), so a code is checked without the codes
/// themselves being in the app.
String stampHashOf(String code) => sha256.convert(utf8.encode('kynren-stamp:${code.trim().toUpperCase()}')).toString();

/// What scanning a poster did.
enum StampResult { added, already, unknown }

/// The guest's passport: which stamps they have found (and when), kept on the phone, and whether the reward was claimed.
class PassportState extends ChangeNotifier with SafeNotify {
  Map<String, DateTime> found = {};
  DateTime? claimedAt;

  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        found = {for (final e in ((j['found'] as Map?) ?? const {}).entries) e.key as String: DateTime.parse(e.value as String)};
        claimedAt = j['claimedAt'] == null ? null : DateTime.tryParse(j['claimedAt'] as String);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode({
        'found': found.map((k, v) => MapEntry(k, v.toIso8601String())),
        'claimedAt': claimedAt?.toIso8601String(),
      }));
    } catch (_) {}
  }

  /// Checks a scanned code against the passport's stamps and keeps it when it is one. Works offline.
  Future<({StampResult result, PassportStamp? stamp})> collect(String code, Passport? passport) async {
    if (passport == null) return (result: StampResult.unknown, stamp: null);
    final hash = stampHashOf(code);
    final stamp = passport.stamps.where((s) => s.hash == hash).firstOrNull;
    if (stamp == null) return (result: StampResult.unknown, stamp: null);
    if (found.containsKey(stamp.id)) return (result: StampResult.already, stamp: stamp);
    found = {...found, stamp.id: DateTime.now()};
    await _save();
    notifyListeners();
    return (result: StampResult.added, stamp: stamp);
  }

  int countIn(Passport? p) => p == null ? 0 : p.stamps.where((s) => found.containsKey(s.id)).length;
  bool completeIn(Passport? p) => p != null && p.stamps.isNotEmpty && countIn(p) == p.stamps.length;

  /// Staff at the shop press this when they hand over the reward, so the same passport is not used twice.
  Future<void> markClaimed() async {
    claimedAt = DateTime.now();
    await _save();
    notifyListeners();
  }
}
