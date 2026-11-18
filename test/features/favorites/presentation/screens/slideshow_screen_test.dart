import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/favorites/presentation/screens/slideshow_screen.dart';
import 'package:media_fast_view/features/favorites/presentation/view_models/slideshow_view_model.dart';
import 'package:media_fast_view/features/favorites/presentation/widgets/slideshow_overlay.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/tagging/domain/repositories/tag_repository.dart';
import 'package:media_fast_view/features/tagging/presentation/widgets/tag_chip.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:media_fast_view/shared/utils/tag_lookup.dart';
import 'package:media_fast_view/shared/utils/tag_mutation_service.dart';
import 'package:mockito/mockito.dart';
import '../view_models/slideshow_view_model_test.mocks.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';

/// 1x1 transparent PNG.
const List<int> _kPngBytes = <int>[
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  1,
  8,
  6,
  0,
  0,
  0,
  31,
  21,
  196,
  137,
  0,
  0,
  0,
  10,
  73,
  68,
  65,
  84,
  120,
  156,
  99,
  0,
  1,
  0,
  0,
  5,
  0,
  1,
  13,
  10,
  45,
  180,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
];

MediaEntity _still(String id, String path) => MediaEntity(
  id: id,
  path: path,
  name: '$id.png',
  type: MediaType.image,
  size: 10,
  lastModified: DateTime(2025),
  tagIds: const <String>[],
  directoryId: 'dir',
);

class _EmptyTags implements TagRepository {
  @override
  Future<List<TagEntity>> getTags() async => const <TagEntity>[];
  @override
  Future<TagEntity?> getTagById(String id) async => null;
  @override
  Future<void> createTag(TagEntity tag) async {}
  @override
  Future<void> updateTag(TagEntity tag) async {}
  @override
  Future<void> deleteTag(String id) async {}
  @override
  Future<void> clearTags() async {}
}

class _SingleTag implements TagRepository {
  _SingleTag(this.tag);

  final TagEntity tag;

  @override
  Future<List<TagEntity>> getTags() async => <TagEntity>[tag];
  @override
  Future<TagEntity?> getTagById(String id) async => id == tag.id ? tag : null;
  @override
  Future<void> createTag(TagEntity tag) async {}
  @override
  Future<void> updateTag(TagEntity tag) async {}
  @override
  Future<void> deleteTag(String id) async {}
  @override
  Future<void> clearTags() async {}
}

class _EmptyFavorites implements FavoritesRepository {
  @override
  Future<List<FavoriteEntity>> getFavorites() async => const [];
  @override
  Future<List<String>> getFavoriteMediaIds() async => const [];
  @override
  Future<List<String>> getFavoriteDirectoryIds() async => const [];
  @override
  Future<void> addFavorite(String mediaId) async {}
  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {}
  @override
  Future<void> removeFavorite(String itemId) async {}
  @override
  Future<void> removeFavorites(List<String> itemIds) async {}
  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async => false;
}

class _ThrowingMedia implements MediaRepository {
  @override
  Future<List<MediaEntity>> getAllMedia() async => throw UnimplementedError();
  @override
  Future<MediaEntity?> getMediaById(String id) => throw UnimplementedError();
  @override
  Future<void> upsertMedia(List<MediaEntity> media) async =>
      throw UnimplementedError();
  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) => throw UnimplementedError();
  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) =>
      throw UnimplementedError();
  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() =>
      throw UnimplementedError();
  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) => throw UnimplementedError();
  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) => throw UnimplementedError();
  @override
  Future<void> removeMediaForDirectory(String directoryId) =>
      throw UnimplementedError();
  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) =>
      throw UnimplementedError();
  @override
  Future<int> pruneMissingMedia() => throw UnimplementedError();
  @override
  Future<int> rescanLibrary({void Function(int done, int total)? onProgress}) =>
      throw UnimplementedError();
  @override
  Future<void> clearAllMedia() async => throw UnimplementedError();
}

void main() {
  late Directory tempDir;
  late MediaEntity first;
  late MediaEntity second;
  late List<MediaEntity> items;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('slideshow_screen_test');
    final firstFile = File('${tempDir.path}/a.png')
      ..writeAsBytesSync(_kPngBytes);
    final secondFile = File('${tempDir.path}/b.png')
      ..writeAsBytesSync(_kPngBytes);
    first = _still('a', firstFile.path);
    second = _still('b', secondFile.path);
    items = <MediaEntity>[first, second];
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    TagRepository? tagRepository,
    TagMutationService? tagMutationService,
    Duration hideDelay = const Duration(minutes: 10),
  }) {
    final mediaRepo = _ThrowingMedia();
    return tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          tagLookupProvider.overrideWithValue(
            TagLookup(tagRepository ?? _EmptyTags()),
          ),
          tagMutationServiceProvider.overrideWithValue(
            tagMutationService ?? MockTagMutationService(),
          ),
          videoPlaybackSettingsProvider.overrideWithValue(
            const PlaybackSettings.initial(),
          ),
          slideshowControlsHideDelayProvider.overrideWithValue(hideDelay),
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(_EmptyFavorites()),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(mediaRepo, GetMediaUseCase(mediaRepo)),
          ),
        ],
        child: MaterialApp(home: SlideshowScreen(mediaList: items)),
      ),
    );
  }

  SlideshowViewModel viewModelOf(WidgetTester tester) {
    final element = tester.element(find.byType(SlideshowScreen));
    final container = ProviderScope.containerOf(element);
    return container.read(slideshowViewModelProvider(items).notifier);
  }

  testWidgets('progress ticks leave still image and overlay shell untouched', (
    tester,
  ) async {
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(Image), findsOneWidget);

    // Start playback through the production view model, then settle the
    // structural rebuild it causes before capturing the baseline.
    viewModelOf(tester).resumeSlideshow();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final imageBefore = tester.widget<Image>(find.byType(Image));
    final overlayBefore = tester.widget<SlideshowOverlay>(
      find.byType(SlideshowOverlay),
    );

    // Let progress ticks flow.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Ticks advanced playback state.
    final state = viewModelOf(tester).state;
    expect(state, isA<SlideshowPlaying>());
    expect((state as SlideshowPlaying).progress, greaterThan(0.0));

    // ...but neither the still image nor the overlay shell rebuilt.
    final imageAfter = tester.widget<Image>(find.byType(Image));
    final overlayAfter = tester.widget<SlideshowOverlay>(
      find.byType(SlideshowOverlay),
    );
    expect(identical(imageAfter, imageBefore), isTrue);
    expect(identical(overlayAfter, overlayBefore), isTrue);
  });

  testWidgets('navigation swaps the still image structurally', (tester) async {
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    viewModelOf(tester).startSlideshow();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final imageBefore = tester.widget<Image>(find.byType(Image));

    viewModelOf(tester).nextItem();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Structural change propagated: a different image is displayed.
    final imageAfter = tester.widget<Image>(find.byType(Image));
    expect(identical(imageAfter, imageBefore), isFalse);
    // The revision-sensitive cache key carries the file path.
    expect('${imageAfter.key}', contains('b.png'));
    expect(find.text('2 / 2'), findsOneWidget);
  });

  // NOTE: the grey-placeholder error path (Image.file errorBuilder) is not
  // covered here: in flutter_test image load failures never reach
  // errorBuilder — neither under fake async nor tester.runAsync (verified
  // with a bare Image.file probe). The renderer itself is pre-existing code
  // preserved unchanged by this track.

  testWidgets('play/pause control toggles playback structurally', (
    tester,
  ) async {
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    viewModelOf(tester).startSlideshow();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Pause'), findsWidgets);

    await tester.tap(find.byTooltip('Pause').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(viewModelOf(tester).state, isA<SlideshowPaused>());
    expect(find.byTooltip('Play'), findsWidgets);

    await tester.tap(find.byTooltip('Play').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(viewModelOf(tester).state, isA<SlideshowPlaying>());
  });

  testWidgets('tag chip tap toggles selection on current media', (
    tester,
  ) async {
    final tag = TagEntity(
      id: 't1',
      name: 'Beach',
      color: 0xFF000000,
      createdAt: DateTime(2024, 1, 1),
    );
    final tagService = MockTagMutationService();
    when(tagService.toggleTagForMedia(any, any)).thenAnswer((invocation) async {
      final media = invocation.positionalArguments[0] as MediaEntity;
      return TagMutationResult(
        outcome: TagMutationOutcome.added,
        updatedMedia: media.copyWith(tagIds: <String>[tag.id]),
      );
    });
    await pumpScreen(
      tester,
      tagRepository: _SingleTag(tag),
      tagMutationService: tagService,
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final chip = find.byKey(ValueKey<String>('tag_overlay_${tag.id}'));
    expect(chip, findsOneWidget);
    expect(tester.widget<TagChip>(chip).selected, isFalse);

    await tester.tap(chip);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.widget<TagChip>(chip).selected, isTrue);
    expect(viewModelOf(tester).currentMedia?.tagIds, contains(tag.id));
    verify(tagService.toggleTagForMedia(any, any)).called(1);
  });

  testWidgets('still image carries viewport-aware decode sizing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // This environment reports 800x600 @3.0: 800 * 3 * 4x headroom = 9600,
    // capped at the 4096 bound.
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.fit, equals(BoxFit.contain));
    final provider = image.image as ResizeImage;
    expect(provider.width, equals(4096));
    // Zoom-quality evidence: far above the 1024px thumbnail ceiling, so a 4x
    // pinch-zoom still resolves detail instead of magnifying a thumbnail.
    expect(provider.width, greaterThan(1024));
    // The policy agrees with the production decode width.
    expect(
      provider.width,
      equals(
        SlideshowImagePolicy.resolveCacheWidth(
          const Size(800, 600),
          tester.view.devicePixelRatio,
        ),
      ),
    );
  });

  testWidgets('resize recomputes still-image decode width', (tester) async {
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final before = tester.widget<Image>(find.byType(Image));
    expect((before.image as ResizeImage).width, equals(4096));

    // Widen (not narrow): 700px would overflow the pre-existing shared
    // playback-controls row; production windows are wider than that.
    tester.view.physicalSize = const Size(900, 500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pump(const Duration(milliseconds: 100));

    final after = tester.widget<Image>(find.byType(Image));
    expect((after.image as ResizeImage).width, equals(900 * 4));
    expect(identical(after, before), isFalse);
    // The revision-sensitive key carries the decode width.
    expect('${after.key}', contains(':3600'));
  });

  testWidgets('only the visible still is decoded (no whole-list prefetch)', (
    tester,
  ) async {
    PaintingBinding.instance.imageCache.clear();
    await pumpScreen(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Exactly one live image: the current still. The off-screen sibling is
    // never resolved — no whole-list prefetch, single-image residency.
    expect(PaintingBinding.instance.imageCache.liveImageCount, equals(1));
  });

  test('SlideshowImagePolicy bounds the decode width', () {
    // Degenerate viewport during layout warm-up: floor, never zero/negative.
    expect(
      SlideshowImagePolicy.resolveCacheWidth(Size.zero, 1.0),
      equals(SlideshowImagePolicy.minDecodeWidth),
    );
    // Typical 1x surface: viewport * DPR * 4x zoom headroom.
    expect(
      SlideshowImagePolicy.resolveCacheWidth(const Size(800, 600), 1.0),
      equals(3200),
    );
    // High-DPR surface: capped at the memory bound.
    expect(
      SlideshowImagePolicy.resolveCacheWidth(const Size(800, 600), 3.0),
      equals(SlideshowImagePolicy.maxDecodeExtent),
    );
    // Tiny surface: floored.
    expect(
      SlideshowImagePolicy.resolveCacheWidth(const Size(100, 100), 1.0),
      equals(SlideshowImagePolicy.minDecodeWidth),
    );
  });

  test('SlideshowControlsHidePolicy remaining delay floors at zero', () {
    final lastActivity = DateTime(2026, 1, 1);
    const hideDelay = Duration(seconds: 3);
    expect(
      SlideshowControlsHidePolicy.remainingDelay(
        now: lastActivity,
        lastActivity: lastActivity,
        hideDelay: hideDelay,
      ),
      equals(const Duration(seconds: 3)),
    );
    expect(
      SlideshowControlsHidePolicy.remainingDelay(
        now: lastActivity.add(const Duration(seconds: 1)),
        lastActivity: lastActivity,
        hideDelay: hideDelay,
      ),
      equals(const Duration(seconds: 2)),
    );
    // Past the deadline: floored, never negative (Timer never gets a
    // negative duration from the re-arm path).
    expect(
      SlideshowControlsHidePolicy.remainingDelay(
        now: lastActivity.add(const Duration(seconds: 5)),
        lastActivity: lastActivity,
        hideDelay: hideDelay,
      ),
      equals(Duration.zero),
    );
    // A backwards system-clock adjustment must not extend visibility beyond
    // one normal hide interval.
    expect(
      SlideshowControlsHidePolicy.remainingDelay(
        now: lastActivity.subtract(const Duration(minutes: 1)),
        lastActivity: lastActivity,
        hideDelay: hideDelay,
      ),
      equals(hideDelay),
    );
  });

  testWidgets(
    'rapid hovers arm O(1) timers and hide at last-activity + delay',
    (tester) async {
      // Steppable clock: tester.pump advances the fake-async timer queue
      // without advancing DateTime.now, so the deadline arithmetic is driven
      // by this fake clock in lockstep with pumped durations.
      var fakeNow = DateTime(2026, 1, 1);
      final defaultClock = slideshowControlsHideNow;
      slideshowControlsHideNow = () => fakeNow;
      addTearDown(() {
        slideshowControlsHideNow = defaultClock;
      });

      const hideDelay = Duration(seconds: 3);
      await pumpScreen(tester, hideDelay: hideDelay);
      await tester.pump();
      expect(find.byType(SlideshowOverlay), findsOneWidget);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);

      // N hover+pump rounds in lockstep (fake clock tracks fake-async elapse):
      // every hover refreshes the deadline while the armed timer is still
      // outstanding, so hover handling must not allocate per-event timers. The
      // early-firing timer re-arms for the remainder, converging on
      // last-activity + delay.
      //
      // Allocation is read from the state's debug counter, not zone
      // interception: re-arms happen in timer-callback dispatch (the creation
      // zone of the fired timer), never in the pumping zone, so a createTimer
      // zone around moveTo or pump observes zero and proves nothing.
      // hideTimerCreations after the loop is exactly 2: the init arm plus the
      // single early-fire re-arm at ~3s pumped (40 events under a
      // cancel-and-restart-per-event design would allocate 41). The
      // deadline-timing bounds below independently prove the machinery ran,
      // so the count cannot pass vacuously.
      int hideTimerCreations() {
        final state = tester.state(find.byType(SlideshowScreen));
        return (state as dynamic).hideTimerCreations as int;
      }

      const hoverCount = 40;
      for (var i = 0; i < hoverCount; i++) {
        await gesture.moveTo(Offset(100 + (i % 50).toDouble(), 100));
        fakeNow = fakeNow.add(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SlideshowOverlay), findsOneWidget);
      expect(hideTimerCreations(), equals(2));

      // Last activity was the final hover; hide lands on last-activity +
      // delay (40 x 100ms of activity + 3s delay = 6.9s after init). A naive
      // single timer re-arming the full window on every early fire would drift
      // hide to ~9s here, so these bounds pin the remainder re-arm.
      Future<void> advanceInLockstep(Duration total) async {
        var remaining = total;
        while (remaining > Duration.zero) {
          final step = remaining >= const Duration(milliseconds: 100)
              ? const Duration(milliseconds: 100)
              : remaining;
          fakeNow = fakeNow.add(step);
          await tester.pump(step);
          remaining -= step;
        }
      }

      await advanceInLockstep(const Duration(milliseconds: 2600));
      // 300ms before the deadline: still visible.
      expect(find.byType(SlideshowOverlay), findsOneWidget);

      await advanceInLockstep(const Duration(milliseconds: 600));
      expect(find.byType(SlideshowOverlay), findsNothing);
    },
  );

  testWidgets('dispose cancels the outstanding hide timer', (tester) async {
    var fakeNow = DateTime(2026, 1, 1);
    final defaultClock = slideshowControlsHideNow;
    slideshowControlsHideNow = () => fakeNow;
    addTearDown(() {
      slideshowControlsHideNow = defaultClock;
    });

    await pumpScreen(tester, hideDelay: const Duration(seconds: 2));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(SlideshowOverlay), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    // Past the hide deadline on a disposed screen: no timer may fire into
    // dead state (no setState-after-dispose crash).
    fakeNow = fakeNow.add(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 10));
    expect(tester.takeException(), isNull);
  });
}
