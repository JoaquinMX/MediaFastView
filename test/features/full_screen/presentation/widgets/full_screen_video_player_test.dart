import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// Transitive plugin-interface pin: video_player re-exports only a subset of
// this package, so the platform instance swap imports it directly. Adding it
// to the pubspec is out of scope for this partition.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:media_fast_view/features/full_screen/presentation/widgets/full_screen_video_player.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import '../../support/full_screen_test_fakes.dart';

void main() {
  late ControllableVideoBackend backend;
  late VideoPlayerPlatform originalPlatform;

  setUp(() {
    backend = ControllableVideoBackend();
    originalPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = backend;
    addTearDown(() {
      VideoPlayerPlatform.instance = originalPlatform;
      backend.disposeAll();
    });
  });

  MediaEntity videoMedia(String id, [String? path]) {
    return MediaEntity(
      id: id,
      path: path ?? '/videos/$id.mp4',
      name: '$id.mp4',
      type: MediaType.video,
      size: 100,
      lastModified: DateTime.utc(2026),
      tagIds: const <String>[],
      directoryId: 'dir-1',
    );
  }

  int positionUpdates = 0;
  int durationUpdates = 0;
  int playingUpdates = 0;
  double? rejectedAttempt;
  double? rejectedFallback;

  setUp(() {
    positionUpdates = 0;
    durationUpdates = 0;
    playingUpdates = 0;
    rejectedAttempt = null;
    rejectedFallback = null;
  });

  Widget playerFor(
    MediaEntity media, {
    bool isPlaying = false,
    bool isMuted = false,
    bool isLooping = false,
    double speed = 1.0,
    String? activePlayerMediaId,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: FullScreenVideoPlayer(
          media: media,
          isPlaying: isPlaying,
          isMuted: isMuted,
          isLooping: isLooping,
          playbackSpeed: speed,
          onPositionUpdate: (_) => positionUpdates++,
          onDurationUpdate: (_) => durationUpdates++,
          onPlayingStateUpdate: (_) => playingUpdates++,
          onPlaybackSpeedRejected: (attempted, fallback) {
            rejectedAttempt = attempted;
            rejectedFallback = fallback;
          },
          activePlayerMediaId: activePlayerMediaId,
        ),
      ),
    );
  }

  testWidgets('rapid A-B-C replacement installs only C', (tester) async {
    final a = videoMedia('a');
    final b = videoMedia('b');
    final c = videoMedia('c');

    // Gate init so all three requests overlap deterministically: A starts
    // its attempt, B/C arrive while it is in flight and coalesce into a
    // single pending request for the latest media (P3 bounded coalescing:
    // superseded requests never start their own attempt).
    backend.gateInit = true;
    await tester.pumpWidget(playerFor(a, isPlaying: true));
    await tester.pump();
    expect(backend.createdIds, hasLength(1));
    await tester.pumpWidget(playerFor(b, isPlaying: true));
    await tester.pumpWidget(playerFor(c, isPlaying: true));
    await tester.pump();
    expect(backend.createdIds, hasLength(1));
    backend.gateInit = false;
    backend.releaseAllInit();
    await pumpBoundedSettle(tester);
    // A was created then discarded; only C was installed.
    expect(backend.createdIds, hasLength(2));
    expect(backend.liveIds, hasLength(1));
    expect(backend.liveIds.single, backend.createdIds.last);
    final live = backend.liveIds.single;
    expect(backend.creationsById[live]?.dataSource.uri, contains('c.mp4'));

    final superseded = backend.createdIds.where((id) => id != live).toList();
    for (final id in superseded) {
      // Exactly one platform dispose per superseded player: the
      // Expando-deduped direct release is the deterministic record.
      expect(
        backend.disposedIds.where((disposed) => disposed == id).length,
        1,
        reason: 'superseded player $id disposed exactly once',
      );
      expect(backend.playCalls[id] ?? 0, 0);
    }
    expect(backend.playCalls[live], 1);

    expect(positionUpdates, 1);
    expect(durationUpdates, 1);
    expect(playingUpdates, 1);

    final state = tester.state<FullScreenVideoPlayerState>(
      find.byType(FullScreenVideoPlayer),
    );
    await state.stopPlayback();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('stop then explicit play intent resumes with restored volume', (
    tester,
  ) async {
    // Covers the delete-cancel path: the screen calls stopPlayback() before
    // the confirmation dialog, so a cancel returns with playback stopped and
    // the player muted. An explicit user play intent (pause -> play) must
    // clear the stale stop request and restore the widget's mute intent.
    final a = videoMedia('a');

    await tester.pumpWidget(playerFor(a, isPlaying: true));
    await pumpBoundedSettle(tester);
    final live = backend.liveIds.single;
    expect(backend.playCalls[live], 1);

    final state = tester.state<FullScreenVideoPlayerState>(
      find.byType(FullScreenVideoPlayer),
    );
    await state.stopPlayback();
    // The controller internals pause once when applying state on the
    // initialized event; the stop itself pauses a second time and mutes.
    expect(backend.pauseCalls[live], 2);
    expect(backend.volumeCalls[live]?.last, 0.0);
    final playsBefore = backend.playCalls[live] ?? 0;

    // The stop suppresses autoplay-style resumes: a rebuild that keeps the
    // paused intent (dialog still open) must not replay.
    await tester.pumpWidget(playerFor(a, isPlaying: false));
    await tester.pump();
    expect(backend.playCalls[live] ?? 0, playsBefore);

    // Cancel: the user explicitly resumes. The stale stop clears, the stale
    // mute is re-applied from the widget intent, and playback resumes.
    await tester.pumpWidget(playerFor(a, isPlaying: true));
    await pumpBoundedSettle(tester);

    expect(backend.playCalls[live] ?? 0, greaterThan(playsBefore));
    expect(backend.volumeCalls[live]?.last, 1.0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('delayed init with stop suppresses autoplay and stays silent', (
    tester,
  ) async {
    backend.gateInit = true;
    final a = videoMedia('a');

    await tester.pumpWidget(playerFor(a, isPlaying: true));
    await tester.pump();

    final state = tester.state<FullScreenVideoPlayerState>(
      find.byType(FullScreenVideoPlayer),
    );
    await state.stopPlayback();
    backend.releaseAllInit();
    backend.gateInit = false;
    await pumpBoundedSettle(tester);

    final live = backend.liveIds.single;
    expect(backend.playCalls[live] ?? 0, 0);
    expect(positionUpdates, 1);
    expect(durationUpdates, 1);

    backend.gateInit = true;
    await tester.pumpWidget(playerFor(videoMedia('b'), isPlaying: true));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final seenPositions = positionUpdates;
    backend.releaseAllInit();
    await pumpBoundedSettle(tester);
    expect(positionUpdates, seenPositions);

    backend.gateInit = false;
  });

  testWidgets('same-id path replacement recreates the controller', (
    tester,
  ) async {
    await tester.pumpWidget(playerFor(videoMedia('a', '/videos/a-v1.mp4')));
    await pumpBoundedSettle(tester);
    expect(backend.liveIds, hasLength(1));
    final first = backend.liveIds.single;
    final firstDurations = durationUpdates;

    await tester.pumpWidget(playerFor(videoMedia('a', '/videos/a-v2.mp4')));
    await pumpBoundedSettle(tester);

    expect(backend.createdIds, hasLength(2));
    expect(backend.liveIds, hasLength(1));
    expect(backend.liveIds.single, isNot(first));
    // The replaced player is released exactly once (deterministic record).
    expect(
      backend.disposedIds.where((id) => id == first).length,
      1,
      reason: 'replaced player disposed exactly once',
    );
    expect(durationUpdates, greaterThan(firstDurations));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('config change during init reconciles the latest intent', (
    tester,
  ) async {
    backend.gateInit = true;
    final a = videoMedia('a');

    await tester.pumpWidget(
      playerFor(a, isPlaying: false, isMuted: false, speed: 1.0),
    );
    await tester.pump();
    await tester.pumpWidget(
      playerFor(a, isPlaying: true, isMuted: true, speed: 2.0),
    );
    await tester.pump();
    backend.gateInit = false;
    backend.releaseAllInit();
    await pumpBoundedSettle(tester);

    final live = backend.liveIds.single;
    expect(backend.playCalls[live], 1);
    expect(backend.volumeCalls[live]?.last, 0.0);
    expect(backend.speedCalls[live], contains(2.0));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('init failure keeps progress UI without callbacks', (
    tester,
  ) async {
    backend.failCreate = true;

    await tester.pumpWidget(playerFor(videoMedia('a')));
    await pumpBoundedSettle(tester);

    expect(backend.createdIds, isEmpty);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(positionUpdates, 0);
    expect(durationUpdates, 0);
    expect(playingUpdates, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('pause/volume failures during cleanup never throw', (
    tester,
  ) async {
    await tester.pumpWidget(playerFor(videoMedia('a'), isPlaying: true));
    await pumpBoundedSettle(tester);
    final first = backend.liveIds.single;
    backend.failPauseIds.add(first);
    backend.failVolumeIds.add(first);

    await tester.pumpWidget(playerFor(videoMedia('b'), isPlaying: true));
    await pumpBoundedSettle(tester);

    expect(backend.liveIds, hasLength(1));
    expect(backend.liveIds.single, isNot(first));
    // Exactly one platform dispose for the replaced player, even though the
    // cleanup pauses/volumes fail and the controller's own dispose runs
    // best-effort afterwards.
    expect(
      backend.disposedIds.where((id) => id == first).length,
      1,
      reason: 'replaced player disposed exactly once',
    );

    final second = backend.liveIds.single;
    backend.failPauseIds.add(second);
    backend.failVolumeIds.add(second);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(backend.liveIds, isEmpty);
  });

  testWidgets('audio renders surface and rejected speed falls back', (
    tester,
  ) async {
    backend.failSpeeds.add(2.0);
    final audio = MediaEntity(
      id: 'audio-1',
      path: '/audio/song.mp3',
      name: 'song.mp3',
      type: MediaType.audio,
      size: 50,
      lastModified: DateTime.utc(2026),
      tagIds: const <String>[],
      directoryId: 'dir-1',
    );

    await tester.pumpWidget(playerFor(audio, speed: 2.0));
    await pumpBoundedSettle(tester);

    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(find.text('song.mp3'), findsOneWidget);
    expect(rejectedAttempt, 2.0);
    expect(rejectedFallback, 1.0);
    final live = backend.liveIds.single;
    expect(backend.speedCalls[live]?.last, 1.0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('backgrounding pauses, resume honors the latest intent', (
    tester,
  ) async {
    await tester.pumpWidget(playerFor(videoMedia('a'), isPlaying: true));
    await pumpBoundedSettle(tester);
    final live = backend.liveIds.single;
    final playsAfterInit = backend.playCalls[live] ?? 0;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect((backend.pauseCalls[live] ?? 0), greaterThan(0));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect((backend.playCalls[live] ?? 0), greaterThan(playsAfterInit));

    await tester.pumpWidget(playerFor(videoMedia('a'), isPlaying: false));
    await tester.pump();
    final pauses = backend.pauseCalls[live] ?? 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(backend.playCalls[live] ?? 0, playsAfterInit + 1);
    expect(backend.pauseCalls[live] ?? 0, greaterThanOrEqualTo(pauses));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
