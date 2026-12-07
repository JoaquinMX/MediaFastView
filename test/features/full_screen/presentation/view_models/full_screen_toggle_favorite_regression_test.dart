import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/favorites/domain/use_cases/favorite_media_use_case.dart';
import 'package:media_fast_view/features/favorites/presentation/view_models/favorites_view_model.dart';
import 'package:media_fast_view/features/full_screen/domain/entities/viewer_state_entity.dart';
import 'package:media_fast_view/features/full_screen/presentation/view_models/full_screen_view_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/settings/domain/entities/playback_settings.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:media_fast_view/shared/utils/tag_cache_refresher.dart';
import 'package:media_fast_view/shared/utils/tag_mutation_service.dart';

import '../mocks.dart';

MediaEntity _media(String id) => MediaEntity(
  id: id,
  path: '/tmp/$id.jpg',
  name: '$id.jpg',
  type: MediaType.image,
  size: 0,
  lastModified: DateTime(2024, 1, 1),
  tagIds: const <String>[],
  directoryId: 'dir-1',
);

FullScreenLoaded _loaded(MediaEntity item, {bool isFavorite = false}) =>
    FullScreenLoaded(
      mediaList: <MediaEntity>[item],
      currentIndex: 0,
      isPlaying: false,
      isMuted: false,
      isLooping: false,
      playbackSpeed: 1.0,
      currentPosition: Duration.zero,
      totalDuration: Duration.zero,
      isFavorite: isFavorite,
      currentMediaTags: const [],
      allTags: const [],
      shortcutTags: const [],
    );

const _playbackSettings = PlaybackSettings(
  autoplayVideos: false,
  loopVideos: false,
  startMuted: false,
);

class _Favorites implements FavoritesRepository {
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
  }) async => values[itemId]?.itemType == type;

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

class _Media implements MediaRepository {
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
  Future<void> clearAllMedia() => throw UnimplementedError();
}

FullScreenViewModel _viewer({
  required FavoritesViewModel favoritesViewModel,
  required FavoritesRepository favoritesRepository,
}) {
  final viewModel = FullScreenViewModel(
    MockLoadMediaForViewingUseCase(),
    favoritesViewModel,
    favoritesRepository,
    MockAssignTagUseCase(),
    MockTagLookup(),
    MockTagCacheRefresher(),
    _playbackSettings,
  );
  addTearDown(viewModel.dispose);
  return viewModel;
}

void main() {
  group('fullscreen toggle reports the committed outcome', () {
    test('no-op result leaves the viewer signal untouched', () async {
      final favoritesViewModel = MockFavoritesViewModel();
      final viewModel = _viewer(
        favoritesViewModel: favoritesViewModel,
        favoritesRepository: MockFavoritesRepository(),
      );
      viewModel.state = _loaded(_media('a'), isFavorite: false);

      when(
        favoritesViewModel.toggleFavoritesForMedia(any),
      ).thenAnswer((_) async => const FavoritesBatchResult.empty());

      await viewModel.toggleFavorite();

      // A failure or no-op must never present an assumed inversion.
      expect((viewModel.state as FullScreenLoaded).isFavorite, isFalse);
      verify(
        favoritesViewModel.toggleFavoritesForMedia(
          argThat(
            predicate<List<MediaEntity>>(
              (items) => items.length == 1 && items.single.id == 'a',
            ),
          ),
        ),
      ).called(1);
    });

    test(
      'committed add flips the signal on, committed remove flips it off',
      () async {
        final favoritesViewModel = MockFavoritesViewModel();
        final viewModel = _viewer(
          favoritesViewModel: favoritesViewModel,
          favoritesRepository: MockFavoritesRepository(),
        );
        final item = _media('a');
        viewModel.state = _loaded(item, isFavorite: false);

        when(favoritesViewModel.toggleFavoritesForMedia(any)).thenAnswer(
          (_) async => const FavoritesBatchResult(added: 1, removed: 0),
        );
        await viewModel.toggleFavorite();
        expect((viewModel.state as FullScreenLoaded).isFavorite, isTrue);

        when(favoritesViewModel.toggleFavoritesForMedia(any)).thenAnswer(
          (_) async => const FavoritesBatchResult(added: 0, removed: 1),
        );
        await viewModel.toggleFavorite();
        expect((viewModel.state as FullScreenLoaded).isFavorite, isFalse);
      },
    );

    test('mid-toggle navigation keeps its own freshly loaded signal', () async {
      final favoritesViewModel = MockFavoritesViewModel();
      final viewModel = _viewer(
        favoritesViewModel: favoritesViewModel,
        favoritesRepository: MockFavoritesRepository(),
      );
      viewModel.state = _loaded(_media('a'), isFavorite: false);

      // The store commit lands while the viewer has already navigated to a
      // different item whose own signal must not be clobbered.
      when(favoritesViewModel.toggleFavoritesForMedia(any)).thenAnswer((
        invocation,
      ) async {
        viewModel.state = _loaded(_media('b'), isFavorite: false);
        return const FavoritesBatchResult(added: 1, removed: 0);
      });

      await viewModel.toggleFavorite();

      final state = viewModel.state as FullScreenLoaded;
      expect(state.currentMedia.id, 'b');
      expect(
        state.isFavorite,
        isFalse,
        reason: 'navigated-away signal must be left untouched',
      );
    });
  });

  group('fullscreen provider keeps the favorites view model alive', () {
    test('toggle persists and flips through the provider graph', () async {
      final favorites = _Favorites();
      final media = _Media()..cache.add(_media('a'));
      final container = ProviderContainer(
        overrides: <Override>[
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(favorites),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(media, GetMediaUseCase(media)),
          ),
          loadMediaForViewingUseCaseProvider.overrideWithValue(
            MockLoadMediaForViewingUseCase(),
          ),
          assignTagUseCaseProvider.overrideWithValue(MockAssignTagUseCase()),
          tagLookupProvider.overrideWithValue(MockTagLookup()),
          tagCacheRefresherProvider.overrideWithValue(MockTagCacheRefresher()),
          videoPlaybackSettingsProvider.overrideWithValue(_playbackSettings),
          tagMutationServiceProvider.overrideWithValue(
            TagMutationService(
              assignTagUseCase: MockAssignTagUseCase(),
              tagLookup: MockTagLookup(),
              tagCacheRefresher: MockTagCacheRefresher(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // The overlay watches the viewer; that subscription is what keeps the
      // whole chain (including the favorites view model) alive.
      container.listen<FullScreenState>(
        fullScreenViewModelProvider,
        (previous, next) {},
      );
      final viewModel = container.read(fullScreenViewModelProvider.notifier);
      viewModel.state = _loaded(_media('a'), isFavorite: false);

      // Capture the instance the viewer holds, then let any unlistened
      // auto-dispose run: with the fix the viewer subscribes, so the very
      // same instance must survive. (Re-reading the provider here would
      // resurrect a fresh instance and prove nothing.)
      final held = container.read(favoritesViewModelProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        identical(container.read(favoritesViewModelProvider.notifier), held),
        isTrue,
        reason: 'viewer must keep the same favorites VM instance alive',
      );
      expect(held.mounted, isTrue);

      await viewModel.toggleFavorite();
      expect(
        favorites.values.containsKey('a'),
        isTrue,
        reason: 'fullscreen toggle ON must persist through the provider graph',
      );
      expect(
        (container.read(fullScreenViewModelProvider) as FullScreenLoaded)
            .isFavorite,
        isTrue,
      );

      await viewModel.toggleFavorite();
      expect(
        favorites.values.containsKey('a'),
        isFalse,
        reason: 'fullscreen toggle OFF must persist through the provider graph',
      );
      expect(
        (container.read(fullScreenViewModelProvider) as FullScreenLoaded)
            .isFavorite,
        isFalse,
      );
    });
  });
}
