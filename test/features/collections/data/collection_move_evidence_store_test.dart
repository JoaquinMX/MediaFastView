import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/identity/isar_collection_move_evidence_store.dart';
import 'package:media_fast_view/features/collections/data/identity/collection_directory_identity_reconciler.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/isar_flutter_libs/macos/libisar.dylib';

void main() {
  final canRun = Platform.isMacOS && File(_corePath).existsSync();
  setUpAll(() async {
    if (canRun) {
      await Isar.initializeIsarCore(
        libraries: <Abi, String>{
          Abi.macosArm64: File(_corePath).absolute.path,
          Abi.macosX64: File(_corePath).absolute.path,
        },
      );
    }
  });

  test(
    'pre-move source proof survives restart and cleanup stays profile scoped',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'collection-move-evidence-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'move-evidence-test',
        directoryResolver: () async => directory,
      );
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final first = IsarCollectionMoveEvidenceStore(database);
      final a = _asset('a', 'profile-a', 'r1');
      final b = _asset('b', 'profile-b', 'r1');
      await first.saveVerifiedAssets('operation', <CollectionAssetRef>[a, b]);
      await first.saveVerifiedAssets('operation', <CollectionAssetRef>[a]);
      await database.close();

      final restarted = IsarCollectionMoveEvidenceStore(database);
      expect(
        await restarted.verifiedAssetIds('operation', <CollectionAssetRef>[
          a,
          b,
        ]),
        <String>{'a', 'b'},
      );
      expect(
        await restarted.verifiedAssetIds(
          'other-operation',
          <CollectionAssetRef>[a],
        ),
        isEmpty,
      );
      expect(
        await restarted.verifiedAssetIds('operation', <CollectionAssetRef>[
          _asset('a', 'profile-a', 'replaced'),
        ]),
        isEmpty,
      );
      await restarted.deleteProfile('profile-a');
      expect(
        await restarted.verifiedAssetIds('operation', <CollectionAssetRef>[
          a,
          b,
        ]),
        <String>{'b'},
      );
      await restarted.deleteOperation('operation');
      expect(
        await restarted.verifiedAssetIds('operation', <CollectionAssetRef>[b]),
        isEmpty,
      );
      await expectLater(
        restarted.saveVerifiedAssets(
          'oversized',
          List<CollectionAssetRef>.filled(257, b),
        ),
        throwsArgumentError,
      );
    },
    skip: !canRun,
  );

  test(
    'directory identity replay preserves both profiles and streams moved rows',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'collection-directory-identity-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'directory-identity-test',
        directoryResolver: () async => directory,
      );
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final isar = await database.open();
      const oldRoot = '/source/album';
      const newRoot = '/destination/album';
      const otherRoot = '/source/Album/unmoved';
      final oldDirectoryId = generateDirectoryId(oldRoot);
      final otherDirectoryId = generateDirectoryId(otherRoot);
      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().put(
          DirectoryCollection(
            directoryId: oldDirectoryId,
            path: oldRoot,
            name: 'album',
            tagIds: <String>['a-tag', 'b-tag'],
            profileIds: <String>['a', 'b'],
            lastModified: DateTime.utc(2026),
            bookmarkData: 'shared-folder-bookmark',
          ),
        );
        await isar.collection<DirectoryCollection>().put(
          DirectoryCollection(
            directoryId: otherDirectoryId,
            path: otherRoot,
            name: 'unmoved',
            tagIds: <String>[],
            profileIds: <String>['a'],
            lastModified: DateTime.utc(2026),
          ),
        );
        await isar.collection<MediaCollection>().putAll(<MediaCollection>[
          MediaCollection(
            mediaId: 'case-distinct-unmoved',
            path: '$otherRoot/unmoved.jpg',
            name: 'unmoved.jpg',
            type: MediaType.image,
            size: 10,
            lastModified: DateTime.utc(2026),
            tagIds: <String>[],
            directoryId: otherDirectoryId,
          ),
          for (var index = 0; index < 600; index++)
            MediaCollection(
              mediaId: 'physical-$index',
              path: '$oldRoot/$index.jpg',
              name: '$index.jpg',
              type: MediaType.image,
              size: 10,
              lastModified: DateTime.utc(2026),
              tagIds: <String>['a-tag', 'b-tag'],
              directoryId: oldDirectoryId,
            ),
        ]);
      });
      final remaps = <Map<String, String>>[];
      var interruptsScopeWrite = true;
      final reconciler = CollectionDirectoryIdentityReconciler(
        database,
        remapAnalysisScopes: (replacements) async {
          expect(replacements.length, lessThanOrEqualTo(256));
          remaps.add(Map<String, String>.of(replacements));
          if (interruptsScopeWrite) {
            interruptsScopeWrite = false;
            throw StateError('exit after physical root rekey');
          }
        },
      );
      await expectLater(
        reconciler.reconcileTree(oldRoot, newRoot),
        throwsStateError,
      );
      // The scope callback is replayed even though the old directory row was
      // already replaced before the interruption.
      await reconciler.reconcileTree(oldRoot, newRoot);
      final newId = generateDirectoryId(newRoot);
      expect(remaps, everyElement(<String, String>{oldDirectoryId: newId}));
      expect(remaps.length, 2);
      final root = await isar.collection<DirectoryCollection>().get(
        computeDirectoryCollectionId(newId),
      );
      expect(root!.profileIds, <String>['a', 'b']);
      expect(root.tagIds, <String>['a-tag', 'b-tag']);
      expect(root.bookmarkData, 'shared-folder-bookmark');
      expect(
        (await isar.collection<DirectoryCollection>().get(
          computeDirectoryCollectionId(otherDirectoryId),
        ))!.path,
        otherRoot,
      );
      // Simulate exit after the directory transaction but before the media-link
      // transaction, then replay solely from deterministic source/dest paths.
      final stale = await isar.collection<MediaCollection>().get(
        mediaCollectionIdFromMediaId('physical-1'),
      );
      await isar.writeTxn(() async {
        stale!.directoryId = oldDirectoryId;
        await isar.collection<MediaCollection>().put(stale);
      });
      await reconciler.reconcileTree(oldRoot, newRoot);
      expect(
        (await isar.collection<MediaCollection>().get(stale!.id))!.directoryId,
        newId,
      );
      final source = IsarMediaDataSource(database, profileId: 'a');
      var count = 0;
      await for (final page in source.streamMediaUnderPath(oldRoot)) {
        expect(page.length, lessThanOrEqualTo(256));
        count += page.length;
        await isar.writeTxn(() async {
          for (final row in page) {
            final record = await isar.collection<MediaCollection>().get(
              mediaCollectionIdFromMediaId(row.id),
            );
            record!.path = '$newRoot/${row.name}';
            await isar.collection<MediaCollection>().put(record);
          }
        });
      }
      expect(count, 600);
      final unmoved = await isar.collection<MediaCollection>().get(
        mediaCollectionIdFromMediaId('case-distinct-unmoved'),
      );
      expect(unmoved!.path, '$otherRoot/unmoved.jpg');
      expect(unmoved.directoryId, otherDirectoryId);
      expect(
        await isar
            .collection<MediaCollection>()
            .filter()
            .pathStartsWith('$oldRoot/')
            .count(),
        0,
      );
    },
    skip: !canRun,
  );
}

CollectionAssetRef _asset(String assetId, String profileId, String revision) =>
    CollectionAssetRef(
      assetId: assetId,
      profileId: profileId,
      mediaId: 'physical-file',
      path: '/library/photo.jpg',
      name: 'photo.jpg',
      revision: revision,
      type: MediaType.image,
      size: 10,
      lastModified: DateTime.utc(2026),
      directoryId: 'root',
      availability: CollectionAssetAvailability.available,
      lastObservedAt: DateTime.utc(2026),
    );
