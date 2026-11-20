import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/full_screen/presentation/screens/full_screen_viewer_screen.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/features/tagging/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/tagging/presentation/view_models/tags_view_model.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:media_fast_view/shared/utils/tag_cache_refresher.dart';

import '../mocks.dart';
import '../../support/full_screen_test_fakes.dart';

/// Round-3 failing-first repro: the toggle's user-visible outcome must not be
/// gated on the post-commit background refresh.
///
/// Setup models one hypothesized on-device stall shape (the round-1/
/// round-2 tests fake this layer away with instant doubles): one
/// pre-existing favorite (`ghost.png`) whose media is absent from the cache
/// and whose per-id repository lookup never completes (slow/hung filesystem
/// resolution on-device). The shared startup load wedges on it, and the
/// pre-fix toggle joins that load inside `await _startLoad(...)`, so a tap
/// on a HEALTHY item produces ZERO user-visible response -- no heart flip,
/// no SnackBar -- with a completely quiet console: the handler awaits the
/// refresh forever and never logs.
///
/// The commit path itself (`addFavorites` + `upsertMedia`) is instant: the
/// store already holds the toggled item while the UI stays silent.
///
/// Expected post-fix behavior: the committed outcome (heart flip + SnackBar)
/// is reported without awaiting the background refresh.
class _InstantFavoritesRepository implements FavoritesRepository {
  final Map<String, FavoriteEntity> values = <String, FavoriteEntity>{};

  void seed(FavoriteEntity favorite) => values[favorite.itemId] = favorite;

  @override
  Future<List<String>> getFavoriteMediaIds() async => values.values
      .where((favorite) => favorite.itemType == FavoriteItemType.media)
      .map((favorite) => favorite.itemId)
      .toList();

  @override
  Future<List<String>> getFavoriteDirectoryIds() async => values.values
      .where((favorite) => favorite.itemType == FavoriteItemType.directory)
      .map((favorite) => favorite.itemId)
      .toList();

  @override
  Future<List<FavoriteEntity>> getFavorites() async => values.values.toList();

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async =>
      values[itemId]?.itemType == type;

  @override
  Future<void> addFavorite(String mediaId) => addFavorites(<FavoriteEntity>[
        FavoriteEntity(
          itemId: mediaId,
          itemType: FavoriteItemType.media,
          addedAt: DateTime(2025),
        ),
      ]);

  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {
    for (final favorite in favorites) {
      values[favorite.itemId] = favorite;
    }
  }

  @override
  Future<void> removeFavorite(String itemId) async => values.remove(itemId);

  @override
  Future<void> removeFavorites(List<String> itemIds) async {
    for (final id in itemIds) {
      values.remove(id);
    }
  }
}

/// Media double with an instant write path but a stalled missing-id lookup.
///
/// The cache never contains `ghost.png`, and `getMediaById` never completes,
/// so any resolution that needs the ghost stalls. `upsertMedia` is instant,
/// so the toggled item's own write still commits -- only resolution stalls.
class _StalledLookupMediaRepository implements MediaRepository {
  final List<MediaEntity> cache = <MediaEntity>[];
  final Completer<MediaEntity?> lookupGate = Completer<MediaEntity?>();

  @override
  Future<List<MediaEntity>> getAllMedia() async => List.of(cache);

  @override
  Future<MediaEntity?> getMediaById(String id) => lookupGate.future;

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async =>
      cache.addAll(media);

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) =>
      throw UnimplementedError();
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
  }) =>
      throw UnimplementedError();
  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) =>
      throw UnimplementedError();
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
  Future<void> clearAllMedia() => throw UnimplementedError();
}

/// Hand-written double for [TagsViewModel]: the viewer screen only calls
/// `refreshFavorites` on it. Plain field counter (zone-proof across
/// `runAsync`; Mockito `verify` is unreliable for unawaited tap-handler
/// chains inside `runAsync` zones).
class _CountingTagsViewModel extends Mock implements TagsViewModel {
  int refreshCalls = 0;

  @override
  Future<void> refreshFavorites() {
    refreshCalls++;
    return Future<void>.value();
  }

  @override
  TagsState get state => super.noSuchMethod(
        Invocation.getter(#state),
        returnValue: const TagsLoading(),
        returnValueForMissingStub: const TagsLoading(),
      ) as TagsState;
}

void main() {
  late Directory tempDir;
  late Duration previousVisibilityInterval;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('fs_fav_stall');
  });
  tearDownAll(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  setUp(() {
    previousVisibilityInterval =
        VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(() {
      VisibilityDetectorController.instance.updateInterval =
          previousVisibilityInterval;
      imageCache.clear();
      imageCache.clearLiveImages();
    });
  });

  Future<MediaEntity> fileMedia(WidgetTester tester, String name) async {
    final file = await tester.runAsync(() => writeFixtureImage(tempDir, name));
    return MediaEntity(
      id: name,
      path: file!.path,
      name: name,
      type: MediaType.image,
      size: 10,
      lastModified: DateTime.utc(2026),
      tagIds: const <String>[],
      directoryId: 'dir-1',
    );
  }

  testWidgets(
    'stalled background refresh still reports the committed toggle outcome',
    (tester) async {
      final favoritesRepo = _InstantFavoritesRepository();
      // Pre-existing favorite whose media can never resolve: wedges the
      // shared startup load on-device (and here).
      favoritesRepo.seed(
        FavoriteEntity(
          itemId: 'ghost.png',
          itemType: FavoriteItemType.media,
          addedAt: DateTime(2025),
        ),
      );
      final mediaRepo = _StalledLookupMediaRepository();
      final tagsDouble = _CountingTagsViewModel();

      // Mockito stubs precede the first runAsync (test-zone rule).
      final tagLookup = MockTagLookup();
      when(tagLookup.getAllTags()).thenAnswer((_) async => const <TagEntity>[]);

      final items = [await fileMedia(tester, 's-a.png')];

      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              // Real viewer + favorites view-model builders; only leaves
              // are doubled. The startup load stalls on `ghost.png`, and
              // the pre-fix toggle joins it instead of reporting.
              favoritesRepositoryProvider.overrideWith(
                (ref) => FavoritesRepositoryNotifier(favoritesRepo),
              ),
              favoriteMediaUseCaseProvider.overrideWithValue(
                FavoriteMediaUseCase(
                  mediaRepo,
                  GetMediaUseCase(mediaRepo),
                ),
              ),
              loadMediaForViewingUseCaseProvider.overrideWithValue(
                MockLoadMediaForViewingUseCase(),
              ),
              assignTagUseCaseProvider.overrideWithValue(
                MockAssignTagUseCase(),
              ),
              tagLookupProvider.overrideWithValue(tagLookup),
              tagCacheRefresherProvider.overrideWithValue(
                MockTagCacheRefresher(),
              ),
              videoPlaybackSettingsProvider.overrideWithValue(
                const PlaybackSettings(
                  autoplayVideos: false,
                  loopVideos: false,
                  startMuted: false,
                ),
              ),
              tagsViewModelProvider.overrideWith((ref) => tagsDouble),
            ],
            child: MaterialApp(
              home: FullScreenViewerScreen(
                directoryPath: '/dir',
                mediaList: items,
              ),
            ),
          ),
        );
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });
      await tester.runAsync(() => pumpRealSettle(tester));
      await tester.pump();

      // The viewer itself still loads: its favorite read is direct and
      // instant, so the heart renders while the shared load is wedged.
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);

      // The loaded heart must be enabled: a disabled button with the
      // explicit idle color looks identical to an enabled one.
      final heartButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.favorite_border),
          matching: find.byType(IconButton),
        ),
      );
      expect(
        heartButton.onPressed,
        isNotNull,
        reason: 'loaded viewer heart must be enabled (onPressed non-null)',
      );

      await tester.tap(find.byIcon(Icons.favorite_border));
      // Bounded wait: the committed outcome must arrive without the stalled
      // background refresh. Never pumpAndSettle here -- pre-fix this hangs.
      await tester.runAsync(() => pumpRealSettle(tester));
      await tester.pump();

      // The write committed even though the refresh stalled.
      expect(
        favoritesRepo.values.containsKey('s-a.png'),
        isTrue,
        reason: 'favorite write commits even when the refresh stalls',
      );
      // ... so the user must see the outcome anyway.
      expect(
        find.byIcon(Icons.favorite),
        findsOneWidget,
        reason: 'heart flips without awaiting the stalled refresh',
      );
      expect(find.text('Added to favorites'), findsOneWidget);

      // The stalled lookup stays pending; nothing may complete it to pass.
      expect(mediaRepo.lookupGate.isCompleted, isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
