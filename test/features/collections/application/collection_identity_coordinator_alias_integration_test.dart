import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/file_transfer_result.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/application/collection_identity_coordinator.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/data/identity/isar_collection_move_evidence_store.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:path/path.dart' as p;

const String _isarCorePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

final bool _canRun =
    Platform.isMacOS &&
    File(_isarCorePath).existsSync() &&
    Directory('/private/tmp').existsSync();

void main() {
  setUpAll(() async {
    if (!_canRun) {
      return;
    }
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: File(_isarCorePath).absolute.path,
        Abi.macosX64: File(_isarCorePath).absolute.path,
      },
    );
  });

  test(
    'cross-profile move round trip keeps catalog path, UUIDs, cover, and provenance',
    () async {
      final Directory root = await Directory(
        '/private/tmp',
      ).createTemp('collections-identity-roundtrip-');
      final Directory photos = await Directory(
        p.join(root.path, 'photos'),
      ).create();
      final Directory destination = await Directory(
        p.join(root.path, 'destination'),
      ).create();
      final String aliasRoot = p.join('/tmp', p.basename(root.path));
      final String aliasDestination = p.join(aliasRoot, 'destination');
      expect(
        await Directory(aliasDestination).resolveSymbolicLinks(),
        await destination.resolveSymbolicLinks(),
      );

      final File photosFile = File(p.join(photos.path, 'people-one.jpg'));
      await photosFile.writeAsBytes(<int>[1, 2, 3, 4, 5]);
      final FileStat initialStat = await photosFile.stat();
      final String initialRevision = collectionAssetRevision(
        size: initialStat.size,
        lastModified: initialStat.modified,
      );
      final Directory databaseDirectory = await Directory.systemTemp.createTemp(
        'collections-identity-roundtrip-db-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'identity_roundtrip_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => databaseDirectory,
      );
      await database.open();
      final _FakeBookmarks bookmarks = _FakeBookmarks(<String, String>{
        'photos-root': photos.path,
        'destination-root': destination.path,
        'b-picker-destination': aliasDestination,
      });
      final IsarCollectionsRepository collections = IsarCollectionsRepository(
        database,
      );
      final IsarLibraryMediaCatalog catalog = IsarLibraryMediaCatalog(
        database,
        bookmarks: bookmarks,
      );
      final CollectionIdentityCoordinator coordinator =
          CollectionIdentityCoordinator(
            collections: collections,
            catalog: catalog,
            journal: collections,
            moveEvidence: IsarCollectionMoveEvidenceStore(database),
            profileExists: (_) async => true,
            bookmarks: bookmarks,
            receiptDirectory: () async =>
                Directory(p.join(databaseDirectory.path, 'move-receipts')),
            reconcileCatalog: (profileId, source, result, bookmarkData) async =>
                source.copyWith(path: result.destinationPath),
          );
      addTearDown(() async {
        await catalog.dispose();
        await database.close();
        await databaseDirectory.delete(recursive: true);
        await root.delete(recursive: true);
      });

      final Isar isar = database.instance;
      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().putAll(
          <DirectoryCollection>[
            DirectoryCollection(
              directoryId: 'photos-root',
              path: photos.path,
              name: 'photos',
              tagIds: const <String>[],
              profileIds: const <String>['profile-a', 'profile-b'],
              lastModified: DateTime.utc(2026),
              bookmarkData: 'photos-root',
            ),
            DirectoryCollection(
              directoryId: 'destination-root',
              path: destination.path,
              name: 'destination',
              tagIds: const <String>[],
              profileIds: const <String>['profile-a'],
              lastModified: DateTime.utc(2026),
              bookmarkData: 'destination-root',
            ),
          ],
        );
        await isar.collection<MediaCollection>().put(
          _media(
            mediaId: 'people-one-media',
            path: photosFile.path,
            directoryId: 'photos-root',
            size: initialStat.size,
            lastModified: initialStat.modified,
          ),
        );
      });

      final MediaEntity initialMedia = MediaEntity(
        id: 'people-one-media',
        path: photosFile.path,
        name: p.basename(photosFile.path),
        type: MediaType.image,
        size: initialStat.size,
        lastModified: initialStat.modified,
        tagIds: const <String>[],
        directoryId: 'photos-root',
        bookmarkData: 'photos-root',
      );
      final CollectionAsset initialAsset = CollectionAsset(
        mediaId: initialMedia.id,
        path: initialMedia.path,
        revision: initialRevision,
        type: initialMedia.type,
        size: initialMedia.size,
        lastModified: initialMedia.lastModified,
        directoryId: initialMedia.directoryId,
        bookmarkData: 'photos-root',
      );
      final CollectionAssetRef initialA = await collections.ensureAsset(
        profileId: 'profile-a',
        asset: initialAsset,
      );
      final CollectionAssetRef initialB = await collections.ensureAsset(
        profileId: 'profile-b',
        asset: initialAsset,
      );
      final collectionA = await collections.saveManualCollection(
        profileId: 'profile-a',
        name: 'People A',
        assets: <CollectionAsset>[initialAsset],
        provenance: 'roundtrip-source',
      );
      expect(
        (await collections.getCollection(
          profileId: 'profile-a',
          collectionId: collectionA.id,
        ))?.profileId,
        'profile-a',
      );
      final collectionB = await collections.saveManualCollection(
        profileId: 'profile-b',
        name: 'People B',
        assets: <CollectionAsset>[initialAsset],
        provenance: 'roundtrip-source',
      );
      expect(
        (await collections.getCollection(
          profileId: 'profile-b',
          collectionId: collectionB.id,
        ))?.profileId,
        'profile-b',
      );
      await collections.setCoverAsset(
        profileId: 'profile-a',
        collectionId: collectionA.id,
        assetId: initialA.assetId,
      );
      await collections.setCoverAsset(
        profileId: 'profile-b',
        collectionId: collectionB.id,
        assetId: initialB.assetId,
      );

      final CollectionMoveIntent firstIntent = await coordinator.prepareMove(
        profileId: 'profile-b',
        source: initialMedia,
        destinationDirectoryPath: aliasDestination,
        sourceBookmarkData: 'photos-root',
        destinationBookmarkData: 'b-picker-destination',
      );
      expect(
        firstIntent.entry.profileIds,
        unorderedEquals(<String>['profile-a', 'profile-b']),
      );
      final FileTransferResult firstResult = await coordinator.executeMove(
        firstIntent,
        () => _moveAndReindex(
          isar,
          sourcePath: photosFile.path,
          destinationPath: p.join(destination.path, 'people-one.jpg'),
          receiptDestinationPath: p.join(aliasDestination, 'people-one.jpg'),
          directoryId: 'destination-root',
          size: initialStat.size,
        ),
      );
      await coordinator.settleMove(firstIntent, firstResult);

      final String destinationPath = p.join(destination.path, 'people-one.jpg');
      final CollectionAssetRef movedA = (await _referencesAt(
        collections,
        destinationPath,
      )).singleWhere((asset) => asset.profileId == 'profile-a');
      final CollectionAssetRef movedB = (await _referencesAt(
        collections,
        destinationPath,
      )).singleWhere((asset) => asset.profileId == 'profile-b');
      expect(movedA.assetId, initialA.assetId);
      expect(movedB.assetId, initialB.assetId);
      expect(movedA.availability, CollectionAssetAvailability.available);
      expect(movedB.availability, CollectionAssetAvailability.accessDenied);
      expect((await collections.pageAssetRefs()).references, hasLength(2));

      final LibraryCatalogAsset indexedDestination = (await catalog
          .resolvePaths(
            profileId: 'profile-a',
            paths: <String>[destinationPath],
          ))[destinationPath]!;
      final CollectionAssetRef ensuredAfterMove = await collections.ensureAsset(
        profileId: 'profile-a',
        asset: _collectionAsset(indexedDestination),
      );
      expect(ensuredAfterMove.assetId, initialA.assetId);
      expect((await collections.pageAssetRefs()).references, hasLength(2));

      final FileStat movedStat = await File(destinationPath).stat();
      final MediaEntity movedMedia = MediaEntity(
        id: indexedDestination.mediaId,
        path: indexedDestination.path,
        name: indexedDestination.name,
        type: indexedDestination.type,
        size: indexedDestination.size,
        lastModified: indexedDestination.lastModified,
        tagIds: indexedDestination.tagIds,
        directoryId: indexedDestination.directoryId,
        bookmarkData: indexedDestination.bookmarkData,
      );
      final CollectionMoveIntent returnIntent = await coordinator.prepareMove(
        profileId: 'profile-a',
        source: movedMedia,
        destinationDirectoryPath: photos.path,
        sourceBookmarkData: 'destination-root',
        destinationBookmarkData: 'photos-root',
      );
      final FileTransferResult returnResult = await coordinator.executeMove(
        returnIntent,
        () => _moveAndReindex(
          isar,
          sourcePath: destinationPath,
          destinationPath: photosFile.path,
          receiptDestinationPath: photosFile.path,
          directoryId: 'photos-root',
          size: movedStat.size,
        ),
      );
      await coordinator.settleMove(returnIntent, returnResult);

      final List<CollectionAssetRef> returned = await _referencesAt(
        collections,
        photosFile.path,
      );
      expect(returned, hasLength(2));
      final Map<String, CollectionAssetRef> returnedByProfile =
          <String, CollectionAssetRef>{
            for (final reference in returned) reference.profileId: reference,
          };
      expect(returnedByProfile['profile-a']!.assetId, initialA.assetId);
      expect(returnedByProfile['profile-b']!.assetId, initialB.assetId);
      expect(
        returnedByProfile.values.map((asset) => asset.availability),
        everyElement(CollectionAssetAvailability.available),
      );
      expect((await collections.pageAssetRefs()).references, hasLength(2));

      for (final profile in <String>['profile-a', 'profile-b']) {
        final current = (await catalog.resolvePaths(
          profileId: profile,
          paths: <String>[photosFile.path],
        ))[photosFile.path]!;
        final ensured = await collections.ensureAsset(
          profileId: profile,
          asset: _collectionAsset(current),
        );
        expect(
          ensured.assetId,
          profile == 'profile-a' ? initialA.assetId : initialB.assetId,
        );
        final String collectionId = profile == 'profile-a'
            ? collectionA.id
            : collectionB.id;
        final collection = await collections.getCollection(
          profileId: profile,
          collectionId: collectionId,
        );
        expect(collection?.coverAssetId, ensured.assetId);
        final member = await collections.getMember(
          profileId: profile,
          collectionId: collectionId,
          assetId: ensured.assetId,
        );
        expect(member, isNotNull);
        expect(member!.asset.path, photosFile.path);
        expect(member.contributions, hasLength(1));
        expect(
          member.contributions.single.provenance,
          contains('roundtrip-source'),
        );
      }
      expect(bookmarks.starts.length, bookmarks.stops.length);
      expect(bookmarks.starts.toSet(), containsAll(bookmarks.stops.toSet()));
    },
    skip: _canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

Future<FileTransferResult> _moveAndReindex(
  Isar isar, {
  required String sourcePath,
  required String destinationPath,
  required String receiptDestinationPath,
  required String directoryId,
  required int size,
}) async {
  await File(sourcePath).rename(destinationPath);
  final FileStat stat = await File(destinationPath).stat();
  await isar.writeTxn(() async {
    final MediaCollection row = (await isar
        .collection<MediaCollection>()
        .filter()
        .mediaIdEqualTo('people-one-media')
        .findFirst())!;
    row.path = destinationPath;
    row.directoryId = directoryId;
    row.size = stat.size;
    row.lastModified = stat.modified;
    await isar.collection<MediaCollection>().put(row);
  });
  return FileTransferResult(
    sourcePath: sourcePath,
    destinationPath: receiptDestinationPath,
    renamed: false,
    sameVolume: true,
    size: stat.size,
    lastModified: stat.modified,
    isDirectory: false,
  );
}

Future<List<CollectionAssetRef>> _referencesAt(
  IsarCollectionsRepository collections,
  String path,
) async => (await collections.pageAssetRefs(path: path)).references;

CollectionAsset _collectionAsset(LibraryCatalogAsset asset) => CollectionAsset(
  mediaId: asset.mediaId,
  path: asset.path,
  revision: asset.revision,
  type: asset.type,
  size: asset.size,
  lastModified: asset.lastModified,
  directoryId: asset.directoryId,
  tagIds: asset.tagIds,
  bookmarkData: asset.bookmarkData,
);

MediaCollection _media({
  required String mediaId,
  required String path,
  required String directoryId,
  required int size,
  required DateTime lastModified,
}) => MediaCollection(
  mediaId: mediaId,
  path: path,
  name: p.basename(path),
  type: MediaType.image,
  size: size,
  lastModified: lastModified,
  tagIds: const <String>[],
  directoryId: directoryId,
);

final class _FakeBookmarks implements BookmarkService {
  _FakeBookmarks(this.paths);

  final Map<String, String> paths;
  final List<String> starts = <String>[];
  final List<String> stops = <String>[];

  @override
  Future<String> startAccessingBookmark(String bookmarkData) async {
    starts.add(bookmarkData);
    return paths[bookmarkData]!;
  }

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {
    stops.add(bookmarkData);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
