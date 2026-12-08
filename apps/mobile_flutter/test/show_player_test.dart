import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storiedlands/core/theme.dart';
import 'package:storiedlands/ui/show_player.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A phone's player that only remembers what it was told.
class _Fake extends VideoPlayerPlatform {
  final asked = <String>[];
  Duration at = Duration.zero;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(VideoEvent(eventType: VideoEventType.initialized, duration: const Duration(seconds: 100), size: const Size(1280, 720)));
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async => asked.add('volume ${volume.round()}');
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> play(int playerId) async => asked.add('play');
  @override
  Future<void> pause(int playerId) async => asked.add('pause');
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    at = position;
    asked.add('seek ${position.inSeconds}');
  }

  @override
  Future<Duration> getPosition(int playerId) async => at;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox.expand();
}

void main() {
  testWidgets('the show video has its own controls', (tester) async {
    final phone = _Fake();
    VideoPlayerPlatform.instance = phone;
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final turns = <bool>[];
    await tester.pumpWidget(MaterialApp(theme: buildTheme(false), home: Scaffold(body: ShowPlayer(url: 'https://example.test/a.mp4', title: 'The Vikings arrive', onTurned: turns.add))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(phone.asked, contains('play'));
    expect(find.text('The Vikings arrive'), findsOneWidget);

    double shown() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    expect(shown(), 1);
    await tester.pump(const Duration(seconds: 4));
    expect(shown(), 0, reason: 'the controls get out of the way while it plays');

    // a press in the middle brings them back and does not stop the video
    phone.asked.clear(); // setting up the player pauses it once before the first play
    await tester.tapAt(const Offset(195, 150));
    await tester.pump(const Duration(milliseconds: 400));
    expect(shown(), 1);
    expect(phone.asked, isNot(contains('pause')));

    await tester.tap(find.bySemanticsLabel('Forward 10 seconds'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(phone.asked.last, 'seek 10');

    // two presses on the right jump ten seconds more
    await tester.tapAt(const Offset(370, 150));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(370, 150));
    await tester.pump(const Duration(milliseconds: 100));
    expect(phone.asked.last, 'seek 20');
    expect(find.text('+10'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));

    final bar = tester.getRect(find.byKey(const ValueKey('seek')));
    await tester.tapAt(Offset(bar.left + bar.width / 2, bar.center.dy));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(phone.asked.last, 'seek 50');

    await tester.tap(find.bySemanticsLabel('Mute'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(phone.asked.last, 'volume 0');
    expect(find.bySemanticsLabel('Unmute'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Unmute'));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.bySemanticsLabel('Pause'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(phone.asked.last, 'pause');
    await tester.pump(const Duration(seconds: 5));
    expect(shown(), 1, reason: 'they stay while it is paused');

    await tester.tap(find.bySemanticsLabel('Full screen'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(turns, [true]);
    expect(find.byType(RotatedBox), findsOneWidget);

    // the bar still works with the picture on its side
    final side = tester.getRect(find.byKey(const ValueKey('seek')));
    expect(side.height, greaterThan(side.width));
    await tester.dragFrom(side.center, Offset(0, side.height / 4));
    await tester.pump(const Duration(milliseconds: 200));
    expect(phone.asked.last, startsWith('seek 7'));

    // the phone's back button leaves full screen
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(turns, [true, false]);
    expect(find.byType(RotatedBox), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
  });
}
