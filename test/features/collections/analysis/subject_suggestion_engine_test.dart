import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/data/analysis/indexed_subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence_index.dart';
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

import 'analysis_fakes.dart';

void main() {
  const recipe = 'shared-vision-recipe';

  test(
    'indexes actual labels, retains sampled timestamps, and proposes at 3',
    () async {
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        for (var index = 0; index < 3; index++)
          _asset(index, isVideo: index == 2),
      ]);
      final projections = FakeAnalysisRepository();
      for (var index = 0; index < 3; index++) {
        final asset = _asset(index, isVideo: index == 2);
        await projections.upsertSubjectProjection(
          SubjectClassificationProjection(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            updatedAt: DateTime.utc(2026),
            payload: jsonEncode(<String, Object?>{
              'subjects': <String, double>{'tree': 0.51},
              'frames': <Map<String, Object?>>[
                <String, Object?>{
                  'timestampMs': 1000,
                  'subjects': <String, double>{'tree': 0.60},
                },
                <String, Object?>{
                  'timestampMs': 2300,
                  'subjects': <String, double>{'tree': 0.91},
                },
              ],
            }),
          ),
        );
      }
      final evidence = FakeSubjectEvidenceIndex();
      final collections = FakeCollectionsRepository();
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 16,
      );

      expect(result.processed, 3);
      expect(result.failed, 0);
      expect(collections.reconciledSubjectCandidates, hasLength(3));
      expect(collections.removedSubjectCandidates, isEmpty);
      expect(
        collections.reconciledSubjectCandidates.every(
          (evidence) => evidence.labels.isNotEmpty,
        ),
        isTrue,
      );
      final tally = await evidence.countLabel(
        profileId: 'profile-a',
        recipe: recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 3);
      expect(tally.possibleFiles, 3);
      final suggestion = projections.projections.values.single;
      expect(suggestion.kind, CollectionProjectionKind.subjectSuggestion);
      final payload = jsonDecode(suggestion.payload) as Map<String, dynamic>;
      expect(payload['visionLabel'], 'tree');
      expect(payload['strongFileCount'], 3);
      final video = await evidence.pageAssetsForLabel(
        profileId: 'profile-a',
        recipe: recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
        minimumConfidence: 0.50,
        limit: 16,
      );
      expect(
        video.evidence
            .singleWhere((item) => item.mediaId == 'media-2')
            .labels
            .single
            .bestVideoTimestampMs,
        2300,
      );
    },
  );

  test('stale source revision removes previously indexed evidence', () async {
    final current = _asset(0);
    final catalog = FakeCatalog(<LibraryCatalogAsset>[current]);
    final projectionRepository = FakeAnalysisRepository();
    await projectionRepository.upsertSubjectProjection(
      SubjectClassificationProjection(
        profileId: 'profile-a',
        assetId: 'stable-0',
        mediaId: current.mediaId,
        revision: 'old-revision',
        recipe: recipe,
        updatedAt: DateTime.utc(2026),
        payload: jsonEncode(<String, Object?>{
          'subjects': <String, double>{'tree': 0.95},
          'frames': const <Object?>[],
        }),
      ),
    );
    final evidence = FakeSubjectEvidenceIndex();
    final previous = SubjectAssetEvidence(
      profileId: 'profile-a',
      assetId: 'stable-0',
      mediaId: current.mediaId,
      revision: 'old-revision',
      recipe: recipe,
      rootScopeKey: 'all',
      labels: const <SubjectLabelEvidence>[
        SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.96),
      ],
      updatedAt: DateTime.utc(2026),
    );
    await evidence.replaceAssetEvidence(previous);
    final collections = FakeCollectionsRepository();
    final engine = _engine(
      catalog: catalog,
      projections: projectionRepository,
      evidence: evidence,
      collections: collections,
    );

    final result = await engine.reconcilePage(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );

    expect(result.failed, 0);
    expect(collections.removedSubjectCandidates, <(String, String)>[
      ('profile-a', 'stable-0'),
    ]);
    expect(collections.removedSubjectCandidateScopes, <(String?, String?)>[
      (recipe, 'all'),
    ]);
    final page = await evidence.pageAssetsForLabel(
      profileId: 'profile-a',
      recipe: recipe,
      rootScopeKey: 'all',
      visionLabel: 'tree',
      minimumConfidence: 0.20,
    );
    expect(page.evidence, isEmpty);
    expect(projectionRepository.projections, isEmpty);
  });

  test(
    'physical replacement prunes cached classifications without a catalog change',
    () async {
      final assets = <LibraryCatalogAsset>[
        for (var index = 0; index < 3; index++) _asset(index),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collections = FakeCollectionsRepository();
      final metadataReader = _metadataReader(assets);
      metadataReader.metadataByPath[assets.first.path] = _replacementMetadata();
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        await projections.upsertSubjectProjection(
          SubjectClassificationProjection(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            updatedAt: DateTime.utc(2026),
            payload: jsonEncode(<String, Object?>{
              'subjects': <String, double>{'tree': 0.9},
              'frames': const <Object?>[],
            }),
          ),
        );
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: 'all',
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.9),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final suggestionId = sha256
          .convert(utf8.encode('$recipe\u0000all\u0000tree'))
          .toString();
      await projections.upsertProjection(
        CollectionProjection(
          id: suggestionId,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.subjectSuggestion,
          key: suggestionId,
          recipe: recipe,
          payload: jsonEncode(<String, Object?>{
            'visionLabel': 'tree',
            'rootScopeKey': 'all',
            'strongFileCount': 3,
            'possibleFileCount': 3,
          }),
          updatedAt: DateTime.utc(2026),
        ),
      );
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
        metadataReader: metadataReader,
      );

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 16,
      );

      expect(result.processed, 3);
      expect(result.failed, 0);
      expect(
        collections.removedSubjectCandidates,
        contains(('profile-a', 'stable-0')),
      );
      expect(projections.subjectProjections, hasLength(3));
      expect(projections.projections, isEmpty);
      final tally = await evidence.countLabel(
        profileId: 'profile-a',
        recipe: recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 2);
    },
  );

  test(
    'dismissal survives a recipe upgrade for the same actual label',
    () async {
      const upgradedRecipe = 'vision-recipe-after-upgrade';
      final assets = <LibraryCatalogAsset>[
        for (var index = 0; index < 3; index++) _asset(index),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        await projections.upsertSubjectProjection(
          SubjectClassificationProjection(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: upgradedRecipe,
            updatedAt: DateTime.utc(2026),
            payload: jsonEncode(<String, Object?>{
              'subjects': <String, double>{'tree': 0.95},
              'frames': const <Object?>[],
            }),
          ),
        );
      }
      final collections = FakeCollectionsRepository()
        ..decisions.add(
          CollectionDecision(
            id: 'dismissed-tree',
            profileId: 'profile-a',
            kind: CollectionDecisionKind.subjectDismissed,
            reason: '$recipe\u001ftree',
            createdAt: DateTime.utc(2026),
          ),
        );
      final evidence = FakeSubjectEvidenceIndex();
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 16,
      );

      expect(projections.projections, isEmpty);
      await collections.restoreSubjectSuggestion(
        profileId: 'profile-a',
        visionLabel: 'tree',
      );
      await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 16,
      );
      expect(projections.projections, hasLength(1));
      final tally = await evidence.countLabel(
        profileId: 'profile-a',
        recipe: upgradedRecipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 3);
    },
  );

  test(
    'confirmation persists the canonical directory filter without changing scope',
    () async {
      final assets = <LibraryCatalogAsset>[
        _assetAt(0, '/library/x/one.jpg'),
        _assetAt(1, '/library/x/nested/two.jpg'),
        _assetAt(2, '/library/x/three.jpg'),
        _assetAt(3, '/library/y/outside.jpg'),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final scopeKey = sha256.convert(utf8.encode('root-a')).toString();
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        final assetId = 'stable-$index';
        evidence.subjectEvidencePaths[assetId] = asset.path;
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: assetId,
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: scopeKey,
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.70),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final collections = FakeCollectionsRepository();
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      await engine.confirmSuggestion(
        profileId: 'profile-a',
        visionLabel: 'tree',
        recipe: recipe,
        rootDirectoryIds: const <String>['root-a'],
        name: 'Trees',
        directoryPaths: const <String>[
          '/library/x/nested/..',
          '/library/x',
          '/library/x/nested',
        ],
      );

      expect(collections.confirmedRule?.visionLabel, 'tree');
      expect(collections.confirmedRule?.directoryPaths, <String>['/library/x']);
      expect(collections.confirmedRootScopeKey, scopeKey);
    },
  );

  test(
    'bulk subject confirmation preflights physical files before the strong threshold',
    () async {
      final assets = <LibraryCatalogAsset>[
        for (var index = 0; index < 3; index++) _asset(index),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final scopeKey = sha256.convert(utf8.encode('root-a')).toString();
      final collections = FakeCollectionsRepository();
      final metadataReader = _metadataReader(assets)
        ..metadataByPath[assets.first.path] = _replacementMetadata();
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: scopeKey,
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.9),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
        metadataReader: metadataReader,
      );

      await expectLater(
        engine.confirmSuggestion(
          profileId: 'profile-a',
          visionLabel: 'tree',
          recipe: recipe,
          rootDirectoryIds: const <String>['root-a'],
          name: 'Trees',
        ),
        throwsStateError,
      );

      expect(collections.confirmedRule, isNull);
      expect(
        collections.removedSubjectCandidates,
        contains(('profile-a', 'stable-0')),
      );
      final tally = await evidence.countLabel(
        profileId: 'profile-a',
        recipe: recipe,
        rootScopeKey: scopeKey,
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 2);
    },
  );

  test(
    'unsaved preview preserves advancing empty evidence continuation',
    () async {
      final source = _asset(0);
      final collections = FakeCollectionsRepository();
      final analysis = FakeAnalysisRepository();
      final catalog = _TrackingPreviewCatalog(<LibraryCatalogAsset>[source]);
      final evidenceIndex = _EmptyContinuationEvidenceIndex(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: 'asset-001',
          mediaId: source.mediaId,
          revision: source.revision,
          recipe: recipe,
          rootScopeKey: 'scope-a',
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
          ],
          updatedAt: DateTime.utc(2026),
        ),
      );
      final engine = IndexedSubjectSuggestionEngine(
        projections: analysis,
        analysis: analysis,
        collections: collections,
        catalog: catalog,
        evidenceIndex: evidenceIndex,
        metadataReader: _metadataReader(<LibraryCatalogAsset>[source]),
      );

      final emptyPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: 'scope-a',
      );

      expect(emptyPage.items, isEmpty);
      expect(emptyPage.nextCursor, 'asset-000');
      expect(emptyPage.hasMore, isTrue);
      expect(evidenceIndex.pageCalls, 1);
      expect(evidenceIndex.pageLimits, <int>[256]);
      expect(evidenceIndex.afterAssetIds, <String?>[null]);
      expect(catalog.resolveCalls, 0);
      expect(collections.collections, isEmpty);
      expect(collections.members, isEmpty);
      expect(collections.decisions, isEmpty);
      expect(collections.confirmedRule, isNull);
      expect(collections.confirmedSubjectCandidates, isEmpty);

      final candidatePage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: 'scope-a',
        afterAssetId: emptyPage.nextCursor,
      );

      expect(candidatePage.items.map((item) => item.assetId), <String>[
        'asset-001',
      ]);
      expect(candidatePage.hasMore, isFalse);
      expect(candidatePage.nextCursor, isNull);
      expect(evidenceIndex.pageCalls, 2);
      expect(evidenceIndex.pageLimits, <int>[256, 256]);
      expect(evidenceIndex.afterAssetIds, <String?>[null, 'asset-000']);
      expect(catalog.resolveCalls, 1);
      expect(collections.collections, isEmpty);
      expect(collections.confirmedRule, isNull);
      expect(collections.confirmedSubjectCandidates, isEmpty);
    },
  );

  test(
    'unsaved preview terminates malformed empty evidence continuation',
    () async {
      final source = _asset(0);
      final collections = FakeCollectionsRepository();
      final analysis = FakeAnalysisRepository();
      final catalog = _TrackingPreviewCatalog(<LibraryCatalogAsset>[source]);
      final evidenceIndex = _EmptyContinuationEvidenceIndex(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: 'asset-001',
          mediaId: source.mediaId,
          revision: source.revision,
          recipe: recipe,
          rootScopeKey: 'scope-a',
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
          ],
          updatedAt: DateTime.utc(2026),
        ),
        repeatCursor: true,
      );
      final engine = IndexedSubjectSuggestionEngine(
        projections: analysis,
        analysis: analysis,
        collections: collections,
        catalog: catalog,
        evidenceIndex: evidenceIndex,
        metadataReader: _metadataReader(<LibraryCatalogAsset>[source]),
      );

      final firstPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: 'scope-a',
      );
      final malformedPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: 'scope-a',
        afterAssetId: firstPage.nextCursor,
      );

      expect(firstPage.hasMore, isTrue);
      expect(malformedPage.items, isEmpty);
      expect(malformedPage.hasMore, isFalse);
      expect(malformedPage.nextCursor, isNull);
      expect(evidenceIndex.pageCalls, 2);
      expect(evidenceIndex.pageLimits, <int>[256, 256]);
      expect(evidenceIndex.afterAssetIds, <String?>[null, 'asset-000']);
      expect(catalog.resolveCalls, 0);
      expect(collections.collections, isEmpty);
      expect(collections.confirmedRule, isNull);
      expect(collections.confirmedSubjectCandidates, isEmpty);
    },
  );

  test(
    'unsaved suggestion preview keyset-pages at most four unique candidates',
    () async {
      final assets = <LibraryCatalogAsset>[
        _asset(0),
        _asset(1, isVideo: true),
        _asset(2),
        _asset(3),
        _asset(4),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collections = FakeCollectionsRepository();
      const rootScopeKey = 'scope-from-suggestion-projection';
      final confidences = <double>[0.91, 0.35, 0.70, 0.49, 0.88];
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: rootScopeKey,
            labels: <SubjectLabelEvidence>[
              SubjectLabelEvidence(
                visionLabel: 'cat',
                confidence: confidences[index],
                bestVideoTimestampMs: index == 1 ? 2300 : null,
              ),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      final firstPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'cat',
        recipe: recipe,
        rootScopeKey: rootScopeKey,
        limit: 4,
      );

      expect(firstPage.items, hasLength(4));
      expect(firstPage.items.map((item) => item.assetId).toSet(), hasLength(4));
      expect(firstPage.items.map((item) => item.assetId), <String>[
        'stable-0',
        'stable-1',
        'stable-2',
        'stable-3',
      ]);
      expect(firstPage.items.first.strength, SubjectCandidateStrength.strong);
      expect(firstPage.items[1].strength, SubjectCandidateStrength.possible);
      expect(firstPage.items[1].bestVideoTimestampMs, 2300);
      expect(firstPage.nextCursor, 'stable-3');
      expect(firstPage.hasMore, isTrue);

      final secondPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'cat',
        recipe: recipe,
        rootScopeKey: rootScopeKey,
        afterAssetId: firstPage.nextCursor,
        limit: 4,
      );

      expect(secondPage.items.map((item) => item.assetId), <String>[
        'stable-4',
      ]);
      expect(secondPage.hasMore, isFalse);
      expect(secondPage.nextCursor, isNull);
      expect(evidence.subjectEvidencePageLimits, <int>[256, 256]);
      expect(evidence.subjectEvidencePageCursors, <String?>[null, 'stable-3']);

      // Preview remains read-only even though no saved subject exists.
      expect(collections.collections, isEmpty);
      expect(collections.members, isEmpty);
      expect(collections.decisions, isEmpty);
      expect(collections.confirmedRule, isNull);
      expect(collections.confirmedSubjectCandidates, isEmpty);
      expect(collections.rejectedSubjectCandidates, isEmpty);
      expect(collections.reconciledSubjectCandidates, isEmpty);
      expect(collections.removedSubjectCandidates, isEmpty);
      expect(projections.projections, isEmpty);
    },
  );

  test('suggestion pages and counts honor OR directory filters', () async {
    final assets = <LibraryCatalogAsset>[
      _assetAt(0, '/library/x/one.jpg'),
      _assetAt(1, '/library/x/nested/two.jpg'),
      _assetAt(2, '/library/y/three.jpg'),
      _assetAt(3, '/library/xtra/four.jpg'),
    ];
    final catalog = _TrackingPreviewCatalog(assets);
    final evidence = FakeSubjectEvidenceIndex();
    final collections = FakeCollectionsRepository();
    for (var index = 0; index < assets.length; index++) {
      final asset = assets[index];
      final assetId = 'stable-$index';
      evidence.subjectEvidencePaths[assetId] = asset.path;
      await evidence.replaceAssetEvidence(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: assetId,
          mediaId: asset.mediaId,
          revision: asset.revision,
          recipe: recipe,
          rootScopeKey: 'root-scope-from-projection',
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'cat', confidence: 0.90),
          ],
          updatedAt: DateTime.utc(2026),
        ),
      );
    }
    final metadataReader = _metadataReader(assets);
    final engine = _engine(
      catalog: catalog,
      projections: FakeAnalysisRepository(),
      evidence: evidence,
      collections: collections,
      metadataReader: metadataReader,
    );

    final xOnlyCount = await engine.countSuggestionCandidates(
      profileId: 'profile-a',
      visionLabel: 'cat',
      recipe: recipe,
      rootScopeKey: 'root-scope-from-projection',
      directoryPaths: const <String>['/library/x'],
    );
    final xAndYCount = await engine.countSuggestionCandidates(
      profileId: 'profile-a',
      visionLabel: 'cat',
      recipe: recipe,
      rootScopeKey: 'root-scope-from-projection',
      directoryPaths: const <String>['/library/y', '/library/x'],
    );
    final emptyCount = await engine.countSuggestionCandidates(
      profileId: 'profile-a',
      visionLabel: 'cat',
      recipe: recipe,
      rootScopeKey: 'root-scope-from-projection',
      directoryPaths: const <String>['/library/empty'],
    );
    expect((xOnlyCount.strongFiles, xOnlyCount.possibleFiles), (2, 2));
    expect((xAndYCount.strongFiles, xAndYCount.possibleFiles), (3, 3));
    expect((emptyCount.strongFiles, emptyCount.possibleFiles), (0, 0));

    final xOnlyPage = await engine.pageSuggestionCandidates(
      profileId: 'profile-a',
      visionLabel: 'cat',
      recipe: recipe,
      rootScopeKey: 'root-scope-from-projection',
      directoryPaths: const <String>['/library/x'],
    );
    expect(xOnlyPage.items.map((item) => item.assetId), <String>[
      'stable-0',
      'stable-1',
    ]);
    expect(catalog.resolvedMediaIds, <String>['media-0', 'media-1']);
    expect(metadataReader.pathReads, <String>[
      '/library/x/one.jpg',
      '/library/x/nested/two.jpg',
    ]);
    expect(evidence.subjectEvidencePageDirectoryPaths.single, <String>[
      '/library/x',
    ]);

    final xAndYPage = await engine.pageSuggestionCandidates(
      profileId: 'profile-a',
      visionLabel: 'cat',
      recipe: recipe,
      rootScopeKey: 'root-scope-from-projection',
      directoryPaths: const <String>['/library/y', '/library/x'],
    );
    expect(xAndYPage.items.map((item) => item.assetId), <String>[
      'stable-0',
      'stable-1',
      'stable-2',
    ]);
    expect(catalog.resolvedMediaIds, <String>[
      'media-0',
      'media-1',
      'media-0',
      'media-1',
      'media-2',
    ]);
    expect(collections.collections, isEmpty);
    expect(collections.members, isEmpty);
    expect(collections.decisions, isEmpty);
    expect(collections.confirmedSubjectCandidates, isEmpty);
    expect(collections.rejectedSubjectCandidates, isEmpty);
  });

  test(
    'saved subject previews and preflight retain persisted directories',
    () async {
      final assets = <LibraryCatalogAsset>[
        _assetAt(0, '/library/x/one.jpg'),
        _assetAt(1, '/library/y/two.jpg'),
      ];
      final catalog = FakeCatalog(assets);
      final evidence = FakeSubjectEvidenceIndex();
      final collections = FakeCollectionsRepository();
      final collection = CollectionEntity(
        id: 'subject-x',
        profileId: 'profile-a',
        kind: CollectionKind.subject,
        name: 'Cats in X',
        subjectRule: const SubjectCollectionRule(
          visionLabel: 'cat',
          directoryPaths: <String>['/library/x'],
        ),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      collections.collections[collection.id] = collection;
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        final assetId = 'stable-$index';
        evidence.subjectEvidencePaths[assetId] = asset.path;
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: assetId,
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: 'all',
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'cat', confidence: 0.90),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final engine = _engine(
        catalog: catalog,
        projections: FakeAnalysisRepository(),
        evidence: evidence,
        collections: collections,
      );

      final savedPage = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: recipe,
        rootDirectoryIds: const <String>[],
      );
      expect(savedPage.items.map((item) => item.assetId), <String>['stable-0']);
      expect(evidence.subjectEvidencePageDirectoryPaths.single, <String>[
        '/library/x',
      ]);

      final outOfScopePreview = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'cat',
        recipe: recipe,
        rootScopeKey: 'all',
      );
      final yCandidate = outOfScopePreview.items.singleWhere(
        (candidate) => candidate.assetId == 'stable-1',
      );
      await expectLater(
        engine.confirmSelectedCandidates(
          profileId: 'profile-a',
          collectionId: collection.id,
          recipe: recipe,
          rootDirectoryIds: const <String>[],
          candidates: <SubjectCollectionCandidate>[yCandidate],
        ),
        throwsStateError,
      );
      await expectLater(
        engine.rejectSelectedCandidates(
          profileId: 'profile-a',
          collectionId: collection.id,
          recipe: recipe,
          rootDirectoryIds: const <String>[],
          candidates: <SubjectCollectionCandidate>[yCandidate],
        ),
        throwsStateError,
      );
      expect(collections.confirmedSubjectCandidates, isEmpty);
      expect(collections.rejectedSubjectCandidates, isEmpty);
      expect(collections.removedSubjectCandidates, isEmpty);
      expect(
        await evidence.getAssetForLabel(
          profileId: 'profile-a',
          assetId: 'stable-1',
          recipe: recipe,
          rootScopeKey: 'all',
          visionLabel: 'cat',
        ),
        isNotNull,
      );
    },
  );

  test(
    'unsaved preview deduplicates asset references by visible media id',
    () async {
      final sharedMedia = _asset(0);
      final nextMedia = _asset(1);
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        sharedMedia,
        nextMedia,
      ]);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collections = FakeCollectionsRepository();
      for (final (assetId, source) in <(String, LibraryCatalogAsset)>[
        ('stable-0', sharedMedia),
        ('stable-1', sharedMedia),
        ('stable-2', nextMedia),
      ]) {
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: assetId,
            mediaId: source.mediaId,
            revision: source.revision,
            recipe: recipe,
            rootScopeKey: 'scope-a',
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.8),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      final firstPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: 'scope-a',
        limit: 1,
      );

      expect(firstPage.items.map((item) => item.assetId), <String>['stable-0']);
      expect(firstPage.items.map((item) => item.mediaId).toSet(), hasLength(1));
      expect(firstPage.nextCursor, 'stable-1');
      expect(firstPage.hasMore, isTrue);

      final secondPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: 'scope-a',
        afterAssetId: firstPage.nextCursor,
        limit: 1,
      );

      expect(secondPage.items.map((item) => item.assetId), <String>[
        'stable-2',
      ]);
      expect(
        secondPage.items.map((item) => item.mediaId).toSet(),
        hasLength(1),
      );
      expect(secondPage.hasMore, isFalse);
      expect(evidence.subjectEvidencePageCursors, <String?>[null, 'stable-1']);
    },
  );

  test(
    'unsaved suggestion preview caps output at 100 and progresses keyset cursor',
    () async {
      final assets = <LibraryCatalogAsset>[
        for (var index = 0; index < 101; index++) _asset(index),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collections = FakeCollectionsRepository();
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-${index.toString().padLeft(3, '0')}',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: 'scope-a',
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.8),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      final firstPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'tree',
        recipe: recipe,
        rootScopeKey: 'scope-a',
        limit: 1000,
      );

      expect(firstPage.items, hasLength(100));
      expect(
        firstPage.items.map((item) => item.assetId).toSet(),
        hasLength(100),
      );
      expect(firstPage.nextCursor, 'stable-099');
      expect(firstPage.hasMore, isTrue);

      final secondPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'tree',
        recipe: recipe,
        rootScopeKey: 'scope-a',
        afterAssetId: firstPage.nextCursor,
        limit: 1000,
      );

      expect(secondPage.items.map((item) => item.assetId), <String>[
        'stable-100',
      ]);
      expect(secondPage.hasMore, isFalse);
      expect(evidence.subjectEvidencePageLimits, <int>[256, 256]);
      expect(collections.collections, isEmpty);
      expect(collections.confirmedRule, isNull);
    },
  );

  test(
    'unsaved preview filters stale evidence and returns empty progress pages',
    () async {
      final validAsset = _asset(256);
      final changedCatalogAsset = _asset(257);
      final replacedPhysicalAsset = _asset(258);
      final catalog = FakeCatalog(<LibraryCatalogAsset>[
        validAsset,
        changedCatalogAsset,
        replacedPhysicalAsset,
      ]);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collections = FakeCollectionsRepository();
      const previewScope = 'scope-from-old-suggestion';
      for (var index = 0; index < 256; index++) {
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-${index.toString().padLeft(4, '0')}',
            mediaId: 'unavailable-$index',
            revision: validAsset.revision,
            recipe: recipe,
            rootScopeKey: previewScope,
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      await evidence.replaceAssetEvidence(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: 'stable-0256',
          mediaId: validAsset.mediaId,
          revision: validAsset.revision,
          recipe: recipe,
          rootScopeKey: previewScope,
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
          ],
          updatedAt: DateTime.utc(2026),
        ),
      );
      await evidence.replaceAssetEvidence(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: 'stable-0257',
          mediaId: changedCatalogAsset.mediaId,
          revision: 'old-index-revision',
          recipe: recipe,
          rootScopeKey: previewScope,
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
          ],
          updatedAt: DateTime.utc(2026),
        ),
      );
      await evidence.replaceAssetEvidence(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: 'stable-0258',
          mediaId: replacedPhysicalAsset.mediaId,
          revision: replacedPhysicalAsset.revision,
          recipe: recipe,
          rootScopeKey: previewScope,
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
          ],
          updatedAt: DateTime.utc(2026),
        ),
      );
      await evidence.replaceAssetEvidence(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: 'stable-0259',
          mediaId: 'unavailable-last',
          revision: validAsset.revision,
          recipe: recipe,
          rootScopeKey: previewScope,
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
          ],
          updatedAt: DateTime.utc(2026),
        ),
      );
      for (final (assetId, mediaId, evidenceRecipe, scope, profileId)
          in <(String, String, String, String, String)>[
            (
              'other-recipe',
              validAsset.mediaId,
              'new-recipe',
              previewScope,
              'profile-a',
            ),
            (
              'other-scope',
              validAsset.mediaId,
              recipe,
              'new-scope',
              'profile-a',
            ),
            (
              'other-profile',
              validAsset.mediaId,
              recipe,
              previewScope,
              'profile-b',
            ),
          ]) {
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: profileId,
            assetId: assetId,
            mediaId: mediaId,
            revision: validAsset.revision,
            recipe: evidenceRecipe,
            rootScopeKey: scope,
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'bird', confidence: 0.9),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final metadataReader = _metadataReader(<LibraryCatalogAsset>[
        validAsset,
        changedCatalogAsset,
        replacedPhysicalAsset,
      ])..metadataByPath[replacedPhysicalAsset.path] = _replacementMetadata();
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
        metadataReader: metadataReader,
      );

      final emptyPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: previewScope,
      );

      expect(emptyPage.items, isEmpty);
      expect(emptyPage.nextCursor, 'stable-0255');
      expect(emptyPage.hasMore, isTrue);

      final continuationPage = await engine.pageSuggestionCandidates(
        profileId: 'profile-a',
        visionLabel: 'bird',
        recipe: recipe,
        rootScopeKey: previewScope,
        afterAssetId: emptyPage.nextCursor,
      );

      expect(continuationPage.items.map((item) => item.assetId), <String>[
        'stable-0256',
      ]);
      expect(continuationPage.hasMore, isFalse);
      expect(evidence.subjectEvidencePageLimits, <int>[256, 256]);
      expect(evidence.subjectEvidencePageCursors, <String?>[
        null,
        'stable-0255',
      ]);
      expect(collections.collections, isEmpty);
      expect(collections.members, isEmpty);
      expect(collections.decisions, isEmpty);
      expect(collections.confirmedRule, isNull);
      expect(collections.confirmedSubjectCandidates, isEmpty);
      expect(collections.rejectedSubjectCandidates, isEmpty);
      expect(collections.removedSubjectCandidates, isEmpty);
    },
  );

  test(
    'saved subject candidate page filters members, stale roots, and rejections',
    () async {
      final visibleAssets = <LibraryCatalogAsset>[
        _asset(0),
        _asset(1, isVideo: true),
        _asset(3),
      ];
      final catalog = FakeCatalog(visibleAssets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collection = CollectionEntity(
        id: 'subject-cats',
        profileId: 'profile-a',
        kind: CollectionKind.subject,
        name: 'Cats',
        subjectRule: const SubjectCollectionRule(visionLabel: 'cat'),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final collections = FakeCollectionsRepository()
        ..collections[collection.id] = collection;
      final memberAsset = visibleAssets.first;
      collections.members['subject-cats\u0000stable-0'] = CollectionMember(
        asset: CollectionAssetRef(
          assetId: 'stable-0',
          profileId: 'profile-a',
          mediaId: memberAsset.mediaId,
          path: memberAsset.path,
          name: memberAsset.name,
          revision: memberAsset.revision,
          type: memberAsset.type,
          size: memberAsset.size,
          lastModified: memberAsset.lastModified,
          directoryId: memberAsset.directoryId,
          availability: CollectionAssetAvailability.available,
          lastObservedAt: DateTime.utc(2026),
        ),
        contributions: const <CollectionMembershipContribution>[],
      );
      collections.decisions.add(
        CollectionDecision(
          id: 'rejected-revision',
          profileId: 'profile-a',
          kind: CollectionDecisionKind.photoRemoved,
          collectionId: 'subject-cats',
          assetId: 'stable-3',
          revision: _asset(3).revision,
          createdAt: DateTime.utc(2026),
        ),
      );
      for (final (index, confidence) in <(int, double)>[
        (0, 0.9),
        (1, 0.35),
        (2, 0.95),
        (3, 0.8),
      ]) {
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: 'media-$index',
            revision: _asset(index).revision,
            recipe: recipe,
            rootScopeKey: 'all',
            labels: <SubjectLabelEvidence>[
              SubjectLabelEvidence(
                visionLabel: 'cat',
                confidence: confidence,
                bestVideoTimestampMs: index == 1 ? 2300 : null,
              ),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      final page = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-cats',
        recipe: recipe,
        rootDirectoryIds: const <String>[],
      );

      expect(page.items, hasLength(1));
      final candidate = page.items.single;
      expect(candidate.assetId, 'stable-1');
      expect(candidate.strength, SubjectCandidateStrength.possible);
      expect(candidate.bestVideoTimestampMs, 2300);
      expect(candidate.path, '/library/file-1.mov');

      await engine.confirmSelectedCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-cats',
        recipe: recipe,
        rootDirectoryIds: const <String>[],
        candidates: <SubjectCollectionCandidate>[candidate],
      );
      expect(collections.confirmedSubjectCandidates.single.assetId, 'stable-1');
      expect(
        collections.confirmedSubjectCandidates.single.revision,
        _asset(1).revision,
      );

      await engine.rejectSelectedCandidates(
        profileId: 'profile-a',
        collectionId: 'subject-cats',
        recipe: recipe,
        rootDirectoryIds: const <String>[],
        candidates: <SubjectCollectionCandidate>[candidate],
      );
      expect(collections.rejectedSubjectCandidates, <String, String>{
        'stable-1': _asset(1, isVideo: true).revision,
      });
    },
  );

  test(
    'saved subject candidates reopen only stale subject-only memberships',
    () async {
      final assets = <LibraryCatalogAsset>[
        for (var index = 0; index < 4; index += 1) _asset(index),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collection = CollectionEntity(
        id: 'subject-trees',
        profileId: 'profile-a',
        kind: CollectionKind.subject,
        name: 'Trees',
        subjectRule: const SubjectCollectionRule(visionLabel: 'tree'),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final collections = FakeCollectionsRepository()
        ..collections[collection.id] = collection;
      final membershipSources = <CollectionContributionSource>[
        CollectionContributionSource.subject,
        CollectionContributionSource.explicit,
        CollectionContributionSource.subject,
        CollectionContributionSource.face,
      ];
      for (var index = 0; index < assets.length; index += 1) {
        final asset = assets[index];
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: 'all',
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.35),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
        final source = membershipSources[index];
        final contributionRevision = index == 2
            ? asset.revision
            : 'older-revision';
        collections.members['${collection.id}\u0000stable-$index'] =
            CollectionMember(
              asset: CollectionAssetRef(
                assetId: 'stable-$index',
                profileId: 'profile-a',
                mediaId: asset.mediaId,
                path: asset.path,
                name: asset.name,
                revision: asset.revision,
                type: asset.type,
                size: asset.size,
                lastModified: asset.lastModified,
                directoryId: asset.directoryId,
                availability: CollectionAssetAvailability.available,
                lastObservedAt: DateTime.utc(2026),
              ),
              contributions: <CollectionMembershipContribution>[
                CollectionMembershipContribution(
                  id: 'contribution-$index',
                  profileId: 'profile-a',
                  collectionId: collection.id,
                  assetId: 'stable-$index',
                  source: source,
                  sourceId: 'subject-source-$index',
                  revision: contributionRevision,
                  createdAt: DateTime.utc(2026),
                ),
              ],
            );
      }
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );

      final page = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: recipe,
        rootDirectoryIds: const <String>[],
      );

      expect(page.items.map((candidate) => candidate.assetId), <String>[
        'stable-0',
      ]);
    },
  );

  test(
    'selected subject confirmation rejects changed source revisions',
    () async {
      final original = _asset(1);
      final catalog = FakeCatalog(<LibraryCatalogAsset>[original]);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      await evidence.replaceAssetEvidence(
        SubjectAssetEvidence(
          profileId: 'profile-a',
          assetId: 'stable-1',
          mediaId: original.mediaId,
          revision: original.revision,
          recipe: recipe,
          rootScopeKey: 'all',
          labels: const <SubjectLabelEvidence>[
            SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.8),
          ],
          updatedAt: DateTime.utc(2026),
        ),
      );
      final collection = CollectionEntity(
        id: 'subject-trees',
        profileId: 'profile-a',
        kind: CollectionKind.subject,
        name: 'Trees',
        subjectRule: const SubjectCollectionRule(visionLabel: 'tree'),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final collections = FakeCollectionsRepository()
        ..collections[collection.id] = collection;
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
      );
      final candidate = (await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: recipe,
        rootDirectoryIds: const <String>[],
      )).items.single;
      catalog.assetsById[original.mediaId] = LibraryCatalogAsset(
        mediaId: original.mediaId,
        path: original.path,
        name: original.name,
        revision: 'new-revision',
        type: original.type,
        size: original.size,
        lastModified: original.lastModified,
        directoryId: original.directoryId,
      );

      await expectLater(
        engine.confirmSelectedCandidates(
          profileId: 'profile-a',
          collectionId: collection.id,
          recipe: recipe,
          rootDirectoryIds: const <String>[],
          candidates: <SubjectCollectionCandidate>[candidate],
        ),
        throwsStateError,
      );
      expect(collections.confirmedSubjectCandidates, isEmpty);
    },
  );

  test(
    'candidate paging and selected actions reject unchanged-catalog replacements',
    () async {
      final assets = <LibraryCatalogAsset>[
        _asset(0, bookmarkData: 'first-photo-bookmark'),
        _asset(1, bookmarkData: 'second-photo-bookmark'),
        _asset(2, bookmarkData: 'third-photo-bookmark'),
      ];
      final catalog = FakeCatalog(assets);
      final projections = FakeAnalysisRepository();
      final evidence = FakeSubjectEvidenceIndex();
      final collection = CollectionEntity(
        id: 'subject-trees',
        profileId: 'profile-a',
        kind: CollectionKind.subject,
        name: 'Trees',
        subjectRule: const SubjectCollectionRule(visionLabel: 'tree'),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final collections = FakeCollectionsRepository()
        ..collections[collection.id] = collection;
      for (var index = 0; index < assets.length; index++) {
        final asset = assets[index];
        await evidence.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: asset.mediaId,
            revision: asset.revision,
            recipe: recipe,
            rootScopeKey: 'all',
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.8),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      }
      final suggestionId = sha256
          .convert(utf8.encode('$recipe\u0000all\u0000tree'))
          .toString();
      await projections.upsertProjection(
        CollectionProjection(
          id: suggestionId,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.subjectSuggestion,
          key: suggestionId,
          recipe: recipe,
          payload: jsonEncode(<String, Object?>{
            'visionLabel': 'tree',
            'rootScopeKey': 'all',
            'strongFileCount': 3,
            'possibleFileCount': 3,
          }),
          updatedAt: DateTime.utc(2026),
        ),
      );
      final metadataReader = _metadataReader(assets);
      final engine = _engine(
        catalog: catalog,
        projections: projections,
        evidence: evidence,
        collections: collections,
        metadataReader: metadataReader,
      );
      final candidatePage = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: recipe,
        rootDirectoryIds: const <String>[],
      );
      final candidatesByAsset = <String, SubjectCollectionCandidate>{
        for (final candidate in candidatePage.items)
          candidate.assetId: candidate,
      };
      expect(candidatePage.items, hasLength(3));
      expect(
        metadataReader.bookmarkReads,
        containsAll(<String?>[
          'first-photo-bookmark',
          'second-photo-bookmark',
          'third-photo-bookmark',
        ]),
      );
      metadataReader.metadataByPath[assets[0].path] = _replacementMetadata();
      metadataReader.metadataByPath[assets[1].path] = _replacementMetadata();

      await expectLater(
        engine.confirmSelectedCandidates(
          profileId: 'profile-a',
          collectionId: collection.id,
          recipe: recipe,
          rootDirectoryIds: const <String>[],
          candidates: <SubjectCollectionCandidate>[
            candidatesByAsset['stable-0']!,
          ],
        ),
        throwsStateError,
      );
      expect(
        collections.removedSubjectCandidates,
        contains(('profile-a', 'stable-0')),
      );
      expect(projections.projections, isEmpty);
      await expectLater(
        engine.rejectSelectedCandidates(
          profileId: 'profile-a',
          collectionId: collection.id,
          recipe: recipe,
          rootDirectoryIds: const <String>[],
          candidates: <SubjectCollectionCandidate>[
            candidatesByAsset['stable-1']!,
          ],
        ),
        throwsStateError,
      );
      expect(
        collections.removedSubjectCandidates,
        contains(('profile-a', 'stable-1')),
      );
      expect(collections.confirmedSubjectCandidates, isEmpty);
      expect(collections.rejectedSubjectCandidates, isEmpty);

      final afterReplacement = await engine.pageCollectionCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: recipe,
        rootDirectoryIds: const <String>[],
      );
      expect(afterReplacement.items.map((item) => item.assetId), <String>[
        'stable-2',
      ]);
    },
  );
}

IndexedSubjectSuggestionEngine _engine({
  required FakeCatalog catalog,
  required FakeAnalysisRepository projections,
  required FakeSubjectEvidenceIndex evidence,
  required FakeCollectionsRepository collections,
  MediaAnalysisFileMetadataReader? metadataReader,
}) => IndexedSubjectSuggestionEngine(
  projections: projections,
  analysis: projections,
  collections: collections,
  catalog: catalog,
  evidenceIndex: evidence,
  metadataReader:
      metadataReader ??
      _FakeSubjectMetadataReader(<String, MediaAnalysisFileMetadata>{
        for (final asset in catalog.assetsById.values)
          asset.path: MediaAnalysisFileMetadata(
            size: asset.size,
            lastModified: asset.lastModified,
          ),
      }),
  clock: () => DateTime.utc(2026),
);

LibraryCatalogAsset _asset(
  int index, {
  bool isVideo = false,
  String? bookmarkData,
}) => LibraryCatalogAsset(
  mediaId: 'media-$index',
  path: '/library/file-$index.${isVideo ? 'mov' : 'jpg'}',
  name: 'file-$index',
  revision: collectionAssetRevision(
    size: 1000,
    lastModified: DateTime.utc(2026),
  ),
  type: isVideo ? MediaType.video : MediaType.image,
  size: 1000,
  lastModified: DateTime.utc(2026),
  directoryId: 'root-a',
  bookmarkData: bookmarkData,
);

LibraryCatalogAsset _assetAt(int index, String path) => LibraryCatalogAsset(
  mediaId: 'media-$index',
  path: path,
  name: path.split('/').last,
  revision: collectionAssetRevision(
    size: 1000,
    lastModified: DateTime.utc(2026),
  ),
  type: MediaType.image,
  size: 1000,
  lastModified: DateTime.utc(2026),
  directoryId: 'root-a',
);

_FakeSubjectMetadataReader _metadataReader(
  Iterable<LibraryCatalogAsset> assets,
) => _FakeSubjectMetadataReader(<String, MediaAnalysisFileMetadata>{
  for (final asset in assets)
    asset.path: MediaAnalysisFileMetadata(
      size: asset.size,
      lastModified: asset.lastModified,
    ),
});

MediaAnalysisFileMetadata _replacementMetadata() =>
    MediaAnalysisFileMetadata(size: 2000, lastModified: DateTime.utc(2027));

final class _FakeSubjectMetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  _FakeSubjectMetadataReader(this.metadataByPath);

  final Map<String, MediaAnalysisFileMetadata> metadataByPath;
  final List<String?> bookmarkReads = <String?>[];
  final List<String> pathReads = <String>[];

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    bookmarkReads.add(bookmarkData);
    pathReads.add(path);
    return metadataByPath[path];
  }
}

final class _TrackingPreviewCatalog extends FakeCatalog {
  _TrackingPreviewCatalog(super.assets);

  int resolveCalls = 0;
  final List<String> resolvedMediaIds = <String>[];

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    resolveCalls++;
    resolvedMediaIds.addAll(mediaIds);
    return super.resolveMediaIds(
      profileId: profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: rootDirectoryIds,
    );
  }
}

final class _EmptyContinuationEvidenceIndex extends Fake
    implements SubjectEvidenceIndex {
  _EmptyContinuationEvidenceIndex(
    this.laterEvidence, {
    this.repeatCursor = false,
  });

  final SubjectAssetEvidence laterEvidence;
  final bool repeatCursor;
  final List<int> pageLimits = <int>[];
  final List<String?> afterAssetIds = <String?>[];
  int pageCalls = 0;

  @override
  Future<SubjectEvidencePage> pageAssetsForLabel({
    required String profileId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required double minimumConfidence,
    String? afterAssetId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  }) async {
    pageCalls++;
    pageLimits.add(limit);
    afterAssetIds.add(afterAssetId);
    if (afterAssetId == null) {
      return const SubjectEvidencePage(
        evidence: <SubjectAssetEvidence>[],
        nextAssetId: 'asset-000',
        hasMore: true,
      );
    }
    if (afterAssetId == 'asset-000' && !repeatCursor) {
      return SubjectEvidencePage(
        evidence: <SubjectAssetEvidence>[laterEvidence],
        nextAssetId: laterEvidence.assetId,
        hasMore: false,
      );
    }
    return SubjectEvidencePage(
      evidence: const <SubjectAssetEvidence>[],
      nextAssetId: repeatCursor ? afterAssetId : null,
      hasMore: repeatCursor,
    );
  }
}
