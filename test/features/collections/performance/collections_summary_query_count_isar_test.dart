import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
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
    'person summary with 256 suggestions uses at most 9 storage reads',
    () async {
      await _expectBoundedPendingReads(
        distinctAssets: 256,
        readCap: 9,
        literalCap: 9,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'person summary with 1024 suggestions uses at most 27 storage reads',
    () async {
      await _expectBoundedPendingReads(
        distinctAssets: 1024,
        readCap: 27,
        literalCap: 27,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'person summary with 300 projections on one asset counts once',
    () async {
      await _expectBoundedSingleAssetReads(
        projections: 300,
        readCap: 15,
        literalCap: 15,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

/// Seeds one person with [distinctAssets] valid suggestions on distinct
/// assets, then asserts the pending count alongside storage-read caps.
///
/// Each suggestion lives on its own asset so every projection page is full.
/// The expected read budget is 3 (collection page + 2 member counts) plus 6
/// per 256-row projection page (1 projection fetch + assets, anchors,
/// assignments, face rejections, and photo removals in bounded `getAll`
/// batches). Point reads must stay at zero in the pending validation path.
Future<void> _expectBoundedPendingReads({
  required int distinctAssets,
  required int readCap,
  required int literalCap,
}) async {
  final Directory directory = await Directory.systemTemp.createTemp(
    'collections-summary-query-count-',
  );
  final IsarDatabase database = await _openDatabase(directory);
  addTearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });
  final IsarCollectionsRepository repository = IsarCollectionsRepository(
    database,
  );
  final CollectionEntity person = await repository.createCollection(
    profileId: 'profile-a',
    name: 'Alex',
    kind: CollectionKind.person,
  );

  final List<(CollectionAssetRef, FaceAnchor)> seeded =
      <(CollectionAssetRef, FaceAnchor)>[];
  for (var index = 0; index < distinctAssets; index += 1) {
    final String suffix = index.toString().padLeft(4, '0');
    final CollectionAssetRef asset = await repository.ensureAsset(
      profileId: 'profile-a',
      asset: CollectionAsset(
        mediaId: 'query-media-$suffix',
        path: '/library/query-$suffix.jpg',
        revision: 'r1',
        type: MediaType.image,
        size: 1024,
        lastModified: DateTime.utc(2026, 1, 1),
        directoryId: 'root-a',
      ),
    );
    final List<FaceAnchor> anchors = await repository.reconcileFaceAnchors(
      profileId: 'profile-a',
      assetId: asset.assetId,
      mediaId: asset.mediaId,
      path: asset.path,
      revision: asset.revision,
      modelVersion: 'model-1',
      detectedAnchors: <FaceAnchor>[
        FaceAnchor(
          id: 'query-anchor-$suffix',
          profileId: 'profile-a',
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          path: asset.path,
          revision: asset.revision,
          modelVersion: 'model-1',
          left: 0.1,
          top: 0.1,
          width: 0.2,
          height: 0.2,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      ],
    );
    seeded.add((asset, anchors.single));
  }
  await database.instance.writeTxn(() async {
    await database.instance.collection<CollectionProjectionRecord>().putAll(
      <CollectionProjectionRecord>[
        for (final (asset, anchor) in seeded)
          CollectionProjectionRecord(
            projectionId: 'query-projection-${anchor.id}',
            profileId: 'profile-a',
            kind: CollectionProjectionKind.personSuggestion,
            key: 'query-${anchor.id}',
            recipe: 'people-v1',
            payload: jsonEncode(<String, Object?>{
              'kind': 'namedPersonMatch',
              'anchorId': anchor.id,
              'assetId': asset.assetId,
              'revision': asset.revision,
            }),
            assetId: asset.assetId,
            revision: asset.revision,
            collectionId: person.id,
            updatedAt: DateTime.utc(2026, 1, 4),
          ),
      ],
    );
  });

  repository.resetQueryCounts();
  final CollectionSummaryPage page = await repository.pageCollections(
    profileId: 'profile-a',
    kind: CollectionKind.person,
  );

  expect(page.collections, hasLength(1));
  final CollectionSummary summary = page.collections.single;
  expect(summary.memberCount, 0);
  expect(summary.availableCount, 0);
  expect(summary.collection.coverAssetId, isNull);
  expect(summary.pendingCount, distinctAssets);

  final int pages = (distinctAssets + 255) ~/ 256;
  expect(repository.projectionPageReads, pages);
  expect(repository.assetBulkReads, pages);
  expect(repository.anchorBulkReads, pages);
  expect(repository.assignmentBulkReads, pages);
  expect(repository.faceRejectionBulkReads, pages);
  expect(repository.photoRemovalBulkReads, pages);
  expect(repository.assetSingleReads, 0);
  expect(repository.anchorSingleReads, 0);
  expect(repository.assignmentSingleReads, 0);
  expect(repository.decisionSingleReads, 0);
  expect(repository.memberPageReads, 0);
  expect(repository.collectionReads, 1);
  expect(repository.memberCountReads, 2);
  expect(repository.totalStorageReads, lessThanOrEqualTo(readCap));
  expect(readCap, 3 + 6 * pages);
  // Hard-coded literal budgets alongside the formula-derived cap so the
  // budget cannot drift silently with the page arithmetic.
  expect(repository.totalStorageReads, lessThanOrEqualTo(literalCap));
  expect(literalCap, 3 + 6 * pages);
}

/// Seeds one person asset with [projections] suggestion rows on that single
/// asset, then asserts the pending count is exactly one under the same
/// per-page read budget.
///
/// A giant single-asset group spans projection pages; the validator folds
/// each chunk incrementally and carries only the asset identity plus its
/// pending verdict, so rows never accumulate across pages.
Future<void> _expectBoundedSingleAssetReads({
  required int projections,
  required int readCap,
  required int literalCap,
}) async {
  final Directory directory = await Directory.systemTemp.createTemp(
    'collections-summary-single-asset-',
  );
  final IsarDatabase database = await _openDatabase(directory);
  addTearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });
  final IsarCollectionsRepository repository = IsarCollectionsRepository(
    database,
  );
  final CollectionEntity person = await repository.createCollection(
    profileId: 'profile-a',
    name: 'Alex',
    kind: CollectionKind.person,
  );

  final CollectionAssetRef asset = await repository.ensureAsset(
    profileId: 'profile-a',
    asset: CollectionAsset(
      mediaId: 'query-media-single',
      path: '/library/query-single.jpg',
      revision: 'r1',
      type: MediaType.image,
      size: 1024,
      lastModified: DateTime.utc(2026, 1, 1),
      directoryId: 'root-a',
    ),
  );
  final List<FaceAnchor> anchors = await repository.reconcileFaceAnchors(
    profileId: 'profile-a',
    assetId: asset.assetId,
    mediaId: asset.mediaId,
    path: asset.path,
    revision: asset.revision,
    modelVersion: 'model-1',
    detectedAnchors: <FaceAnchor>[
      for (var index = 0; index < projections; index += 1)
        FaceAnchor(
          id: 'query-anchor-single-${index.toString().padLeft(4, '0')}',
          profileId: 'profile-a',
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          path: asset.path,
          revision: asset.revision,
          modelVersion: 'model-1',
          left: 0.01 + (index % 30) * 0.03,
          top: 0.01 + (index ~/ 30) * 0.04,
          width: 0.02,
          height: 0.02,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
    ],
  );
  await database.instance.writeTxn(() async {
    await database.instance.collection<CollectionProjectionRecord>().putAll(
      <CollectionProjectionRecord>[
        for (final anchor in anchors)
          CollectionProjectionRecord(
            projectionId: 'query-projection-${anchor.id}',
            profileId: 'profile-a',
            kind: CollectionProjectionKind.personSuggestion,
            key: 'query-${anchor.id}',
            recipe: 'people-v1',
            payload: jsonEncode(<String, Object?>{
              'kind': 'namedPersonMatch',
              'anchorId': anchor.id,
              'assetId': asset.assetId,
              'revision': asset.revision,
            }),
            assetId: asset.assetId,
            revision: asset.revision,
            collectionId: person.id,
            updatedAt: DateTime.utc(2026, 1, 4),
          ),
      ],
    );
  });

  repository.resetQueryCounts();
  final CollectionSummaryPage page = await repository.pageCollections(
    profileId: 'profile-a',
    kind: CollectionKind.person,
  );

  expect(page.collections, hasLength(1));
  final CollectionSummary summary = page.collections.single;
  expect(summary.memberCount, 0);
  expect(summary.availableCount, 0);
  expect(summary.collection.coverAssetId, isNull);
  // All rows belong to one asset: exactly one pending suggestion.
  expect(summary.pendingCount, 1);

  final int pages = (projections + 255) ~/ 256;
  expect(repository.projectionPageReads, pages);
  expect(repository.assetSingleReads, 0);
  expect(repository.anchorSingleReads, 0);
  expect(repository.assignmentSingleReads, 0);
  expect(repository.decisionSingleReads, 0);
  expect(repository.memberPageReads, 0);
  expect(repository.collectionReads, 1);
  expect(repository.memberCountReads, 2);
  expect(repository.totalStorageReads, lessThanOrEqualTo(readCap));
  expect(readCap, 3 + 6 * pages);
  expect(repository.totalStorageReads, lessThanOrEqualTo(literalCap));
  expect(literalCap, 3 + 6 * pages);
}

Future<IsarDatabase> _openDatabase(Directory directory) async {
  final IsarDatabase database = IsarDatabase(
    schemas: isarCollectionSchemas,
    name: 'collections_summary_query_${DateTime.now().microsecondsSinceEpoch}',
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}
