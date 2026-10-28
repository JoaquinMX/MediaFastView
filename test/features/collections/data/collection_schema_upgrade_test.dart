import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/duplicates/data/isar/image_lookup_history_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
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
    'existing schemas upgrade without losing media or starting analysis',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'collections-schema-upgrade-',
      );
      // These are the thirteen schemas present before Collections was added.
      final previousSchemas = isarCollectionSchemas.take(13).toList();
      expect(
        previousSchemas.last.name,
        ImageLookupHistoryCollectionSchema.name,
      );
      final previous = IsarDatabase(
        schemas: previousSchemas,
        name: 'schema-upgrade',
        directoryResolver: () async => directory,
      );
      final upgraded = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'schema-upgrade',
        directoryResolver: () async => directory,
      );
      addTearDown(() async {
        await previous.close();
        await upgraded.close();
        await directory.delete(recursive: true);
      });
      final oldIsar = await previous.open();
      final modified = DateTime.utc(2026);
      await oldIsar.writeTxn(() async {
        await oldIsar.collection<DirectoryCollection>().put(
          DirectoryCollection(
            directoryId: 'root',
            path: '/library',
            name: 'Library',
            profileIds: <String>['profile'],
            tagIds: <String>['tag'],
            lastModified: modified,
            bookmarkData: 'retained-bookmark',
          ),
        );
        await oldIsar.collection<MediaCollection>().put(
          MediaCollection(
            mediaId: 'original-id',
            path: '/library/photo.jpg',
            name: 'photo.jpg',
            type: MediaType.image,
            size: 10,
            lastModified: modified,
            tagIds: <String>['tag'],
            directoryId: 'root',
          ),
        );
        await oldIsar.collection<ImageLookupHistoryCollection>().put(
          ImageLookupHistoryCollection(
            sessionId: 'old-search',
            profileId: 'profile',
            createdAt: modified,
            payloadJson: '{}',
          ),
        );
      });
      await previous.close();
      final isar = await upgraded.open();
      final repository = IsarCollectionsRepository(upgraded);
      expect(
        (await repository.pageCollections(profileId: 'profile')).collections,
        isEmpty,
      );
      expect(
        await repository.getActiveAnalysisJobs(profileId: 'profile'),
        isEmpty,
      );
      final media =
          (await isar.collection<MediaCollection>().where().findAll()).single;
      expect(media.mediaId, 'original-id');
      expect(media.tagIds, <String>['tag']);
      expect(
        (await isar.collection<DirectoryCollection>().where().findAll())
            .single
            .bookmarkData,
        'retained-bookmark',
      );
      final saved = await repository.saveManualCollection(
        profileId: 'profile',
        name: 'Independent organization',
        assets: <CollectionAsset>[
          CollectionAsset(
            mediaId: media.mediaId,
            path: media.path,
            revision: 'revision',
            type: media.type,
            size: media.size,
            lastModified: media.lastModified,
          ),
        ],
        provenance: 'upgrade regression',
      );
      await repository.clearDerivedData(profileId: 'profile');
      await isar.writeTxn(
        () => isar.collection<ImageLookupHistoryCollection>().clear(),
      );
      await upgraded.close();
      final restarted = IsarCollectionsRepository(upgraded);
      expect(
        (await restarted.getMembers(
          profileId: 'profile',
          collectionId: saved.id,
        )).totalCount,
        1,
      );
      expect(
        (await restarted.getCollection(
          profileId: 'profile',
          collectionId: saved.id,
        ))!.kind,
        CollectionKind.manual,
      );
    },
    skip: !canRun,
  );
}
