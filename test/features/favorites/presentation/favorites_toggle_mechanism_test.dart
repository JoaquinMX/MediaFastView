import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

import '../../full_screen/presentation/mocks.dart';

MediaEntity _media(String id) => MediaEntity(
  id: id,
  path: '/$id.jpg',
  name: '$id.jpg',
  type: MediaType.image,
  size: 1,
  lastModified: DateTime(2025),
  tagIds: const <String>[],
  directoryId: 'dir',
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

const _playbackSettings = PlaybackSettings(
  autoplayVideos: false,
  loopVideos: false,
  startMuted: false,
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

void main() {
  test(
    'mechanism: provider-created VM with no listeners is auto-disposed',
    () async {
      final favorites = _Favorites();
      final media = _Media();
      final container = ProviderContainer(
        overrides: <Override>[
          favoritesRepositoryProvider.overrideWith(
            (ref) => FavoritesRepositoryNotifier(favorites),
          ),
          favoriteMediaUseCaseProvider.overrideWithValue(
            FavoriteMediaUseCase(media, GetMediaUseCase(media)),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Exactly what full_screen_view_model.dart does: ref.read without watch.
      final vm = container.read(favoritesViewModelProvider.notifier);
      expect(vm.mounted, isTrue);
      // Let auto-dispose run with no listeners attached.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        vm.mounted,
        isFalse,
        reason: 'unlistened autoDispose VM should be disposed',
      );
    },
  );

  test(
    'FULLSCREEN MECHANISM: toggle through a disposed VM persists nothing',
    () async {
      final favorites = _Favorites();
      final mediaRepo = _Media()..cache.add(_media('a'));
      final favoritesViewModel = FavoritesViewModel(
        favorites,
        FavoriteMediaUseCase(mediaRepo, GetMediaUseCase(mediaRepo)),
      );
      // Simulate the auto-dispose that happens in the fullscreen tree, where
      // nothing watches favoritesViewModelProvider.
      favoritesViewModel.dispose();
      expect(favoritesViewModel.mounted, isFalse);

      final viewModel = FullScreenViewModel(
        MockLoadMediaForViewingUseCase(),
        favoritesViewModel,
        favorites,
        MockAssignTagUseCase(),
        MockTagLookup(),
        MockTagCacheRefresher(),
        _playbackSettings,
      );
      addTearDown(viewModel.dispose);

      viewModel.state = _loaded(_media('a'), isFavorite: false);
      await viewModel.toggleFavorite();

      expect(
        favorites.values.containsKey('a'),
        isTrue,
        reason:
            'full-screen toggle ON must persist even when the VM was recreated/disposed',
      );
    },
  );
}
