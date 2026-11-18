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

  test(
    'person summary with straddling groups stays within the page budget',
    () async {
      // Three live rows per asset across 1024 assets: every 256-row page
      // straddles a group boundary, so the old head/trailing/complete
      // triple-call shape cost ~11 reads per page. The single folded call
      // keeps 6 per page (1 projection fetch + assets, anchors,
      // assignments, face rejections, and photo removals in bounded
      // `getAll` batches): 12 pages cost 72 plus the 3 summary reads.
      await _expectBoundedStraddlingReads(
        distinctAssets: 1024,
        rowsPerAsset: 3,
        readCap: 75,
        literalCap: 75,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'person summary with head, complete, and trailing groups stays bounded',
    () async {
      // A carried asset completing on a page that also holds complete
      // groups and a new trailing group exercises the head-completes
      // branch, the complete-order counting, and the trailing carry in one
      // folded call: 3 pages cost 18 plus the 3 summary reads.
      await _expectBoundedIntricateReads(readCap: 21, literalCap: 21);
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

/// Seeds [specs] as valid pending person-suggestion groups with deterministic
/// ids, then returns the seeded asset count.
///
/// Deterministic `assetId`s keep `sortByAssetId` page layouts exact, so tests
/// can place group boundaries relative to the 256-row projection pages.
/// Every row carries a live anchor with no assignment, rejection, or removal,
/// so every seeded asset counts as exactly one pending suggestion.
Future<int> _seedPendingAssetGroups(
  IsarDatabase database,
  IsarCollectionsRepository repository,
  CollectionEntity person,
  List<(String token, int rows)> specs,
  String idPrefix,
) async {
  final projections = <CollectionProjectionRecord>[];
  for (final (token, rowCount) in specs) {
    final asset = await repository.ensureAsset(
      profileId: 'profile-a',
      asset: CollectionAsset(
        assetId: '$idPrefix-asset-$token',
        mediaId: '$idPrefix-media-$token',
        path: '/library/$idPrefix-$token.jpg',
        revision: 'r1',
        type: MediaType.image,
        size: 1024,
        lastModified: DateTime.utc(2026, 1, 1),
        directoryId: 'root-a',
      ),
    );
    final anchors = await repository.reconcileFaceAnchors(
      profileId: 'profile-a',
      assetId: asset.assetId,
      mediaId: asset.mediaId,
      path: asset.path,
      revision: asset.revision,
      modelVersion: 'model-1',
      detectedAnchors: <FaceAnchor>[
        for (var row = 0; row < rowCount; row++)
          FaceAnchor(
            id: '$idPrefix-anchor-$token-${row.toString().padLeft(4, '0')}',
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
    for (var row = 0; row < anchors.length; row++) {
      final anchor = anchors[row];
      projections.add(
        CollectionProjectionRecord(
          projectionId:
              '$idPrefix-projection-$token-${row.toString().padLeft(4, '0')}',
          profileId: 'profile-a',
          kind: CollectionProjectionKind.personSuggestion,
          key: '$idPrefix-$token-$row',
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
      );
    }
  }
  await database.instance.writeTxn(() async {
    await database.instance.collection<CollectionProjectionRecord>().putAll(
      projections,
    );
  });
  return specs.length;
}

/// Seeds [distinctAssets] groups of [rowsPerAsset] live rows (every projection
/// page straddles a group boundary), then asserts the pending count alongside
/// storage-read caps.
///
/// The expected budget is 3 (collection page + 2 member counts) plus 6 per
/// 256-row projection page (1 projection fetch + 5 bounded `getAll`
/// batches), with one folded validation call per page instead of separate
/// head/trailing/complete calls.
Future<void> _expectBoundedStraddlingReads({
  required int distinctAssets,
  required int rowsPerAsset,
  required int readCap,
  required int literalCap,
}) async {
  final Directory directory = await Directory.systemTemp.createTemp(
    'collections-summary-straddling-',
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

  final seeded = await _seedPendingAssetGroups(
    database,
    repository,
    person,
    <(String, int)>[
      for (var index = 0; index < distinctAssets; index++)
        (index.toString().padLeft(4, '0'), rowsPerAsset),
    ],
    'straddle',
  );

  repository.resetQueryCounts();
  final CollectionSummaryPage page = await repository.pageCollections(
    profileId: 'profile-a',
    kind: CollectionKind.person,
  );

  expect(page.collections, hasLength(1));
  final CollectionSummary summary = page.collections.single;
  expect(summary.pendingCount, seeded);

  final int totalRows = distinctAssets * rowsPerAsset;
  final int pages = (totalRows + 255) ~/ 256;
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
  expect(repository.totalStorageReads, lessThanOrEqualTo(literalCap));
  expect(literalCap, 3 + 6 * pages);
}

/// Seeds a three-page layout where the middle page holds a completing head
/// group, complete groups, and a new trailing group, then asserts the exact
/// pending count alongside the folded single-call-per-page read budget.
Future<void> _expectBoundedIntricateReads({
  required int readCap,
  required int literalCap,
}) async {
  final Directory directory = await Directory.systemTemp.createTemp(
    'collections-summary-intricate-',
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

  // Page 1 carries asset A; page 2 completes A, counts B and C, and carries
  // D; page 3 completes D and counts E. Deterministic ids keep the groups
  // contiguous in this order across the 256-row pages.
  final seeded = await _seedPendingAssetGroups(
    database,
    repository,
    person,
    const <(String, int)>[
      ('a', 300),
      ('b', 100),
      ('c', 100),
      ('d', 50),
      ('e', 218),
    ],
    'intricate',
  );

  repository.resetQueryCounts();
  final CollectionSummaryPage page = await repository.pageCollections(
    profileId: 'profile-a',
    kind: CollectionKind.person,
  );

  expect(page.collections, hasLength(1));
  final CollectionSummary summary = page.collections.single;
  expect(summary.pendingCount, seeded);
  expect(seeded, 5);

  const int pages = 3;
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
  // One folded validation call per page keeps every bulk category pinned to
  // the page count, mirroring the multi-asset cases above.
  expect(repository.assetBulkReads, pages);
  expect(repository.anchorBulkReads, pages);
  expect(repository.assignmentBulkReads, pages);
  expect(repository.faceRejectionBulkReads, pages);
  expect(repository.photoRemovalBulkReads, pages);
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
