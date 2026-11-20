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
import 'package:media_fast_view/features/favorites/presentation/view_models/favorites_view_model.dart';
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

import '../mocks.dart';
import '../../support/full_screen_test_fakes.dart';

/// Round-2 repro: drives the REAL viewer screen + controls overlay (the exact
/// widget chain behind the on-device favorite button) with a REAL
/// [FullScreenViewModel] over a REAL [FavoritesViewModel] backed by
/// in-memory fakes. Taps the heart and asserts the store flips AND the icon
/// reflects it — the two halves of the user-visible symptom.
///
/// Mockito rule: every `when` stub precedes the first `tester.runAsync` in
/// the test; stubs created inside `runAsync` never apply in the test zone.
class _FakeFavoritesRepository implements FavoritesRepository {
  final Map<String, FavoriteEntity> values = <String, FavoriteEntity>{};

  /// When true, writes throw like a broken on-device store.
  bool failWrites = false;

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
    if (failWrites) {
      throw StateError('simulated store write failure');
    }
    for (final favorite in favorites) {
      values[favorite.itemId] = favorite;
    }
  }

  @override
  Future<void> removeFavorite(String itemId) async => values.remove(itemId);

  @override
  Future<void> removeFavorites(List<String> itemIds) async {
    if (failWrites) {
      throw StateError('simulated store write failure');
    }
    for (final id in itemIds) {
      values.remove(id);
    }
  }
}

class _FakeMediaRepository implements MediaRepository {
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
/// `refreshFavorites` on it.
///
/// Mockito `when`/`verify` are deliberately NOT used for [refreshFavorites]:
/// the tap handler runs unawaited and its invocation can execute inside
/// `tester.runAsync`'s zone, where mockito invocation recording is
/// unreliable (proven: body executed but `verify().called(2)` saw 1).
/// A plain field counter records every call in every zone.
class _MockTagsViewModel extends Mock implements TagsViewModel {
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

const _playbackSettings = PlaybackSettings(
  autoplayVideos: false,
  loopVideos: false,
  startMuted: false,
);

void main() {
  late Directory tempDir;
  late Duration previousVisibilityInterval;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('fs_fav_wiring');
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

  /// Real viewer VM over a real favorites VM backed by [favoritesRepo].
  /// Call before the first `runAsync` in the test (contains `when` stubs).
  FullScreenViewModel buildWiredViewer(
    _FakeFavoritesRepository favoritesRepo,
    FavoritesViewModel favoritesViewModel,
  ) {
    final tags = MockTagLookup();
    when(tags.getAllTags()).thenAnswer((_) async => const <TagEntity>[]);
    when(tags.getTagsByIds(any)).thenAnswer((_) async => const <TagEntity>[]);
    final viewModel = FullScreenViewModel(
      MockLoadMediaForViewingUseCase(),
      favoritesViewModel,
      favoritesRepo,
      MockAssignTagUseCase(),
      tags,
      MockTagCacheRefresher(),
      _playbackSettings,
    );
    // NOTE: no addTearDown(dispose) here: ProviderScope owns override
    // instances and disposes them when the test pumps an empty tree;
    // disposing here as well double-disposes in debug mode.
    return viewModel;
  }

  /// Pumps the real viewer screen; no stubbing inside (runAsync zone).
  Future<void> pumpViewer(
    WidgetTester tester,
    FullScreenViewModel viewModel,
    _MockTagsViewModel tagsDouble,
    List<MediaEntity> mediaList,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fullScreenViewModelProvider.overrideWith((ref) => viewModel),
            tagsViewModelProvider.overrideWith((ref) => tagsDouble),
          ],
          child: MaterialApp(
            home: FullScreenViewerScreen(
              directoryPath: '/dir',
              mediaList: mediaList,
            ),
          ),
        ),
      );
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final settled = viewModel.state;
        if (settled is FullScreenLoaded || settled is FullScreenError) {
          break;
        }
      }
    });
    expect(viewModel.state, isA<FullScreenLoaded>());
    await tester.runAsync(() => pumpRealSettle(tester));
  }

  testWidgets(
    'viewer heart tap persists the favorite and flips the icon (on then off)',
    (tester) async {
      final favoritesRepo = _FakeFavoritesRepository();
      final mediaRepo = _FakeMediaRepository();
      final favoritesViewModel = FavoritesViewModel(
        favoritesRepo,
        FavoriteMediaUseCase(mediaRepo, GetMediaUseCase(mediaRepo)),
      );
      addTearDown(favoritesViewModel.dispose);
      final viewModel = buildWiredViewer(favoritesRepo, favoritesViewModel);
      // No mockito stubbing: _MockTagsViewModel.refreshFavorites records
      // every call in a plain field (zone-proof across runAsync).
      final tagsDouble = _MockTagsViewModel();

      final items = [await fileMedia(tester, 'w-a.png')];
      mediaRepo.cache.addAll(items);
      await pumpViewer(tester, viewModel, tagsDouble, items);

      expect(find.byType(FullScreenControlsOverlay), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);

      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.runAsync(() => pumpRealSettle(tester));
      await tester.pump();

      expect(
        favoritesRepo.values.containsKey('w-a.png'),
        isTrue,
        reason: 'heart tap must persist the favorite in the store',
      );
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(find.text('Added to favorites'), findsOneWidget);
      expect(tagsDouble.refreshCalls, 1);

      await tester.tap(find.byIcon(Icons.favorite));
      await tester.runAsync(() => pumpRealSettle(tester));
      await tester.pump();

      expect(favoritesRepo.values.containsKey('w-a.png'), isFalse,
        reason: 'second tap must remove the favorite from the store',
      );
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(find.text('Removed from favorites'), findsOneWidget);
      expect(tagsDouble.refreshCalls, 2);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'viewer heart reflects a favorite seeded through the grid path '
    '(cross-instance identity)',
    (tester) async {
      final favoritesRepo = _FakeFavoritesRepository();
      final mediaRepo = _FakeMediaRepository();
      final favoritesViewModel = FavoritesViewModel(
        favoritesRepo,
        FavoriteMediaUseCase(mediaRepo, GetMediaUseCase(mediaRepo)),
      );
      addTearDown(favoritesViewModel.dispose);
      final viewModel = buildWiredViewer(favoritesRepo, favoritesViewModel);
      // No mockito stubbing: _MockTagsViewModel.refreshFavorites records
      // every call in a plain field (zone-proof across runAsync).
      final tagsDouble = _MockTagsViewModel();

      final items = [await fileMedia(tester, 'x-a.png')];
      mediaRepo.cache.addAll(items);

      // Seed through a DIFFERENT MediaEntity instance with the same id, the
      // way the grid path would: the viewer must honor store membership by
      // identity, not by instance.
      final gridCopy = items.single.copyWith();
      await favoritesViewModel.toggleFavoritesForMedia(<MediaEntity>[gridCopy]);
      expect(favoritesRepo.values.containsKey('x-a.png'), isTrue);

      await pumpViewer(tester, viewModel, tagsDouble, items);

      // The viewer must start with a filled heart for the seeded favorite.
      expect(find.byIcon(Icons.favorite), findsOneWidget);

      await tester.tap(find.byIcon(Icons.favorite));
      await tester.runAsync(() => pumpRealSettle(tester));
      await tester.pump();

      expect(favoritesRepo.values.containsKey('x-a.png'), isFalse);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'viewer heart tap surfaces a failure instead of failing silently',
    (tester) async {
      final favoritesRepo = _FakeFavoritesRepository()..failWrites = true;
      final mediaRepo = _FakeMediaRepository();
      final favoritesViewModel = FavoritesViewModel(
        favoritesRepo,
        FavoriteMediaUseCase(mediaRepo, GetMediaUseCase(mediaRepo)),
      );
      addTearDown(favoritesViewModel.dispose);
      final viewModel = buildWiredViewer(favoritesRepo, favoritesViewModel);
      // No mockito stubbing: _MockTagsViewModel.refreshFavorites records
      // every call in a plain field (zone-proof across runAsync).
      final tagsDouble = _MockTagsViewModel();

      final items = [await fileMedia(tester, 'f-a.png')];
      mediaRepo.cache.addAll(items);
      await pumpViewer(tester, viewModel, tagsDouble, items);

      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.runAsync(() => pumpRealSettle(tester));
      await tester.pump();

      expect(
        find.text('Couldn\'t update favorite. Please try again.'),
        findsOneWidget,
        reason: 'a failed toggle must surface feedback, not fail silently',
      );
      // The failed attempt must not corrupt visible state either.
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(favoritesRepo.values.containsKey('f-a.png'), isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
