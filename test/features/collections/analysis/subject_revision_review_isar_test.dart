import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/analysis/indexed_subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import 'analysis_fakes.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';
const String _recipe = 'revision-review-vision-v1';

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
    'stale subject membership stays visible until the new revision is confirmed',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'subject-revision-review-',
      );
      final database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final evidenceIndex = IsarSubjectEvidenceIndex(database: database);
      final originalAssets = <CollectionAsset>[
        for (var index = 0; index < 3; index += 1) _asset(index),
      ];
      final references = <CollectionAssetRef>[];
      for (final asset in originalAssets) {
        references.add(
          await repository.ensureAsset(profileId: 'profile-a', asset: asset),
        );
      }
      for (final reference in references) {
        await evidenceIndex.replaceAssetEvidence(
          _evidence(
            assetId: reference.assetId,
            mediaId: reference.mediaId,
            revision: reference.revision,
            confidence: 0.90,
          ),
        );
      }
      const rule = SubjectCollectionRule(
        visionLabel: 'tree',
        strongConfidence: 0.50,
        possibleConfidence: 0.20,
        minimumStrongFiles: 3,
      );
      await repository.confirmSubjectSuggestionFromEvidence(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        name: 'Trees',
        rule: rule,
        recipe: _recipe,
        rootScopeKey: 'all',
      );

      final priorMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        assetId: references.first.assetId,
      );
      final priorContribution = priorMember!.contributions.single;
      final replacement = _asset(
        0,
        assetId: references.first.assetId,
        size: 2000,
        lastModified: DateTime.utc(2026, 2, 1),
      );
      final replacementReference = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: replacement,
      );
      final replacementEvidence = _evidence(
        assetId: replacementReference.assetId,
        mediaId: replacementReference.mediaId,
        revision: replacementReference.revision,
        confidence: 0.35,
      );
      await evidenceIndex.replaceAssetEvidence(replacementEvidence);
      await repository.reconcileSubjectCandidatesForAsset(
        evidence: replacementEvidence,
      );

      final catalogAssets = <LibraryCatalogAsset>[
        _catalogAsset(replacement),
        for (final asset in originalAssets.skip(1)) _catalogAsset(asset),
      ];
      final metadataReader =
          _MetadataReader(<String, MediaAnalysisFileMetadata>{
            for (final asset in catalogAssets)
              asset.path: MediaAnalysisFileMetadata(
                size: asset.size,
                lastModified: asset.lastModified,
              ),
          });
      final engine = _engine(
        repository: repository,
        evidenceIndex: evidenceIndex,
        catalogAssets: catalogAssets,
        metadataReader: metadataReader,
      );
      final candidatePage = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
      );

      expect(
        candidatePage.items.map((candidate) => candidate.assetId),
        <String>[references.first.assetId],
      );
      expect(
        candidatePage.items.single.revision,
        replacementReference.revision,
      );
      final stillHistorical = await repository.getMember(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        assetId: references.first.assetId,
      );
      expect(stillHistorical!.asset.revision, replacementReference.revision);
      expect(stillHistorical.hasStaleDerivedEvidence, isTrue);
      expect(
        stillHistorical.contributions.single.revision,
        priorContribution.revision,
      );
      expect(
        stillHistorical.contributions.single.sourceId,
        priorContribution.sourceId,
      );
      expect(
        stillHistorical.contributions.single.provenance,
        priorContribution.provenance,
      );
      expect(
        (await repository.pageCollections(
          profileId: 'profile-a',
        )).collections.single.pendingCount,
        1,
      );

      await engine.confirmSelectedCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
        candidates: candidatePage.items,
      );

      final reviewed = await repository.getMember(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        assetId: references.first.assetId,
      );
      expect(reviewed!.contributions, hasLength(1));
      expect(
        reviewed.contributions.single.sourceId,
        priorContribution.sourceId,
      );
      expect(
        reviewed.contributions.single.revision,
        replacementReference.revision,
      );
      expect(reviewed.hasStaleDerivedEvidence, isFalse);
      expect(
        (await repository.pageCollections(
          profileId: 'profile-a',
        )).collections.single.pendingCount,
        0,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'review excludes explicit/current contributions and rejection follows revision',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'subject-revision-exclusions-',
      );
      final database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final repository = IsarCollectionsRepository(database);
      final evidenceIndex = IsarSubjectEvidenceIndex(database: database);
      final originalAssets = <CollectionAsset>[
        for (var index = 0; index < 4; index += 1) _asset(index),
      ];
      final references = <CollectionAssetRef>[];
      for (final asset in originalAssets) {
        references.add(
          await repository.ensureAsset(profileId: 'profile-a', asset: asset),
        );
      }
      for (final reference in references) {
        await evidenceIndex.replaceAssetEvidence(
          _evidence(
            assetId: reference.assetId,
            mediaId: reference.mediaId,
            revision: reference.revision,
            confidence: 0.90,
          ),
        );
      }
      const rule = SubjectCollectionRule(
        visionLabel: 'tree',
        strongConfidence: 0.50,
        possibleConfidence: 0.20,
        minimumStrongFiles: 3,
      );
      await repository.confirmSubjectSuggestionFromEvidence(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        name: 'Trees',
        rule: rule,
        recipe: _recipe,
        rootScopeKey: 'all',
      );

      final revisionTwo = <CollectionAsset>[
        for (var index = 0; index < references.length; index += 1)
          _asset(
            index,
            assetId: references[index].assetId,
            size: 2000,
            lastModified: DateTime.utc(2026, 2, 1),
          ),
      ];
      final revisionTwoEvidence = <SubjectAssetEvidence>[];
      for (var index = 0; index < references.length; index += 1) {
        final reference = await repository.ensureAsset(
          profileId: 'profile-a',
          asset: revisionTwo[index],
        );
        final evidence = _evidence(
          assetId: reference.assetId,
          mediaId: reference.mediaId,
          revision: reference.revision,
          confidence: 0.35,
        );
        revisionTwoEvidence.add(evidence);
        await evidenceIndex.replaceAssetEvidence(evidence);
      }

      await repository.addExplicitMembers(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        assets: <CollectionAsset>[revisionTwo[1]],
        provenance: 'manual-subject-addition',
      );
      await repository.confirmSubjectCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
        candidates: <SubjectEvidenceSelection>[
          SubjectEvidenceSelection(
            assetId: references[2].assetId,
            revision: revisionTwoEvidence[2].revision,
            confidence: revisionTwoEvidence[2].labels.single.confidence,
          ),
        ],
      );
      for (final evidence in revisionTwoEvidence) {
        await repository.reconcileSubjectCandidatesForAsset(evidence: evidence);
      }

      var catalogAssets = revisionTwo.map(_catalogAsset).toList();
      var metadataReader = _MetadataReader(_metadataByPath(catalogAssets));
      var engine = _engine(
        repository: repository,
        evidenceIndex: evidenceIndex,
        catalogAssets: catalogAssets,
        metadataReader: metadataReader,
      );
      final revisionTwoPage = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
      );
      expect(
        revisionTwoPage.items.map((candidate) => candidate.assetId).toSet(),
        <String>{references[0].assetId, references[3].assetId},
      );

      final rejected = revisionTwoPage.items.singleWhere(
        (candidate) => candidate.assetId == references[3].assetId,
      );
      await engine.rejectSelectedCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
        candidates: <SubjectCollectionCandidate>[rejected],
      );
      final afterRevisionTwoRejection = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
      );
      expect(
        afterRevisionTwoRejection.items.map((candidate) => candidate.assetId),
        <String>[references[0].assetId],
      );

      final revisionThree = _asset(
        3,
        assetId: references[3].assetId,
        size: 3000,
        lastModified: DateTime.utc(2026, 3, 1),
      );
      final revisionThreeReference = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: revisionThree,
      );
      final revisionThreeEvidence = _evidence(
        assetId: revisionThreeReference.assetId,
        mediaId: revisionThreeReference.mediaId,
        revision: revisionThreeReference.revision,
        confidence: 0.40,
      );
      await evidenceIndex.replaceAssetEvidence(revisionThreeEvidence);
      await repository.reconcileSubjectCandidatesForAsset(
        evidence: revisionThreeEvidence,
      );
      catalogAssets = <LibraryCatalogAsset>[
        ...revisionTwo.take(3).map(_catalogAsset),
        _catalogAsset(revisionThree),
      ];
      metadataReader = _MetadataReader(_metadataByPath(catalogAssets));
      engine = _engine(
        repository: repository,
        evidenceIndex: evidenceIndex,
        catalogAssets: catalogAssets,
        metadataReader: metadataReader,
      );
      final revisionThreePage = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-trees',
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
      );
      expect(
        revisionThreePage.items.map((candidate) => candidate.assetId).toSet(),
        <String>{references[0].assetId, references[3].assetId},
      );
      expect(
        revisionThreePage.items
            .singleWhere(
              (candidate) => candidate.assetId == references[3].assetId,
            )
            .revision,
        revisionThreeReference.revision,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

Future<IsarDatabase> _openDatabase(Directory directory) async {
  final database = IsarDatabase(
    schemas: isarCollectionSchemas,
    name: 'subject_revision_${DateTime.now().microsecondsSinceEpoch}',
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}

CollectionAsset _asset(
  int index, {
  String? assetId,
  int size = 1000,
  DateTime? lastModified,
}) {
  final modified = lastModified ?? DateTime.utc(2026, 1, 1);
  return CollectionAsset(
    assetId: assetId,
    mediaId: 'media-$index',
    path: '/library/revision-$index.jpg',
    revision: collectionAssetRevision(size: size, lastModified: modified),
    type: MediaType.image,
    size: size,
    lastModified: modified,
    directoryId: 'root-a',
  );
}

LibraryCatalogAsset _catalogAsset(CollectionAsset asset) => LibraryCatalogAsset(
  mediaId: asset.mediaId,
  path: asset.path,
  name: asset.path.split('/').last,
  revision: asset.revision,
  type: asset.type,
  size: asset.size,
  lastModified: asset.lastModified,
  directoryId: asset.directoryId,
);

SubjectAssetEvidence _evidence({
  required String assetId,
  required String mediaId,
  required String revision,
  required double confidence,
}) => SubjectAssetEvidence(
  profileId: 'profile-a',
  assetId: assetId,
  mediaId: mediaId,
  revision: revision,
  recipe: _recipe,
  rootScopeKey: 'all',
  labels: <SubjectLabelEvidence>[
    SubjectLabelEvidence(visionLabel: 'tree', confidence: confidence),
  ],
  updatedAt: DateTime.utc(2026, 1, 1),
);

Map<String, MediaAnalysisFileMetadata> _metadataByPath(
  Iterable<LibraryCatalogAsset> assets,
) => <String, MediaAnalysisFileMetadata>{
  for (final asset in assets)
    asset.path: MediaAnalysisFileMetadata(
      size: asset.size,
      lastModified: asset.lastModified,
    ),
};

IndexedSubjectSuggestionEngine _engine({
  required IsarCollectionsRepository repository,
  required IsarSubjectEvidenceIndex evidenceIndex,
  required List<LibraryCatalogAsset> catalogAssets,
  required _MetadataReader metadataReader,
}) => IndexedSubjectSuggestionEngine(
  projections: repository,
  analysis: repository,
  collections: repository,
  catalog: FakeCatalog(catalogAssets),
  evidenceIndex: evidenceIndex,
  metadataReader: metadataReader,
);

final class _MetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  _MetadataReader(this.metadataByPath);

  final Map<String, MediaAnalysisFileMetadata> metadataByPath;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async => metadataByPath[path];
}
