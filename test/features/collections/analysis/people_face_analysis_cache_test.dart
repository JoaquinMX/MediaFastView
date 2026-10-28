import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/grouping/isar_people_face_analysis_cache.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';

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
    'persists no-face success and replaces stale source/model descriptors',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'people-face-cache-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        directoryResolver: () async => directory,
      );
      await database.open(directory: directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final cache = IsarPeopleFaceAnalysisCache(database: database);

      await cache.put(_projection(revision: 'revision-1', faces: const []));
      final noFace = await cache.get(
        profileId: 'profile-a',
        assetId: 'asset-a',
        revision: 'revision-1',
        modelVersion: 'model-1',
        recipe: 'recipe-1',
      );
      expect(noFace, isNotNull);
      expect(noFace!.hasNoFaces, isTrue);
      expect(
        await cache.get(
          profileId: 'profile-a',
          assetId: 'asset-a',
          revision: 'revision-2',
          modelVersion: 'model-1',
          recipe: 'recipe-1',
        ),
        isNull,
      );

      final face = _cachedFace(
        id: 'anchor-a',
        revision: 'revision-2',
        descriptor: _descriptor(),
      );
      await cache.put(
        _projection(revision: 'revision-2', faces: <PeopleCachedFace>[face]),
      );
      expect(
        await cache.get(
          profileId: 'profile-a',
          assetId: 'asset-a',
          revision: 'revision-1',
          modelVersion: 'model-1',
          recipe: 'recipe-1',
        ),
        isNull,
      );
      final current = await cache.get(
        profileId: 'profile-a',
        assetId: 'asset-a',
        revision: 'revision-2',
        modelVersion: 'model-1',
        recipe: 'recipe-1',
      );
      expect(current?.faces.single.anchor.id, 'anchor-a');
      expect(current?.faces.single.descriptor, hasLength(128));
      expect(current?.faces.single.sourceWidth, 100);
      expect(current?.faces.single.sourceHeight, 100);

      final page = await cache.pageDirectoryDescriptors(
        profileId: 'profile-a',
        directoryId: 'root-a',
        modelVersion: 'model-1',
        recipe: 'recipe-1',
      );
      expect(page.faces.single.anchor.id, 'anchor-a');
      expect(page.faces.single.descriptor, hasLength(128));
      expect(page.faces.single.sourceWidth, 100);
      expect(page.faces.single.sourceHeight, 100);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

PeopleFaceAnalysisProjection _projection({
  required String revision,
  required List<PeopleCachedFace> faces,
}) => PeopleFaceAnalysisProjection(
  profileId: 'profile-a',
  assetId: 'asset-a',
  mediaId: 'media-a',
  path: '/root-a/photo.jpg',
  directoryId: 'root-a',
  revision: revision,
  modelVersion: 'model-1',
  recipe: 'recipe-1',
  sourceWidth: 100,
  sourceHeight: 100,
  faces: faces,
  updatedAt: DateTime.utc(2026),
);

PeopleCachedFace _cachedFace({
  required String id,
  required String revision,
  required Float32List descriptor,
}) => PeopleCachedFace(
  anchor: FaceAnchor(
    id: id,
    profileId: 'profile-a',
    assetId: 'asset-a',
    mediaId: 'media-a',
    path: '/root-a/photo.jpg',
    revision: revision,
    modelVersion: 'model-1',
    left: 0.2,
    top: 0.2,
    width: 0.3,
    height: 0.3,
    createdAt: DateTime.utc(2026),
  ),
  descriptor: descriptor,
);

Float32List _descriptor() {
  final descriptor = Float32List(128);
  descriptor[0] = 1;
  return descriptor;
}
