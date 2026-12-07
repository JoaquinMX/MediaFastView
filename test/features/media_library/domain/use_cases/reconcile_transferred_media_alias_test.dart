import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/file_transfer_result.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/reconcile_transferred_media_use_case.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';
import 'package:media_fast_view/shared/utils/media_id_utils.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

class _NoopBookmarkService implements BookmarkService {
  @override
  Future<String> startAccessingBookmark(String bookmarkData) async =>
      '/destination-scope';

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedFavoritesRepository implements FavoritesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedDirectoryRepository implements DirectoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NullDirectoryRepository implements DirectoryRepository {
  @override
  Future<DirectoryEntity?> getDirectoryById(String id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyFavoritesRepository implements FavoritesRepository {
  @override
  Future<List<FavoriteEntity>> getFavorites() async => const <FavoriteEntity>[];

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async => false;

  @override
  Future<void> addFavorites(List<FavoriteEntity> newFavorites) async {}

  @override
  Future<void> removeFavorite(String itemId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'reconciles picker and receipt aliases to the persisted root spelling',
    () async {
      final InMemoryMediaCollectionStore mediaStore =
          InMemoryMediaCollectionStore();
      final InMemoryDirectoryCollectionStore directoryStore =
          InMemoryDirectoryCollectionStore();
      final IsarMediaDataSource mediaDataSource = IsarMediaDataSource(
        FakeIsarDatabase(),
        profileId: 'profile-a',
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => InMemoryTagCollectionStore(),
      );
      final DateTime modified = DateTime.utc(2026, 1, 1);
      const String sourcePath = '/source/people-one.jpg';
      const String storedRoot = '/private/tmp/collections-qa/destination';
      const String pickerAlias = '/tmp/collections-qa/destination';
      const String receiptAlias =
          '/private/tmp/collections-qa/destination/people-one.jpg';
      const String sourceDirectory = '/source';
      const int size = 100;
      final String sourceId = generateMediaIdFromMetadata(
        size: size,
        lastModified: modified,
        fileName: 'people-one.jpg',
      );
      final MediaEntity source = MediaEntity(
        id: sourceId,
        path: sourcePath,
        name: 'people-one.jpg',
        type: MediaType.image,
        size: size,
        lastModified: modified,
        tagIds: const <String>['tag-a'],
        directoryId: generateDirectoryId(sourceDirectory),
      );
      await directoryStore.put(
        DirectoryModel(
          id: generateDirectoryId(storedRoot),
          path: storedRoot,
          name: 'destination',
          profileIds: const <String>['profile-a'],
          lastModified: modified,
        ).toCollection(),
      );
      await mediaDataSource.upsertMedia(<MediaModel>[
        MediaModel(
          id: source.id,
          path: source.path,
          name: source.name,
          type: source.type,
          size: source.size,
          lastModified: source.lastModified,
          tagIds: source.tagIds,
          directoryId: source.directoryId,
        ),
      ]);

      final List<String> resolvedDirectories = <String>[];
      final ReconcileTransferredMediaUseCase reconcile =
          ReconcileTransferredMediaUseCase(
            mediaDataSource,
            _UnusedFavoritesRepository(),
            _UnusedDirectoryRepository(),
            _NoopBookmarkService(),
            resolveDestinationDirectory: (path, bookmarkData) async {
              expect(bookmarkData, 'destination-bookmark');
              resolvedDirectories.add(path);
              return switch (path) {
                pickerAlias ||
                '/private/tmp/collections-qa/destination' => storedRoot,
                _ => null,
              };
            },
          );

      final ReconciledTransfer result = await reconcile(
        source: source,
        transfer: FileTransferResult(
          sourcePath: sourcePath,
          destinationPath: receiptAlias,
          renamed: false,
          sameVolume: true,
          size: size,
          lastModified: modified,
          isDirectory: false,
        ),
        destinationDirectoryPath: pickerAlias,
        destinationBookmarkData: 'destination-bookmark',
        mode: TransferMode.move,
      );

      expect(resolvedDirectories, <String>[
        pickerAlias,
        '/private/tmp/collections-qa/destination',
      ]);
      expect(result.media.path, '$storedRoot/people-one.jpg');
      expect(result.media.directoryId, generateDirectoryId(storedRoot));
      final MediaModel? reconciled = (await mediaStore.getByMediaId(
        source.id,
      ))?.toModel();
      expect(reconciled?.path, '$storedRoot/people-one.jpg');
      expect(reconciled?.directoryId, generateDirectoryId(storedRoot));
      expect(reconciled?.tagIds, <String>['tag-a']);
    },
  );

  test(
    'reconciles a moved directory through picker and receipt aliases',
    () async {
      final InMemoryMediaCollectionStore mediaStore =
          InMemoryMediaCollectionStore();
      final InMemoryDirectoryCollectionStore directoryStore =
          InMemoryDirectoryCollectionStore();
      final IsarMediaDataSource mediaDataSource = IsarMediaDataSource(
        FakeIsarDatabase(),
        profileId: 'profile-a',
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => InMemoryTagCollectionStore(),
      );
      final DateTime modified = DateTime.utc(2026, 1, 1);
      const String sourceFolder = '/source/Album';
      const String storedRoot = '/private/tmp/collections-qa/destination';
      const String pickerAlias = '/tmp/collections-qa/destination';
      const String storedAlbum = '$storedRoot/Album';
      const int size = 100;
      await directoryStore.put(
        DirectoryModel(
          id: generateDirectoryId(storedRoot),
          path: storedRoot,
          name: 'destination',
          profileIds: const <String>['profile-a'],
          lastModified: modified,
        ).toCollection(),
      );
      final MediaEntity folder = MediaEntity(
        id: generateMediaIdFromPath(sourceFolder),
        path: sourceFolder,
        name: 'Album',
        type: MediaType.directory,
        size: 0,
        lastModified: modified,
        tagIds: const <String>['album-tag'],
        directoryId: generateDirectoryId('/source'),
      );
      const String childName = 'photo.jpg';
      final String childId = generateMediaIdFromMetadata(
        size: size,
        lastModified: modified,
        fileName: childName,
      );
      await mediaDataSource.upsertMedia(<MediaModel>[
        MediaModel(
          id: folder.id,
          path: folder.path,
          name: folder.name,
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: folder.tagIds,
          directoryId: folder.directoryId,
        ),
        MediaModel(
          id: childId,
          path: '$sourceFolder/$childName',
          name: childName,
          type: MediaType.image,
          size: size,
          lastModified: modified,
          tagIds: const <String>['tag-a'],
          directoryId: generateDirectoryId(sourceFolder),
        ),
      ]);

      final List<String> resolvedDirectories = <String>[];
      final ReconcileTransferredMediaUseCase directoryReconcile =
          ReconcileTransferredMediaUseCase(
            mediaDataSource,
            _EmptyFavoritesRepository(),
            _NullDirectoryRepository(),
            _NoopBookmarkService(),
            resolveDestinationDirectory: (path, bookmarkData) async {
              resolvedDirectories.add(path);
              return switch (path) {
                pickerAlias ||
                '/private/tmp/collections-qa/destination' => storedRoot,
                _ => null,
              };
            },
          );

      final ReconciledTransfer result = await directoryReconcile(
        source: folder,
        transfer: FileTransferResult(
          sourcePath: sourceFolder,
          destinationPath: '/private/tmp/collections-qa/destination/Album',
          renamed: false,
          sameVolume: true,
          size: 0,
          lastModified: modified,
          isDirectory: true,
        ),
        destinationDirectoryPath: pickerAlias,
        destinationBookmarkData: 'destination-bookmark',
        mode: TransferMode.move,
      );

      expect(result.media.path, storedAlbum);
      expect(result.media.directoryId, generateDirectoryId(storedRoot));
      final MediaModel? movedChild = (await mediaStore.getByMediaId(
        childId,
      ))?.toModel();
      expect(movedChild?.path, '$storedAlbum/$childName');
      expect(movedChild?.tagIds, <String>['tag-a']);
      expect(resolvedDirectories, contains(pickerAlias));
    },
  );
}
