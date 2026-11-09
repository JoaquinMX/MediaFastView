import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/error/app_error.dart';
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
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';
import 'package:media_fast_view/shared/utils/media_id_utils.dart';
import 'package:path/path.dart' as p;

import '../../../../helpers/in_memory_isar_stores.dart';

/// A bookmark service that never touches the platform channel. The reconciler
/// only uses it to bracket its filesystem reads in security-scoped access, which
/// is a no-op in tests.
class _NoopBookmarkService implements BookmarkService {
  @override
  Future<String> startAccessingBookmark(String bookmarkData) async => '/scope';

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFavoritesRepository implements FavoritesRepository {
  final List<FavoriteEntity> favorites = <FavoriteEntity>[];

  @override
  Future<List<FavoriteEntity>> getFavorites() async => List.of(favorites);

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async {
    return favorites.any((f) => f.itemId == itemId && f.itemType == type);
  }

  @override
  Future<void> addFavorites(List<FavoriteEntity> newFavorites) async {
    favorites.addAll(newFavorites);
  }

  @override
  Future<void> removeFavorite(String itemId) async {
    favorites.removeWhere((f) => f.itemId == itemId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDirectoryRepository implements DirectoryRepository {
  final Map<String, DirectoryEntity> directories = <String, DirectoryEntity>{};
  final List<({String id, String? path, String? name})> metadataUpdates = [];

  @override
  Future<DirectoryEntity?> getDirectoryById(String id) async => directories[id];

  @override
  Future<void> updateDirectoryMetadata(
    String directoryId, {
    String? path,
    String? name,
    String? bookmarkData,
  }) async {
    metadataUpdates.add((id: directoryId, path: path, name: name));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Counts media-store transactions so tests can assert one
/// [IsarMediaDataSource.replaceMediaBatch] per page without replacing the
/// batching algorithm itself.
class _TxnCountingMediaStore extends InMemoryMediaCollectionStore {
  int writeTxns = 0;

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    writeTxns++;
    return super.writeTxn(action);
  }
}

class _CountingFavoritesRepository extends _FakeFavoritesRepository {
  int getFavoritesCalls = 0;

  @override
  Future<List<FavoriteEntity>> getFavorites() async {
    getFavoritesCalls++;
    return super.getFavorites();
  }
}

/// Fails `addFavorites` for selected new ids so per-remap isolation is
/// observable through the real reconciler.
class _FailingFavoritesRepository extends _CountingFavoritesRepository {
  _FailingFavoritesRepository({this.failAdds = const <String>{}});

  final Set<String> failAdds;

  @override
  Future<void> addFavorites(List<FavoriteEntity> newFavorites) async {
    for (final favorite in newFavorites) {
      if (failAdds.contains(favorite.itemId)) {
        throw Exception('add failed for ${favorite.itemId}');
      }
    }
    return super.addFavorites(newFavorites);
  }
}

class _RecordingBookmarkService implements BookmarkService {
  int starts = 0;
  int stops = 0;

  @override
  Future<String> startAccessingBookmark(String bookmarkData) async {
    starts++;
    return '/scope';
  }

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {
    stops++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A bookmark service whose scope can never be opened. The reconciler must
/// abort the transfer instead of reconciling rows against unscoped stats.
class _ThrowingBookmarkService implements BookmarkService {
  @override
  Future<String> startAccessingBookmark(String bookmarkData) async {
    throw Exception('scoped resource unavailable');
  }

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A favorites repository whose snapshot read always fails. The transfer
/// itself must still succeed (with tags), leaving an empty snapshot behind.
class _ThrowingFavoritesRepository extends _FakeFavoritesRepository {
  @override
  Future<List<FavoriteEntity>> getFavorites() async {
    throw Exception('favorites unavailable');
  }
}

/// Fails one media-store transaction so a mid-loop reconcile failure is
/// observable through the real data source. Set [failOnWriteTxn] to the
/// 1-based write-transaction index that should throw, or -1 to disable.
class _FailingTxnMediaStore extends _TxnCountingMediaStore {
  int failOnWriteTxn = -1;

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    // _TxnCountingMediaStore.writeTxn counts on delegation; account for the
    // injected failure here so the count stays exact.
    if (writeTxns + 1 == failOnWriteTxn) {
      writeTxns++;
      throw Exception('injected page-write failure');
    }
    return super.writeTxn(action);
  }
}

/// Minimal [FileStat] stand-in for stats the test invents.
class _TestStat implements FileStat {
  const _TestStat(this.size, this.modified);

  @override
  final int size;

  @override
  final DateTime modified;

  @override
  DateTime get accessed => modified;

  @override
  DateTime get changed => modified;

  @override
  int get mode => 0;

  @override
  String modeString() => '';

  @override
  FileSystemEntityType get type => FileSystemEntityType.file;
}

/// Modification time invented stats report in P5 tests.
final _landedAt = DateTime.utc(2025, 3, 3);

void main() {
  late InMemoryMediaCollectionStore mediaStore;
  late IsarMediaDataSource mediaDataSource;
  late _FakeFavoritesRepository favorites;
  late _FakeDirectoryRepository directories;
  late ReconcileTransferredMediaUseCase reconcile;

  late InMemoryDirectoryCollectionStore directoryStore;

  setUp(() async {
    mediaStore = InMemoryMediaCollectionStore();
    directoryStore = InMemoryDirectoryCollectionStore();
    mediaDataSource = IsarMediaDataSource(
      FakeIsarDatabase(),
      profileId: 'profile-1',
      mediaStoreBuilder: (_) => mediaStore,
      directoryStoreBuilder: (_) => directoryStore,
      tagStoreBuilder: (_) => InMemoryTagCollectionStore(),
    );

    // Media is visible to a profile through the directory that contains it, so
    // both ends of a transfer have to be directories the profile actually owns.
    for (final path in <String>['/library/Photos', '/library/Trips']) {
      await directoryStore.put(
        DirectoryModel(
          id: generateDirectoryId(path),
          path: path,
          name: path.split('/').last,
          profileIds: const <String>['profile-1'],
          lastModified: DateTime.utc(2024, 1, 1),
        ).toCollection(),
      );
    }
    favorites = _FakeFavoritesRepository();
    directories = _FakeDirectoryRepository();
    reconcile = ReconcileTransferredMediaUseCase(
      mediaDataSource,
      favorites,
      directories,
      _NoopBookmarkService(),
    );
  });

  const sourceDir = '/library/Photos';
  const destinationDir = '/library/Trips';
  final modified = DateTime.utc(2024, 5, 1);

  String fileId(String name, {int size = 100, DateTime? at}) {
    return generateMediaIdFromMetadata(
      size: size,
      lastModified: at ?? modified,
      fileName: name,
    );
  }

  MediaEntity buildFile({
    required String name,
    List<String> tagIds = const ['holiday'],
    int size = 100,
  }) {
    return MediaEntity(
      id: fileId(name, size: size),
      path: '$sourceDir/$name',
      name: name,
      type: MediaType.image,
      size: size,
      lastModified: modified,
      tagIds: tagIds,
      directoryId: generateDirectoryId(sourceDir),
    );
  }

  Future<void> seed(MediaEntity media) {
    return mediaDataSource.upsertMedia([
      MediaModel(
        id: media.id,
        path: media.path,
        name: media.name,
        type: media.type,
        size: media.size,
        lastModified: media.lastModified,
        tagIds: media.tagIds,
        directoryId: media.directoryId,
      ),
    ]);
  }

  /// The native result for a transfer that preserved the file's metadata — what
  /// a same-volume move produces.
  FileTransferResult movedTo(
    String path, {
    bool renamed = false,
    bool sameVolume = true,
    int size = 100,
    DateTime? at,
  }) {
    return FileTransferResult(
      sourcePath: '',
      destinationPath: path,
      renamed: renamed,
      sameVolume: sameVolume,
      size: size,
      lastModified: at ?? modified,
      isDirectory: false,
    );
  }

  group('moving a file', () {
    test(
      'keeps its identity, tags and favorite when the metadata survives',
      () async {
        final media = buildFile(name: 'beach.jpg');
        await seed(media);
        favorites.favorites.add(
          FavoriteEntity(
            itemId: media.id,
            itemType: FavoriteItemType.media,
            addedAt: DateTime.utc(2023),
          ),
        );

        final result = await reconcile(
          source: media,
          transfer: movedTo('$destinationDir/beach.jpg'),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        expect(result.identityChanged, isFalse);
        expect(result.media.id, media.id);

        final rows = await mediaDataSource.getMedia();
        expect(rows, hasLength(1));
        expect(rows.single.path, '$destinationDir/beach.jpg');
        expect(rows.single.directoryId, generateDirectoryId(destinationDir));
        expect(rows.single.tagIds, ['holiday']);

        // The favorite is keyed by an id that did not change, so it needs no
        // repair.
        expect(favorites.favorites.single.itemId, media.id);
        expect(favorites.favorites.single.addedAt, DateTime.utc(2023));
      },
    );

    test('re-keys and carries tags when a rename changed the name', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);
      favorites.favorites.add(
        FavoriteEntity(
          itemId: media.id,
          itemType: FavoriteItemType.media,
          addedAt: DateTime.utc(2023),
        ),
      );

      // "Keep both" renamed the file, and the name is part of the id — so the
      // identity changes even though this was a same-volume move.
      final result = await reconcile(
        source: media,
        transfer: movedTo('$destinationDir/beach 2.jpg', renamed: true),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      final expectedId = fileId('beach 2.jpg');
      expect(result.identityChanged, isTrue);
      expect(result.media.id, expectedId);
      expect(expectedId, isNot(media.id));

      final rows = await mediaDataSource.getMedia();
      expect(rows, hasLength(1), reason: 'the old row must be gone');
      expect(rows.single.id, expectedId);
      expect(rows.single.tagIds, ['holiday']);

      // The favorite follows the item to its new id, keeping its original
      // position in the recently-favorited ordering.
      expect(favorites.favorites.single.itemId, expectedId);
      expect(favorites.favorites.single.addedAt, DateTime.utc(2023));
    });

    test('re-keys when a cross-volume move changed the timestamp', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);

      final landedAt = DateTime.utc(2024, 6, 9);
      // The destination stat succeeds and reports the new metadata, so the
      // reconciler derives the post-move identity from observed values.
      final statful = ReconcileTransferredMediaUseCase(
        mediaDataSource,
        favorites,
        directories,
        _NoopBookmarkService(),
        statFile: (path) async => _TestStat(100, landedAt),
      );
      final result = await statful(
        source: media,
        transfer: movedTo(
          '$destinationDir/beach.jpg',
          sameVolume: false,
          at: landedAt,
        ),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      expect(result.identityChanged, isTrue);
      expect(result.media.id, fileId('beach.jpg', at: landedAt));

      final rows = await mediaDataSource.getMedia();
      expect(rows, hasLength(1));
      expect(rows.single.tagIds, ['holiday']);
    });

    test(
      'a cross-volume move without a destination stat keeps the old id '
      'instead of committing a mis-keyed one',
      () async {
        final media = buildFile(name: 'beach.jpg');
        await seed(media);
        favorites.favorites.add(
          FavoriteEntity(
            itemId: media.id,
            itemType: FavoriteItemType.media,
            addedAt: DateTime.utc(2023),
          ),
        );

        Future<FileStat?> unreadable(String path) async {
          throw const FileSystemException('unreadable');
        }

        final result = await ReconcileTransferredMediaUseCase(
          mediaDataSource,
          favorites,
          directories,
          _NoopBookmarkService(),
          statFile: unreadable,
        )(
          source: media,
          transfer: movedTo(
            '$destinationDir/beach.jpg',
            sameVolume: false,
            at: _landedAt,
          ),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        // The stale fallback metadata cannot produce the id a scan will
        // compute, so the row keeps its identity on the rebased path (marked
        // for re-reconcile) instead of being replaced under a wrong id.
        expect(result.identityChanged, isFalse);
        expect(result.media.id, media.id);
        expect(result.media.path, '$destinationDir/beach.jpg');

        final rows = await mediaDataSource.getMedia();
        expect(rows, hasLength(1));
        expect(rows.single.id, media.id);
        expect(rows.single.path, '$destinationDir/beach.jpg');
        expect(rows.single.tagIds, ['holiday']);

        // The favorite is keyed by the unchanged id, so it needs no repair.
        expect(favorites.favorites.single.itemId, media.id);
      },
    );

    test('aborts when the security scope could not be opened', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);

      await expectLater(
        ReconcileTransferredMediaUseCase(
          mediaDataSource,
          favorites,
          directories,
          _ThrowingBookmarkService(),
        )(
          source: media,
          transfer: movedTo('$destinationDir/beach.jpg'),
          destinationDirectoryPath: destinationDir,
          destinationBookmarkData: 'unopenable-bookmark',
          mode: TransferMode.move,
        ),
        throwsA(isA<StateError>()),
      );

      // Nothing was reconciled: the row still points at the source.
      final rows = await mediaDataSource.getMedia();
      expect(rows, hasLength(1));
      expect(rows.single.path, '$sourceDir/beach.jpg');
      expect(rows.single.tagIds, ['holiday']);
    });
  });

  group('copying a file', () {
    test('leaves the source intact and gives the copy the tags', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);
      favorites.favorites.add(
        FavoriteEntity(
          itemId: media.id,
          itemType: FavoriteItemType.media,
          addedAt: DateTime.utc(2023),
        ),
      );

      // The native copy stamps a fresh modification time, so the copy gets an
      // identity of its own.
      final copiedAt = DateTime.utc(2024, 7, 4);
      final result = await reconcile(
        source: media,
        transfer: movedTo('$destinationDir/beach.jpg', at: copiedAt),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.copy,
      );

      final rows = await mediaDataSource.getMedia();
      expect(rows, hasLength(2), reason: 'the source row must survive a copy');

      final copy = rows.firstWhere((r) => r.id == result.media.id);
      final original = rows.firstWhere((r) => r.id == media.id);
      expect(original.path, '$sourceDir/beach.jpg');
      expect(original.tagIds, ['holiday']);
      expect(copy.path, '$destinationDir/beach.jpg');
      expect(copy.tagIds, ['holiday']);

      // A favorite is a curated pointer to an item; duplicating the item should
      // not duplicate the entry in the favorites grid.
      expect(favorites.favorites, hasLength(1));
      expect(favorites.favorites.single.itemId, media.id);
    });

    test('can be told not to carry the tags over', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);

      final result = await reconcile(
        source: media,
        transfer: movedTo(
          '$destinationDir/beach.jpg',
          at: DateTime.utc(2024, 7, 4),
        ),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.copy,
        copyInheritsTags: false,
      );

      final rows = await mediaDataSource.getMedia();
      final copy = rows.firstWhere((r) => r.id == result.media.id);
      expect(copy.tagIds, isEmpty);
    });

    test('refuses to persist a copy that kept its source id, rather than '
        'overwriting the original', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);

      // Simulates the native modification-time stamp failing: the copy hashes
      // to its source's id, and the cache is keyed by that id — persisting it
      // would silently overwrite the original's record.
      final result = await reconcile(
        source: media,
        transfer: movedTo('$destinationDir/beach.jpg'),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.copy,
      );

      expect(result.identityChanged, isFalse);

      final rows = await mediaDataSource.getMedia();
      expect(rows, hasLength(1));
      expect(
        rows.single.path,
        '$sourceDir/beach.jpg',
        reason: 'the original must still point at its own location',
      );
      expect(rows.single.tagIds, ['holiday']);
    });
  });

  group('moving a directory', () {
    test('copy leaves original subtree and tracked roots unchanged', () async {
      final folder = MediaEntity(
        id: generateMediaIdFromPath('$sourceDir/Album'),
        path: '$sourceDir/Album',
        name: 'Album',
        type: MediaType.directory,
        size: 0,
        lastModified: modified,
        tagIds: const <String>[],
        directoryId: generateDirectoryId(sourceDir),
      );
      await seed(folder);
      final child = buildFile(
        name: 'child.jpg',
      ).copyWith(path: '${folder.path}/child.jpg');
      await seed(child);
      final copiedPath = '$destinationDir/Album';
      await reconcile(
        source: folder,
        transfer: FileTransferResult(
          sourcePath: folder.path,
          destinationPath: copiedPath,
          renamed: false,
          sameVolume: true,
          size: 0,
          lastModified: modified,
          isDirectory: true,
        ),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.copy,
      );
      final rows = await mediaStore.getAll();
      expect(
        rows.map((row) => row.path),
        containsAll(<String>[folder.path, child.path, copiedPath]),
      );
      expect(directories.metadataUpdates, isEmpty);
      expect(favorites.favorites, isEmpty);
    });
    test('re-keys the folder and every row beneath it', () async {
      const folder = '$sourceDir/Summer';
      final folderMedia = MediaEntity(
        id: generateMediaIdFromPath(folder),
        path: folder,
        name: 'Summer',
        type: MediaType.directory,
        size: 0,
        lastModified: modified,
        tagIds: const ['trip'],
        directoryId: generateDirectoryId(sourceDir),
      );
      await seed(folderMedia);

      // A tagged file inside the folder, indexed under the folder's own grid.
      final child = MediaModel(
        id: fileId('sunset.jpg'),
        path: '$folder/sunset.jpg',
        name: 'sunset.jpg',
        type: MediaType.image,
        size: 100,
        lastModified: modified,
        tagIds: const ['sunset'],
        directoryId: generateDirectoryId(folder),
      );
      await mediaDataSource.upsertMedia([child]);

      const newFolder = '$destinationDir/Summer';
      await reconcile(
        source: folderMedia,
        transfer: FileTransferResult(
          sourcePath: folder,
          destinationPath: newFolder,
          renamed: false,
          sameVolume: true,
          size: 0,
          lastModified: modified,
          isDirectory: true,
        ),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      final rows = await mediaDataSource.getMedia();
      expect(rows, hasLength(2));

      // A directory's id is derived from its path, so a move always changes it.
      final movedFolder = rows.firstWhere((r) => r.type == MediaType.directory);
      expect(movedFolder.id, generateMediaIdFromPath(newFolder));
      expect(movedFolder.path, newFolder);
      expect(movedFolder.tagIds, ['trip']);
      expect(movedFolder.directoryId, generateDirectoryId(destinationDir));

      // The child's path is rebased and it is re-attributed to the folder's new
      // id, with its tags intact.
      final movedChild = rows.firstWhere((r) => r.type == MediaType.image);
      expect(movedChild.path, '$newFolder/sunset.jpg');
      expect(movedChild.directoryId, generateDirectoryId(newFolder));
      expect(movedChild.tagIds, ['sunset']);
    });

    test(
      're-keys a tracked library root through the directory record',
      () async {
        const root = '/library/Photos';
        final rootId = generateDirectoryId(root);
        directories.directories[rootId] = DirectoryEntity(
          id: rootId,
          path: root,
          name: 'Photos',
          thumbnailPath: null,
          tagIds: const [],
          lastModified: modified,
        );

        final rootMedia = MediaEntity(
          id: rootId,
          path: root,
          name: 'Photos',
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: generateDirectoryId('/library'),
        );

        await reconcile(
          source: rootMedia,
          transfer: FileTransferResult(
            sourcePath: root,
            destinationPath: '/archive/Photos',
            renamed: false,
            sameVolume: true,
            size: 0,
            lastModified: modified,
            isDirectory: true,
          ),
          destinationDirectoryPath: '/archive',
          mode: TransferMode.move,
        );

        // Re-keying the record is delegated, so the scan fingerprints, tags and
        // bookmark on it survive.
        expect(directories.metadataUpdates, hasLength(1));
        expect(directories.metadataUpdates.single.id, rootId);
        expect(directories.metadataUpdates.single.path, '/archive/Photos');
      },
    );
  });

  group('regression', () {
    test(
      'a rescan of the destination after a move does not wipe the tags',
      () async {
        final media = buildFile(name: 'beach.jpg');
        await seed(media);

        await reconcile(
          source: media,
          transfer: movedTo('$destinationDir/beach.jpg'),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        // Replays exactly what MediaViewModel.loadMedia() does on the
        // destination: the filesystem scan always yields empty tags, and the
        // only thing that puts them back is a persisted row matched by id
        // *within that directory*. Reconciling first is what makes this a no-op
        // instead of a data loss.
        final destinationId = generateDirectoryId(destinationDir);
        final scanned = MediaModel(
          id: fileId('beach.jpg'),
          path: '$destinationDir/beach.jpg',
          name: 'beach.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: modified,
          tagIds: const [],
          directoryId: destinationId,
        );

        final persisted = await mediaDataSource.getMediaForDirectory(
          destinationId,
        );
        final byId = {for (final m in persisted) m.id: m};
        final merged = scanned.copyWith(
          tagIds: byId[scanned.id]?.tagIds ?? scanned.tagIds,
        );

        await mediaDataSource.removeMediaForDirectory(destinationId);
        await mediaDataSource.upsertMedia([merged]);

        final rows = await mediaDataSource.getMedia();
        expect(rows.single.tagIds, ['holiday']);
      },
    );

    test('a rescan of the source after a move does not delete the row', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);

      await reconcile(
        source: media,
        transfer: movedTo('$destinationDir/beach.jpg'),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      // The source directory rescans and clears its own rows. The moved file now
      // belongs to the destination, so it must not be caught by that sweep.
      await mediaDataSource.removeMediaForDirectory(
        generateDirectoryId(sourceDir),
      );

      final rows = await mediaDataSource.getMedia();
      expect(rows, hasLength(1));
      expect(rows.single.tagIds, ['holiday']);
    });
  });

  group('paged reconciliation (P5)', () {
    Future<InMemoryDirectoryCollectionStore> profileDirs() async {
      final dirs = InMemoryDirectoryCollectionStore();
      for (final path in <String>['/library/Photos', '/library/Trips']) {
        await dirs.put(
          DirectoryModel(
            id: generateDirectoryId(path),
            path: path,
            name: path.split('/').last,
            profileIds: const <String>['profile-1'],
            lastModified: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }
      return dirs;
    }

    IsarMediaDataSource dataSourceWith({
      required InMemoryMediaCollectionStore media,
      required InMemoryDirectoryCollectionStore dirs,
      required InMemoryTagCollectionStore tags,
    }) {
      return IsarMediaDataSource(
        FakeIsarDatabase(),
        profileId: 'profile-1',
        mediaStoreBuilder: (_) => media,
        directoryStoreBuilder: (_) => dirs,
        tagStoreBuilder: (_) => tags,
      );
    }

    MediaEntity folderMedia(String folder) {
      return MediaEntity(
        id: generateMediaIdFromPath(folder),
        path: folder,
        name: folder.split('/').last,
        type: MediaType.directory,
        size: 0,
        lastModified: modified,
        tagIds: const ['trip'],
        directoryId: generateDirectoryId(sourceDir),
      );
    }

    FileTransferResult moveDir(String from, String to) {
      return FileTransferResult(
        sourcePath: from,
        destinationPath: to,
        renamed: false,
        sameVolume: true,
        size: 0,
        lastModified: modified,
        isDirectory: true,
      );
    }

    test(
      'moves more than 256 descendants through bounded pages with one batch per page',
      () async {
        final media = _TxnCountingMediaStore();
        final dirs = await profileDirs();
        final tags = InMemoryTagCollectionStore();
        final ds = dataSourceWith(media: media, dirs: dirs, tags: tags);
        final countingFavorites = _CountingFavoritesRepository();
        const folder = '$sourceDir/Album';
        const newFolder = '$destinationDir/Album';

        await ds.upsertMedia([
          MediaModel(
            id: generateMediaIdFromPath(folder),
            path: folder,
            name: 'Album',
            type: MediaType.directory,
            size: 0,
            lastModified: modified,
            tagIds: const ['trip'],
            directoryId: generateDirectoryId(sourceDir),
          ),
        ]);
        const childCount = 300;
        for (var i = 0; i < childCount; i++) {
          final name = 'img_$i.jpg';
          await ds.upsertMedia([
            MediaModel(
              id: fileId(name),
              path: '$folder/$name',
              name: name,
              type: MediaType.image,
              size: 100,
              lastModified: modified,
              tagIds: const ['sunset'],
              directoryId: generateDirectoryId(folder),
            ),
          ]);
        }
        // Favorite the folder and a few children; every id survives the move
        // (no real files to stat, so the row metadata is reused) except the
        // folder's own path-derived id.
        for (final id in <String>[
          generateMediaIdFromPath(folder),
          fileId('img_0.jpg'),
          fileId('img_1.jpg'),
        ]) {
          countingFavorites.favorites.add(
            FavoriteEntity(
              itemId: id,
              itemType: FavoriteItemType.media,
              addedAt: DateTime.utc(2023),
            ),
          );
        }

        final seenPageSizes = <int>[];
        // Test-only simplification: this injected pager pre-materializes the
        // subtree with one getAll, so it cannot prove the production walk is
        // bounded. That guarantee comes from the no-injected-pager test
        // ('moves more than 256 descendants with no injected pager through
        // the real store in bounded batches' at
        // reconcile_transferred_media_use_case_test.dart:1738), which drives
        // the real store's chunked fallback; here only page boundaries and
        // the one-batch-per-page commit discipline are under test.
        Stream<List<MediaModel>> pager(String path) async* {
          final under = (await media.getAll())
              .where((c) => p.isWithin(path, c.path))
              .map((c) => c.toModel())
              .toList(growable: false);
          for (var i = 0; i < under.length; i += 100) {
            final end = (i + 100).clamp(0, under.length);
            seenPageSizes.add(end - i);
            yield under.sublist(i, end);
          }
        }

        final reconciler = ReconcileTransferredMediaUseCase(
          ds,
          countingFavorites,
          _FakeDirectoryRepository(),
          _NoopBookmarkService(),
          subtreePages: pager,
        );
        media.writeTxns = 0;
        await reconciler(
          source: folderMedia(folder),
          transfer: moveDir(folder, newFolder),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        // Three bounded pages in, one batch per page plus the folder row.
        expect(seenPageSizes, [100, 100, 100]);
        expect(media.writeTxns, 4);

        final rows = await ds.getMedia();
        expect(rows, hasLength(childCount + 1));
        for (final row in rows) {
          expect(
            row.path.startsWith(newFolder),
            isTrue,
            reason: 'every row is rebased: ${row.path}',
          );
          expect(
            row.tagIds,
            contains(row.type == MediaType.directory ? 'trip' : 'sunset'),
          );
        }

        // One typed snapshot for the whole move, not a full-list read per row.
        expect(countingFavorites.getFavoritesCalls, 1);
        // The folder's path-derived id changed, so its favorite followed.
        expect(
          countingFavorites.favorites.map((f) => f.itemId),
          contains(generateMediaIdFromPath(newFolder)),
        );
      },
    );

    test('prepares each page stats with small fixed concurrency', () async {
      final media = _TxnCountingMediaStore();
      final dirs = await profileDirs();
      final ds = dataSourceWith(
        media: media,
        dirs: dirs,
        tags: InMemoryTagCollectionStore(),
      );
      const folder = '$sourceDir/Spread';
      const newFolder = '$destinationDir/Spread';
      await ds.upsertMedia([
        MediaModel(
          id: generateMediaIdFromPath(folder),
          path: folder,
          name: 'Spread',
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: generateDirectoryId(sourceDir),
        ),
      ]);
      for (var i = 0; i < 40; i++) {
        final name = 'shot_$i.jpg';
        await ds.upsertMedia([
          MediaModel(
            id: fileId(name),
            path: '$folder/$name',
            name: name,
            type: MediaType.image,
            size: 100,
            lastModified: modified,
            tagIds: const [],
            directoryId: generateDirectoryId(folder),
          ),
        ]);
      }

      var inFlight = 0;
      var maxObserved = 0;
      Future<FileStat?> measuringStat(String path) async {
        inFlight++;
        maxObserved = inFlight > maxObserved ? inFlight : maxObserved;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        inFlight--;
        return null;
      }

      final reconciler = ReconcileTransferredMediaUseCase(
        ds,
        _FakeFavoritesRepository(),
        _FakeDirectoryRepository(),
        _NoopBookmarkService(),
        statFile: measuringStat,
      );
      media.writeTxns = 0;
      await reconciler(
        source: folderMedia(folder).copyWith(tagIds: const <String>[]),
        transfer: moveDir(folder, newFolder),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      expect(maxObserved, greaterThan(1));
      expect(
        maxObserved,
        lessThanOrEqualTo(
          ReconcileTransferredMediaUseCase.statConcurrency,
        ),
      );
      // Fallback chunked read: one page, one batch, plus the folder row.
      expect(media.writeTxns, 2);
      final rows = await ds.getMedia();
      expect(rows, hasLength(41));
      expect(
        rows.every((r) => r.path == newFolder || r.path.startsWith('$newFolder/')),
        isTrue,
      );
    });

    test('derives new identities from real temp-file metadata', () async {
      final srcRoot = await Directory.systemTemp.createTemp('reconcile-src');
      final dstRoot = await Directory.systemTemp.createTemp('reconcile-dst');
      addTearDown(() async {
        await srcRoot.delete(recursive: true);
        await dstRoot.delete(recursive: true);
      });

      final media = InMemoryMediaCollectionStore();
      final dirs = InMemoryDirectoryCollectionStore();
      for (final root in <Directory>[srcRoot, dstRoot]) {
        await dirs.put(
          DirectoryModel(
            id: generateDirectoryId(root.path),
            path: root.path,
            name: p.basename(root.path),
            profileIds: const <String>['profile-1'],
            lastModified: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }
      final ds = dataSourceWith(
        media: media,
        dirs: dirs,
        tags: InMemoryTagCollectionStore(),
      );
      final favorites = _FakeFavoritesRepository();

      final names = <String>['a.jpg', 'b.jpg'];
      for (var i = 0; i < names.length; i++) {
        // The destination already holds the moved bytes; the reconciler stats
        // these real files to compute the new identities.
        await File(p.join(dstRoot.path, names[i])).writeAsBytes(
          List<int>.filled(100 + i, i),
        );
        await ds.upsertMedia([
          MediaModel(
            id: fileId(names[i], size: 1, at: DateTime.utc(2020)),
            path: p.join(srcRoot.path, names[i]),
            name: names[i],
            type: MediaType.image,
            size: 1,
            lastModified: DateTime.utc(2020),
            tagIds: const ['holiday'],
            directoryId: generateDirectoryId(srcRoot.path),
          ),
        ]);
      }
      final folder = MediaEntity(
        id: generateMediaIdFromPath(srcRoot.path),
        path: srcRoot.path,
        name: p.basename(srcRoot.path),
        type: MediaType.directory,
        size: 0,
        lastModified: modified,
        tagIds: const [],
        directoryId: generateDirectoryId(p.dirname(srcRoot.path)),
      );
      await ds.upsertMedia([
        MediaModel(
          id: folder.id,
          path: folder.path,
          name: folder.name,
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: folder.directoryId,
        ),
      ]);
      favorites.favorites.add(
        FavoriteEntity(
          itemId: fileId('a.jpg', size: 1, at: DateTime.utc(2020)),
          itemType: FavoriteItemType.media,
          addedAt: DateTime.utc(2023),
        ),
      );

      await ReconcileTransferredMediaUseCase(
        ds,
        favorites,
        _FakeDirectoryRepository(),
        _NoopBookmarkService(),
      )(
        source: folder,
        transfer: moveDir(srcRoot.path, dstRoot.path),
        destinationDirectoryPath: p.dirname(dstRoot.path),
        mode: TransferMode.move,
      );

      for (var i = 0; i < names.length; i++) {
        final stat = await FileStat.stat(p.join(dstRoot.path, names[i]));
        final expectedId = generateMediaIdFromMetadata(
          size: stat.size,
          lastModified: stat.modified,
          fileName: names[i],
        );
        final stored = await media.getByMediaId(expectedId);
        expect(
          stored,
          isNotNull,
          reason: 'real destination metadata indexes ${names[i]}',
        );
        expect(stored!.size, stat.size);
        expect(stored.path, p.join(dstRoot.path, names[i]));
        expect(stored.tagIds, ['holiday']);
      }
      expect(favorites.favorites, hasLength(1));
      expect(
        favorites.favorites.single.addedAt,
        DateTime.utc(2023),
        reason: 'favorite kept its ordering position',
      );
    });

    test('falls back to row metadata when a stat fails', () async {
      final media = InMemoryMediaCollectionStore();
      final dirs = await profileDirs();
      final ds = dataSourceWith(
        media: media,
        dirs: dirs,
        tags: InMemoryTagCollectionStore(),
      );
      const folder = '$sourceDir/Album';
      const newFolder = '$destinationDir/Album';
      await ds.upsertMedia([
        MediaModel(
          id: generateMediaIdFromPath(folder),
          path: folder,
          name: 'Album',
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: generateDirectoryId(sourceDir),
        ),
        MediaModel(
          id: fileId('good.jpg'),
          path: '$folder/good.jpg',
          name: 'good.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: modified,
          tagIds: const ['kept'],
          directoryId: generateDirectoryId(folder),
        ),
        MediaModel(
          id: fileId('broken.jpg'),
          path: '$folder/broken.jpg',
          name: 'broken.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: modified,
          tagIds: const ['kept'],
          directoryId: generateDirectoryId(folder),
        ),
      ]);

      Future<FileStat?> flakyStat(String path) async {
        if (path.endsWith('broken.jpg')) {
          throw const FileSystemException('unreadable');
        }
        return _TestStat(999, _landedAt);
      }

      await ReconcileTransferredMediaUseCase(
        ds,
        _FakeFavoritesRepository(),
        _FakeDirectoryRepository(),
        _NoopBookmarkService(),
        statFile: flakyStat,
      )(
        source: folderMedia(folder).copyWith(tagIds: const <String>[]),
        transfer: moveDir(folder, newFolder),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      final goodId = generateMediaIdFromMetadata(
        size: 999,
        lastModified: _landedAt,
        fileName: 'good.jpg',
      );
      final good = await media.getByMediaId(goodId);
      expect(good, isNotNull);
      expect(good!.path, '$newFolder/good.jpg');
      expect(good.tagIds, ['kept']);

      // The unreadable file keeps its row metadata for the id but is still
      // rebased, so a later scan finds it instead of losing the tags.
      final broken = await media.getByMediaId(fileId('broken.jpg'));
      expect(broken, isNotNull);
      expect(broken!.path, '$newFolder/broken.jpg');
      expect(broken.tagIds, ['kept']);
    });

    test('isolates per-remap favorite failures', () async {
      final media = InMemoryMediaCollectionStore();
      final dirs = await profileDirs();
      final ds = dataSourceWith(
        media: media,
        dirs: dirs,
        tags: InMemoryTagCollectionStore(),
      );
      const folder = '$sourceDir/Album';
      const newFolder = '$destinationDir/Album';
      final childNames = <String>['one.jpg', 'two.jpg', 'three.jpg'];
      await ds.upsertMedia([
        MediaModel(
          id: generateMediaIdFromPath(folder),
          path: folder,
          name: 'Album',
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: generateDirectoryId(sourceDir),
        ),
        for (final name in childNames)
          MediaModel(
            id: fileId(name),
            path: '$folder/$name',
            name: name,
            type: MediaType.image,
            size: 100,
            lastModified: modified,
            tagIds: const [],
            directoryId: generateDirectoryId(folder),
          ),
      ]);
      String newChildId(String name) => generateMediaIdFromMetadata(
        size: 999,
        lastModified: _landedAt,
        fileName: name,
      );
      final favorites = _FailingFavoritesRepository(
        failAdds: {newChildId('two.jpg')},
      );
      for (final name in childNames) {
        favorites.favorites.add(
          FavoriteEntity(
            itemId: fileId(name),
            itemType: FavoriteItemType.media,
            addedAt: DateTime.utc(2023),
            metadata: const {'note': 'keep'},
          ),
        );
      }

      await ReconcileTransferredMediaUseCase(
        ds,
        favorites,
        _FakeDirectoryRepository(),
        _NoopBookmarkService(),
        statFile: (path) async => _TestStat(999, _landedAt),
      )(
        source: folderMedia(folder).copyWith(tagIds: const <String>[]),
        transfer: moveDir(folder, newFolder),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      // The transfer itself succeeded for every row.
      expect((await ds.getMedia()), hasLength(4));
      // The two healthy remaps landed with addedAt and metadata preserved.
      for (final name in <String>['one.jpg', 'three.jpg']) {
        final entry = favorites.favorites
            .where(
              (f) =>
                  f.itemId == newChildId(name) &&
                  f.itemType == FavoriteItemType.media,
            )
            .single;
        expect(entry.addedAt, DateTime.utc(2023));
        expect(entry.metadata, {'note': 'keep'});
      }
      // The failed remap stranded its favorite instead of losing it: the add
      // runs before the remove, so the original is still favorited.
      expect(
        favorites.favorites
            .where(
              (f) =>
                  f.itemId == fileId('two.jpg') &&
                  f.itemType == FavoriteItemType.media,
            ),
        hasLength(1),
      );
    });

    test('keeps the destination favorite instead of overwriting it', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);
      final expectedId = fileId('beach 2.jpg');
      favorites.favorites.addAll([
        FavoriteEntity(
          itemId: media.id,
          itemType: FavoriteItemType.media,
          addedAt: DateTime.utc(2023),
          metadata: const {'note': 'old'},
        ),
        FavoriteEntity(
          itemId: expectedId,
          itemType: FavoriteItemType.media,
          addedAt: DateTime.utc(2024),
          metadata: const {'note': 'destination'},
        ),
      ]);

      final result = await reconcile(
        source: media,
        transfer: movedTo('$destinationDir/beach 2.jpg', renamed: true),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      expect(result.identityChanged, isTrue);
      expect(result.media.id, expectedId);
      final entries = favorites.favorites
          .where((f) => f.itemType == FavoriteItemType.media)
          .toList();
      expect(entries, hasLength(1));
      expect(entries.single.itemId, expectedId);
      expect(
        entries.single.addedAt,
        DateTime.utc(2024),
        reason: 'the destination entry wins over the moved one',
      );
      expect(entries.single.metadata, {'note': 'destination'});
    });

    test('preserves foreign-profile tags across a paged move', () async {
      final tags = InMemoryTagCollectionStore();
      await tags.put(
        TagCollection(
          tagId: 'own-tag',
          profileId: 'profile-1',
          name: 'Own',
          color: 0xFF000000,
          createdAt: DateTime.utc(2024, 1, 1),
        ),
      );
      await tags.put(
        TagCollection(
          tagId: 'foreign-tag',
          profileId: 'profile-2',
          name: 'Foreign',
          color: 0xFF000000,
          createdAt: DateTime.utc(2024, 1, 1),
        ),
      );
      final media = InMemoryMediaCollectionStore();
      final dirs = await profileDirs();
      final ds = dataSourceWith(media: media, dirs: dirs, tags: tags);
      const folder = '$sourceDir/Album';
      const newFolder = '$destinationDir/Album';
      await ds.upsertMedia([
        MediaModel(
          id: generateMediaIdFromPath(folder),
          path: folder,
          name: 'Album',
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: generateDirectoryId(sourceDir),
        ),
        MediaModel(
          id: fileId('shared.jpg'),
          path: '$folder/shared.jpg',
          name: 'shared.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: modified,
          tagIds: const ['own-tag', 'foreign-tag'],
          directoryId: generateDirectoryId(folder),
        ),
      ]);

      await ReconcileTransferredMediaUseCase(
        ds,
        _FakeFavoritesRepository(),
        _FakeDirectoryRepository(),
        _NoopBookmarkService(),
      )(
        source: folderMedia(folder).copyWith(tagIds: const <String>[]),
        transfer: moveDir(folder, newFolder),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      // The persisted row keeps every profile's assignments.
      final stored = await media.getByMediaId(fileId('shared.jpg'));
      expect(stored, isNotNull);
      expect(stored!.path, '$newFolder/shared.jpg');
      expect(stored.tagIds, containsAll(['own-tag', 'foreign-tag']));
      // The scoped read hides the other profile's assignment.
      final scoped = await ds.getMedia();
      final scopedChild = scoped.firstWhere(
        (m) => m.id == fileId('shared.jpg'),
      );
      expect(scopedChild.tagIds, contains('own-tag'));
      expect(scopedChild.tagIds, isNot(contains('foreign-tag')));
    });

    test('copies favorite metadata instead of sharing the map', () async {
      final media = buildFile(name: 'beach.jpg');
      await seed(media);
      final originalMetadata = <String, dynamic>{'note': 'old'};
      favorites.favorites.add(
        FavoriteEntity(
          itemId: media.id,
          itemType: FavoriteItemType.media,
          addedAt: DateTime.utc(2023),
          metadata: originalMetadata,
        ),
      );

      await reconcile(
        source: media,
        transfer: movedTo('$destinationDir/beach 2.jpg', renamed: true),
        destinationDirectoryPath: destinationDir,
        mode: TransferMode.move,
      );

      final moved = favorites.favorites.single;
      expect(moved.metadata, {'note': 'old'});
      expect(identical(moved.metadata, originalMetadata), isFalse);
      originalMetadata['note'] = 'mutated';
      expect(
        moved.metadata,
        {'note': 'old'},
        reason: 'later mutations of the original must not leak across',
      );
    });

    test('holds the security scope until all page work completes', () async {
      final bookmarks = _RecordingBookmarkService();
      final media = InMemoryMediaCollectionStore();
      final dirs = await profileDirs();
      final ds = dataSourceWith(
        media: media,
        dirs: dirs,
        tags: InMemoryTagCollectionStore(),
      );
      const folder = '$sourceDir/Album';
      const newFolder = '$destinationDir/Album';
      await ds.upsertMedia([
        MediaModel(
          id: generateMediaIdFromPath(folder),
          path: folder,
          name: 'Album',
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: generateDirectoryId(sourceDir),
        ),
        for (var i = 0; i < 3; i++)
          MediaModel(
            id: fileId('img_$i.jpg'),
            path: '$folder/img_$i.jpg',
            name: 'img_$i.jpg',
            type: MediaType.image,
            size: 100,
            lastModified: modified,
            tagIds: const [],
            directoryId: generateDirectoryId(folder),
          ),
      ]);
      var pagesSeen = 0;
      Stream<List<MediaModel>> pager(String path) async* {
        for (var i = 0; i < 3; i++) {
          pagesSeen++;
          yield [
            MediaModel(
              id: fileId('img_$i.jpg'),
              path: '$folder/img_$i.jpg',
              name: 'img_$i.jpg',
              type: MediaType.image,
              size: 100,
              lastModified: modified,
              tagIds: const [],
              directoryId: generateDirectoryId(folder),
            ),
          ];
        }
      }

      await ReconcileTransferredMediaUseCase(
        ds,
        _FakeFavoritesRepository(),
        _FakeDirectoryRepository(),
        bookmarks,
        subtreePages: pager,
      )(
        source: folderMedia(folder).copyWith(tagIds: const <String>[]),
        transfer: moveDir(folder, newFolder),
        destinationDirectoryPath: destinationDir,
        destinationBookmarkData: 'scope-bookmark',
        mode: TransferMode.move,
      );

      expect(pagesSeen, 3);
      expect(bookmarks.starts, 1);
      expect(
        bookmarks.stops,
        1,
        reason: 'the scope closes once every page has been reconciled',
      );
      final rows = await ds.getMedia();
      expect(rows, hasLength(4));
    });

    test('releases the security scope when paging fails', () async {
      final bookmarks = _RecordingBookmarkService();
      final media = InMemoryMediaCollectionStore();
      final dirs = await profileDirs();
      final ds = dataSourceWith(
        media: media,
        dirs: dirs,
        tags: InMemoryTagCollectionStore(),
      );
      const folder = '$sourceDir/Album';
      const newFolder = '$destinationDir/Album';
      await ds.upsertMedia([
        MediaModel(
          id: generateMediaIdFromPath(folder),
          path: folder,
          name: 'Album',
          type: MediaType.directory,
          size: 0,
          lastModified: modified,
          tagIds: const [],
          directoryId: generateDirectoryId(sourceDir),
        ),
      ]);
      Stream<List<MediaModel>> failingPager(String path) async* {
        yield [
          MediaModel(
            id: fileId('img_0.jpg'),
            path: '$folder/img_0.jpg',
            name: 'img_0.jpg',
            type: MediaType.image,
            size: 100,
            lastModified: modified,
            tagIds: const [],
            directoryId: generateDirectoryId(folder),
          ),
        ];
        throw Exception('page lost');
      }

      await expectLater(
        ReconcileTransferredMediaUseCase(
          ds,
          _FakeFavoritesRepository(),
          _FakeDirectoryRepository(),
          bookmarks,
          subtreePages: failingPager,
        )(
          source: folderMedia(folder).copyWith(tagIds: const <String>[]),
          transfer: moveDir(folder, newFolder),
          destinationDirectoryPath: destinationDir,
          destinationBookmarkData: 'scope-bookmark',
          mode: TransferMode.move,
        ),
        throwsA(isA<Exception>()),
      );
      expect(bookmarks.starts, 1);
      expect(bookmarks.stops, 1);
    });

    test(
      'splits an oversized injected page into 256-row batches',
      () async {
        final media = _TxnCountingMediaStore();
        final dirs = await profileDirs();
        final ds = dataSourceWith(
          media: media,
          dirs: dirs,
          tags: InMemoryTagCollectionStore(),
        );
        const folder = '$sourceDir/Oversized';
        const newFolder = '$destinationDir/Oversized';
        await ds.upsertMedia([
          MediaModel(
            id: generateMediaIdFromPath(folder),
            path: folder,
            name: 'Oversized',
            type: MediaType.directory,
            size: 0,
            lastModified: modified,
            tagIds: const [],
            directoryId: generateDirectoryId(sourceDir),
          ),
        ]);
        const childCount = 300;
        for (var i = 0; i < childCount; i++) {
          final name = 'img_$i.jpg';
          await ds.upsertMedia([
            MediaModel(
              id: fileId(name),
              path: '$folder/$name',
              name: name,
              type: MediaType.image,
              size: 100,
              lastModified: modified,
              tagIds: const ['sunset'],
              directoryId: generateDirectoryId(folder),
            ),
          ]);
        }

        // One unbounded yield: the reconciler must still resolve directory
        // identities and commit in 256-row chunks. Like the bounded pager
        // above, this yield pre-materializes via getAll (test-only); the
        // production bounded-walk guarantee is covered by the
        // no-injected-pager test at
        // reconcile_transferred_media_use_case_test.dart:1738.
        Stream<List<MediaModel>> oversizedPager(String path) async* {
          final under = (await media.getAll())
              .where((c) => p.isWithin(path, c.path))
              .map((c) => c.toModel())
              .toList(growable: false);
          yield under;
        }

        media.writeTxns = 0;
        await ReconcileTransferredMediaUseCase(
          ds,
          _FakeFavoritesRepository(),
          _FakeDirectoryRepository(),
          _NoopBookmarkService(),
          subtreePages: oversizedPager,
        )(
          source: folderMedia(folder).copyWith(tagIds: const <String>[]),
          transfer: moveDir(folder, newFolder),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        // The folder row plus two 256-bounded descendant batches (256 + 44).
        expect(media.writeTxns, 3);
        final rows = await ds.getMedia();
        expect(rows, hasLength(childCount + 1));
        expect(
          rows.every(
            (r) => r.path == newFolder || r.path.startsWith('$newFolder/'),
          ),
          isTrue,
        );
        expect(
          rows
              .where((r) => r.type == MediaType.image)
              .every((r) => r.tagIds.contains('sunset')),
          isTrue,
        );
      },
    );

    test(
      'moves more than 256 descendants with no injected pager through the '
      'real store in bounded batches',
      () async {
        final media = _TxnCountingMediaStore();
        final dirs = await profileDirs();
        final ds = dataSourceWith(
          media: media,
          dirs: dirs,
          tags: InMemoryTagCollectionStore(),
        );
        final countingFavorites = _CountingFavoritesRepository();
        const folder = '$sourceDir/Album';
        const newFolder = '$destinationDir/Album';
        await ds.upsertMedia([
          MediaModel(
            id: generateMediaIdFromPath(folder),
            path: folder,
            name: 'Album',
            type: MediaType.directory,
            size: 0,
            lastModified: modified,
            tagIds: const ['trip'],
            directoryId: generateDirectoryId(sourceDir),
          ),
        ]);
        const childCount = 300;
        for (var i = 0; i < childCount; i++) {
          final name = 'img_$i.jpg';
          await ds.upsertMedia([
            MediaModel(
              id: fileId(name),
              path: '$folder/$name',
              name: name,
              type: MediaType.image,
              size: 100,
              lastModified: modified,
              tagIds: const ['sunset'],
              directoryId: generateDirectoryId(folder),
            ),
          ]);
        }
        countingFavorites.favorites.add(
          FavoriteEntity(
            itemId: fileId('img_7.jpg'),
            itemType: FavoriteItemType.media,
            addedAt: DateTime.utc(2023),
          ),
        );

        // No subtreePages: the production bounded stream is unavailable on the
        // in-memory store, so the chunked fallback read carries the move —
        // never an unbounded getAll-then-slice pager.
        media.writeTxns = 0;
        await ReconcileTransferredMediaUseCase(
          ds,
          countingFavorites,
          _FakeDirectoryRepository(),
          _NoopBookmarkService(),
        )(
          source: folderMedia(folder),
          transfer: moveDir(folder, newFolder),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        // The folder row plus two bounded descendant batches (256 + 44).
        expect(media.writeTxns, 3);
        final rows = await ds.getMedia();
        expect(rows, hasLength(childCount + 1));
        for (final row in rows) {
          expect(
            row.path == newFolder || row.path.startsWith('$newFolder/'),
            isTrue,
            reason: 'every row is rebased: ${row.path}',
          );
        }
        expect(
          rows
              .where((r) => r.type == MediaType.image)
              .every((r) => r.tagIds.contains('sunset')),
          isTrue,
        );
        expect(countingFavorites.getFavoritesCalls, 1);
      },
    );

    test(
      'a mid-loop failure keeps committed pages intact and the retry '
      'completes without tag or favorite loss',
      () async {
        final media = _FailingTxnMediaStore();
        final dirs = await profileDirs();
        final ds = dataSourceWith(
          media: media,
          dirs: dirs,
          tags: InMemoryTagCollectionStore(),
        );
        final favorites = _FakeFavoritesRepository();
        const folder = '$sourceDir/Album';
        const newFolder = '$destinationDir/Album';
        await ds.upsertMedia([
          MediaModel(
            id: generateMediaIdFromPath(folder),
            path: folder,
            name: 'Album',
            type: MediaType.directory,
            size: 0,
            lastModified: modified,
            tagIds: const ['trip'],
            directoryId: generateDirectoryId(sourceDir),
          ),
        ]);
        const childCount = 300;
        for (var i = 0; i < childCount; i++) {
          final name = 'img_$i.jpg';
          await ds.upsertMedia([
            MediaModel(
              id: fileId(name),
              path: '$folder/$name',
              name: name,
              type: MediaType.image,
              size: 100,
              lastModified: modified,
              tagIds: const ['sunset'],
              directoryId: generateDirectoryId(folder),
            ),
          ]);
        }
        favorites.favorites.addAll([
          FavoriteEntity(
            itemId: generateMediaIdFromPath(folder),
            itemType: FavoriteItemType.media,
            addedAt: DateTime.utc(2023),
          ),
          FavoriteEntity(
            itemId: fileId('img_0.jpg'),
            itemType: FavoriteItemType.media,
            addedAt: DateTime.utc(2023),
          ),
        ]);

        Stream<List<MediaModel>> pager(String path) async* {
          final under = (await media.getAll())
              .where((c) => p.isWithin(path, c.path))
              .map((c) => c.toModel())
              .toList(growable: false);
          for (var i = 0; i < under.length; i += 100) {
            final end = (i + 100).clamp(0, under.length);
            yield under.sublist(i, end);
          }
        }

        ReconcileTransferredMediaUseCase reconciler() {
          return ReconcileTransferredMediaUseCase(
            ds,
            favorites,
            _FakeDirectoryRepository(),
            _NoopBookmarkService(),
            subtreePages: pager,
          );
        }

        // Folder row is txn 1, page batches are txns 2..4: fail page 2 of 3.
        media.writeTxns = 0;
        media.failOnWriteTxn = 3;
        await expectLater(
          reconciler()(
            source: folderMedia(folder),
            transfer: moveDir(folder, newFolder),
            destinationDirectoryPath: destinationDir,
            mode: TransferMode.move,
          ),
          // The store wraps write failures; the partial move still surfaces.
          throwsA(isA<PersistenceError>()),
        );

        // The committed first page is fully reconciled: rebased with tags.
        var rows = await ds.getMedia();
        final moved = rows
            .where((r) => r.path.startsWith(newFolder))
            .toList();
        expect(moved, hasLength(101), reason: 'folder row + first page');
        expect(
          moved
              .where((r) => r.type == MediaType.image)
              .every((r) => r.tagIds.contains('sunset')),
          isTrue,
        );

        // Resuming re-runs the reconcile: already-moved rows live under the
        // new root, so only the remainder is processed — idempotent.
        media.failOnWriteTxn = -1;
        await reconciler()(
          source: folderMedia(folder),
          transfer: moveDir(folder, newFolder),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        rows = await ds.getMedia();
        expect(rows, hasLength(childCount + 1));
        expect(
          rows.every(
            (r) => r.path == newFolder || r.path.startsWith('$newFolder/'),
          ),
          isTrue,
        );
        // No tag or favorite loss across the partial failure and the resume.
        expect(
          rows
              .where((r) => r.type == MediaType.image)
              .every((r) => r.tagIds.contains('sunset')),
          isTrue,
        );
        expect(
          rows
              .where((r) => r.type == MediaType.directory)
              .single
              .tagIds,
          ['trip'],
        );
        expect(
          favorites.favorites.map((f) => f.itemId),
          containsAll(<String>[
            generateMediaIdFromPath(newFolder),
            fileId('img_0.jpg'),
          ]),
        );
      },
    );

    test(
      'a throwing favorites snapshot does not fail the transfer',
      () async {
        final media = buildFile(name: 'beach.jpg');
        await seed(media);

        final result = await ReconcileTransferredMediaUseCase(
          mediaDataSource,
          _ThrowingFavoritesRepository(),
          directories,
          _NoopBookmarkService(),
        )(
          source: media,
          transfer: movedTo('$destinationDir/beach.jpg'),
          destinationDirectoryPath: destinationDir,
          mode: TransferMode.move,
        );

        expect(result.identityChanged, isFalse);
        final rows = await mediaDataSource.getMedia();
        expect(rows, hasLength(1));
        expect(rows.single.path, '$destinationDir/beach.jpg');
        expect(rows.single.tagIds, ['holiday']);
      },
    );
  });
}
