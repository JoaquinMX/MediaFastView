import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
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
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_projection_repository.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';
const String _recipe = 'vision-v1';
const String _rootScopeKey = 'all';
final DateTime _modifiedAt = DateTime.utc(2026, 10, 15, 12);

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
    'saved subject rules hide aggregate proposals but preserve file review',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'saved-subject-rule-suppression-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'saved_subject_rule_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      final repository = IsarCollectionsRepository(database);
      final evidenceIndex = IsarSubjectEvidenceIndex(database: database);
      final catalog = _Catalog();
      final metadataReader = _MetadataReader();
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });

      final profileAAssets = <CollectionAssetRef>[
        for (var index = 0; index < 34; index += 1)
          await _registerAsset(
            repository: repository,
            evidenceIndex: evidenceIndex,
            catalog: catalog,
            metadataReader: metadataReader,
            profileId: 'profile-a',
            index: index,
          ),
      ];
      final profileBAssets = <CollectionAssetRef>[
        for (var index = 0; index < 3; index += 1)
          await _registerAsset(
            repository: repository,
            evidenceIndex: evidenceIndex,
            catalog: catalog,
            metadataReader: metadataReader,
            profileId: 'profile-b',
            index: index,
            writeClassification: true,
          ),
      ];

      final staleProposalKey = _suggestionKey('crowd');
      await repository.upsertProjection(
        CollectionProjection(
          id: staleProposalKey,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.subjectSuggestion,
          key: staleProposalKey,
          recipe: _recipe,
          payload: jsonEncode(<String, Object?>{
            'visionLabel': 'crowd',
            'rootScopeKey': _rootScopeKey,
            'strongFileCount': 34,
            'possibleFileCount': 34,
          }),
          updatedAt: _modifiedAt,
        ),
      );
      await repository.dismissSubjectSuggestion(
        profileId: 'profile-a',
        visionLabel: 'river',
        recipe: _recipe,
      );

      final collection = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Crowd',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(visionLabel: 'crowd'),
        subjectRecipe: _recipe,
        subjectRootScopeKey: _rootScopeKey,
      );
      expect(
        await repository.hasSavedSubjectRule(
          profileId: 'profile-a',
          visionLabel: 'crowd',
        ),
        isTrue,
      );
      expect(
        await repository.hasSavedSubjectRule(
          profileId: 'profile-b',
          visionLabel: 'crowd',
        ),
        isFalse,
      );
      await _waitForBootstrap(repository, collection.id);

      var summaries = await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.subject,
      );
      expect(summaries.collections.single.pendingCount, 34);
      expect(summaries.collections.single.memberCount, 0);
      expect(
        summaries.collections.single.collection.subjectRule?.visionLabel,
        'crowd',
      );
      expect(
        (await repository.getMembers(
          profileId: 'profile-a',
          collectionId: collection.id,
        )).totalCount,
        0,
      );

      for (final asset in profileAAssets) {
        await _upsertClassification(repository, asset);
      }
      final newAAsset = await _registerAsset(
        repository: repository,
        evidenceIndex: evidenceIndex,
        catalog: catalog,
        metadataReader: metadataReader,
        profileId: 'profile-a',
        index: 34,
        writeClassification: true,
      );

      final engine = IndexedSubjectSuggestionEngine(
        projections: repository,
        analysis: repository,
        collections: repository,
        catalog: catalog,
        evidenceIndex: evidenceIndex,
        metadataReader: metadataReader,
      );
      final profileAReconciliation = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 100,
      );
      expect(profileAReconciliation.processed, 35);
      expect(profileAReconciliation.failed, 0);

      final candidates = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
        limit: 50,
      );
      expect(candidates.items, hasLength(35));
      expect(
        candidates.items.map((candidate) => candidate.assetId),
        contains(newAAsset.assetId),
        reason: 'New files remain in explicit per-file review.',
      );
      expect(
        (await repository.pageCollections(
          profileId: 'profile-a',
          kind: CollectionKind.subject,
        )).collections.single.pendingCount,
        35,
      );
      expect(
        (await repository.getProjectionPage(
          profileId: 'profile-a',
          kind: CollectionProjectionKind.subjectSuggestion,
        )).where((projection) => _projectionLabel(projection) == 'crowd'),
        isEmpty,
        reason: 'Fresh reconciliation consumes the stale aggregate proposal.',
      );

      await repository.renameCollection(
        profileId: 'profile-a',
        collectionId: collection.id,
        name: 'Large Crowd',
      );
      expect(
        await repository.hasSavedSubjectRule(
          profileId: 'profile-a',
          visionLabel: 'crowd',
        ),
        isTrue,
        reason: 'Rule suppression follows the rule, not the editable name.',
      );

      final profileBReconciliation = await engine.reconcilePage(
        profileId: 'profile-b',
        rootDirectoryIds: const <String>[],
        limit: 100,
      );
      expect(profileBReconciliation.processed, 3);
      expect(profileBReconciliation.failed, 0);
      final profileBProposals = await repository.getProjectionPage(
        profileId: 'profile-b',
        kind: CollectionProjectionKind.subjectSuggestion,
      );
      expect(profileBProposals.map(_projectionLabel), contains('crowd'));
      expect(profileBAssets, hasLength(3));

      await repository.deleteCollection(
        profileId: 'profile-a',
        collectionId: collection.id,
      );
      expect(
        await repository.hasSavedSubjectRule(
          profileId: 'profile-a',
          visionLabel: 'crowd',
        ),
        isFalse,
      );
      final laterAAsset = await _registerAsset(
        repository: repository,
        evidenceIndex: evidenceIndex,
        catalog: catalog,
        metadataReader: metadataReader,
        profileId: 'profile-a',
        index: 35,
        writeClassification: true,
      );
      expect(laterAAsset.assetId, isNot(newAAsset.assetId));
      final postDeleteReconciliation = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 100,
      );
      expect(postDeleteReconciliation.failed, 0);
      final profileAProposals = await repository.getProjectionPage(
        profileId: 'profile-a',
        kind: CollectionProjectionKind.subjectSuggestion,
      );
      expect(profileAProposals.map(_projectionLabel), contains('crowd'));
      final decisions = await repository.getDecisions(
        profileId: 'profile-a',
        kind: CollectionDecisionKind.subjectDismissed,
      );
      expect(
        decisions.map((decision) => decision.reason),
        contains('$_recipe\u001friver'),
      );
      expect(
        decisions.any(
          (decision) => decision.reason?.endsWith('\u001fcrowd') ?? false,
        ),
        isFalse,
        reason: 'Creating/removing a saved rule does not invent a dismissal.',
      );
      summaries = await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.subject,
      );
      expect(summaries.collections, isEmpty);
    },
    skip: !canRun,
  );
}

Future<CollectionAssetRef> _registerAsset({
  required IsarCollectionsRepository repository,
  required IsarSubjectEvidenceIndex evidenceIndex,
  required _Catalog catalog,
  required _MetadataReader metadataReader,
  required String profileId,
  required int index,
  bool writeClassification = false,
}) async {
  final size = 1000 + index;
  final asset = CollectionAsset(
    mediaId: '$profileId-media-$index',
    path: '/$profileId/$index.jpg',
    revision: collectionAssetRevision(size: size, lastModified: _modifiedAt),
    type: MediaType.image,
    size: size,
    lastModified: _modifiedAt,
  );
  final reference = await repository.ensureAsset(
    profileId: profileId,
    asset: asset,
  );
  final catalogAsset = LibraryCatalogAsset(
    mediaId: reference.mediaId,
    path: reference.path,
    name: reference.name,
    revision: reference.revision,
    type: reference.type,
    size: reference.size,
    lastModified: reference.lastModified,
  );
  catalog.assetsByProfile.putIfAbsent(
    profileId,
    () => <String, LibraryCatalogAsset>{},
  )[reference.mediaId] = catalogAsset;
  metadataReader.byPath[reference.path] = MediaAnalysisFileMetadata(
    size: reference.size,
    lastModified: reference.lastModified,
  );
  await evidenceIndex.replaceAssetEvidence(
    SubjectAssetEvidence(
      profileId: profileId,
      assetId: reference.assetId,
      mediaId: reference.mediaId,
      revision: reference.revision,
      recipe: _recipe,
      rootScopeKey: _rootScopeKey,
      labels: const <SubjectLabelEvidence>[
        SubjectLabelEvidence(visionLabel: 'crowd', confidence: 0.91),
      ],
      updatedAt: _modifiedAt,
    ),
  );
  if (writeClassification) {
    await _upsertClassification(repository, reference);
  }
  return reference;
}

Future<void> _upsertClassification(
  IsarCollectionsRepository repository,
  CollectionAssetRef asset,
) async {
  await repository.upsertSubjectProjection(
    SubjectClassificationProjection(
      profileId: asset.profileId,
      assetId: asset.assetId,
      mediaId: asset.mediaId,
      revision: asset.revision,
      recipe: _recipe,
      payload: jsonEncode(<String, Object?>{
        'subjects': <String, double>{'crowd': 0.91},
      }),
      updatedAt: _modifiedAt,
    ),
  );
}

Future<void> _waitForBootstrap(
  IsarCollectionsRepository repository,
  String collectionId,
) async {
  for (var attempt = 0; attempt < 200; attempt += 1) {
    final collection = await repository.getCollection(
      profileId: 'profile-a',
      collectionId: collectionId,
    );
    if (collection != null && !collection.isInitializingSubjectCandidates) {
      expect(collection.subjectCandidateBootstrapError, isNull);
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Subject candidate bootstrap did not finish.');
}

String _suggestionKey(String label) => sha256
    .convert(utf8.encode('$_recipe\u0000$_rootScopeKey\u0000$label'))
    .toString();

String _projectionLabel(CollectionProjection projection) {
  final decoded = jsonDecode(projection.payload);
  return decoded is Map<String, dynamic> && decoded['visionLabel'] is String
      ? decoded['visionLabel'] as String
      : '';
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  final Map<String, Map<String, LibraryCatalogAsset>> assetsByProfile =
      <String, Map<String, LibraryCatalogAsset>>{};

  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final assets =
        assetsByProfile[profileId] ?? const <String, LibraryCatalogAsset>{};
    return <String, LibraryCatalogAsset>{
      for (final mediaId in mediaIds)
        if (assets[mediaId] case final asset?) mediaId: asset,
    };
  }
}

final class _MetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  final Map<String, MediaAnalysisFileMetadata> byPath =
      <String, MediaAnalysisFileMetadata>{};

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async => byPath[path];
}
