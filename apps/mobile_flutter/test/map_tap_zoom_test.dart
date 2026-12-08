import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:storiedlands/core/auth.dart';
import 'package:storiedlands/core/favorites.dart';
import 'package:storiedlands/core/location.dart';
import 'package:storiedlands/core/models.dart';
import 'package:storiedlands/core/park_geo.dart';
import 'package:storiedlands/core/restaurant_favs.dart';
import 'package:storiedlands/core/sync.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/screens/map/map_screen.dart';
import 'package:storiedlands/screens/map/map_widgets.dart';

Bundle _bundle() => Bundle.fromJson({
      'date': '2026-12-07',
      'attractions': [
        {'id': 'a1', 'slug': 'vikings', 'name': 'Land of the Vikings', 'category': 'VIKINGS', 'synopsis': 'x', 'poiId': 'p1'},
      ],
      'pois': [
        {'id': 'p1', 'type': 'ATTRACTION', 'name': 'Land of the Vikings', 'lat': (parkBounds.minLat + parkBounds.maxLat) / 2, 'lng': (parkBounds.minLng + parkBounds.maxLng) / 2},
      ],
      'restaurants': [],
      'sessions': [],
    });

void main() {
  testWidgets('pressing a marker brings the map in to it', (tester) async {
    SharedPreferences.setMockInitialValues({'kynren_map_hint_seen': true});
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final sync = SyncState()
      ..bundle = _bundle()
      ..loading = false;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<SyncState>.value(value: sync),
        ChangeNotifierProvider(create: (_) => AuthState()),
        ChangeNotifierProvider(create: (_) => FavoritesState()),
        ChangeNotifierProvider(create: (_) => RestaurantFavs()),
        ChangeNotifierProvider(create: (_) => LocationState()),
      ],
      child: MaterialApp(theme: buildTheme(false), home: const Scaffold(body: MapScreen())),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    // away from the park there is nowhere to save a car; the heart is among the map's buttons
    expect(find.bySemanticsLabel('Save where I parked'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Favourites'));
    await settle();
    expect(find.textContaining('No favourites yet'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(MapScreen))).removeCurrentSnackBar();
    await settle();
    double zoom() => tester.widget<Anchored>(find.ancestor(of: find.byType(PinMarker), matching: find.byType(Anchored))).controller.value.getMaxScaleOnAxis();
    expect(zoom(), closeTo(1, 0.01));
    await tester.tap(find.byType(PinMarker));
    await settle();
    expect(zoom(), closeTo(5.44, 0.01));
    expect(tester.takeException(), isNull);
  });
}
