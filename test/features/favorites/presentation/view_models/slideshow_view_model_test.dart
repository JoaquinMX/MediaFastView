import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:media_fast_view/features/favorites/presentation/view_models/slideshow_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/shared/utils/tag_mutation_service.dart';

import 'slideshow_view_model_test.mocks.dart';

@GenerateMocks([TagMutationService])
void main() {
  late MockTagMutationService tagMutationService;
  late List<MediaEntity> media;

  setUp(() {
    tagMutationService = MockTagMutationService();
    media = [
      MediaEntity(
        id: 'image-1',
        path: '/image.jpg',
        name: 'Image',
        type: MediaType.image,
        size: 1,
        lastModified: DateTime(2024, 1, 1),
        tagIds: const [],
        directoryId: 'dir',
        bookmarkData: null,
      ),
      MediaEntity(
        id: 'video-1',
        path: '/video.mp4',
        name: 'Video',
        type: MediaType.video,
        size: 2,
        lastModified: DateTime(2024, 1, 1),
        tagIds: const [],
        directoryId: 'dir',
        bookmarkData: null,
      ),
    ];
  });

  group('SlideshowViewModel', () {
    test('initializes paused state when media exist', () {
      final viewModel = SlideshowViewModel(
        media,
        tagMutationService: tagMutationService,
        playbackSettings: const PlaybackSettings.initial(),
      );

      expect(viewModel.state, isA<SlideshowPaused>());
      expect(viewModel.currentIndex, equals(0));
      expect(viewModel.totalItems, equals(media.length));
    });

    test('start, pause, and resume slideshow transitions', () {
      final viewModel = SlideshowViewModel(
        media,
        tagMutationService: tagMutationService,
        playbackSettings: const PlaybackSettings.initial(),
      );
      addTearDown(viewModel.dispose);

      viewModel.startSlideshow();
      expect(viewModel.state, isA<SlideshowPlaying>());

      viewModel.pauseSlideshow();
      expect(viewModel.state, isA<SlideshowPaused>());

      viewModel.resumeSlideshow();
      expect(viewModel.state, isA<SlideshowPlaying>());
    });

    test('advances and finishes slideshow respecting looping', () {
      fakeAsync((async) {
        final viewModel = SlideshowViewModel(
          media,
          tagMutationService: tagMutationService,
          playbackSettings: const PlaybackSettings.initial(),
        );

        viewModel.startSlideshow();
        viewModel.toggleLoop();
        viewModel.nextItem();
        expect(viewModel.currentIndex, equals(1));

        viewModel.toggleLoop();
        viewModel.nextItem();
        expect(viewModel.state, isA<SlideshowFinished>());

        viewModel.dispose();
        async.flushTimers();
      });
    });

    test(
      'updateProgress stores raw values without clamping (render clamps)',
      () {
        // Semantics are deliberately unclamped here: progress bars clamp at
        // render (e.g. MediaPlaybackControls clamps to 0..1). This test pins
        // that contract so a future clamping change is explicit, not silent.
        final viewModel = SlideshowViewModel(
          media,
          tagMutationService: tagMutationService,
          playbackSettings: const PlaybackSettings.initial(),
        );

        viewModel.startSlideshow();
        viewModel.updateProgress(1.5);

        final state = viewModel.state as SlideshowPlaying;
        expect(state.progress, equals(1.5));
        addTearDown(viewModel.dispose);
      },
    );

    test('setPlaybackSpeed snaps, clamps, and rejects invalid values', () {
      final viewModel = SlideshowViewModel(
        media,
        tagMutationService: tagMutationService,
        playbackSettings: const PlaybackSettings.initial(),
      );

      viewModel.setPlaybackSpeed(2.6);
      expect(viewModel.playbackSpeed, 2.5);

      viewModel.setPlaybackSpeed(100);
      expect(viewModel.playbackSpeed, 16.0);

      viewModel.setPlaybackSpeed(0.1);
      expect(viewModel.playbackSpeed, 0.5);

      viewModel.setPlaybackSpeed(double.nan);
      expect(viewModel.playbackSpeed, 0.5);
    });

    test('toggleTag updates media and emits state change', () async {
      final tag = TagEntity(
        id: 't1',
        name: 'Tag',
        color: 0xFF000000,
        createdAt: DateTime(2024, 1, 1),
      );
      final updatedMedia = media.first.copyWith(tagIds: const ['t1']);
      when(tagMutationService.toggleTagForMedia(media.first, tag)).thenAnswer(
        (_) async => TagMutationResult(
          outcome: TagMutationOutcome.added,
          updatedMedia: updatedMedia,
        ),
      );

      final viewModel = SlideshowViewModel(
        media,
        tagMutationService: tagMutationService,
        playbackSettings: const PlaybackSettings.initial(),
      );
      addTearDown(viewModel.dispose);

      final result = await viewModel.toggleTag(tag);

      expect(result.outcome, equals(TagMutationOutcome.added));
      expect(viewModel.currentMedia?.tagIds, contains(tag.id));
    });
  });

  group('SlideshowViewModel rebuild isolation and coalescing', () {
    late MockTagMutationService tagMutationService;
    late List<MediaEntity> media;

    setUp(() {
      tagMutationService = MockTagMutationService();
      media = [
        MediaEntity(
          id: 'image-1',
          path: '/image.jpg',
          name: 'Image',
          type: MediaType.image,
          size: 1,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const [],
          directoryId: 'dir',
          bookmarkData: null,
        ),
        MediaEntity(
          id: 'video-1',
          path: '/video.mp4',
          name: 'Video',
          type: MediaType.video,
          size: 2,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const [],
          directoryId: 'dir',
          bookmarkData: null,
        ),
      ];
    });

    SlideshowViewModel createViewModel() {
      final viewModel = SlideshowViewModel(
        media,
        tagMutationService: tagMutationService,
        playbackSettings: const PlaybackSettings.initial(),
      );
      addTearDown(viewModel.dispose);
      return viewModel;
    }

    test(
      'image progression advances on the 100ms cadence and auto-advances',
      () {
        fakeAsync((async) {
          final viewModel = createViewModel();
          final events = <SlideshowState>[];
          viewModel.addListener(events.add);
          events.clear();

          viewModel.startSlideshow();
          expect(events.length, equals(1));
          events.clear();

          async.elapse(const Duration(milliseconds: 500));
          final progressed = viewModel.state as SlideshowPlaying;
          expect(progressed.progress, closeTo(0.1, 1e-9));
          // One emission per tick, revision preserved (progress-only).
          expect(events.length, equals(5));
          expect(
            (viewModel.state as SlideshowPlaying).structureRevision,
            equals(progressed.structureRevision),
          );

          async.elapse(const Duration(seconds: 5));
          // 5s display duration elapsed: advanced past the image to the video.
          expect(viewModel.currentIndex, equals(1));
          expect(viewModel.state, isA<SlideshowPlaying>());
          async.flushTimers();
        });
      },
    );

    test('pause freezes progress and resume continues it', () {
      fakeAsync((async) {
        final viewModel = createViewModel();
        final events = <SlideshowState>[];
        viewModel.addListener(events.add);
        events.clear();

        viewModel.startSlideshow();
        async.elapse(const Duration(milliseconds: 300));
        final beforePause = (viewModel.state as SlideshowPlaying).progress;
        expect(beforePause, greaterThan(0));

        viewModel.pauseSlideshow();
        events.clear();
        async.elapse(const Duration(seconds: 2));
        expect(events, isEmpty);
        expect(viewModel.state, isA<SlideshowPaused>());

        viewModel.resumeSlideshow();
        async.elapse(const Duration(milliseconds: 200));
        final resumed = viewModel.state as SlideshowPlaying;
        expect(resumed.progress, greaterThan(beforePause));
        // Resume emission plus one per tick.
        expect(events.length, equals(1 + 2));
        async.flushTimers();
      });
    });

    test('looping wraps navigation instead of finishing', () {
      fakeAsync((async) {
        final viewModel = createViewModel();
        viewModel.startSlideshow();
        viewModel.toggleLoop();
        viewModel.goToIndex(1);
        viewModel.nextItem();
        expect(viewModel.currentIndex, equals(0));
        expect(viewModel.state, isA<SlideshowPlaying>());

        viewModel.previousItem();
        expect(viewModel.currentIndex, equals(1));
        async.flushTimers();
      });
    });

    test('unchanged progress/position/duration samples emit nothing', () {
      final viewModel = createViewModel();
      final events = <SlideshowState>[];
      viewModel.addListener(events.add);

      viewModel.startSlideshow();
      viewModel.goToIndex(1);
      events.clear();

      final playing = viewModel.state as SlideshowPlaying;
      viewModel.updateProgress(playing.progress);
      viewModel.updateVideoPosition(playing.currentPosition);
      viewModel.updateVideoDuration(playing.totalDuration);
      expect(events, isEmpty);

      viewModel.updateVideoPosition(const Duration(seconds: 1));
      expect(events.length, equals(1));
      // Identical repeat suppressed (matches committed now).
      viewModel.updateVideoPosition(const Duration(seconds: 1));
      expect(events.length, equals(1));

      viewModel.updateVideoDuration(const Duration(seconds: 10));
      final afterDuration = events.length;
      viewModel.updateVideoDuration(const Duration(seconds: 10));
      expect(events.length, equals(afterDuration));
    });

    test('rapid video samples coalesce with exact trailing values', () {
      fakeAsync((async) {
        final viewModel = createViewModel();
        final events = <SlideshowState>[];
        viewModel.addListener(events.add);
        events.clear();

        viewModel.startSlideshow();
        viewModel.goToIndex(1);
        events.clear();

        for (var i = 1; i <= 10; i++) {
          viewModel.updateVideoPosition(Duration(milliseconds: 100 * i));
          viewModel.updateVideoDuration(const Duration(seconds: 10));
          viewModel.updateProgress(0.01 * i);
        }
        async.flushTimers();

        // Leading-edge publish plus a single trailing flush, regardless of
        // the 30 decoder-rate samples above.
        expect(events.length, equals(2));
        final last = viewModel.state as SlideshowPlaying;
        expect(last.currentPosition, equals(const Duration(seconds: 1)));
        expect(last.totalDuration, equals(const Duration(seconds: 10)));
        expect(last.progress, closeTo(0.1, 1e-9));
      });
    });

    test('terminal progress publishes immediately and exactly once', () {
      final viewModel = createViewModel();
      final events = <SlideshowState>[];
      viewModel.addListener(events.add);

      viewModel.startSlideshow();
      viewModel.goToIndex(1);
      events.clear();

      viewModel.updateProgress(1.0);
      expect(events.length, equals(1));
      expect((viewModel.state as SlideshowPlaying).progress, equals(1.0));
      // Repeat terminal sample suppressed as unchanged.
      viewModel.updateProgress(1.0);
      expect(events.length, equals(1));
    });

    test('progress ticks preserve structuralKey; structure bumps it', () async {
      final viewModel = createViewModel();
      viewModel.startSlideshow();
      viewModel.goToIndex(1);

      final structuralBefore = viewModel.state.structuralKey;
      final progressBefore = viewModel.state.progressKey;
      viewModel.updateVideoPosition(const Duration(seconds: 1));
      expect(viewModel.state.structuralKey, equals(structuralBefore));
      expect(viewModel.state.progressKey, isNot(equals(progressBefore)));

      // currentIndex alone is insufficient: a tag revision keeps the index
      // while changing what is displayed, and must still trip structural
      // subscribers via the revision.
      final tag = TagEntity(
        id: 't1',
        name: 'Tag',
        color: 0xFF000000,
        createdAt: DateTime(2024, 1, 1),
      );
      final current = viewModel.currentMedia!;
      when(tagMutationService.toggleTagForMedia(current, tag)).thenAnswer(
        (_) async => TagMutationResult(
          outcome: TagMutationOutcome.added,
          updatedMedia: current.copyWith(tagIds: const ['t1']),
        ),
      );
      final indexBefore = viewModel.currentIndex;
      await viewModel.toggleTag(tag);
      expect(viewModel.currentIndex, equals(indexBefore));
      expect(viewModel.state.structuralKey, isNot(equals(structuralBefore)));

      final structuralAfterTag = viewModel.state.structuralKey;
      viewModel.toggleMute();
      expect(viewModel.state.structuralKey, isNot(equals(structuralAfterTag)));

      final structuralAfterMute = viewModel.state.structuralKey;
      viewModel.toggleShuffle();
      expect(viewModel.state.structuralKey, isNot(equals(structuralAfterMute)));
      expect(viewModel.totalItems, equals(media.length));
    });

    test('control change discards pending video samples', () {
      fakeAsync((async) {
        final viewModel = createViewModel();
        final events = <SlideshowState>[];
        viewModel.addListener(events.add);
        events.clear();

        viewModel.startSlideshow();
        viewModel.goToIndex(1);
        events.clear();

        viewModel.updateVideoPosition(const Duration(seconds: 1));
        viewModel.updateVideoPosition(const Duration(seconds: 2));
        // Leading publish (1s) plus the pause emission; the buffered 2s
        // sample must never surface after the structural change.
        viewModel.pauseSlideshow();
        expect(events.length, equals(2));
        async.flushTimers();
        expect(events.length, equals(2));

        viewModel.resumeSlideshow();
        final resumed = viewModel.state as SlideshowPlaying;
        expect(resumed.currentPosition, equals(Duration.zero));
        async.flushTimers();
      });
    });

    test('seekVideo flushes pending samples before requesting seek', () {
      fakeAsync((async) {
        final viewModel = createViewModel();
        final requested = <Duration>[];
        viewModel.onSeekRequested = requested.add;

        viewModel.startSlideshow();
        viewModel.goToIndex(1);

        viewModel.updateVideoPosition(const Duration(seconds: 1));
        viewModel.updateVideoPosition(const Duration(seconds: 2));
        viewModel.seekVideo(const Duration(seconds: 5));

        // Pre-seek sample published synchronously (immediate control update),
        // then the seek request forwarded to the player widget.
        expect(requested, equals([const Duration(seconds: 5)]));
        expect(
          (viewModel.state as SlideshowPlaying).currentPosition,
          equals(const Duration(seconds: 2)),
        );
        async.flushTimers();
      });
    });

    test('dispose cancels the image timer and pending video work', () {
      fakeAsync((async) {
        // Manual construction: this test disposes the notifier itself, so
        // it must not also register the auto-dispose tearDown.
        final viewModel = SlideshowViewModel(
          media,
          tagMutationService: tagMutationService,
          playbackSettings: const PlaybackSettings.initial(),
        );
        final events = <SlideshowState>[];
        viewModel.addListener(events.add);
        events.clear();

        viewModel.startSlideshow();
        async.elapse(const Duration(milliseconds: 300));
        expect(events, isNotEmpty);

        viewModel.dispose();
        events.clear();
        async.elapse(const Duration(seconds: 10));
        expect(events, isEmpty);
      });
    });
  });

  group('SlideshowViewModel P-showvm round-2 fixes', () {
    late MockTagMutationService tagMutationService;

    setUp(() {
      tagMutationService = MockTagMutationService();
    });

    List<MediaEntity> imageMedia(int count) {
      return List<MediaEntity>.generate(
        count,
        (i) => MediaEntity(
          id: 'img-$i',
          path: '/img-$i.jpg',
          name: 'Img $i',
          type: MediaType.image,
          size: 1,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const [],
          directoryId: 'dir',
          bookmarkData: null,
        ),
      );
    }

    SlideshowViewModel createVm(List<MediaEntity> list) {
      final vm = SlideshowViewModel(
        list,
        tagMutationService: tagMutationService,
        playbackSettings: const PlaybackSettings.initial(),
      );
      addTearDown(vm.dispose);
      return vm;
    }

    test('unchanged duration is a no-op; changed duration resets', () {
      fakeAsync((async) {
        final list = imageMedia(2);
        final viewModel = createVm(list);
        final events = <SlideshowState>[];
        viewModel.addListener(events.add);
        events.clear();

        viewModel.startSlideshow();
        expect(events.length, equals(1));
        events.clear();

        async.elapse(const Duration(milliseconds: 300));
        final before = viewModel.state as SlideshowPlaying;
        expect(before.progress, greaterThan(0));
        final revisionBefore = before.structureRevision;
        events.clear();

        // Unchanged (default 5s): no emission, progress + revision preserved.
        viewModel.setImageDisplayDuration(const Duration(seconds: 5));
        expect(events, isEmpty);
        final afterNoop = viewModel.state as SlideshowPlaying;
        expect(afterNoop.progress, equals(before.progress));
        expect(afterNoop.structureRevision, equals(revisionBefore));
        expect(
          afterNoop.imageDisplayDuration,
          equals(const Duration(seconds: 5)),
        );

        // Timer must still be running: progress advances without new input.
        async.elapse(const Duration(milliseconds: 200));
        expect(
          (viewModel.state as SlideshowPlaying).progress,
          greaterThan(afterNoop.progress),
        );
        expect(events.length, equals(2));
        events.clear();

        // Changed duration: resets progress, bumps revision, emits.
        final revBeforeChange =
            (viewModel.state as SlideshowPlaying).structureRevision;
        viewModel.setImageDisplayDuration(const Duration(seconds: 10));
        final changed = viewModel.state as SlideshowPlaying;
        expect(changed.progress, equals(0.0));
        expect(
          changed.imageDisplayDuration,
          equals(const Duration(seconds: 10)),
        );
        expect(changed.structureRevision, equals(revBeforeChange + 1));
        expect(events.length, equals(1));
        async.flushTimers();
      });
    });

    test('unchanged duration preserves pending video sample', () {
      fakeAsync((async) {
        final viewModel = createVm(media);
        viewModel.startSlideshow();
        viewModel.goToIndex(1);
        final events = <SlideshowState>[];
        viewModel.addListener(events.add);
        events.clear();

        viewModel.updateVideoPosition(const Duration(seconds: 1));
        expect(events.length, equals(1));
        // Second sample inside the window buffers as pending.
        viewModel.updateVideoPosition(const Duration(seconds: 2));
        expect(events.length, equals(1));

        // Unchanged duration must not discard the buffered 2s sample.
        viewModel.setImageDisplayDuration(const Duration(seconds: 5));
        expect(events.length, equals(1));
        async.flushTimers();
        expect(events.length, equals(2));
        expect(
          (viewModel.state as SlideshowPlaying).currentPosition,
          equals(const Duration(seconds: 2)),
        );
      });
    });

    test('changed duration discards pending video sample', () {
      fakeAsync((async) {
        final viewModel = createVm(media);
        viewModel.startSlideshow();
        viewModel.goToIndex(1);
        final events = <SlideshowState>[];
        viewModel.addListener(events.add);
        events.clear();

        viewModel.updateVideoPosition(const Duration(seconds: 1));
        expect(events.length, equals(1));
        viewModel.updateVideoPosition(const Duration(seconds: 2));
        expect(events.length, equals(1));

        // Changed duration discards pending and resets progress state.
        viewModel.setImageDisplayDuration(const Duration(seconds: 10));
        expect(events.length, equals(2));
        async.flushTimers();
        expect(events.length, equals(2));
        expect(
          (viewModel.state as SlideshowPlaying).currentPosition,
          equals(Duration.zero),
        );
      });
    });

    test('mid-shuffle removal preserves survivor order', () {
      fakeAsync((async) {
        final list = imageMedia(5);
        final viewModel = createVm(list);
        viewModel.toggleShuffle();
        expect(viewModel.totalItems, equals(5));

        List<String> orderIds() {
          final ids = <String>[];
          for (var i = 0; i < viewModel.totalItems; i++) {
            viewModel.goToIndex(i);
            ids.add(viewModel.currentMedia!.id);
          }
          return ids;
        }

        final before = orderIds();
        expect(before.toSet().length, equals(5));

        viewModel.goToIndex(1);
        final removedId = viewModel.currentMedia!.id;
        final ok = viewModel.removeCurrentItem();
        expect(ok, isTrue);
        expect(viewModel.totalItems, equals(4));

        final after = orderIds();
        expect(after, equals(before.where((id) => id != removedId).toList()));
        async.flushTimers();
      });
    });

    test('empty removal finishes with false; boundary clamping', () {
      fakeAsync((async) {
        final single = imageMedia(1);
        final lone = createVm(single);
        expect(lone.removeCurrentItem(), isFalse);
        expect(lone.state, isA<SlideshowFinished>());

        final pair = createVm(imageMedia(2));
        pair.goToIndex(1);
        expect(pair.currentMedia!.id, equals('img-1'));
        expect(pair.removeCurrentItem(), isTrue);
        expect(pair.totalItems, equals(1));
        expect(pair.currentIndex, equals(0));
        expect(pair.currentMedia!.id, equals('img-0'));

        // Removing the first of two clamps to the new head.
        final pair2 = createVm(imageMedia(2));
        pair2.goToIndex(0);
        expect(pair2.removeCurrentItem(), isTrue);
        expect(pair2.currentIndex, equals(0));
        expect(pair2.currentMedia!.id, equals('img-1'));
        async.flushTimers();
      });
    });

    test(
      'tag race: deletion during await drops write, result passes through',
      () async {
        final list = imageMedia(2);
        final viewModel = createVm(list);
        final tag = TagEntity(
          id: 't1',
          name: 'Tag',
          color: 0xFF000000,
          createdAt: DateTime(2024, 1, 1),
        );
        final target = list[0];
        final updatedTarget = target.copyWith(tagIds: const ['t1']);
        final gate = Completer<TagMutationResult>();
        when(
          tagMutationService.toggleTagForMedia(target, tag),
        ).thenAnswer((_) => gate.future);

        final pending = viewModel.toggleTag(tag);
        // Concurrent deletion of the target row while the mutation is in flight.
        expect(viewModel.removeCurrentItem(), isTrue);

        gate.complete(
          TagMutationResult(
            outcome: TagMutationOutcome.added,
            updatedMedia: updatedTarget,
          ),
        );
        final result = await pending;
        expect(result.outcome, equals(TagMutationOutcome.added));
        expect(result.updatedMedia?.tagIds, contains('t1'));

        // Survivor row must not be corrupted by the stale write.
        expect(viewModel.totalItems, equals(1));
        expect(viewModel.currentMedia!.id, equals('img-1'));
        expect(viewModel.currentMedia!.tagIds, isEmpty);
        expect(viewModel.mediaList.single.tagIds, isEmpty);
      },
    );

    test(
      'tag write follows shifted target by identity, revision bumps',
      () async {
        final list = imageMedia(3);
        final viewModel = createVm(list);
        viewModel.goToIndex(1);
        final tag = TagEntity(
          id: 't1',
          name: 'Tag',
          color: 0xFF000000,
          createdAt: DateTime(2024, 1, 1),
        );
        final target = list[1];
        final updatedTarget = target.copyWith(tagIds: const ['t1']);
        final gate = Completer<TagMutationResult>();
        when(
          tagMutationService.toggleTagForMedia(target, tag),
        ).thenAnswer((_) => gate.future);

        final pending = viewModel.toggleTag(tag);
        // Concurrent removal of an EARLIER item mid-await: the target
        // survives but shifts from index 1 to index 0.
        viewModel.goToIndex(0);
        expect(viewModel.removeCurrentItem(), isTrue);
        expect(viewModel.totalItems, equals(2));
        expect(viewModel.currentMedia!.id, equals('img-1'));
        final revisionAfterRemoval =
            (viewModel.state as SlideshowPaused).structureRevision;

        gate.complete(
          TagMutationResult(
            outcome: TagMutationOutcome.added,
            updatedMedia: updatedTarget,
          ),
        );
        final result = await pending;
        // Result passes through on all paths.
        expect(result.outcome, equals(TagMutationOutcome.added));
        expect(result.updatedMedia?.tagIds, contains('t1'));

        // The surviving target row refreshes despite the index shift, and
        // the in-place write emits a structural update (revision bump).
        expect(
          viewModel.mediaList.firstWhere((m) => m.id == 'img-1').tagIds,
          contains('t1'),
        );
        expect(viewModel.currentMedia?.tagIds, contains('t1'));
        expect(
          (viewModel.state as SlideshowPaused).structureRevision,
          greaterThan(revisionAfterRemoval),
        );
      },
    );

    test('tag success writes in place and returns result', () async {
      final list = imageMedia(2);
      final viewModel = createVm(list);
      final tag = TagEntity(
        id: 't1',
        name: 'Tag',
        color: 0xFF000000,
        createdAt: DateTime(2024, 1, 1),
      );
      final updated = list[0].copyWith(tagIds: const ['t1']);
      when(tagMutationService.toggleTagForMedia(list[0], tag)).thenAnswer(
        (_) async => TagMutationResult(
          outcome: TagMutationOutcome.added,
          updatedMedia: updated,
        ),
      );

      final result = await viewModel.toggleTag(tag);
      expect(result.outcome, equals(TagMutationOutcome.added));
      expect(viewModel.mediaList[0].tagIds, contains('t1'));
      expect(viewModel.currentMedia?.tagIds, contains('t1'));
    });
  });
}
