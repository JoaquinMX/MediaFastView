import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:media_fast_view/features/favorites/presentation/widgets/slideshow_video_player.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

MediaEntity _media(String name, MediaType type) => MediaEntity(
  id: name,
  path: '/$name',
  name: name,
  type: type,
  size: 1,
  lastModified: DateTime(2025),
  tagIds: const <String>[],
  directoryId: 'dir',
);

/// Controllable platform boundary for the REAL [SlideshowVideoPlayer].
///
/// Initialization events are gated ([gateInit]) so stale-init races can be
/// scripted, positions/durations are programmable, and chosen playback speeds
/// can be rejected, mirroring the platform fake shipped with video_player
/// itself but with scriptable init timing.
class _ControllableVideoPlatform extends VideoPlayerPlatform {
  final List<String> calls = <String>[];
  final List<DataSource> dataSources = <DataSource>[];
  final Map<int, StreamController<VideoEvent>> streams = <int, StreamController<VideoEvent>>{};
  final Map<int, Duration> positions = <int, Duration>{};
  final Map<int, Duration> durations = <int, Duration>{};
  final Set<double> failingSpeeds = <double>{};

  /// Scripted `play()` failures: while positive, each `play` call throws and
  /// decrements. Lets tests distinguish a rejected speed (fallback + retry
  /// succeeds) from a genuine playback failure (retry fails -> rethrow).
  int failPlayTimes = 0;

  /// Scripted init failure: when true, controller creation throws, so
  /// `initialize()` fails and the widget must enter its terminal failure
  /// state (static error affordance, no spinner, no further emissions).
  bool failCreate = false;
  int _nextId = 0;
  bool gateInit = false;

  int get lastId => _nextId - 1;

  @override
  Future<void> init() async {
    calls.add('init');
  }

  @override
  Future<int?> create(DataSource dataSource) {
    return _create(dataSource);
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) {
    return _create(options.dataSource);
  }

  Future<int?> _create(DataSource dataSource) async {
    calls.add('create');
    if (failCreate) {
      throw PlatformException(code: 'init-failed', message: 'nope');
    }
    final id = _nextId++;
    dataSources.add(dataSource);
    streams[id] = StreamController<VideoEvent>();
    positions[id] = Duration.zero;
    durations[id] = const Duration(seconds: 10);
    if (!gateInit) {
      _emitInitialized(id);
    }
    return id;
  }

  void releaseInit(int id) => _emitInitialized(id);

  void _emitInitialized(int id) {
    streams[id]!.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(100, 100),
        duration: durations[id],
      ),
    );
  }

  void emitPlaying(int id, bool isPlaying) {
    streams[id]!.add(
      VideoEvent(
        eventType: VideoEventType.isPlayingStateUpdate,
        isPlaying: isPlaying,
      ),
    );
  }

  void emitCompleted(int id) {
    positions[id] = durations[id] ?? Duration.zero;
    streams[id]!.add(
      VideoEvent(eventType: VideoEventType.completed),
    );
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) =>
      streams[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    calls.add('dispose');
  }

  @override
  Future<void> play(int playerId) async {
    calls.add('play');
    if (failPlayTimes > 0) {
      failPlayTimes--;
      throw PlatformException(code: 'play-failed', message: 'nope');
    }
  }

  @override
  Future<void> pause(int playerId) async {
    calls.add('pause');
  }

  @override
  Future<Duration> getPosition(int playerId) async {
    calls.add('position');
    return positions[playerId] ?? Duration.zero;
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    calls.add('seekTo');
    positions[playerId] = position;
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {
    calls.add('setLooping');
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {
    calls.add('setVolume');
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    calls.add('setPlaybackSpeed:$speed');
    if (failingSpeeds.contains(speed)) {
      throw PlatformException(code: 'unsupported', message: 'nope');
    }
  }

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildView(int playerId) => Texture(textureId: playerId);
}

Future<void> _pumpPlayer(
  WidgetTester tester, {
  required MediaEntity media,
  bool isPlaying = true,
  double playbackSpeed = 1.0,
  ValueNotifier<Duration?>? seekNotifier,
  List<double>? progress,
  List<Duration>? positions,
  List<Duration>? durations,
  List<Duration>? completed,
  List<(double, double)>? rejections,
}) {
  final notifier = seekNotifier ?? ValueNotifier<Duration?>(null);
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SlideshowVideoPlayer(
          media: media,
          isPlaying: isPlaying,
          isMuted: false,
          isVideoLooping: false,
          playbackSpeed: playbackSpeed,
          onProgress: (value) => progress?.add(value),
          onCompleted: () => completed?.add(Duration.zero),
          seekNotifier: notifier,
          onPositionUpdate: (value) => positions?.add(value),
          onDurationUpdate: (value) => durations?.add(value),
          onPlaybackSpeedRejected: (attempted, fallback) =>
              rejections?.add((attempted, fallback)),
        ),
      ),
    ),
  );
}

void main() {
  late _ControllableVideoPlatform fake;

  setUp(() {
    fake = _ControllableVideoPlatform();
    VideoPlayerPlatform.instance = fake;
  });

  testWidgets('initializes, publishes progress, and completes exactly once',
      (tester) async {
    final progress = <double>[];
    final positions = <Duration>[];
    final durations = <Duration>[];
    final completed = <Duration>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      progress: progress,
      positions: positions,
      durations: durations,
      completed: completed,
    );
    await tester.pumpAndSettle();

    expect(find.byType(AspectRatio), findsOneWidget);
    expect(progress.first, equals(0.0));
    expect(positions, contains(Duration.zero));
    expect(durations, contains(const Duration(seconds: 10)));

    // Advance the programmed position; the 100ms poll picks it up.
    fake.positions[fake.lastId] = const Duration(seconds: 4);
    await tester.pump(const Duration(milliseconds: 200));
    expect(positions.last, equals(const Duration(seconds: 4)));
    expect(progress.last, closeTo(0.4, 1e-9));

    final positionCalls = positions.length;
    // A state-only event (play-state flip) must not re-emit unchanged samples.
    fake.emitPlaying(fake.lastId, true);
    await tester.pump();
    expect(positions.length, equals(positionCalls));

    fake.emitCompleted(fake.lastId);
    await tester.pump();
    fake.emitCompleted(fake.lastId);
    await tester.pump();
    expect(completed.length, equals(1));
    expect(progress.last, equals(1.0));
  });

  testWidgets('stale init never clobbers the active controller', (tester) async {
    fake.gateInit = true;
    final progress = <double>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      progress: progress,
    );
    await tester.pump();
    expect(fake.dataSources.single.uri, contains('a.mp4'));
    final staleId = fake.lastId;

    // Path change while A is still initializing: B takes over.
    await _pumpPlayer(
      tester,
      media: _media('b.mp4', MediaType.video),
      progress: progress,
    );
    await tester.pump();
    expect(fake.dataSources.last.uri, contains('b.mp4'));
    final activeId = fake.lastId;
    expect(activeId, isNot(equals(staleId)));

    // The stale init event arrives late and must be ignored.
    fake.releaseInit(staleId);
    await tester.pump();
    expect(find.byType(AspectRatio), findsNothing);

    fake.releaseInit(activeId);
    await tester.pumpAndSettle();
    expect(find.byType(AspectRatio), findsOneWidget);

    // Events for the stale controller no longer reach the widget.
    fake.emitCompleted(staleId);
    await tester.pump();
    expect(progress.where((p) => p == 1.0), isEmpty);
    fake.emitCompleted(activeId);
    await tester.pump();
    expect(progress.last, equals(1.0));
  });

  testWidgets('path change disposes the old controller and resets progress',
      (tester) async {
    final progress = <double>[];
    final completed = <Duration>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      progress: progress,
      completed: completed,
    );
    await tester.pumpAndSettle();
    final firstId = fake.lastId;

    await _pumpPlayer(
      tester,
      media: _media('b.mp4', MediaType.video),
      progress: progress,
      completed: completed,
    );
    await tester.pumpAndSettle();

    // NOTE: the platform controller's own disposal awaits its event-stream
    // cancel, which never completes under flutter_test's fake async, so no
    // platform 'dispose' call is asserted here. What matters behaviorally:
    // a fresh controller owns the path, progress resets, and the old
    // controller's events no longer reach the widget.
    expect(fake.lastId, isNot(equals(firstId)));
    expect(fake.dataSources.last.uri, contains('b.mp4'));
    // Fresh controller resets progress.
    expect(progress.last, equals(0.0));
    expect(find.byType(AspectRatio), findsOneWidget);
    fake.emitPlaying(firstId, true);
    await tester.pump();
    expect(progress.where((p) => p == 1.0), isEmpty);
  });

  testWidgets('seek-notifier replacement migrates the listener', (tester) async {
    final first = ValueNotifier<Duration?>(null);
    final second = ValueNotifier<Duration?>(null);
    addTearDown(() {
      first.dispose();
      second.dispose();
    });
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      seekNotifier: first,
    );
    await tester.pumpAndSettle();
    final seeksBefore = fake.calls.where((c) => c == 'seekTo').length;

    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      seekNotifier: second,
    );
    await tester.pump();

    // Stale notifier no longer drives seeks.
    first.value = const Duration(seconds: 1);
    await tester.pump();
    expect(
      fake.calls.where((c) => c == 'seekTo').length,
      equals(seeksBefore),
    );

    second.value = const Duration(seconds: 2);
    await tester.pump();
    expect(
      fake.calls.where((c) => c == 'seekTo').length,
      equals(seeksBefore + 1),
    );
    expect(fake.positions[fake.lastId], equals(const Duration(seconds: 2)));
  });

  testWidgets('seek requested before init is consumed, not dropped',
      (tester) async {
    fake.gateInit = true;
    final notifier = ValueNotifier<Duration?>(null);
    addTearDown(notifier.dispose);
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      seekNotifier: notifier,
    );
    await tester.pump();

    notifier.value = const Duration(seconds: 3);
    await tester.pump();
    fake.releaseInit(fake.lastId);
    await tester.pumpAndSettle();

    expect(fake.positions[fake.lastId], equals(const Duration(seconds: 3)));
    expect(notifier.value, isNull);
  });

  testWidgets('looping video never reports completion', (tester) async {
    final completed = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SlideshowVideoPlayer(
            media: _media('a.mp4', MediaType.video),
            isPlaying: true,
            isMuted: false,
            isVideoLooping: true,
            playbackSpeed: 1.0,
            onProgress: (_) {},
            onCompleted: () => completed.add(Duration.zero),
            seekNotifier: ValueNotifier<Duration?>(null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    fake.emitCompleted(fake.lastId);
    await tester.pump();
    expect(completed, isEmpty);
  });

  testWidgets('dispose detaches listeners and stops callbacks', (tester) async {
    final positions = <Duration>[];
    final completed = <Duration>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      positions: positions,
      completed: completed,
    );
    await tester.pumpAndSettle();
    final callsBefore = positions.length;

    await tester.pumpWidget(const SizedBox());
    fake.emitPlaying(fake.lastId, true);
    fake.emitCompleted(fake.lastId);
    await tester.pump();

    expect(positions.length, equals(callsBefore));
    expect(completed, isEmpty);
    // NOTE: same fake-async limitation as above — the platform 'dispose'
    // call itself cannot complete here. Listener detachment (no further
    // callbacks) is the observable widget-level guarantee.
  });

  testWidgets('playback-speed rejection falls back and still initializes',
      (tester) async {
    fake.failingSpeeds.add(3.0);
    final rejections = <(double, double)>[];
    final progress = <double>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      playbackSpeed: 3.0,
      progress: progress,
      rejections: rejections,
    );
    await tester.pumpAndSettle();

    expect(rejections, equals([(3.0, 1.0)]));
    expect(find.byType(AspectRatio), findsOneWidget);

    // Update path goes through the serialized applier and rejects likewise.
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      playbackSpeed: 1.0,
      progress: progress,
      rejections: rejections,
    );
    await tester.pumpAndSettle();
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      playbackSpeed: 3.0,
      progress: progress,
      rejections: rejections,
    );
    await tester.pumpAndSettle();
    expect(rejections, equals([(3.0, 1.0), (3.0, 1.0)]));
  });

  testWidgets('play failure with default speed rethrows and fails init',
      (tester) async {
    fake.failPlayTimes = 99;
    final progress = <double>[];
    final rejections = <(double, double)>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      progress: progress,
      rejections: rejections,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Genuine playback failure: no AspectRatio, no speed-rejection report,
    // and only the init-event sample (0.0) is ever published.
    expect(find.byType(AspectRatio), findsNothing);
    expect(rejections, isEmpty);
    expect(progress, equals([0.0]));
  });

  testWidgets('play failure with rejected speed falls back on retry',
      (tester) async {
    fake.failingSpeeds.add(3.0);
    fake.failPlayTimes = 1;
    final progress = <double>[];
    final rejections = <(double, double)>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      playbackSpeed: 3.0,
      progress: progress,
      rejections: rejections,
    );
    await tester.pumpAndSettle();

    // First play threw (speed applied lazily at play time); restoring 1.0
    // and retrying succeeded, so init completed with a reported rejection.
    expect(find.byType(AspectRatio), findsOneWidget);
    expect(rejections, equals([(3.0, 1.0)]));
    expect(progress.first, equals(0.0));
  });

  testWidgets('persistent play failure rethrows even with speed fallback',
      (tester) async {
    fake.failingSpeeds.add(3.0);
    fake.failPlayTimes = 99;
    final progress = <double>[];
    final rejections = <(double, double)>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      playbackSpeed: 3.0,
      progress: progress,
      rejections: rejections,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Retry also failed: the original play error propagates, init never
    // completes, and no speed rejection is reported for a dead player.
    expect(find.byType(AspectRatio), findsNothing);
    expect(rejections, isEmpty);
    expect(progress, equals([0.0]));
  });

  testWidgets('audio renders the audio surface and reports progress',
      (tester) async {
    final progress = <double>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp3', MediaType.audio),
      progress: progress,
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(progress.first, equals(0.0));
  });

  // NOTE (round-2): init failure previously fell through to the loading
  // branch (controller null / uninitialized), rendering an endless
  // CircularProgressIndicator for a dead player. The terminal failure state
  // now renders a static error affordance instead; these tests pin the icon,
  // the absence of the spinner, listener detachment, and clean disposal.

  testWidgets('init failure renders a static error, never a spinner',
      (tester) async {
    fake.failCreate = true;
    final progress = <double>[];
    final positions = <Duration>[];
    final completed = <Duration>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      progress: progress,
      positions: positions,
      completed: completed,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(
      find.bySemanticsLabel('Video could not be loaded'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(AspectRatio), findsNothing);
    expect(progress, isEmpty);
    expect(positions, isEmpty);
    expect(completed, isEmpty);

    // No listener was ever attached: further pumps emit nothing ...
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(progress, isEmpty);
    expect(positions, isEmpty);
    expect(completed, isEmpty);

    // ... and the failed widget still disposes cleanly.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('play failure detaches the listener: no emissions after init',
      (tester) async {
    fake.failPlayTimes = 99;
    final progress = <double>[];
    final positions = <Duration>[];
    final completed = <Duration>[];
    await _pumpPlayer(
      tester,
      media: _media('a.mp4', MediaType.video),
      progress: progress,
      positions: positions,
      completed: completed,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Terminal failure affordance, not an endless spinner. The init-event
    // sample (0.0) published before the play failure is preserved.
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(progress, equals([0.0]));

    // Events arriving on the abandoned stream no longer reach the widget:
    // no further progress, no completion.
    final staleId = fake.lastId;
    final positionCalls = positions.length;
    fake.emitCompleted(staleId);
    await tester.pump();
    fake.emitPlaying(staleId, true);
    await tester.pump();
    expect(progress, equals([0.0]));
    expect(positions.length, equals(positionCalls));
    expect(completed, isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });






}