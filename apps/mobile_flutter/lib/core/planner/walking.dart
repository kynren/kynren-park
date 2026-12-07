/// How long it takes to walk between two park places: along the paths on the park map when it has them, otherwise in a
/// straight line with a bit added.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;
import '../location.dart';
import '../models.dart';
import '../park_geo.dart';
import '../walk_grid.dart';

Offset _onPicture(double lat, double lng) => Offset(
      (lng - parkBounds.minLng) / (parkBounds.maxLng - parkBounds.minLng),
      (parkBounds.maxLat - lat) / (parkBounds.maxLat - parkBounds.minLat),
    );

/// Minutes on foot between places by their ids. A null [from] is where the guest starts: [here] when their position is
/// known and in the park, otherwise the entrance. A place the map does not hold is taken to be [unknown] minutes away.
int Function(String? from, String? to) walkingTimes({required List<Poi> pois, WalkGrid? grid, required double pace, Geo? here, int unknown = 5}) {
  final byId = {for (final p in pois) p.id: p};
  final entrance = pois.where((p) => p.type == 'ENTRANCE').firstOrNull;
  final start = here != null ? mapFrameOf(here) : (entrance == null ? null : Geo(entrance.lat, entrance.lng));
  final cache = <String, int>{};
  return (from, to) {
    if (to == null) return unknown;
    if (from == to) return 0;
    return cache['$from>$to'] ??= () {
      final end = byId[to];
      final a = from == null ? start : (byId[from] == null ? null : Geo(byId[from]!.lat, byId[from]!.lng));
      if (end == null || a == null) return unknown;
      final metres = grid != null
          ? grid.route(_onPicture(a.lat, a.lng), _onPicture(end.lat, end.lng), metresAcross: pictureMetresAcross, metresDown: pictureMetresDown).metres
          : distMeters(groundOfMapFrame(a), groundOfMapFrame(Geo(end.lat, end.lng))) * 1.3;
      return math.max(1, (metres / pace).ceil());
    }();
  };
}
