import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/application/collection_selection.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:path/path.dart' as p;

const String _isarCorePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

class _IntegrationBookmarkService implements BookmarkService {
  _IntegrationBookmarkService(this.paths, {Set<String>? revoked})
    : revoked = revoked ?? <String>{};

  final Map<String, String> paths;
  final Set<String> revoked;

  @override
  Future<String> startAccessingBookmark(String bookmarkData) async {
    if (revoked.contains(bookmarkData)) {
      throw StateError('Bookmark revoked.');
    }
    final path = paths[bookmarkData];
    if (path == null) {
      throw StateError('Unknown bookmark.');
    }
    return path;
  }

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final bool canRun = Platform.isMacOS && File(_isarCorePath).existsSync();

  setUpAll(() async {
    if (!canRun) {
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
    'explicit member pages persist all collection kinds atomically and bounded',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-explicit-pages-',
      );
      final Directory libraryDirectory = await Directory.systemTemp.createTemp(
        'collections-explicit-library-',
      );
      final Directory nestedDirectory = await Directory(
        p.join(libraryDirectory.path, 'nested'),
      ).create();
      final Directory aliasDirectory = await Directory(
        '/tmp',
      ).createTemp('collections-explicit-alias-');
      final String aliasCanonicalPath = await aliasDirectory
          .resolveSymbolicLinks();
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'collections_explicit_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      final Isar isar = database.instance;
      final DateTime modifiedAt = DateTime.utc(2026, 10, 15, 12);
      const int imageCount = 700;
      const String profileId = 'profile-a';
      await Future.wait<void>(<Future<void>>[
        for (var index = 0; index < imageCount; index += 1)
          File(p.join(libraryDirectory.path, '$index.jpg')).create(),
        File(p.join(libraryDirectory.path, 'video.mp4')).create(),
        File(p.join(nestedDirectory.path, 'nested.jpg')).create(),
        File(p.join(aliasCanonicalPath, 'alias.jpg')).create(),
      ]);

      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().putAll(
          <DirectoryCollection>[
            DirectoryCollection(
              directoryId: 'root-a',
              path: libraryDirectory.path,
              name: 'Library',
              tagIds: <String>[],
              profileIds: <String>[profileId],
              lastModified: modifiedAt,
              bookmarkData: 'profile-a-root-bookmark',
            ),
            DirectoryCollection(
              directoryId: 'root-nested',
              path: nestedDirectory.path,
              name: 'Nested',
              tagIds: <String>[],
              profileIds: <String>[profileId],
              lastModified: modifiedAt,
              bookmarkData: 'revoked-nested-bookmark',
            ),
            DirectoryCollection(
              directoryId: 'root-alias',
              path: aliasDirectory.path,
              name: 'Alias',
              tagIds: <String>[],
              profileIds: <String>[profileId],
              lastModified: modifiedAt,
              bookmarkData: 'profile-a-alias-bookmark',
            ),
          ],
        );
        await isar.collection<MediaCollection>().putAll(<MediaCollection>[
          for (var index = 0; index < imageCount; index += 1)
            _media(index, modifiedAt, libraryDirectory.path),
          MediaCollection(
            mediaId: 'paged-video',
            path: p.join(libraryDirectory.path, 'video.mp4'),
            name: 'video.mp4',
            type: MediaType.video,
            size: 8192,
            lastModified: modifiedAt,
            tagIds: <String>[],
            directoryId: 'root-a',
            bookmarkData: 'video-bookmark',
          ),
          MediaCollection(
            mediaId: 'nested-overlap',
            path: p.join(nestedDirectory.path, 'nested.jpg'),
            name: 'nested.jpg',
            type: MediaType.image,
            size: 2048,
            lastModified: modifiedAt,
            tagIds: <String>[],
            directoryId: 'root-a',
            bookmarkData: 'foreign-nested-row-bookmark',
          ),
          MediaCollection(
            mediaId: 'alias-root-file',
            path: p.join(aliasCanonicalPath, 'alias.jpg'),
            name: 'alias.jpg',
            type: MediaType.image,
            size: 3072,
            lastModified: modifiedAt,
            tagIds: <String>[],
            directoryId: 'root-alias',
            bookmarkData: 'foreign-alias-row-bookmark',
          ),
        ]);
      });

      final bookmarks = _IntegrationBookmarkService(
        <String, String>{
          'profile-a-root-bookmark': libraryDirectory.path,
          'profile-a-alias-bookmark': aliasCanonicalPath,
        },
        revoked: <String>{'revoked-nested-bookmark'},
      );
      final catalog = IsarLibraryMediaCatalog(database, bookmarks: bookmarks);
      final repository = IsarCollectionsRepository(database, catalog: catalog);
      addTearDown(() async {
        await catalog.dispose();
        await database.close();
        await directory.delete(recursive: true);
        await libraryDirectory.delete(recursive: true);
        await aliasDirectory.delete(recursive: true);
      });

      await catalog.resolveMediaIds(
        profileId: profileId,
        mediaIds: const <String>['paged-0'],
      );
      final int catalogGeneration = catalog.generation;
      final CollectionEntity manualSaveTarget = await repository
          .createCollection(
            profileId: profileId,
            name: 'Manual save bookmark check',
            kind: CollectionKind.manual,
          );
      final CollectionMemberSelectionSnapshot nullBookmarkSelection =
          CollectionMemberSelectionSnapshot(<CollectionMemberSelectionIdentity>[
            _identity(_media(0, modifiedAt, libraryDirectory.path)),
          ]);
      await repository.saveManualCollectionPages(
        profileId: profileId,
        collectionId: manualSaveTarget.id,
        pages: nullBookmarkSelection.currentAssetPages(
          catalog: catalog,
          profileId: profileId,
          isSnapshotCurrent: () => catalog.generation == catalogGeneration,
        ),
        expectedAssetCount: 1,
        provenance: 'manual-save-bookmark-check',
        isSnapshotCurrent: () => catalog.generation == catalogGeneration,
      );
      final CollectionMemberPage manualSaveMembers = await repository
          .getMembers(profileId: profileId, collectionId: manualSaveTarget.id);
      expect(manualSaveMembers.totalCount, 1);
      expect(
        manualSaveMembers.members.single.asset.bookmarkData,
        'profile-a-root-bookmark',
      );

      final MediaCollection nestedOverlapMedia = MediaCollection(
        mediaId: 'nested-overlap',
        path: p.join(nestedDirectory.path, 'nested.jpg'),
        name: 'nested.jpg',
        type: MediaType.image,
        size: 2048,
        lastModified: modifiedAt,
        tagIds: <String>[],
        directoryId: 'root-a',
        bookmarkData: 'foreign-nested-row-bookmark',
      );
      await _addSelection(
        repository: repository,
        catalog: catalog,
        catalogGeneration: catalogGeneration,
        profileId: profileId,
        collectionId: manualSaveTarget.id,
        selection: CollectionMemberSelectionSnapshot(
          <CollectionMemberSelectionIdentity>[_identity(nestedOverlapMedia)],
        ),
      );
      final CollectionMemberPage nestedMembers = await repository.getMembers(
        profileId: profileId,
        collectionId: manualSaveTarget.id,
        limit: 100,
      );
      expect(nestedMembers.totalCount, 2);
      expect(
        nestedMembers.members
            .singleWhere((member) => member.asset.mediaId == 'nested-overlap')
            .asset
            .bookmarkData,
        'profile-a-root-bookmark',
      );

      if (aliasDirectory.path != aliasCanonicalPath) {
        final MediaCollection aliasMedia = MediaCollection(
          mediaId: 'alias-root-file',
          path: p.join(aliasCanonicalPath, 'alias.jpg'),
          name: 'alias.jpg',
          type: MediaType.image,
          size: 3072,
          lastModified: modifiedAt,
          tagIds: <String>[],
          directoryId: 'root-alias',
          bookmarkData: 'foreign-alias-row-bookmark',
        );
        await _addSelection(
          repository: repository,
          catalog: catalog,
          catalogGeneration: catalogGeneration,
          profileId: profileId,
          collectionId: manualSaveTarget.id,
          selection: CollectionMemberSelectionSnapshot(
            <CollectionMemberSelectionIdentity>[_identity(aliasMedia)],
          ),
        );
        final CollectionMemberPage aliasMembers = await repository.getMembers(
          profileId: profileId,
          collectionId: manualSaveTarget.id,
          limit: 100,
        );
        expect(aliasMembers.totalCount, 3);
        expect(
          aliasMembers.members
              .singleWhere(
                (member) => member.asset.mediaId == 'alias-root-file',
              )
              .asset
              .bookmarkData,
          'profile-a-alias-bookmark',
        );
      }
      final CollectionEntity manual = await repository.createCollection(
        profileId: profileId,
        name: 'Manual',
        kind: CollectionKind.manual,
      );
      final CollectionEntity subject = await repository.createCollection(
        profileId: profileId,
        name: 'Subject',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(visionLabel: 'cat'),
      );
      final CollectionEntity person = await repository.createCollection(
        profileId: profileId,
        name: 'Person',
        kind: CollectionKind.person,
      );
      final CollectionEntity staleTarget = await repository.createCollection(
        profileId: profileId,
        name: 'Rollback target',
        kind: CollectionKind.manual,
      );
      final CollectionEntity bookmarkStaleTarget = await repository
          .createCollection(
            profileId: profileId,
            name: 'Bookmark rollback target',
            kind: CollectionKind.manual,
          );

      final selection =
          CollectionMemberSelectionSnapshot(<CollectionMemberSelectionIdentity>[
            for (var index = 0; index < imageCount; index += 1)
              _identity(_media(index, modifiedAt, libraryDirectory.path)),
          ]);
      final pageSizes = <int>[];
      Stream<ManualCollectionSavePage> manualPages() async* {
        await for (final page in selection.currentAssetPages(
          catalog: catalog,
          profileId: profileId,
          isSnapshotCurrent: () => catalog.generation == catalogGeneration,
        )) {
          pageSizes.add(page.assets.length);
          yield page;
        }
      }

      await repository
          .addExplicitMemberPages(
            profileId: profileId,
            collectionId: manual.id,
            pages: manualPages(),
            expectedAssetCount: imageCount,
            provenance: 'collection-detail-add',
            isSnapshotCurrent: () => catalog.generation == catalogGeneration,
          )
          .timeout(const Duration(seconds: 15));

      expect(pageSizes, <int>[256, 256, 188]);
      final CollectionMemberPage manualMembers = await repository.getMembers(
        profileId: profileId,
        collectionId: manual.id,
        limit: 1,
      );
      expect(manualMembers.totalCount, imageCount);
      expect(
        manualMembers.members.single.contributions.single.source,
        CollectionContributionSource.explicit,
      );
      expect(
        manualMembers.members.single.contributions.single.provenance,
        'collection-detail-add',
      );

      final CollectionMemberSelectionSnapshot videoSelection =
          CollectionMemberSelectionSnapshot(<CollectionMemberSelectionIdentity>[
            _identity(
              MediaCollection(
                mediaId: 'paged-video',
                path: p.join(libraryDirectory.path, 'video.mp4'),
                name: 'video.mp4',
                type: MediaType.video,
                size: 8192,
                lastModified: modifiedAt,
                tagIds: <String>[],
                directoryId: 'root-a',
                bookmarkData: 'video-bookmark',
              ),
            ),
          ]);
      await _addSelection(
        repository: repository,
        catalog: catalog,
        catalogGeneration: catalogGeneration,
        profileId: profileId,
        collectionId: subject.id,
        selection: videoSelection,
      ).timeout(const Duration(seconds: 15));
      final CollectionMemberPage subjectMembers = await repository.getMembers(
        profileId: profileId,
        collectionId: subject.id,
      );
      expect(subjectMembers.totalCount, 1);
      expect(subjectMembers.members.single.asset.type, MediaType.video);
      expect(
        subjectMembers.members.single.asset.bookmarkData,
        'profile-a-root-bookmark',
      );
      expect(
        subjectMembers.members.single.contributions.single.provenance,
        'collection-detail-add',
      );

      final MediaCollection firstImage = _media(
        0,
        modifiedAt,
        libraryDirectory.path,
      );
      final CollectionMemberSelectionSnapshot imageSelection =
          CollectionMemberSelectionSnapshot(<CollectionMemberSelectionIdentity>[
            _identity(firstImage),
          ]);
      await _addSelection(
        repository: repository,
        catalog: catalog,
        catalogGeneration: catalogGeneration,
        profileId: profileId,
        collectionId: person.id,
        selection: imageSelection,
      ).timeout(const Duration(seconds: 15));
      await repository.addExplicitMembers(
        profileId: profileId,
        collectionId: person.id,
        assets: <CollectionAsset>[
          _assetFromMedia(firstImage, bookmarkData: 'profile-a-root-bookmark'),
        ],
        provenance: 'legacy-explicit-add',
      );
      final CollectionMemberPage personMembers = await repository.getMembers(
        profileId: profileId,
        collectionId: person.id,
      );
      expect(personMembers.totalCount, 1);
      expect(personMembers.members.single.contributions, hasLength(2));
      expect(
        personMembers.members.single.contributions
            .map((contribution) => contribution.provenance)
            .toSet(),
        <String?>{'collection-detail-add', 'legacy-explicit-add'},
      );
      expect(
        personMembers.members.single.asset.bookmarkData,
        'profile-a-root-bookmark',
      );

      await expectLater(
        _addSelection(
          repository: repository,
          catalog: catalog,
          catalogGeneration: catalogGeneration,
          profileId: profileId,
          collectionId: person.id,
          selection: videoSelection,
        ),
        throwsArgumentError,
      );
      expect(
        (await repository.getMembers(
          profileId: profileId,
          collectionId: person.id,
        )).totalCount,
        1,
      );

      final staleSelection =
          CollectionMemberSelectionSnapshot(<CollectionMemberSelectionIdentity>[
            for (var index = 0; index < 600; index += 1)
              _identity(_media(index, modifiedAt, libraryDirectory.path)),
          ]);
      var changedDuringSave = false;
      Stream<ManualCollectionSavePage> stalePages() async* {
        await for (final page in staleSelection.currentAssetPages(
          catalog: catalog,
          profileId: profileId,
          isSnapshotCurrent: () => catalog.generation == catalogGeneration,
        )) {
          yield page;
          if (!changedDuringSave) {
            changedDuringSave = true;
            final target = await isar.collection<MediaCollection>().get(
              mediaCollectionIdFromMediaId('paged-300'),
            );
            target!.size += 1;
            await isar.collection<MediaCollection>().put(target);
          }
        }
      }

      await expectLater(
        repository
            .addExplicitMemberPages(
              profileId: profileId,
              collectionId: staleTarget.id,
              pages: stalePages(),
              expectedAssetCount: staleSelection.length,
              provenance: 'collection-detail-add',
              isSnapshotCurrent: () => catalog.generation == catalogGeneration,
            )
            .timeout(const Duration(seconds: 15)),
        throwsStateError,
      );
      expect(changedDuringSave, isTrue);
      expect(
        (await repository.getMembers(
          profileId: profileId,
          collectionId: staleTarget.id,
        )).totalCount,
        0,
      );
      expect(
        (await isar.collection<MediaCollection>().get(
          mediaCollectionIdFromMediaId('paged-300'),
        ))?.size,
        1300,
      );

      final LibraryCatalogAsset oldGrant = (await catalog.resolveMediaIds(
        profileId: profileId,
        mediaIds: const <String>['paged-1'],
      ))['paged-1']!;
      expect(oldGrant.bookmarkData, 'profile-a-root-bookmark');
      final CollectionAsset oldGrantAsset = _assetFromCatalogAsset(oldGrant);
      await isar.writeTxn(() async {
        final root = await isar.collection<DirectoryCollection>().get(
          computeDirectoryCollectionId('root-a'),
        );
        root!.bookmarkData = null;
        await isar.collection<DirectoryCollection>().put(root);
      });

      Stream<ManualCollectionSavePage> oldGrantPage() async* {
        yield ManualCollectionSavePage(
          assets: <CollectionAsset>[oldGrantAsset],
        );
      }

      await expectLater(
        repository.saveManualCollectionPages(
          profileId: profileId,
          collectionId: bookmarkStaleTarget.id,
          pages: oldGrantPage(),
          expectedAssetCount: 1,
          provenance: 'stale-root-grant',
          isSnapshotCurrent: () => true,
        ),
        throwsStateError,
      );
      expect(
        (await repository.getMembers(
          profileId: profileId,
          collectionId: bookmarkStaleTarget.id,
        )).totalCount,
        0,
      );

      await isar.writeTxn(() async {
        final root = await isar.collection<DirectoryCollection>().get(
          computeDirectoryCollectionId('root-a'),
        );
        root!.bookmarkData = 'rotated-root-bookmark';
        await isar.collection<DirectoryCollection>().put(root);
      });
      await expectLater(
        repository.addExplicitMemberPages(
          profileId: profileId,
          collectionId: bookmarkStaleTarget.id,
          pages: oldGrantPage(),
          expectedAssetCount: 1,
          provenance: 'stale-root-grant',
          isSnapshotCurrent: () => true,
        ),
        throwsStateError,
      );
      expect(
        (await repository.getMembers(
          profileId: profileId,
          collectionId: bookmarkStaleTarget.id,
        )).totalCount,
        0,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

Future<void> _addSelection({
  required IsarCollectionsRepository repository,
  required IsarLibraryMediaCatalog catalog,
  required int catalogGeneration,
  required String profileId,
  required String collectionId,
  required CollectionMemberSelectionSnapshot selection,
}) => repository.addExplicitMemberPages(
  profileId: profileId,
  collectionId: collectionId,
  pages: selection.currentAssetPages(
    catalog: catalog,
    profileId: profileId,
    isSnapshotCurrent: () => catalog.generation == catalogGeneration,
  ),
  expectedAssetCount: selection.length,
  provenance: 'collection-detail-add',
  isSnapshotCurrent: () => catalog.generation == catalogGeneration,
);

MediaCollection _media(int index, DateTime modifiedAt, String rootPath) =>
    MediaCollection(
      mediaId: 'paged-$index',
      path: p.join(rootPath, '$index.jpg'),
      name: '$index.jpg',
      type: MediaType.image,
      size: 1300,
      lastModified: modifiedAt,
      tagIds: <String>[],
      directoryId: 'root-a',
      bookmarkData: index == 0 ? null : 'media-row-bookmark-$index',
    );

CollectionMemberSelectionIdentity _identity(MediaCollection media) =>
    CollectionMemberSelectionIdentity(
      mediaId: media.mediaId,
      path: media.path,
      revision: collectionAssetRevision(
        size: media.size,
        lastModified: media.lastModified,
      ),
    );

CollectionAsset _assetFromMedia(
  MediaCollection media, {
  String? bookmarkData,
}) => CollectionAsset(
  mediaId: media.mediaId,
  path: media.path,
  revision: collectionAssetRevision(
    size: media.size,
    lastModified: media.lastModified,
  ),
  type: media.type,
  size: media.size,
  lastModified: media.lastModified,
  directoryId: media.directoryId,
  bookmarkData: bookmarkData ?? media.bookmarkData,
);

CollectionAsset _assetFromCatalogAsset(LibraryCatalogAsset asset) =>
    CollectionAsset(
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
