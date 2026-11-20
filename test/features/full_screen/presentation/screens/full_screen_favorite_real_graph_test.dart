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
import 'package:media_fast_view/features/full_screen/domain/entities/viewer_state_entity.dart';
import 'package:media_fast_view/features/full_screen/presentation/screens/full_screen_viewer_screen.dart';
import 'package:media_fast_view/features/full_screen/presentation/view_models/full_screen_view_model.dart';
import 'package:media_fast_view/features/full_screen/presentation/widgets/full_screen_controls_overlay.dart';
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

/// Round-3 Step-1 validation: drives the viewer through the REAL provider
/// graph (real `fullScreenViewModelProvider` + real
/// `favoritesViewModelProvider` builders; leaf-only overrides), closing the
/// layer rounds 1+2 never covered (they overrode the viewer provider with a
/// hand-built VM, bypassing the `ref.watch` liveness wiring entirely).
///
/// Failing-first: reproduces ZERO user-visible response (disabled button or
/// silent tap) on HEAD if the real graph drops the toggle.
class _GraphFakeFavoritesRepository implements FavoritesRepository {
  final Map<String, FavoriteEntity> values = <String, FavoriteEntity>{};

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

class _GraphFakeMediaRepository implements MediaRepository {
  final List<MediaEntity> cache = <MediaEntity>[];

  @override
  Future<List<MediaEntity>> getAllMedia() async => List.of(cache);

  @override
  Future<MediaEntity?> getMediaById(String id) async =>
      cache.where((media) => media.id == id).firstOrNull;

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
class _GraphMockTagsViewModel extends Mock implements TagsViewModel {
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
    tempDir = await Directory.systemTemp.createTemp('fs_fav_real_graph');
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
    'real provider graph: heart is enabled and tap reports a visible outcome',
    (tester) async {
      final favoritesRepo = _GraphFakeFavoritesRepository();
      final mediaRepo = _GraphFakeMediaRepository();
      final tagsDouble = _GraphMockTagsViewModel();

      // Mockito stubs precede the first runAsync (test-zone rule).
      final tagLookup = MockTagLookup();
      when(tagLookup.getAllTags()).thenAnswer((_) async => const <TagEntity>[]);

      final items = [await fileMedia(tester, 'g-a.png')];
      mediaRepo.cache.addAll(items);

      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              // Leaf-only overrides: the viewer + favorites VMs build via
              // their REAL provider builders (round-1 watch-liveness included).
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

      expect(find.byType(FullScreenControlsOverlay), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);

      // Investigation item 1: the heart button must be ENABLED (non-null
      // onPressed) in the loaded state. A disabled button with the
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
      await tester.runAsync(() => pumpRealSettle(tester));
      await tester.pump();

      // ANY user-visible outcome: store commit, heart flip, or feedback.
      expect(
        favoritesRepo.values.containsKey('g-a.png'),
        isTrue,
        reason: 'heart tap must persist the favorite in the store',
      );
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(find.text('Added to favorites'), findsOneWidget);
      expect(tagsDouble.refreshCalls, 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
