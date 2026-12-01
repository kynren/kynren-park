import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'format.dart';
import 'safe_notify.dart';

const _key = 'kynren_ratings';

/// The key for one thing rated on one day: `attraction:<id>:2026-11-30`, `visit::2026-11-30`.
String ratingKey(String kind, String targetId, String date) => '$kind:$targetId:$date';

/// The guest's ratings. Not tied to their account: the phone sends a random number of its own (hashed by the API), so the
/// park knows one phone rated a show once, and nothing more. Kept: what was rated, and what the guest waved away, so the
/// app does not ask again.
class RatingsState extends ChangeNotifier with SafeNotify {
  String _deviceId = '';
  Set<String> done = {};

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        _deviceId = j['device'] as String? ?? '';
        done = {...((j['done'] as List?) ?? const []).cast<String>()};
      }
      if (_deviceId.isEmpty) {
        final r = Random.secure();
        _deviceId = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
        await _save();
      }
      // Only the last 30 days matter.
      final cutoff = DateTime.now().subtract(const Duration(days: 30)).toIso8601String().substring(0, 10);
      done = {for (final k in done) if (k.split(':').last.compareTo(cutoff) >= 0) k};
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode({'device': _deviceId, 'done': done.toList()}));
    } catch (_) {}
  }

  bool isDone(String kind, String targetId, [String? date]) => done.contains(ratingKey(kind, targetId, date ?? ukTodayStr()));

  /// Sends a rating. Throws when it could not be sent (offline), so the screen can say so and keep what was typed.
  Future<void> rate(String kind, String targetId, int stars, {String? comment, bool? recommend, String? date}) async {
    final day = date ?? ukTodayStr();
    await api('/ratings', method: 'POST', body: {
      'kind': kind,
      'targetId': targetId,
      'date': day,
      'deviceId': _deviceId,
      'stars': stars,
      if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
      'recommend': ?recommend,
    });
    done = {...done, ratingKey(kind, targetId, day)};
    await _save();
    notifyListeners();
  }

  /// "Not now": the app does not ask about this again.
  Future<void> dismiss(String kind, String targetId) async {
    done = {...done, ratingKey(kind, targetId, ukTodayStr())};
    await _save();
    notifyListeners();
  }
}
