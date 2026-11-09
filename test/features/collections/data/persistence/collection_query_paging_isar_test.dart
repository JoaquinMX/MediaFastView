import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

void main() {
  final bool canRun = Platform.isMacOS && File(_corePath).existsSync();

  setUpAll(() async {
    if (!canRun) {
      return;
    }
    await Isar.initializeIsarCore(
      libraries: <Abi, String>{
        Abi.macosArm64: File(_corePath).absolute.path,
        Abi.macosX64: File(_corePath).absolute.path,
      },
    );
  });

  test(
    'member pages chain with stable cursors and visit every row once',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-paging-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final saved = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Paging chain',
        assets: <CollectionAsset>[
          for (var index = 0; index < 250; index += 1)
            _asset(
              mediaId: 'chain-media-$index',
              path: '/library/chain-$index.jpg',
              revision: 'rev-$index',
            ),
        ],
        provenance: 'paging-fixture',
      );

      final seen = <String>[];
      String? cursor;
      var pages = 0;
      while (true) {
        final page = await repository.getMembers(
          profileId: 'profile-a',
          collectionId: saved.id,
          afterAssetId: cursor,
          limit: 100,
        );
        expect(page.totalCount, 250);
        expect(page.availableCount, 250);
        pages += 1;
        for (final member in page.members) {
          expect(seen, isNot(contains(member.asset.assetId)));
          seen.add(member.asset.assetId);
        }
        if (!page.hasMore) {
          expect(page.nextCursor, isNull);
          break;
        }
        expect(page.nextCursor, isNotNull);
        expect(page.members, isNotEmpty);
        expect(page.nextCursor, page.members.last.asset.assetId);
        cursor = page.nextCursor;
      }
      expect(pages, 3);
      expect(seen, hasLength(250));

      // A second traversal from scratch yields the identical stable order.
      final reseen = <String>[];
      String? cursor2;
      while (true) {
        final page = await repository.getMembers(
          profileId: 'profile-a',
          collectionId: saved.id,
          afterAssetId: cursor2,
          limit: 100,
        );
        reseen.addAll(page.members.map((member) => member.asset.assetId));
        if (!page.hasMore) {
          break;
        }
        cursor2 = page.nextCursor;
      }
      expect(reseen, seen);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'page boundaries walk the full ordering one row at a time',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-boundary-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final saved = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Boundaries',
        assets: <CollectionAsset>[
          for (var index = 0; index < 5; index += 1)
            _asset(
              mediaId: 'boundary-media-$index',
              path: '/library/boundary-$index.jpg',
              revision: 'rev-$index',
            ),
        ],
        provenance: 'paging-fixture',
      );

      final full = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
        limit: 100,
      );
      expect(full.members, hasLength(5));
      expect(full.hasMore, isFalse);
      final expected = full.members
          .map((member) => member.asset.assetId)
          .toList(growable: false);

      final stepped = <String>[];
      String? cursor;
      for (var step = 0; step < 5; step += 1) {
        final page = await repository.getMembers(
          profileId: 'profile-a',
          collectionId: saved.id,
          afterAssetId: cursor,
          limit: 1,
        );
        expect(page.members, hasLength(1));
        expect(page.totalCount, 5);
        stepped.add(page.members.single.asset.assetId);
        cursor = page.nextCursor;
        if (step < 4) {
          expect(page.hasMore, isTrue);
          expect(cursor, isNotNull);
        } else {
          expect(page.hasMore, isFalse);
          expect(cursor, isNull);
        }
      }
      expect(stepped, expected);

      final empty = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
        afterAssetId: expected.last,
        limit: 100,
      );
      expect(empty.members, isEmpty);
      expect(empty.hasMore, isFalse);
      expect(empty.nextCursor, isNull);
      expect(empty.totalCount, 5);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'duplicate contributions stay on one member with stable ordering',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-duplicates-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final asset = _asset(
        mediaId: 'dup-media',
        path: '/library/dup.jpg',
        revision: 'rev-dup',
      );
      final saved = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Duplicates',
        assets: <CollectionAsset>[asset],
        provenance: 'first-dialog',
      );
      await repository.addExplicitMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
        assets: <CollectionAsset>[asset],
        provenance: 'second-dialog',
      );

      final page = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
      );
      expect(page.totalCount, 1);
      expect(page.availableCount, 1);
      expect(page.members, hasLength(1));
      expect(page.members.single.contributions, hasLength(2));
      final sourceIds = page.members.single.contributions
          .map((contribution) => contribution.sourceId)
          .toSet();
      expect(sourceIds, <String>{'first-dialog', 'second-dialog'});

      // Single-row and window hydration agree on the same contribution order.
      final single = await repository.getMember(
        profileId: 'profile-a',
        collectionId: saved.id,
        assetId: page.members.single.asset.assetId,
      );
      expect(single, isNotNull);
      expect(
        single!.contributions.map((contribution) => contribution.sourceId),
        page.members.single.contributions.map(
          (contribution) => contribution.sourceId,
        ),
      );
      final window = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: saved.id,
        anchorAssetId: page.members.single.asset.assetId,
      );
      expect(window.members, hasLength(1));
      expect(
        window.members.single.contributions.map(
          (contribution) => contribution.sourceId,
        ),
        page.members.single.contributions.map(
          (contribution) => contribution.sourceId,
        ),
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'empty collections and unknown anchors return empty pages',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-empty-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final empty = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Empty',
        kind: CollectionKind.manual,
      );

      final page = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: empty.id,
      );
      expect(page.members, isEmpty);
      expect(page.hasMore, isFalse);
      expect(page.nextCursor, isNull);
      expect(page.totalCount, 0);
      expect(page.availableCount, 0);

      final window = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: empty.id,
        anchorAssetId: 'no-such-asset',
      );
      expect(window.members, isEmpty);
      expect(window.anchorIndex, -1);
      expect(window.hasEarlier, isFalse);
      expect(window.hasLater, isFalse);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'member paging and windows are isolated per profile',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-isolation-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final saved = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Private',
        assets: <CollectionAsset>[
          _asset(
            mediaId: 'private-media',
            path: '/library/private.jpg',
            revision: 'rev-private',
          ),
        ],
        provenance: 'paging-fixture',
      );
      final anchorAssetId = (await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
      )).members.single.asset.assetId;

      await expectLater(
        repository.getMembers(profileId: 'profile-b', collectionId: saved.id),
        throwsStateError,
      );
      await expectLater(
        repository.getMember(
          profileId: 'profile-b',
          collectionId: saved.id,
          assetId: anchorAssetId,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.getMemberWindow(
          profileId: 'profile-b',
          collectionId: saved.id,
          anchorAssetId: anchorAssetId,
        ),
        throwsStateError,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'member window centers the anchor and reports edges',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-window-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final saved = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Window',
        assets: <CollectionAsset>[
          for (var index = 0; index < 10; index += 1)
            _asset(
              mediaId: 'window-media-$index',
              path: '/library/window-$index.jpg',
              revision: 'rev-$index',
            ),
        ],
        provenance: 'paging-fixture',
      );
      final full = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
        limit: 100,
      );
      final ordered = full.members
          .map((member) => member.asset.assetId)
          .toList(growable: false);
      expect(ordered, hasLength(10));

      final middle = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: saved.id,
        anchorAssetId: ordered[5],
        before: 3,
        after: 3,
      );
      expect(
        middle.members.map((member) => member.asset.assetId),
        ordered.sublist(2, 9),
      );
      expect(middle.anchorIndex, 3);
      expect(middle.hasEarlier, isTrue);
      expect(middle.hasLater, isTrue);

      final atStart = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: saved.id,
        anchorAssetId: ordered.first,
        before: 5,
        after: 2,
      );
      expect(atStart.anchorIndex, 0);
      expect(atStart.hasEarlier, isFalse);
      expect(atStart.hasLater, isTrue);
      expect(
        atStart.members.map((member) => member.asset.assetId),
        ordered.sublist(0, 3),
      );

      final atEnd = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: saved.id,
        anchorAssetId: ordered.last,
        before: 2,
        after: 5,
      );
      expect(atEnd.anchorIndex, 2);
      expect(atEnd.hasEarlier, isTrue);
      expect(atEnd.hasLater, isFalse);
      expect(
        atEnd.members.map((member) => member.asset.assetId),
        ordered.sublist(7, 10),
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'missing asset references fail member hydration',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-missing-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final saved = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Dangling',
        assets: <CollectionAsset>[
          _asset(
            mediaId: 'dangling-media',
            path: '/library/dangling.jpg',
            revision: 'rev-dangling',
          ),
        ],
        provenance: 'paging-fixture',
      );
      final assetId = (await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
      )).members.single.asset.assetId;

      final Isar isar = database.instance;
      await isar.writeTxn(() async {
        await isar
            .collection<CollectionAssetRecord>()
            .filter()
            .assetIdEqualTo(assetId)
            .deleteAll();
      });

      await expectLater(
        repository.getMembers(profileId: 'profile-a', collectionId: saved.id),
        throwsStateError,
      );
      await expectLater(
        repository.getMemberWindow(
          profileId: 'profile-a',
          collectionId: saved.id,
          anchorAssetId: assetId,
        ),
        throwsStateError,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

Future<IsarDatabase> _openDatabase(Directory directory) async {
  final database = IsarDatabase(
    schemas: isarCollectionSchemas,
    name: 'collections_paging_${DateTime.now().microsecondsSinceEpoch}',
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}

CollectionAsset _asset({
  required String mediaId,
  required String path,
  required String revision,
}) => CollectionAsset(
  mediaId: mediaId,
  path: path,
  revision: revision,
  type: MediaType.image,
  size: 1024,
  lastModified: DateTime.utc(2026, 1, 1),
  directoryId: 'root-a',
  tagIds: const <String>[],
);
