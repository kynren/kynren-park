import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'api.dart';
import 'auth.dart';
import 'safe_notify.dart';

class Geo {
  final double lat, lng;
  const Geo(this.lat, this.lng);
}

enum LocationPermissionState { unknown, granted, denied }

/// Great-circle distance in metres, so proximity reflects real distance and not map pixels.
double distMeters(Geo a, Geo b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat), dLng = rad(b.lng - a.lng);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(h));
}

/// Starts locating the guest as soon as the app boots, so the map already has a fix by the time it opens and the
/// "you are here" beacon appears at once. Strategy: ask permission, use the instant last-known position, refine with an
/// accurate fix, then keep it fresh with a light watcher. Presence is reported once for signed-in guests.
class LocationState extends ChangeNotifier with SafeNotify {
  Geo? gps;

  /// The phone says its position is a fake one (Android's mock-location setting). Such a position is never used: the map, the
  /// distances, the nearest-first lists and the presence report all behave as if the location were unknown.
  bool fakeLocation = false;
  bool ready = false;
  LocationPermissionState permission = LocationPermissionState.unknown;
  StreamSubscription<Position>? _sub;
  /// Where and when presence was last sent: again at most every 5 minutes, and only after moving, so "leave now"
  /// reminders can use a recent position (the API keeps it 6 hours at most).
  Geo? _reportedAt;
  DateTime? _reportedWhen;
  AuthUser? _user;

  Future<void> start() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        permission = LocationPermissionState.denied;
        ready = true;
        notifyListeners();
        return;
      }
      permission = LocationPermissionState.granted;

      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) _set(last);
      } catch (_) {/* not available on every platform */}
      try {
        _set(await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium)));
      } catch (_) {}
      ready = true;
      notifyListeners();

      _sub = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, distanceFilter: 20)).listen(_set, onError: (_) {});
    } catch (_) {
      ready = true;
      notifyListeners();
    }
  }

  /// Turn location on from a button: ask for permission, or, when it has been refused for good or the phone's location
  /// switch is off, take the guest to the setting that fixes it.
  Future<void> enable() async {
    try {
      if (await Geolocator.checkPermission() == LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        await Geolocator.openLocationSettings();
        return;
      }
    } catch (_) {/* not available on every platform: asking below still works */}
    await start();
  }

  void _set(Position p) => accept(p.latitude, p.longitude, mocked: p.isMocked);

  /// Take a new fix from the phone, unless it is marked as a mock location.
  @visibleForTesting
  void accept(double lat, double lng, {required bool mocked}) {
    fakeLocation = mocked;
    gps = mocked ? null : Geo(lat, lng);
    notifyListeners();
    if (!mocked) _report();
  }

  void syncWith(AuthUser? user) {
    if (user?.id != _user?.id) _reportedWhen = null; // a different guest: tell the API about them at once
    _user = user;
    _report();
  }

  void _report() {
    final here = gps;
    if (here == null || _user == null) return;
    if (!presenceDue(_reportedAt, _reportedWhen, here, DateTime.now())) return;
    _reportedAt = here;
    _reportedWhen = DateTime.now();
    api('/me/presence', method: 'POST', body: {'lat': here.lat, 'lng': here.lng}).catchError((_) => null);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Whether to send presence again: the first time, then at most every 5 minutes and only after moving 30 metres.
bool presenceDue(Geo? last, DateTime? when, Geo here, DateTime now) {
  if (last == null || when == null) return true;
  if (now.difference(when) < const Duration(minutes: 5)) return false;
  return distMeters(last, here) >= 30;
}
