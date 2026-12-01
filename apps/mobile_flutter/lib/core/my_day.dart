import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'format.dart';
import 'safe_notify.dart';

const _key = 'kynren_my_day';
const _groupKey = 'kynren_group_plan';

/// The show times a guest picked for [date], kept on the device. Picks for any other day read as none.
Future<Set<String>> loadMyDay(String date) async {
  try {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return {};
    final j = jsonDecode(raw) as Map<String, dynamic>;
    if (j['date'] != date) return {};
    return {...(j['ids'] as List).cast<String>()};
  } catch (_) {
    return {}; // an unreadable value is the same as no picks
  }
}

Future<void> saveMyDay(String date, Set<String> ids) async {
  try {
    final p = await SharedPreferences.getInstance();
    if (ids.isEmpty) {
      await p.remove(_key);
    } else {
      await p.setString(_key, jsonEncode({'date': date, 'ids': ids.toList()}));
    }
  } catch (_) {}
}

/// A plan a group shares by a 6-character code: the shows they picked for one day and where they meet.
class GroupPlan {
  final String code, date;
  final String? name;
  final List<String> sessionIds;
  final ({double lat, double lng, String? note})? meet;
  const GroupPlan({required this.code, required this.date, this.name, this.sessionIds = const [], this.meet});

  factory GroupPlan.fromJson(Map<String, dynamic> j) {
    final m = j['meet'];
    return GroupPlan(
      code: j['code'] as String,
      date: j['date'] as String,
      name: j['name'] as String?,
      sessionIds: ((j['sessionIds'] as List?) ?? const []).cast<String>(),
      meet: m is Map && m['lat'] is num && m['lng'] is num ? (lat: (m['lat'] as num).toDouble(), lng: (m['lng'] as num).toDouble(), note: m['note'] as String?) : null,
    );
  }
  Map<String, dynamic> toJson() => {
        'code': code,
        'date': date,
        'name': name,
        'sessionIds': sessionIds,
        'meet': meet == null ? null : {'lat': meet!.lat, 'lng': meet!.lng, 'note': meet!.note},
      };

  /// What a phone's scanner reads to join.
  String get link => 'kynren://group/$code';
  /// The code in two halves, easier to read out: "AB3 K7M".
  String get spaced => '${code.substring(0, 3)} ${code.substring(3)}';
}

/// A typed or scanned group code, tidied: "ab3-k7m" or "kynren://group/AB3K7M" -> "AB3K7M". Null when it is not one.
String? groupCodeFrom(String raw) {
  final m = RegExp(r'group/([A-Za-z2-9]{6})\b').firstMatch(raw);
  final c = (m?.group(1) ?? raw).trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^[A-Z2-9]{6}$').hasMatch(c) ? c : null;
}

/// The shows the guest picked for today. On their own they stay on the phone; in a group, the group's picks are the
/// picks, shared through the API so everyone in the group sees the same plan.
class MyDayState extends ChangeNotifier with SafeNotify {
  String date = ukTodayStr();
  Set<String> _own = {};
  GroupPlan? group;
  /// Set when the group's plan could not be fetched (offline): the last copy is still shown.
  bool groupStale = false;
  Timer? _poll;

  Set<String> get ids {
    if (date != ukTodayStr()) {
      scheduleMicrotask(load); // a new day: yesterday's picks are not today's
      return const {};
    }
    return group != null && group!.date == date ? {...group!.sessionIds} : _own;
  }
  bool get inGroup => group != null;

  Future<void> load() async {
    date = ukTodayStr();
    _own = await loadMyDay(date);
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_groupKey);
      if (raw != null) {
        final g = GroupPlan.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        group = g.date.compareTo(date) < 0 ? null : g; // a group plan for a day gone by is let go
        if (group == null) await _saveGroup(null);
      }
    } catch (_) {}
    notifyListeners();
    if (group != null) unawaited(refreshGroup());
  }

  /// Polls the group's plan every 30 seconds while something is watching it (the plan screen is open).
  void watchGroup(bool on) {
    _poll?.cancel();
    _poll = on && group != null ? Timer.periodic(const Duration(seconds: 30), (_) => refreshGroup()) : null;
  }

  bool has(String id) => ids.contains(id);

  Future<void> toggle(String id) => setPicks(ids.contains(id) ? ids.difference({id}) : {...ids, id});

  Future<void> setPicks(Set<String> next) async {
    if (group != null) {
      final before = group!;
      group = GroupPlan(code: before.code, date: before.date, name: before.name, sessionIds: next.toList(), meet: before.meet);
      notifyListeners();
      try {
        group = GroupPlan.fromJson(await api('/groups/${before.code}', method: 'PUT', body: {'sessionIds': next.toList()}) as Map<String, dynamic>);
        groupStale = false;
      } catch (_) {
        groupStale = true; // kept on the phone; sent with the next change
      }
      await _saveGroup(group);
    } else {
      _own = next;
      await saveMyDay(date, next);
    }
    notifyListeners();
  }

  Future<void> clear() => setPicks({});

  /// Starts a group plan from the guest's own picks and returns it, to share.
  Future<GroupPlan> startGroup({String? name}) async {
    final g = GroupPlan.fromJson(await api('/groups', method: 'POST', body: {'date': date, 'sessionIds': _own.toList(), 'name': ?name}) as Map<String, dynamic>);
    group = g;
    groupStale = false;
    await _saveGroup(g);
    notifyListeners();
    return g;
  }

  /// Joins a group by its code. Throws with the API's message when there is no such plan.
  Future<GroupPlan> joinGroup(String code) async {
    final g = GroupPlan.fromJson(await api('/groups/$code') as Map<String, dynamic>);
    group = g;
    groupStale = false;
    await _saveGroup(g);
    notifyListeners();
    return g;
  }

  /// Leaves the group: the group's picks become the guest's own, so nothing they planned is lost.
  Future<void> leaveGroup() async {
    if (group != null) {
      _own = {...group!.sessionIds};
      await saveMyDay(date, _own);
    }
    group = null;
    watchGroup(false);
    await _saveGroup(null);
    notifyListeners();
  }

  Future<void> setMeet(double lat, double lng, {String? note}) async {
    final g = group;
    if (g == null) return;
    try {
      group = GroupPlan.fromJson(await api('/groups/${g.code}', method: 'PUT', body: {'meet': {'lat': lat, 'lng': lng, 'note': ?note}}) as Map<String, dynamic>);
      await _saveGroup(group);
      notifyListeners();
    } catch (_) {
      groupStale = true;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> refreshGroup() async {
    final g = group;
    if (g == null) return;
    try {
      group = GroupPlan.fromJson(await api('/groups/${g.code}') as Map<String, dynamic>);
      groupStale = false;
      await _saveGroup(group);
    } on ApiError catch (e) {
      if (e.status == 404) {
        await leaveGroup(); // the plan has gone (its day is over): keep the picks as the guest's own
        return;
      }
      groupStale = true;
    } catch (_) {
      groupStale = true;
    }
    notifyListeners();
  }

  Future<void> _saveGroup(GroupPlan? g) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (g == null) {
        await p.remove(_groupKey);
      } else {
        await p.setString(_groupKey, jsonEncode(g.toJson()));
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
