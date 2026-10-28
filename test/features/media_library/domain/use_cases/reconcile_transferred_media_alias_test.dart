import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/file_transfer_result.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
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
}
