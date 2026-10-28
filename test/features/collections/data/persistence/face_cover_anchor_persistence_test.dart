import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _isarCorePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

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
    'persists face-cover anchor and rejects another person’s assigned anchor',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-face-cover-',
      );
      final database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final Isar isar = database.instance;
      final DateTime modifiedAt = DateTime.utc(2026, 10, 15, 12);
      await _seedLibrary(isar, modifiedAt);
      final repository = IsarCollectionsRepository(database);
      final CollectionAsset asset = _asset(modifiedAt);
      final reference = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: asset,
      );
      final CollectionEntity firstPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'First person',
        kind: CollectionKind.person,
      );
      final CollectionEntity secondPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Second person',
        kind: CollectionKind.person,
      );
      final FaceAnchor firstFace = _face(
        anchorId: 'first-face',
        assetId: reference.assetId,
        revision: asset.revision,
        modifiedAt: modifiedAt,
        left: 0.1,
      );
      final FaceAnchor secondFace = _face(
        anchorId: 'second-face',
        assetId: reference.assetId,
        revision: asset.revision,
        modifiedAt: modifiedAt,
        left: 0.6,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        name: firstPerson.name,
        anchors: <FaceAnchor>[firstFace],
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: secondPerson.id,
        name: secondPerson.name,
        anchors: <FaceAnchor>[secondFace],
      );

      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        assetId: reference.assetId,
        faceAnchorId: firstFace.id,
      );
      final CollectionEntity? saved = await repository.getCollection(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
      );
      expect(saved?.coverAssetId, reference.assetId);
      expect(saved?.coverFaceAnchorId, firstFace.id);

      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        name: firstPerson.name,
        anchors: <FaceAnchor>[firstFace],
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: firstPerson.id,
        ))?.coverFaceAnchorId,
        firstFace.id,
      );

      await expectLater(
        repository.setCoverAsset(
          profileId: 'profile-a',
          collectionId: firstPerson.id,
          assetId: reference.assetId,
          faceAnchorId: secondFace.id,
        ),
        throwsStateError,
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: firstPerson.id,
        ))?.coverFaceAnchorId,
        firstFace.id,
      );

      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        assetId: reference.assetId,
      );
      final CollectionEntity? genericCover = await repository.getCollection(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
      );
      expect(genericCover?.coverAssetId, reference.assetId);
      expect(genericCover?.coverFaceAnchorId, isNull);
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        assetId: null,
      );
      final CollectionEntity? cleared = await repository.getCollection(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
      );
      expect(cleared?.coverAssetId, isNull);
      expect(cleared?.coverFaceAnchorId, isNull);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'clears face crop when its assignment is rejected or split away',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-face-cover-lifecycle-',
      );
      final database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final DateTime modifiedAt = DateTime.utc(2026, 10, 15, 12);
      await _seedLibrary(database.instance, modifiedAt);
      final repository = IsarCollectionsRepository(database);
      final CollectionAsset asset = _asset(modifiedAt);
      final reference = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: asset,
      );
      final CollectionEntity source = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Source person',
        kind: CollectionKind.person,
      );
      final FaceAnchor rejectedFace = _face(
        anchorId: 'rejected-face',
        assetId: reference.assetId,
        revision: asset.revision,
        modifiedAt: modifiedAt,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: source.id,
        name: source.name,
        anchors: <FaceAnchor>[rejectedFace],
      );
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: source.id,
        assetId: reference.assetId,
        faceAnchorId: rejectedFace.id,
      );
      await repository.rejectFace(
        profileId: 'profile-a',
        collectionId: source.id,
        anchorId: rejectedFace.id,
        revision: asset.revision,
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: source.id,
        ))?.coverFaceAnchorId,
        isNull,
      );

      final FaceAnchor splitFace = _face(
        anchorId: 'split-face',
        assetId: reference.assetId,
        revision: asset.revision,
        modifiedAt: modifiedAt,
        left: 0.6,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: source.id,
        name: source.name,
        anchors: <FaceAnchor>[splitFace],
      );
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: source.id,
        assetId: reference.assetId,
        faceAnchorId: splitFace.id,
      );
      await repository.splitPerson(
        profileId: 'profile-a',
        sourceCollectionId: source.id,
        newCollectionId: 'split-person',
        newName: 'Split person',
        anchorIds: <String>[splitFace.id],
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: source.id,
        ))?.coverFaceAnchorId,
        isNull,
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: 'split-person',
        ))?.coverFaceAnchorId,
        isNull,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'clears face crop when derived face anchors are cleared or photo revision changes',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-face-cover-stale-',
      );
      final database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final Isar isar = database.instance;
      final DateTime modifiedAt = DateTime.utc(2026, 10, 15, 12);
      await _seedLibrary(isar, modifiedAt);
      final repository = IsarCollectionsRepository(database);
      final CollectionAsset originalAsset = _asset(modifiedAt);
      final reference = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: originalAsset,
      );
      final CollectionEntity person = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Person',
        kind: CollectionKind.person,
      );
      final FaceAnchor face = _face(
        anchorId: 'stale-face',
        assetId: reference.assetId,
        revision: originalAsset.revision,
        modifiedAt: modifiedAt,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: person.name,
        anchors: <FaceAnchor>[face],
      );
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: person.id,
        assetId: reference.assetId,
        faceAnchorId: face.id,
      );

      final media = await isar.collection<MediaCollection>().get(
        mediaCollectionIdFromMediaId('cover-media'),
      );
      media!.size += 1;
      await isar.writeTxn(() async {
        await isar.collection<MediaCollection>().put(media);
      });
      final CollectionAsset changedAsset = CollectionAsset(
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
        bookmarkData: media.bookmarkData,
      );
      await expectLater(
        repository.setCoverAsset(
          profileId: 'profile-a',
          collectionId: person.id,
          assetId: reference.assetId,
          faceAnchorId: face.id,
        ),
        throwsStateError,
      );
      await repository.ensureAsset(profileId: 'profile-a', asset: changedAsset);
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: person.id,
        ))?.coverFaceAnchorId,
        isNull,
      );

      final FaceAnchor freshFace = _face(
        anchorId: 'fresh-face',
        assetId: reference.assetId,
        revision: changedAsset.revision,
        modifiedAt: modifiedAt,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: person.name,
        anchors: <FaceAnchor>[freshFace],
      );
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: person.id,
        assetId: reference.assetId,
        faceAnchorId: freshFace.id,
      );
      await repository.clearDerivedData(profileId: 'profile-a');
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: person.id,
        ))?.coverFaceAnchorId,
        freshFace.id,
      );
      expect(
        await repository.getFaceAnchor(
          profileId: 'profile-a',
          anchorId: freshFace.id,
        ),
        isNotNull,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: freshFace.id,
        ))?.personCollectionId,
        person.id,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

Future<IsarDatabase> _openDatabase(Directory directory) async {
  final database = IsarDatabase(
    schemas: isarCollectionSchemas,
    name: 'collections_face_cover_${DateTime.now().microsecondsSinceEpoch}',
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}

Future<void> _seedLibrary(Isar isar, DateTime modifiedAt) async {
  await isar.writeTxn(() async {
    await isar.collection<DirectoryCollection>().put(
      DirectoryCollection(
        directoryId: 'root-a',
        path: '/library',
        name: 'Library',
        tagIds: <String>[],
        profileIds: <String>['profile-a'],
        lastModified: modifiedAt,
      ),
    );
    await isar.collection<MediaCollection>().put(
      MediaCollection(
        mediaId: 'cover-media',
        path: '/library/photo.jpg',
        name: 'photo.jpg',
        type: MediaType.image,
        size: 1000,
        lastModified: modifiedAt,
        tagIds: <String>[],
        directoryId: 'root-a',
        bookmarkData: 'cover-bookmark',
      ),
    );
  });
}

CollectionAsset _asset(DateTime modifiedAt) => CollectionAsset(
  mediaId: 'cover-media',
  path: '/library/photo.jpg',
  revision: collectionAssetRevision(size: 1000, lastModified: modifiedAt),
  type: MediaType.image,
  size: 1000,
  lastModified: modifiedAt,
  directoryId: 'root-a',
  bookmarkData: 'cover-bookmark',
);

FaceAnchor _face({
  required String anchorId,
  required String assetId,
  required String revision,
  required DateTime modifiedAt,
  double left = 0.25,
}) => FaceAnchor(
  id: anchorId,
  profileId: 'profile-a',
  assetId: assetId,
  mediaId: 'cover-media',
  path: '/library/photo.jpg',
  revision: revision,
  modelVersion: 'model-v1',
  left: left,
  top: 0.25,
  width: 0.2,
  height: 0.2,
  createdAt: modifiedAt,
);
