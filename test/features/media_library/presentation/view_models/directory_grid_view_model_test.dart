import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/directory_access_grant.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/permission_service.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/data/data_sources/local_directory_data_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/remove_directory_use_case.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/clear_directories_use_case.dart';
import 'package:media_fast_view/features/media_library/presentation/view_models/directory_grid_view_model.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../helpers/in_memory_isar_stores.dart';

class InMemoryDirectoryRepository implements DirectoryRepository {
  InMemoryDirectoryRepository(
    this._directories, {
    this.failingPaths = const <String>{},
  });

  final List<DirectoryEntity> _directories;
  List<DirectoryEntity> get directories =>
      List<DirectoryEntity>.unmodifiable(_directories);
  final Set<String> failingPaths;
  final List<String> addAttempts = <String>[];
  int getDirectoriesCallCount = 0;

  @override
  Future<void> addDirectory(
    DirectoryEntity directory, {
    bool silent = false,
  }) async {
    addAttempts.add(directory.path);
    if (failingPaths.contains(directory.path)) {
      throw ArgumentError('Directory does not exist: ${directory.path}');
    }
    _directories.add(directory);
  }

  @override
  Future<void> clearAllDirectories() async {
    _directories.clear();
  }

  @override
  Future<void> refreshChangedLibraryRoots() async {}

  @override
  Future<List<DirectoryEntity>> filterDirectoriesByTags(
    List<String> tagIds,
  ) async {
    if (tagIds.isEmpty) {
      return getDirectories();
    }
    return _directories
        .where((dir) => dir.tagIds.any(tagIds.contains))
        .toList();
  }

  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    getDirectoriesCallCount += 1;
    return List<DirectoryEntity>.from(_directories);
  }

  @override
  Future<DirectoryEntity?> getDirectoryById(String id) async {
    try {
      return _directories.firstWhere((dir) => dir.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> removeDirectory(String id) async {
    _directories.removeWhere((dir) => dir.id == id);
  }

  @override
  Future<List<DirectoryEntity>> searchDirectories(String query) async {
    if (query.isEmpty) {
      return getDirectories();
    }
    final lower = query.toLowerCase();
    return _directories
        .where((dir) => dir.name.toLowerCase().contains(lower))
        .toList();
  }

  @override
  Future<void> updateDirectoryBookmark(
    String directoryId,
    String? bookmarkData,
  ) async {
    final index = _directories.indexWhere((dir) => dir.id == directoryId);
    if (index != -1) {
      _directories[index] = _directories[index].copyWith(
        bookmarkData: bookmarkData,
      );
    }
  }

  @override
  Future<void> updateDirectoryTags(
    String directoryId,
    List<String> tagIds,
  ) async {
    final index = _directories.indexWhere((dir) => dir.id == directoryId);
    if (index != -1) {
      _directories[index] = _directories[index].copyWith(tagIds: tagIds);
    }
  }

  @override
  Future<void> updateDirectoryMetadata(
    String directoryId, {
    String? path,
    String? name,
    String? bookmarkData,
  }) async {
    final index = _directories.indexWhere((dir) => dir.id == directoryId);
    if (index == -1) {
      return;
    }

    final existing = _directories[index];
    _directories[index] = existing.copyWith(
      path: path ?? existing.path,
      name: name ?? existing.name,
      bookmarkData: bookmarkData ?? existing.bookmarkData,
    );
  }

  @override
  Future<BatchUpdateResult> updateDirectoryTagsBatch(
    Map<String, List<String>> directoryTags,
  ) async {
    // Id-based like production: only known ids succeed, unknown ids fail with
    // a reason. (A first-N success list would silently credit the wrong rows
    // and drop failures, making partial-failure tests meaningless.)
    final successfulIds = <String>[];
    final failureReasons = <String, String>{};
    for (final entry in directoryTags.entries) {
      final index = _directories.indexWhere((dir) => dir.id == entry.key);
      if (index != -1) {
        _directories[index] = _directories[index].copyWith(
          tagIds: entry.value,
        );
        successfulIds.add(entry.key);
      } else {
        failureReasons[entry.key] = 'Unknown directory ${entry.key}';
      }
    }
    return BatchUpdateResult(
      successfulIds: successfulIds,
      failureReasons: failureReasons,
    );
  }
}

class InMemoryMediaRepository implements MediaRepository {
  InMemoryMediaRepository(this._media);

  final List<MediaEntity> _media;

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      return List<MediaEntity>.from(_media);
    }
    return _media.where((item) => item.tagIds.any(tagIds.contains)).toList();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) async {
    return (await filterMediaByTags(
      tagIds,
    )).where((item) => item.directoryId == directoryPath).toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) async {
    return _media.where((item) => item.directoryId == directoryId).toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    return getMediaForDirectory(directoryPath);
  }

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    return List<MediaEntity>.from(_media);
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async {
    final countsByDirectory = <String, DirectoryMediaCounts>{};

    for (final item in _media) {
      final previous =
          countsByDirectory[item.directoryId] ?? const DirectoryMediaCounts();
      countsByDirectory[item.directoryId] = DirectoryMediaCounts(
        totalMediaCount: previous.totalMediaCount + 1,
        taggedMediaCount:
            previous.taggedMediaCount + (item.tagIds.isNotEmpty ? 1 : 0),
      );
    }

    return countsByDirectory;
  }

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    try {
      return _media.firstWhere((item) => item.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {
    _media.removeWhere((item) => item.directoryId == directoryId);
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {
    final index = _media.indexWhere((item) => item.id == mediaId);
    if (index != -1) {
      _media[index] = _media[index].copyWith(tagIds: tagIds);
    }
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    final successfulIds = <String>[];
    for (final entry in mediaTags.entries) {
      final index = _media.indexWhere((item) => item.id == entry.key);
      if (index == -1) {
        continue;
      }
      _media[index] = _media[index].copyWith(tagIds: entry.value);
      successfulIds.add(entry.key);
    }
    return BatchUpdateResult(
      successfulIds: successfulIds,
      failureReasons: const <String, String>{},
    );
  }

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) async {
    final allowedIds = directoryIds.toSet();
    _media.removeWhere((item) => !allowedIds.contains(item.directoryId));
  }

  /// No filesystem in this fake, so nothing can be confirmed missing.
  @override
  Future<int> pruneMissingMedia() async => 0;

  /// No filesystem in this fake, so there is nothing to re-read.
  @override
  Future<int> rescanLibrary({
    void Function(int done, int total)? onProgress,
  }) async => 0;

  @override
  Future<void> clearAllMedia() async {
    _media.clear();
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {
    final mediaById = {for (final item in _media) item.id: item};
    for (final item in media) {
      mediaById[item.id] = item;
    }
    _media
      ..clear()
      ..addAll(mediaById.values);
  }
}

class InMemoryFavoritesRepository implements FavoritesRepository {
  final Map<String, FavoriteEntity> _favorites = <String, FavoriteEntity>{};

  String _key(String id, FavoriteItemType type) => '${type.name}::$id';

  @override
  Future<void> addFavorite(String mediaId) async {
    await addFavorites([
      FavoriteEntity(
        itemId: mediaId,
        itemType: FavoriteItemType.media,
        addedAt: DateTime.now(),
      ),
    ]);
  }

  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {
    for (final favorite in favorites) {
      _favorites[_key(favorite.itemId, favorite.itemType)] = favorite;
    }
  }

  @override
  Future<List<FavoriteEntity>> getFavorites() async {
    return _favorites.values.toList(growable: false);
  }

  @override
  Future<List<String>> getFavoriteMediaIds() async {
    return _favorites.values
        .where((fav) => fav.itemType == FavoriteItemType.media)
        .map((fav) => fav.itemId)
        .toList();
  }

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async {
    return _favorites.containsKey(_key(itemId, type));
  }

  @override
  Future<void> removeFavorite(String itemId) async {
    await removeFavorites([itemId]);
  }

  @override
  Future<void> removeFavorites(List<String> itemIds) async {
    final ids = itemIds.toSet();
    _favorites.removeWhere((key, value) => ids.contains(value.itemId));
  }

  @override
  Future<List<String>> getFavoriteDirectoryIds() async {
    return _favorites.values
        .where((fav) => fav.itemType == FavoriteItemType.directory)
        .map((fav) => fav.itemId)
        .toList();
  }
}

class FakeLocalDirectoryDataSource extends LocalDirectoryDataSource {
  FakeLocalDirectoryDataSource()
    : super(bookmarkService: BookmarkService.instance);

  @override
  Future<bool> validateDirectory(DirectoryEntity directory) async => true;
}

class FakePermissionService extends PermissionService {
  FakePermissionService({this.recoveryResult}) : super();

  final DirectoryRecoveryResult? recoveryResult;

  @override
  Future<DirectoryRecoveryResult?> recoverDirectoryAccess(
    String directoryPath,
  ) async {
    return recoveryResult;
  }
}

Future<ProviderContainer> _createDirectoryTestContainer({
  required InMemoryDirectoryRepository directoryRepository,
  required InMemoryMediaRepository mediaRepository,
  required InMemoryFavoritesRepository favoritesRepository,
  PermissionService? permissionService,
}) async {
  final container = ProviderContainer(
    overrides: [
      isarDatabaseProvider.overrideWithValue(FakeIsarDatabase()),
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
      localDirectoryDataSourceProvider.overrideWithValue(
        FakeLocalDirectoryDataSource(),
      ),
      permissionServiceProvider.overrideWithValue(
        permissionService ?? FakePermissionService(),
      ),
      directoryRepositoryProvider.overrideWith((ref) {
        return DirectoryRepositoryNotifier(directoryRepository);
      }),
      mediaRepositoryProvider.overrideWith((ref) {
        return MediaRepositoryNotifier(mediaRepository);
      }),
      favoritesRepositoryProvider.overrideWith((ref) {
        return FavoritesRepositoryNotifier(favoritesRepository);
      }),
    ],
  );

  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemoryDirectoryRepository directoryRepository;
  late InMemoryMediaRepository mediaRepository;
  late InMemoryFavoritesRepository favoritesRepository;

  setUp(() async {
    // Mock SharedPreferences platform channel; production GridColumnsNotifier
    // (read transitively by DirectoryGridViewModel) calls
    // SharedPreferences.getInstance() in its constructor and would otherwise
    // throw MissingPluginException in pure-Dart tests.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    directoryRepository = InMemoryDirectoryRepository([
      DirectoryEntity(
        id: '1',
        path: '/dir1',
        name: 'Directory 1',
        thumbnailPath: null,
        tagIds: const ['shared', 'tag1'],
        lastModified: DateTime(2024, 1, 1),
      ),
      DirectoryEntity(
        id: '2',
        path: '/dir2',
        name: 'Directory 2',
        thumbnailPath: null,
        tagIds: const ['shared', 'tag2'],
        lastModified: DateTime(2024, 1, 2),
      ),
      DirectoryEntity(
        id: '3',
        path: '/dir3',
        name: 'Directory 3',
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024, 1, 3),
      ),
    ]);
    mediaRepository = InMemoryMediaRepository([]);
    favoritesRepository = InMemoryFavoritesRepository();
  });

  test('toggleDirectorySelection toggles selection mode and IDs', () async {
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();

    viewModel.toggleDirectorySelection('1');

    final state = container.read(directoryViewModelProvider);
    expect(state, isA<DirectoryLoaded>());
    final loaded = state as DirectoryLoaded;
    expect(loaded.selectedDirectoryIds, {'1'});
    expect(loaded.isSelectionMode, isTrue);

    viewModel.toggleDirectorySelection('1');
    final cleared =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(cleared.selectedDirectoryIds, isEmpty);
    expect(cleared.isSelectionMode, isFalse);
  });

  test('addDirectories deduplicates paths and reloads once', () async {
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    final callsBeforeBatch = directoryRepository.getDirectoriesCallCount;

    final result = await viewModel.addDirectories(const <DirectoryAccessGrant>[
      DirectoryAccessGrant(path: '/new/first', bookmarkData: 'old'),
      DirectoryAccessGrant(path: '/new/second'),
      DirectoryAccessGrant(path: '/new/first', bookmarkData: 'new'),
      DirectoryAccessGrant(path: ''),
    ]);

    expect(result.successfulPaths, <String>['/new/first', '/new/second']);
    expect(result.failureReasonsByPath, isEmpty);
    expect(directoryRepository.addAttempts, <String>[
      '/new/first',
      '/new/second',
    ]);
    expect(
      directoryRepository.directories
          .firstWhere((directory) => directory.path == '/new/first')
          .bookmarkData,
      'new',
    );
    expect(directoryRepository.getDirectoriesCallCount, callsBeforeBatch + 1);
  });

  test('addDirectories keeps successes and reports failures', () async {
    directoryRepository = InMemoryDirectoryRepository(
      <DirectoryEntity>[],
      failingPaths: const <String>{'/missing'},
    );
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();

    final result = await viewModel.addDirectories(const <DirectoryAccessGrant>[
      DirectoryAccessGrant(path: '/available'),
      DirectoryAccessGrant(path: '/missing'),
    ]);

    expect(result.successfulPaths, <String>['/available']);
    expect(result.failureReasonsByPath.keys, <String>['/missing']);
    expect(result.failureReasonsByPath['/missing'], contains('/missing'));
    final state = container.read(directoryViewModelProvider);
    expect(state, isA<DirectoryLoaded>());
    expect((state as DirectoryLoaded).directories.single.path, '/available');
  });

  test('bookmark recovery updates access without replacing metadata', () async {
    directoryRepository = InMemoryDirectoryRepository([
      DirectoryEntity(
        id: 'recover-me',
        path: '/old/path',
        name: 'Old name',
        thumbnailPath: '/cached/cover.jpg',
        tagIds: const <String>['favorite-tag'],
        lastModified: DateTime(2024, 1, 1),
        bookmarkData: 'legacy-bookmark',
      ),
    ]);
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      permissionService: FakePermissionService(
        recoveryResult: const DirectoryRecoveryResult(
          directoryPath: '/new/path',
          bookmarkData: 'fresh-bookmark',
        ),
      ),
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    await viewModel.recoverDirectoryBookmark('recover-me', '/old/path');

    expect(directoryRepository.directories, hasLength(1));
    final recovered = directoryRepository.directories.single;
    expect(recovered.path, '/new/path');
    expect(recovered.name, 'path');
    expect(recovered.bookmarkData, 'fresh-bookmark');
    expect(recovered.tagIds, const <String>['favorite-tag']);
    expect(recovered.thumbnailPath, '/cached/cover.jpg');
  });

  test('selectDirectoryRange supports append mode', () async {
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();

    viewModel.selectDirectoryRange(const ['1', '2']);
    DirectoryLoaded state =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(state.selectedDirectoryIds, {'1', '2'});
    expect(state.isSelectionMode, isTrue);

    viewModel.selectDirectoryRange(const ['3'], append: true);
    state = container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(state.selectedDirectoryIds, {'1', '2', '3'});
  });

  test('clearDirectorySelection resets providers', () async {
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    viewModel.selectDirectoryRange(const ['1', '2']);

    viewModel.clearDirectorySelection();

    final state = container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(state.selectedDirectoryIds, isEmpty);
    expect(state.isSelectionMode, isFalse);
    expect(container.read(selectedDirectoryIdsProvider), isEmpty);
    expect(container.read(directorySelectionModeProvider), isFalse);
    expect(container.read(selectedDirectoryCountProvider), 0);
  });

  test(
    'commonTagIdsForSelection returns tags shared across selected directories',
    () async {
      final container = await _createDirectoryTestContainer(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
      );
      addTearDown(container.dispose);

      final viewModel = container.read(directoryViewModelProvider.notifier);
      await viewModel.loadDirectories();
      viewModel.selectDirectoryRange(const ['1', '2']);

      final commonTags = viewModel.commonTagIdsForSelection();
      expect(commonTags, ['shared']);
    },
  );

  test(
    'applyTagsToSelection updates repositories and state for selection',
    () async {
      final container = await _createDirectoryTestContainer(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
      );
      addTearDown(container.dispose);

      final viewModel = container.read(directoryViewModelProvider.notifier);
      await viewModel.loadDirectories();
      viewModel.selectDirectoryRange(const ['1', '3']);

      await viewModel.applyTagsToSelection(const ['bulk', 'bulk']);

      final repoDirectories = await directoryRepository.getDirectories();
      expect(repoDirectories.firstWhere((dir) => dir.id == '1').tagIds, [
        'bulk',
      ]);
      expect(repoDirectories.firstWhere((dir) => dir.id == '3').tagIds, [
        'bulk',
      ]);

      final state = container.read(directoryViewModelProvider);
      expect(state, isA<DirectoryLoaded>());
      final loaded = state as DirectoryLoaded;
      expect(loaded.selectedDirectoryIds, {'1', '3'});
      expect(loaded.directories.firstWhere((dir) => dir.id == '1').tagIds, [
        'bulk',
      ]);
      // The success list is id-based: the second selected directory is
      // updated in state too, not whatever row happens to sit second.
      expect(loaded.directories.firstWhere((dir) => dir.id == '3').tagIds, [
        'bulk',
      ]);
      expect(loaded.directories.firstWhere((dir) => dir.id == '2').tagIds, [
        'shared',
        'tag2',
      ]);
    },
  );

  test(
    'updateDirectoryTagsBatch reports id-based successes and failures',
    () async {
      final result = await directoryRepository.updateDirectoryTagsBatch({
        '1': const ['x'],
        'missing': const ['y'],
      });

      expect(result.successfulIds, ['1']);
      expect(result.failureReasons.keys, ['missing']);
      final repoDirectories = await directoryRepository.getDirectories();
      expect(repoDirectories.firstWhere((dir) => dir.id == '1').tagIds, ['x']);
    },
  );

  test(
    'loadDirectories enriches directories with cached media counts',
    () async {
      mediaRepository = InMemoryMediaRepository([
        MediaEntity(
          id: 'media-1',
          path: '/dir1/a.jpg',
          name: 'a.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const ['tag-1'],
          directoryId: '1',
        ),
        MediaEntity(
          id: 'media-2',
          path: '/dir1/b.jpg',
          name: 'b.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const <String>[],
          directoryId: '1',
        ),
        MediaEntity(
          id: 'media-3',
          path: '/dir2/c.jpg',
          name: 'c.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const ['tag-2'],
          directoryId: '2',
        ),
      ]);

      final container = await _createDirectoryTestContainer(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
      );
      addTearDown(container.dispose);

      final viewModel = container.read(directoryViewModelProvider.notifier);
      await viewModel.loadDirectories();

      final state =
          container.read(directoryViewModelProvider) as DirectoryLoaded;
      final directoryOne = state.directories.firstWhere((dir) => dir.id == '1');
      final directoryTwo = state.directories.firstWhere((dir) => dir.id == '2');
      final directoryThree = state.directories.firstWhere(
        (dir) => dir.id == '3',
      );

      expect(directoryOne.mediaCounts.totalMediaCount, 2);
      expect(directoryOne.mediaCounts.taggedMediaCount, 1);
      expect(directoryTwo.mediaCounts.totalMediaCount, 1);
      expect(directoryTwo.mediaCounts.taggedMediaCount, 1);
      expect(directoryThree.mediaCounts.totalMediaCount, 0);
      expect(directoryThree.mediaCounts.taggedMediaCount, 0);
    },
  );

  test(
    'changeSortOption sorts directories by tagged percentage in both directions',
    () async {
      directoryRepository = InMemoryDirectoryRepository([
        DirectoryEntity(
          id: '1',
          path: '/alpha',
          name: 'Alpha',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime(2024, 1, 1),
        ),
        DirectoryEntity(
          id: '2',
          path: '/beta',
          name: 'Beta',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime(2024, 1, 2),
        ),
        DirectoryEntity(
          id: '3',
          path: '/gamma',
          name: 'Gamma',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime(2024, 1, 3),
        ),
        DirectoryEntity(
          id: '4',
          path: '/empty',
          name: 'Empty',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime(2024, 1, 4),
        ),
        DirectoryEntity(
          id: '5',
          path: '/aardvark',
          name: 'Aardvark',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime(2024, 1, 5),
        ),
        DirectoryEntity(
          id: '6',
          path: '/sparse',
          name: 'Sparse',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime(2024, 1, 6),
        ),
      ]);

      List<MediaEntity> createMediaForDirectory({
        required String directoryId,
        required int taggedCount,
        required int totalCount,
      }) {
        return List<MediaEntity>.generate(totalCount, (index) {
          final isTagged = index < taggedCount;
          return MediaEntity(
            id: '$directoryId-media-$index',
            path: '/$directoryId/$index.jpg',
            name: '$index.jpg',
            type: MediaType.image,
            size: 100,
            lastModified: DateTime(2024, 1, 1),
            tagIds: isTagged ? ['tag-$directoryId'] : const <String>[],
            directoryId: directoryId,
          );
        });
      }

      mediaRepository = InMemoryMediaRepository([
        ...createMediaForDirectory(
          directoryId: '1',
          taggedCount: 1,
          totalCount: 2,
        ),
        ...createMediaForDirectory(
          directoryId: '2',
          taggedCount: 2,
          totalCount: 4,
        ),
        ...createMediaForDirectory(
          directoryId: '3',
          taggedCount: 3,
          totalCount: 4,
        ),
        ...createMediaForDirectory(
          directoryId: '5',
          taggedCount: 1,
          totalCount: 2,
        ),
        ...createMediaForDirectory(
          directoryId: '6',
          taggedCount: 4,
          totalCount: 10,
        ),
      ]);

      final container = await _createDirectoryTestContainer(
        directoryRepository: directoryRepository,
        mediaRepository: mediaRepository,
        favoritesRepository: favoritesRepository,
      );
      addTearDown(container.dispose);

      final viewModel = container.read(directoryViewModelProvider.notifier);
      await viewModel.loadDirectories();

      viewModel.changeSortOption(
        DirectorySortOption.taggedPercentageDescending,
      );

      final descendingState =
          container.read(directoryViewModelProvider) as DirectoryLoaded;
      expect(
        descendingState.directories.map((directory) => directory.name).toList(),
        ['Gamma', 'Beta', 'Aardvark', 'Alpha', 'Sparse', 'Empty'],
      );
      expect(
        descendingState.sortOption,
        DirectorySortOption.taggedPercentageDescending,
      );

      final emptyDirectory = descendingState.directories.last;
      expect(emptyDirectory.name, 'Empty');
      expect(emptyDirectory.mediaCounts.totalMediaCount, 0);
      expect(emptyDirectory.mediaCounts.taggedMediaCount, 0);

      viewModel.changeSortOption(DirectorySortOption.taggedPercentageAscending);

      final ascendingState =
          container.read(directoryViewModelProvider) as DirectoryLoaded;
      expect(
        ascendingState.directories.map((directory) => directory.name).toList(),
        ['Empty', 'Sparse', 'Aardvark', 'Alpha', 'Beta', 'Gamma'],
      );
      expect(
        ascendingState.sortOption,
        DirectorySortOption.taggedPercentageAscending,
      );
    },
  );

  test('removeDirectory patches locally without a catalog reload', () async {
    final container = await _createCountingContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      dataSource: FakeLocalDirectoryDataSource(),
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    final callsBeforeRemove = directoryRepository.getDirectoriesCallCount;
    viewModel.selectDirectoryRange(const ['1', '2']);
    expect(viewModel.selectedDirectoryIds, {'1', '2'});

    await viewModel.removeDirectory('1');

    expect(
      directoryRepository.getDirectoriesCallCount,
      callsBeforeRemove,
      reason: 'incremental removal must not refetch the catalog',
    );
    final state = container.read(directoryViewModelProvider);
    expect(state, isA<DirectoryLoaded>());
    final loaded = state as DirectoryLoaded;
    expect(loaded.directories.map((dir) => dir.id), isNot(contains('1')));
    expect(loaded.directories, hasLength(2));
    // Selection is pruned to surviving ids without clearing the rest.
    expect(loaded.selectedDirectoryIds, {'2'});
    expect(loaded.isSelectionMode, isTrue);
    expect(container.read(selectedDirectoryIdsProvider), {'2'});
  });

  test('removeDirectory of an unknown id is a no-op retaining state', () async {
    final container = await _createCountingContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      dataSource: FakeLocalDirectoryDataSource(),
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    viewModel.selectDirectoryRange(const ['1']);
    final before =
        container.read(directoryViewModelProvider) as DirectoryLoaded;

    await viewModel.removeDirectory('missing-id');

    final after =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(after.directories.map((dir) => dir.id).toList(), [
      '1',
      '2',
      '3',
    ]);
    expect(after.selectedDirectoryIds, {'1'});
    expect(identical(before.directories, after.directories), isTrue);
  });

  test('selection-only updates retain projection list identity', () async {
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    final before =
        container.read(directoryViewModelProvider) as DirectoryLoaded;

    viewModel.toggleDirectorySelection('1');
    final selected =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(selected.selectedDirectoryIds, {'1'});
    expect(identical(before.directories, selected.directories), isTrue);

    viewModel.clearDirectorySelection();
    final cleared =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(cleared.selectedDirectoryIds, isEmpty);
    expect(identical(selected.directories, cleared.directories), isTrue);

    // Re-emitting the same filter keeps the projection instance.
    viewModel.searchDirectories('');
    final searched =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(identical(cleared.directories, searched.directories), isTrue);
  });

  test('sort change rebuilds order but retains selection identity', () async {
    final container = await _createDirectoryTestContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    viewModel.selectDirectoryRange(const ['1']);
    final before =
        container.read(directoryViewModelProvider) as DirectoryLoaded;

    viewModel.changeSortOption(DirectorySortOption.nameDescending);
    final after =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(after.directories.map((dir) => dir.id).toList(), ['3', '2', '1']);
    expect(identical(before.directories, after.directories), isFalse);
    expect(after.selectedDirectoryIds, {'1'});
    expect(
      identical(before.selectedDirectoryIds, after.selectedDirectoryIds),
      isTrue,
    );
  });

  test('clearDirectories patches locally without a catalog reload', () async {
    final container = await _createCountingContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      dataSource: FakeLocalDirectoryDataSource(),
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    final callsBeforeClear = directoryRepository.getDirectoriesCallCount;

    await viewModel.clearDirectories();

    expect(
      directoryRepository.getDirectoriesCallCount,
      callsBeforeClear,
      reason: 'clear must patch locally instead of refetching',
    );
    expect(
      container.read(directoryViewModelProvider),
      isA<DirectoryEmpty>(),
    );
  });

  test('addDirectories validates only new paths and reuses counts', () async {
    final countingDataSource = _CountingDataSource();
    final container = await _createCountingContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      dataSource: countingDataSource,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    // The constructor also triggers a load; measure deltas from here.
    final validationsAfterLoad = countingDataSource.validateCalls;
    final callsAfterLoad = directoryRepository.getDirectoriesCallCount;

    final result = await viewModel.addDirectories(const [
      DirectoryAccessGrant(path: '/new/dir'),
    ]);

    expect(result.successfulPaths, ['/new/dir']);
    expect(result.failureReasonsByPath, isEmpty);
    // One incremental catalog fetch, not a full reload cascade.
    expect(
      directoryRepository.getDirectoriesCallCount,
      callsAfterLoad + 1,
    );
    // Only the new path pays for validation; cached partitions are reused.
    expect(
      countingDataSource.validateCalls,
      validationsAfterLoad + 1,
    );
    final state =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(state.directories, hasLength(4));
    final added = state.directories.firstWhere(
      (dir) => dir.path == '/new/dir',
    );
    expect(added.mediaCounts.totalMediaCount, 0);
    expect(added.mediaCounts.taggedMediaCount, 0);
  });

  test('stale full-refresh requests do not clobber newer state', () async {
    final gatedDataSource = _GatedDataSource(blockFirst: 3);
    final container = await _createCountingContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      dataSource: gatedDataSource,
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    expect(
      (container.read(directoryViewModelProvider) as DirectoryLoaded)
          .directories,
      hasLength(3),
    );

    // First refresh blocks inside validation; the repo mutates meanwhile.
    final staleLoad = viewModel.loadDirectories();
    await gatedDataSource.waitForBlocked(3);
    directoryRepository.addForTest(
      DirectoryEntity(
        id: '4',
        path: '/dir4',
        name: 'Directory 4',
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024, 1, 4),
      ),
    );
    await viewModel.loadDirectories();
    expect(
      (container.read(directoryViewModelProvider) as DirectoryLoaded)
          .directories
          .map((dir) => dir.id),
      contains('4'),
    );

    // The stale request resumes last but must be discarded.
    gatedDataSource.release();
    await staleLoad;
    final finalState =
        container.read(directoryViewModelProvider) as DirectoryLoaded;
    expect(finalState.directories.map((dir) => dir.id), contains('4'));
    expect(finalState.directories, hasLength(4));
  });

  test('permission recovery revalidates only the recovered path', () async {
    final gatedAccess = _AccessControlledDataSource(
      inaccessiblePaths: {'/dir2'},
    );
    directoryRepository = InMemoryDirectoryRepository([
      DirectoryEntity(
        id: '1',
        path: '/dir1',
        name: 'Directory 1',
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024, 1, 1),
      ),
      DirectoryEntity(
        id: '2',
        path: '/dir2',
        name: 'Directory 2',
        thumbnailPath: null,
        tagIds: const [],
        lastModified: DateTime(2024, 1, 2),
      ),
    ]);
    final container = await _createCountingContainer(
      directoryRepository: directoryRepository,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      dataSource: gatedAccess,
      permissionService: FakePermissionService(
        recoveryResult: const DirectoryRecoveryResult(
          directoryPath: '/dir2-recovered',
          bookmarkData: 'fresh-bookmark',
        ),
      ),
    );
    addTearDown(container.dispose);

    final viewModel = container.read(directoryViewModelProvider.notifier);
    await viewModel.loadDirectories();
    expect(
      container.read(directoryViewModelProvider),
      isA<DirectoryPermissionRevoked>(),
    );
    final callsAfterLoad = gatedAccess.validateCalls;

    await viewModel.recoverDirectoryBookmark('2', '/dir2');

    final state = container.read(directoryViewModelProvider);
    expect(state, isA<DirectoryLoaded>());
    final loaded = state as DirectoryLoaded;
    expect(
      loaded.directories.map((dir) => dir.path),
      contains('/dir2-recovered'),
    );
    // Only the recovered (changed) path is revalidated; /dir1 is reused.
    expect(gatedAccess.validateCalls, callsAfterLoad + 1);
  });

  test('classification bounds validation concurrency', () async {
    final tracking = _ConcurrencyTrackingDataSource();
    final many = InMemoryDirectoryRepository([
      for (var i = 0; i < 20; i++)
        DirectoryEntity(
          id: 'dir-$i',
          path: '/many-$i',
          name: 'Many $i',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime(2024, 1, 1),
        ),
    ]);
    final container = await _createCountingContainer(
      directoryRepository: many,
      mediaRepository: mediaRepository,
      favoritesRepository: favoritesRepository,
      dataSource: tracking,
    );
    addTearDown(container.dispose);

    DirectoryState state = container.read(directoryViewModelProvider);
    for (var i = 0; i < 200 && state is! DirectoryLoaded; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      state = container.read(directoryViewModelProvider);
    }
    expect(state, isA<DirectoryLoaded>());
    // Same outcome as an unbounded run: every directory validated accessible.
    expect(
      (state as DirectoryLoaded).directories.map((dir) => dir.id).toSet(),
      <String>{for (var i = 0; i < 20; i++) 'dir-$i'},
    );
    // ...but never more than one bounded batch in flight at once.
    expect(tracking.validateCalls, 20);
    expect(
      tracking.maxObserved,
      lessThanOrEqualTo(DirectoryViewModel.validationConcurrency),
    );
  });
}

class _CountingDataSource extends FakeLocalDirectoryDataSource {
  int validateCalls = 0;

  @override
  Future<bool> validateDirectory(DirectoryEntity directory) async {
    validateCalls++;
    return super.validateDirectory(directory);
  }
}

/// Records peak concurrent validations to prove classification is bounded.
class _ConcurrencyTrackingDataSource extends FakeLocalDirectoryDataSource {
  int validateCalls = 0;
  int _inFlight = 0;
  int maxObserved = 0;

  @override
  Future<bool> validateDirectory(DirectoryEntity directory) async {
    validateCalls++;
    _inFlight++;
    if (_inFlight > maxObserved) {
      maxObserved = _inFlight;
    }
    try {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return true;
    } finally {
      _inFlight--;
    }
  }
}

class _AccessControlledDataSource extends FakeLocalDirectoryDataSource {
  _AccessControlledDataSource({required this.inaccessiblePaths});

  final Set<String> inaccessiblePaths;
  int validateCalls = 0;

  @override
  Future<bool> validateDirectory(DirectoryEntity directory) async {
    validateCalls++;
    if (inaccessiblePaths.contains(directory.path)) {
      return false;
    }
    return true;
  }
}

class _GatedDataSource extends FakeLocalDirectoryDataSource {
  _GatedDataSource({required this.blockFirst});

  final int blockFirst;
  int _seen = 0;
  int _blocked = 0;
  final Completer<void> _gate = Completer<void>();

  Future<void> waitForBlocked(int count) async {
    for (var i = 0; i < 1000 && _blocked < count; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    assert(_blocked >= count, 'timed out waiting for blocked validations');
  }

  void release() {
    if (!_gate.isCompleted) {
      _gate.complete();
    }
  }

  @override
  Future<bool> validateDirectory(DirectoryEntity directory) async {
    _seen++;
    if (_seen <= blockFirst) {
      _blocked++;
      await _gate.future;
    }
    return true;
  }
}

Future<ProviderContainer> _createCountingContainer({
  required InMemoryDirectoryRepository directoryRepository,
  required InMemoryMediaRepository mediaRepository,
  required InMemoryFavoritesRepository favoritesRepository,
  required FakeLocalDirectoryDataSource dataSource,
  PermissionService? permissionService,
}) async {
  final container = ProviderContainer(
    overrides: [
      isarDatabaseProvider.overrideWithValue(FakeIsarDatabase()),
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
      localDirectoryDataSourceProvider.overrideWithValue(dataSource),
      permissionServiceProvider.overrideWithValue(
        permissionService ?? FakePermissionService(),
      ),
      directoryRepositoryProvider.overrideWith((ref) {
        return DirectoryRepositoryNotifier(directoryRepository);
      }),
      mediaRepositoryProvider.overrideWith((ref) {
        return MediaRepositoryNotifier(mediaRepository);
      }),
      favoritesRepositoryProvider.overrideWith((ref) {
        return FavoritesRepositoryNotifier(favoritesRepository);
      }),
      // Infra-free use cases: the real cascade against the same fakes,
      // without Isar scope/cover lookups that need platform channels.
      removeDirectoryUseCaseProvider.overrideWith(
        (ref) => RemoveDirectoryUseCase(
          directoryRepository,
          mediaRepository,
          favoritesRepository,
        ),
      ),
      clearDirectoriesUseCaseProvider.overrideWith(
        (ref) => ClearDirectoriesUseCase(directoryRepository),
      ),
    ],
  );
  final keepAlive = container.listen(directoryViewModelProvider, (_, _) {});
  addTearDown(keepAlive.close);

  return container;
}

extension _TestDirectoryRepositoryAdd on InMemoryDirectoryRepository {
  void addForTest(DirectoryEntity directory) {
    _directories.add(directory);
  }
}
