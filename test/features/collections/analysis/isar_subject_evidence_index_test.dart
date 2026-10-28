import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/analysis/indexed_subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import 'analysis_fakes.dart';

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
    'hash-indexed labels count, page, replace, and remove by profile scope',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'subject-evidence-index-',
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
      final index = IsarSubjectEvidenceIndex(database: database);
      final original = SubjectAssetEvidence(
        profileId: 'profile-a',
        assetId: 'asset-a',
        mediaId: 'media-a',
        revision: 'revision-1',
        recipe: 'vision-recipe-1',
        rootScopeKey: 'scope-a',
        labels: const <SubjectLabelEvidence>[
          SubjectLabelEvidence(
            visionLabel: 'tree',
            confidence: 0.91,
            bestVideoTimestampMs: 2100,
          ),
          SubjectLabelEvidence(visionLabel: 'leaf', confidence: 0.30),
        ],
        updatedAt: DateTime.utc(2026),
      );

      final changed = await index.replaceAssetEvidence(original);
      expect(changed, <String>{'tree', 'leaf'});
      final originalTally = await index.countLabel(
        profileId: 'profile-a',
        recipe: 'vision-recipe-1',
        rootScopeKey: 'scope-a',
        visionLabel: 'tree',
      );
      expect(originalTally.strongFiles, 1);
      expect(originalTally.possibleFiles, 1);
      final page = await index.pageAssetsForLabel(
        profileId: 'profile-a',
        recipe: 'vision-recipe-1',
        rootScopeKey: 'scope-a',
        visionLabel: 'tree',
        minimumConfidence: 0.50,
      );
      expect(page.evidence.single.assetId, 'asset-a');
      expect(page.evidence.single.labels.single.bestVideoTimestampMs, 2100);

      await index.replaceAssetEvidence(
        SubjectAssetEvidence(
          profileId: original.profileId,
          assetId: original.assetId,
          mediaId: original.mediaId,
          revision: 'revision-2',
          recipe: original.recipe,
          rootScopeKey: original.rootScopeKey,
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.25),
          ],
          updatedAt: DateTime.utc(2026, 2),
        ),
      );
      final replacementTally = await index.countLabel(
        profileId: 'profile-a',
        recipe: 'vision-recipe-1',
        rootScopeKey: 'scope-a',
        visionLabel: 'tree',
      );
      expect(replacementTally.strongFiles, 0);
      expect(replacementTally.possibleFiles, 1);
      final isolatedTally = await index.countLabel(
        profileId: 'profile-b',
        recipe: 'vision-recipe-1',
        rootScopeKey: 'scope-a',
        visionLabel: 'tree',
      );
      expect(isolatedTally.strongFiles, 0);
      expect(isolatedTally.possibleFiles, 0);
      expect(
        await index.removeAssetEvidence(
          profileId: 'profile-a',
          assetId: 'asset-a',
          recipe: 'vision-recipe-1',
          rootScopeKey: 'scope-a',
        ),
        <String>{'tree'},
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'unsaved preview uses real Isar keyset pages and current physical revisions',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'subject-preview-isar-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'subject_preview_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open(directory: directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });

      final index = IsarSubjectEvidenceIndex(database: database);
      final assets = <LibraryCatalogAsset>[
        for (var index = 0; index < 5; index++) _catalogAsset(index),
      ];
      final metadataReader =
          _PreviewMetadataReader(<String, MediaAnalysisFileMetadata>{
              for (final asset in assets)
                asset.path: MediaAnalysisFileMetadata(
                  size: asset.size,
                  lastModified: asset.lastModified,
                ),
            })
            ..metadataByPath[assets[4].path] = MediaAnalysisFileMetadata(
              size: 2000,
              lastModified: DateTime.utc(2027),
            );
      final catalog = FakeCatalog(assets);
      final analysis = FakeAnalysisRepository();
      final collections = FakeCollectionsRepository();
      final engine = IndexedSubjectSuggestionEngine(
        projections: analysis,
        analysis: analysis,
        collections: collections,
        catalog: catalog,
        evidenceIndex: index,
        metadataReader: metadataReader,
      );

      for (var itemIndex = 0; itemIndex < assets.length; itemIndex++) {
        final asset = assets[itemIndex];
        await index.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'asset-${itemIndex.toString().padLeft(3, '0')}',
            mediaId: asset.mediaId,
            revision: itemIndex == 3 ? 'old-index-revision' : asset.revision,
            recipe: 'older-vision-recipe',
            rootScopeKey: 'old-suggestion-scope',
            labels: <SubjectLabelEvidence>[
              SubjectLabelEvidence(
                visionLabel: 'cat',
                confidence: itemIndex == 1 ? 0.35 : 0.9,
                bestVideoTimestampMs: itemIndex == 0 ? 4300 : null,
              ),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      for (final (profileId, recipe, scope) in <(String, String, String)>[
        ('profile-b', 'older-vision-recipe', 'old-suggestion-scope'),
        ('profile-a', 'newer-vision-recipe', 'old-suggestion-scope'),
        ('profile-a', 'older-vision-recipe', 'newer-scope'),
      ]) {
        await index.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: profileId,
            assetId: 'out-of-query-$profileId-$recipe-$scope',
            mediaId: assets[0].mediaId,
            revision: assets[0].revision,
            recipe: recipe,
            rootScopeKey: scope,
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'cat', confidence: 0.95),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }

      final firstPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'cat',
        recipe: 'older-vision-recipe',
        rootScopeKey: 'old-suggestion-scope',
        limit: 2,
      );

      expect(firstPage.items.map((item) => item.assetId), <String>[
        'asset-000',
        'asset-001',
      ]);
      expect(firstPage.items.first.bestVideoTimestampMs, 4300);
      expect(firstPage.items[1].strength, SubjectCandidateStrength.possible);
      expect(firstPage.nextCursor, 'asset-001');
      expect(firstPage.hasMore, isTrue);

      final secondPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'cat',
        recipe: 'older-vision-recipe',
        rootScopeKey: 'old-suggestion-scope',
        afterAssetId: firstPage.nextCursor,
        limit: 2,
      );

      expect(secondPage.items.map((item) => item.assetId), <String>[
        'asset-002',
      ]);
      expect(secondPage.hasMore, isFalse);
      expect(secondPage.nextCursor, isNull);
      expect(collections.collections, isEmpty);
      expect(collections.members, isEmpty);
      expect(collections.decisions, isEmpty);
      expect(collections.confirmedRule, isNull);
      expect(collections.confirmedSubjectCandidates, isEmpty);
    },
    skip: !canRun,
  );

  test(
    'directory filters join profile asset refs in bounded pages and counts',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'subject-evidence-directory-filter-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name:
            'subject_directory_filter_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open(directory: directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });

      final index = IsarSubjectEvidenceIndex(database: database);
      final currentRevision = collectionAssetRevision(
        size: 1000,
        lastModified: DateTime.utc(2026),
      );
      final rows =
          <({String id, String path, String revision, double confidence})>[
            (
              id: 'asset-000',
              path: '/library/x/0.jpg',
              revision: currentRevision,
              confidence: 0.9,
            ),
            (
              id: 'asset-001',
              path: '/library/y/1.jpg',
              revision: currentRevision,
              confidence: 0.8,
            ),
            (
              id: 'asset-002',
              path: '/library/x/2.jpg',
              revision: 'rev-old',
              confidence: 0.9,
            ),
            (
              id: 'asset-003',
              path: '/library/y/3.jpg',
              revision: currentRevision,
              confidence: 0.3,
            ),
            (
              id: 'asset-004',
              path: '/library/x/4.jpg',
              revision: currentRevision,
              confidence: 0.3,
            ),
            (
              id: 'asset-005',
              path: '/library/x/5.jpg',
              revision: currentRevision,
              confidence: 0.4,
            ),
            (
              id: 'asset-006',
              path: '/library/x/6.jpg',
              revision: currentRevision,
              confidence: 0.4,
            ),
            (
              id: 'asset-007',
              path: '/library/x/7.jpg',
              revision: currentRevision,
              confidence: 0.3,
            ),
          ];
      for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        final row = rows[rowIndex];
        final assetRefRevision = row.id == 'asset-002'
            ? currentRevision
            : row.revision;
        if (row.id != 'asset-006') {
          await _putAssetRef(
            database,
            assetId: row.id,
            mediaId: 'media-${rowIndex.toString().padLeft(3, '0')}',
            path: row.path,
            revision: assetRefRevision,
            profileId: row.id == 'asset-005' ? 'profile-b' : 'profile-a',
            availability: row.id == 'asset-004'
                ? CollectionAssetAvailability.missing
                : CollectionAssetAvailability.available,
          );
        }
        await index.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: row.id,
            mediaId: 'media-${rowIndex.toString().padLeft(3, '0')}',
            revision: row.revision,
            recipe: 'recipe-a',
            rootScopeKey: 'original-scope',
            labels: <SubjectLabelEvidence>[
              SubjectLabelEvidence(
                visionLabel: 'bird',
                confidence: row.confidence,
              ),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }

      final firstRawPage = await index.pageAssetsForLabel(
        profileId: 'profile-a',
        recipe: 'recipe-a',
        rootScopeKey: 'original-scope',
        visionLabel: 'bird',
        minimumConfidence: 0.20,
        directoryPaths: const <String>['/library/x'],
        limit: 2,
      );
      expect(firstRawPage.evidence.map((row) => row.assetId), <String>[
        'asset-000',
      ]);
      expect(firstRawPage.nextAssetId, 'asset-001');
      expect(firstRawPage.hasMore, isTrue);

      final emptyFilteredPage = await index.pageAssetsForLabel(
        profileId: 'profile-a',
        recipe: 'recipe-a',
        rootScopeKey: 'original-scope',
        visionLabel: 'bird',
        minimumConfidence: 0.20,
        afterAssetId: firstRawPage.nextAssetId,
        directoryPaths: const <String>['/library/x'],
        limit: 2,
      );
      expect(emptyFilteredPage.evidence, isEmpty);
      expect(emptyFilteredPage.nextAssetId, 'asset-003');
      expect(emptyFilteredPage.hasMore, isTrue);

      final tally = await index.countLabel(
        profileId: 'profile-a',
        recipe: 'recipe-a',
        rootScopeKey: 'original-scope',
        visionLabel: 'bird',
        directoryPaths: const <String>['/library/x'],
      );
      expect(tally.strongFiles, 1);
      expect(tally.possibleFiles, 2);

      final assets = <LibraryCatalogAsset>[
        for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
          _filterCatalogAsset(
            rowIndex,
            rows[rowIndex].path,
            rows[rowIndex].id == 'asset-002'
                ? currentRevision
                : rows[rowIndex].revision,
          ),
      ];
      final catalog = _TrackingFilterCatalog(assets);
      final metadataReader =
          _TrackingFilterMetadataReader(<String, MediaAnalysisFileMetadata>{
            for (final asset in assets)
              asset.path: MediaAnalysisFileMetadata(
                size: asset.size,
                lastModified: asset.lastModified,
              ),
          });
      final analysis = FakeAnalysisRepository();
      final engine = IndexedSubjectSuggestionEngine(
        projections: analysis,
        analysis: analysis,
        collections: FakeCollectionsRepository(),
        catalog: catalog,
        evidenceIndex: index,
        metadataReader: metadataReader,
      );
      final filteredTally = await engine.countSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: 'recipe-a',
        rootScopeKey: 'original-scope',
        directoryPaths: const <String>['/library/x'],
      );
      expect(filteredTally.strongFiles, 1);
      expect(filteredTally.possibleFiles, 2);
      expect(catalog.resolvedMediaIds, isEmpty);
      expect(metadataReader.readPaths, isEmpty);

      final preview = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: 'recipe-a',
        rootScopeKey: 'original-scope',
        directoryPaths: const <String>['/library/x'],
        limit: 10,
      );
      expect(preview.items.map((item) => item.assetId), <String>[
        'asset-000',
        'asset-007',
      ]);
      expect(catalog.resolvedMediaIds, <String>['media-000', 'media-007']);
      expect(metadataReader.readPaths, <String>[
        '/library/x/0.jpg',
        '/library/x/7.jpg',
      ]);
    },
    skip: !canRun,
  );
}

Future<void> _putAssetRef(
  IsarDatabase database, {
  required String assetId,
  required String mediaId,
  required String path,
  required String revision,
  required String profileId,
  CollectionAssetAvailability availability =
      CollectionAssetAvailability.available,
}) async {
  await database.instance.writeTxn(() async {
    await database.instance.collection<CollectionAssetRecord>().put(
      CollectionAssetRecord(
        assetId: assetId,
        profileId: profileId,
        mediaId: mediaId,
        path: path,
        name: assetId,
        revision: revision,
        type: MediaType.image,
        size: 1000,
        lastModified: DateTime.utc(2026),
        directoryId: 'root-a',
        tagIds: const <String>[],
        availability: availability,
        lastObservedAt: DateTime.utc(2026),
      ),
    );
  });
}

LibraryCatalogAsset _filterCatalogAsset(
  int index,
  String path,
  String revision,
) => LibraryCatalogAsset(
  mediaId: 'media-${index.toString().padLeft(3, '0')}',
  path: path,
  name: path.split('/').last,
  revision: revision,
  type: MediaType.image,
  size: 1000,
  lastModified: DateTime.utc(2026),
  directoryId: 'root-a',
);

final class _TrackingFilterCatalog extends FakeCatalog {
  _TrackingFilterCatalog(super.assets);

  final List<String> resolvedMediaIds = <String>[];

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    resolvedMediaIds.addAll(mediaIds);
    return super.resolveMediaIds(
      profileId: profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: rootDirectoryIds,
    );
  }
}

final class _TrackingFilterMetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  _TrackingFilterMetadataReader(this.metadataByPath);

  final Map<String, MediaAnalysisFileMetadata> metadataByPath;
  final List<String> readPaths = <String>[];

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    readPaths.add(path);
    return metadataByPath[path];
  }
}

LibraryCatalogAsset _catalogAsset(int index) => LibraryCatalogAsset(
  mediaId: 'media-$index',
  path: '/library/file-$index.${index == 0 ? 'mov' : 'jpg'}',
  name: 'file-$index',
  revision: collectionAssetRevision(
    size: 1000,
    lastModified: DateTime.utc(2026),
  ),
  type: index == 0 ? MediaType.video : MediaType.image,
  size: 1000,
  lastModified: DateTime.utc(2026),
  directoryId: 'root-a',
);

final class _PreviewMetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  _PreviewMetadataReader(this.metadataByPath);

  final Map<String, MediaAnalysisFileMetadata> metadataByPath;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async => metadataByPath[path];
}
