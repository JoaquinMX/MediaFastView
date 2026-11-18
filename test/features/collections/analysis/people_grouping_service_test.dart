import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/data/grouping/people_grouping_service_impl.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis_cache.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_group_review_decision_repository.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import 'analysis_fakes.dart';

void main() {
  test(
    'successful no-face result is cached and avoids repeat native inference',
    () async {
      final asset = _asset('revision-1');
      final bridge = _FakePeopleBridge()..faces = const <PeopleDetectedFace>[];
      final cache = _FakePeopleCache();
      final service = _service(asset: asset, bridge: bridge, cache: cache);
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );

      final first = await _analyze(service, asset);
      final second = await _analyze(service, asset);

      expect(first.noFace, isTrue);
      expect(second.noFace, isTrue);
      expect(bridge.analysisCalls, 1);
      expect(cache.values.values.single.hasNoFaces, isTrue);
    },
  );

  test(
    'groupable results persist once and exact revision cache hits',
    () async {
      final asset = _asset('revision-1');
      final bridge = _FakePeopleBridge()..faces = <PeopleDetectedFace>[_face()];
      final cache = _FakePeopleCache();
      final anchors = _FakePeopleRepository();
      final service = _service(
        asset: asset,
        bridge: bridge,
        cache: cache,
        reviewDecisions: _FakePeopleReviewDecisions(),
        peopleRepository: anchors,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );

      final first = await _analyze(service, asset);
      final second = await _analyze(service, asset);

      expect(first.noFace, isFalse);
      expect(first.lowQuality, 0);
      expect(second.noFace, isFalse);
      expect(second.wasCached, isTrue);
      expect(bridge.analysisCalls, 1);
      expect(bridge.searchCalls, 2);
      expect(anchors.reconcileCalls, 1);
      expect(
        cache.values.values.single.faces.single.descriptor,
        hasLength(128),
      );
    },
  );

  test(
    'small or malformed face descriptors are retained only as low quality',
    () async {
      final asset = _asset('revision-1');
      final tooSmall = _face(width: 0.02, height: 0.02);
      final bridge = _FakePeopleBridge()
        ..faces = <PeopleDetectedFace>[tooSmall];
      final cache = _FakePeopleCache();
      final service = _service(asset: asset, bridge: bridge, cache: cache);
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );

      final outcome = await _analyze(service, asset);

      expect(outcome.lowQuality, 1);
      expect(cache.values.values.single.faces.single.descriptor, isNull);
      expect(bridge.searchCalls, 0);
    },
  );

  test('stale native revision is rejected before caching', () async {
    final asset = _asset('revision-1');
    final bridge = _FakePeopleBridge()
      ..faces = const <PeopleDetectedFace>[]
      ..resultRevision = 'stale-revision';
    final cache = _FakePeopleCache();
    final service = _service(asset: asset, bridge: bridge, cache: cache);
    await service.beginJob(profileId: 'profile-a', rootDirectoryIds: const []);

    await expectLater(
      _analyze(service, asset),
      throwsA(isA<PeopleAnalysisException>()),
    );
    expect(cache.values, isEmpty);
  });

  test(
    'physical replacement rejects a cached face result under a balanced bookmark',
    () async {
      final asset = _asset('revision-1', bookmarkData: 'bookmark-token');
      final cache = _FakePeopleCache()
        ..seedProjection(
          PeopleFaceAnalysisProjection(
            profileId: 'profile-a',
            assetId: 'asset-a',
            mediaId: asset.mediaId,
            path: asset.path,
            directoryId: asset.directoryId,
            revision: asset.revision,
            modelVersion: 'model-1',
            recipe: 'people-recipe-1',
            sourceWidth: 1000,
            sourceHeight: 1000,
            faces: <PeopleCachedFace>[
              _cachedFace(asset, 'cached-anchor', _basis(0)),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
      final metadataReader = _FakeMetadataReader(
        <String, MediaAnalysisFileMetadata>{
          asset.path: _metadataFor('replacement'),
        },
      );
      final bridge = _FakePeopleBridge();
      final analysis = FakeAnalysisRepository();
      final service = _service(
        asset: asset,
        bridge: bridge,
        cache: cache,
        metadataReader: metadataReader,
        analysisRepository: analysis,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      await expectLater(
        _analyze(service, asset),
        throwsA(
          isA<PeopleAnalysisException>().having(
            (error) => error.code,
            'code',
            'stale_source',
          ),
        ),
      );

      expect(bridge.analysisCalls, 0);
      expect(bridge.searchCalls, 0);
      expect(
        analysis.projections.values.every(
          (projection) =>
              projection.kind != CollectionProjectionKind.personSuggestion &&
              projection.kind != CollectionProjectionKind.faceGroupSummary,
        ),
        isTrue,
      );
      expect(metadataReader.grantsStarted, greaterThan(0));
      expect(metadataReader.grantsStopped, metadataReader.grantsStarted);
      expect(metadataReader.activeGrants, 0);
    },
  );

  test(
    'named suggestion is not persisted if its source changes during search',
    () async {
      final exemplar = _assetFor(
        'media-exemplar',
        'asset-exemplar',
        'anchor-exemplar',
        'revision-exemplar',
        _basis(0),
      );
      final candidate = _assetFor(
        'media-candidate',
        'asset-candidate',
        'anchor-candidate',
        'revision-candidate',
        _basis(0),
      );
      final cache = _FakePeopleCache()..seed(<_SeededFace>[exemplar]);
      final people = _FakePeopleRepository()
        ..anchors[exemplar.face.anchor.id] = exemplar.face.anchor
        ..assignments[exemplar.face.anchor.id] = FaceAssignment(
          anchorId: exemplar.face.anchor.id,
          profileId: 'profile-a',
          personCollectionId: 'person-a',
          assignedAt: DateTime.utc(2026),
        );
      final collections = _PeopleCollectionsRepository(<CollectionEntity>[
        _person('person-a', 'Ada'),
      ]);
      final analysis = FakeAnalysisRepository();
      final metadataReader =
          _FakeMetadataReader(<String, MediaAnalysisFileMetadata>{
            exemplar.media.path: MediaAnalysisFileMetadata(
              size: exemplar.media.size,
              lastModified: exemplar.media.lastModified,
            ),
            candidate.media.path: MediaAnalysisFileMetadata(
              size: candidate.media.size,
              lastModified: candidate.media.lastModified,
            ),
          });
      final bridge = _FakePeopleBridge()
        ..faces = <PeopleDetectedFace>[_face(descriptor: _basis(0))];
      bridge.onSearch = () {
        bridge.onSearch = null;
        metadataReader.metadataByPath[candidate.media.path] = _metadataFor(
          'replaced-during-search',
        );
      };
      final service = _service(
        asset: candidate.media,
        bridge: bridge,
        cache: cache,
        assets: <LibraryCatalogAsset>[exemplar.media, candidate.media],
        peopleRepository: people,
        collectionsRepository: collections,
        analysisRepository: analysis,
        metadataReader: metadataReader,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      await expectLater(
        _analyze(service, candidate.media, assetId: 'asset-candidate'),
        throwsA(
          isA<PeopleAnalysisException>().having(
            (error) => error.code,
            'code',
            'stale_source',
          ),
        ),
      );

      expect(
        analysis.projections.values.where(
          (projection) =>
              projection.kind == CollectionProjectionKind.personSuggestion,
        ),
        isEmpty,
      );
    },
  );

  test('named search validates a repeated exemplar once per query batch', () async {
    const queryCount = 4;
    final exemplar = _assetFor(
      'media-exemplar',
      'asset-exemplar',
      'anchor-exemplar',
      'revision-exemplar',
      _basis(0),
    );
    final candidate = _asset('revision-candidate');
    final cache = _FakePeopleCache()..seed(<_SeededFace>[exemplar]);
    final people = _FakePeopleRepository()
      ..anchors[exemplar.face.anchor.id] = exemplar.face.anchor
      ..assignments[exemplar.face.anchor.id] = FaceAssignment(
        anchorId: exemplar.face.anchor.id,
        profileId: 'profile-a',
        personCollectionId: 'person-a',
        assignedAt: DateTime.utc(2026),
      );
    final collections = _PeopleCollectionsRepository(<CollectionEntity>[
      _person('person-a', 'Ada'),
    ]);
    final analysis = FakeAnalysisRepository();
    final metadataReader =
        _FakeMetadataReader(<String, MediaAnalysisFileMetadata>{
          exemplar.media.path: MediaAnalysisFileMetadata(
            size: exemplar.media.size,
            lastModified: exemplar.media.lastModified,
          ),
          candidate.path: MediaAnalysisFileMetadata(
            size: candidate.size,
            lastModified: candidate.lastModified,
          ),
        });
    final bridge = _FakePeopleBridge()
      ..faces = <PeopleDetectedFace>[
        for (var index = 0; index < queryCount; index++)
          _face(detectionIndex: index, descriptor: _basis(0)),
      ];
    final catalog = _CountingCatalog(<LibraryCatalogAsset>[
      exemplar.media,
      candidate,
    ]);
    final service = _service(
      asset: candidate,
      bridge: bridge,
      cache: cache,
      assets: <LibraryCatalogAsset>[exemplar.media, candidate],
      peopleRepository: people,
      collectionsRepository: collections,
      analysisRepository: analysis,
      metadataReader: metadataReader,
      catalog: catalog,
    );
    await service.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    metadataReader.readsByPath.clear();
    catalog.resolvedMediaIdBatches.clear();

    await _analyze(service, candidate);

    expect(
      metadataReader.readsByPath[exemplar.media.path],
      queryCount + 1,
      reason:
          'One batch validation is shared, while each saved proposal gets a fresh winner check.',
    );
    expect(
      catalog.resolveCallsForMediaId(exemplar.media.mediaId),
      queryCount + 1,
      reason:
          'One batched candidate lookup is followed by fresh visibility checks before writes.',
    );
    expect(
      analysis.projections.values.where(
        (projection) =>
            projection.kind == CollectionProjectionKind.personSuggestion,
      ),
      hasLength(queryCount),
    );
  });

  test('named neighbor catalog lookups stay within 256 media IDs', () async {
    const queryCount = 6;
    const neighborsPerQuery = 50;
    final exemplars = <_SeededFace>[
      for (var index = 0; index < queryCount * neighborsPerQuery; index++)
        _assetFor(
          'media-exemplar-$index',
          'asset-exemplar-$index',
          'anchor-exemplar-$index',
          'revision-$index',
          _basis(index % 128),
        ),
    ];
    final candidate = _asset('revision-candidate');
    final cache = _FakePeopleCache()..seed(exemplars);
    final people = _FakePeopleRepository()
      ..anchors.addAll(<String, FaceAnchor>{
        for (final exemplar in exemplars)
          exemplar.face.anchor.id: exemplar.face.anchor,
      })
      ..assignments.addAll(<String, FaceAssignment>{
        for (final exemplar in exemplars)
          exemplar.face.anchor.id: FaceAssignment(
            anchorId: exemplar.face.anchor.id,
            profileId: 'profile-a',
            personCollectionId: 'person-a',
            assignedAt: DateTime.utc(2026),
          ),
      });
    final collections = _PeopleCollectionsRepository(<CollectionEntity>[
      _person('person-a', 'Ada'),
    ]);
    final metadataReader =
        _FakeMetadataReader(<String, MediaAnalysisFileMetadata>{
          for (final exemplar in exemplars)
            exemplar.media.path: MediaAnalysisFileMetadata(
              size: exemplar.media.size,
              lastModified: exemplar.media.lastModified,
            ),
          candidate.path: MediaAnalysisFileMetadata(
            size: candidate.size,
            lastModified: candidate.lastModified,
          ),
        });
    final bridge = _FakePeopleBridge()
      ..faces = <PeopleDetectedFace>[
        for (var index = 0; index < queryCount; index++)
          _face(detectionIndex: index, descriptor: _basis(0)),
      ]
      ..searchResultOverride = (queries) => <PeopleIndexNeighbor>[
        for (var queryIndex = 0; queryIndex < queries.length; queryIndex++)
          for (var offset = 0; offset < neighborsPerQuery; offset++)
            PeopleIndexNeighbor(
              queryId: queries[queryIndex].queryId,
              faceId: exemplars[queryIndex * neighborsPerQuery + offset]
                  .face
                  .anchor
                  .id,
              cosineSimilarity: 0.9,
            ),
      ];
    final catalog = _CountingCatalog(<LibraryCatalogAsset>[
      for (final exemplar in exemplars) exemplar.media,
      candidate,
    ]);
    final service = _service(
      asset: candidate,
      bridge: bridge,
      cache: cache,
      assets: <LibraryCatalogAsset>[
        for (final exemplar in exemplars) exemplar.media,
        candidate,
      ],
      peopleRepository: people,
      collectionsRepository: collections,
      metadataReader: metadataReader,
      catalog: catalog,
    );
    await service.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    catalog.resolvedMediaIdBatches.clear();

    await _analyze(service, candidate);

    final multiMediaBatches = catalog.resolvedMediaIdBatches
        .where((batch) => batch.length > 1)
        .map((batch) => batch.length)
        .toList(growable: false);
    expect(multiMediaBatches, <int>[256, 44]);
    expect(multiMediaBatches.every((length) => length <= 256), isTrue);
  });

  test(
    'named search discards a neighbor batch after catalog mutation',
    () async {
      final exemplar = _assetFor(
        'media-exemplar',
        'asset-exemplar',
        'anchor-exemplar',
        'revision-exemplar',
        _basis(0),
      );
      final candidate = _asset('revision-candidate');
      final cache = _FakePeopleCache()..seed(<_SeededFace>[exemplar]);
      final people = _FakePeopleRepository()
        ..anchors[exemplar.face.anchor.id] = exemplar.face.anchor
        ..assignments[exemplar.face.anchor.id] = FaceAssignment(
          anchorId: exemplar.face.anchor.id,
          profileId: 'profile-a',
          personCollectionId: 'person-a',
          assignedAt: DateTime.utc(2026),
        );
      final collections = _PeopleCollectionsRepository(<CollectionEntity>[
        _person('person-a', 'Ada'),
      ]);
      final analysis = FakeAnalysisRepository();
      final metadataReader =
          _FakeMetadataReader(<String, MediaAnalysisFileMetadata>{
            exemplar.media.path: MediaAnalysisFileMetadata(
              size: exemplar.media.size,
              lastModified: exemplar.media.lastModified,
            ),
            candidate.path: MediaAnalysisFileMetadata(
              size: candidate.size,
              lastModified: candidate.lastModified,
            ),
          });
      final catalog = _CountingCatalog(<LibraryCatalogAsset>[
        exemplar.media,
        candidate,
      ]);
      final service = _service(
        asset: candidate,
        bridge: _FakePeopleBridge()..faces = <PeopleDetectedFace>[_face()],
        cache: cache,
        assets: <LibraryCatalogAsset>[exemplar.media, candidate],
        peopleRepository: people,
        collectionsRepository: collections,
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      catalog.resolvedMediaIdBatches.clear();
      var changeCatalog = true;
      catalog.onResolve = (mediaIds) {
        if (changeCatalog && mediaIds.contains(exemplar.media.mediaId)) {
          changeCatalog = false;
          catalog.hiddenMediaIds.add(exemplar.media.mediaId);
          catalog.delegate.currentGeneration++;
        }
      };

      await _analyze(service, candidate);

      expect(catalog.resolveCallsForMediaId(exemplar.media.mediaId), 2);
      expect(
        analysis.projections.values.where(
          (projection) =>
              projection.kind == CollectionProjectionKind.personSuggestion,
        ),
        isEmpty,
      );
    },
  );

  test(
    'named proposal is blocked when winner visibility is revoked before write',
    () async {
      final exemplar = _assetFor(
        'media-exemplar',
        'asset-exemplar',
        'anchor-exemplar',
        'revision-exemplar',
        _basis(0),
      );
      final candidate = _asset('revision-candidate');
      final cache = _FakePeopleCache()..seed(<_SeededFace>[exemplar]);
      final people = _FakePeopleRepository()
        ..anchors[exemplar.face.anchor.id] = exemplar.face.anchor
        ..assignments[exemplar.face.anchor.id] = FaceAssignment(
          anchorId: exemplar.face.anchor.id,
          profileId: 'profile-a',
          personCollectionId: 'person-a',
          assignedAt: DateTime.utc(2026),
        );
      final collections = _PeopleCollectionsRepository(<CollectionEntity>[
        _person('person-a', 'Ada'),
      ]);
      final analysis = FakeAnalysisRepository();
      final catalog = _CountingCatalog(<LibraryCatalogAsset>[
        exemplar.media,
        candidate,
      ]);
      var revokeWinnerWhenValidated = false;
      final metadataReader = _FakeMetadataReader(
        <String, MediaAnalysisFileMetadata>{
          exemplar.media.path: MediaAnalysisFileMetadata(
            size: exemplar.media.size,
            lastModified: exemplar.media.lastModified,
          ),
          candidate.path: MediaAnalysisFileMetadata(
            size: candidate.size,
            lastModified: candidate.lastModified,
          ),
        },
        onRead: (path) {
          if (revokeWinnerWhenValidated && path == exemplar.media.path) {
            catalog.hiddenMediaIds.add(exemplar.media.mediaId);
            revokeWinnerWhenValidated = false;
          }
        },
      );
      final service = _service(
        asset: candidate,
        bridge: _FakePeopleBridge()..faces = <PeopleDetectedFace>[_face()],
        cache: cache,
        assets: <LibraryCatalogAsset>[exemplar.media, candidate],
        peopleRepository: people,
        collectionsRepository: collections,
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      revokeWinnerWhenValidated = true;

      await _analyze(service, candidate);

      expect(
        analysis.projections.values.where(
          (projection) =>
              projection.kind == CollectionProjectionKind.personSuggestion,
        ),
        isEmpty,
      );
    },
  );

  test(
    'current anchor verification shares metadata reads for repeated sources',
    () async {
      final media = _asset('revision-1');
      final first = _cachedFace(media, 'anchor-first', _basis(0)).anchor;
      final second = FaceAnchor(
        id: 'anchor-second',
        profileId: first.profileId,
        assetId: first.assetId,
        mediaId: first.mediaId,
        path: first.path,
        revision: first.revision,
        modelVersion: first.modelVersion,
        left: 0.4,
        top: first.top,
        width: first.width,
        height: first.height,
        createdAt: first.createdAt,
      );
      final people = _FakePeopleRepository()
        ..anchors.addAll(<String, FaceAnchor>{
          first.id: first,
          second.id: second,
        });
      final collections = _PeopleCollectionsRepository(<CollectionEntity>[
        _person('person-a', 'Ada'),
      ]);
      final metadataReader =
          _FakeMetadataReader(<String, MediaAnalysisFileMetadata>{
            media.path: MediaAnalysisFileMetadata(
              size: media.size,
              lastModified: media.lastModified,
            ),
          });
      final service = _service(
        asset: media,
        bridge: _FakePeopleBridge(),
        cache: _FakePeopleCache(),
        assets: <LibraryCatalogAsset>[media],
        peopleRepository: people,
        collectionsRepository: collections,
        metadataReader: metadataReader,
      );

      await service.confirmNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: 'person-a',
        anchorIds: <String>[first.id, second.id],
        rootDirectoryIds: const <String>[],
      );

      expect(metadataReader.readsByPath[media.path], 3);
      expect(people.confirmedAnchors, hasLength(2));
    },
  );

  test(
    'exemplar scan validates one photo once and keeps its later usable face',
    () async {
      final media = _asset('revision-1');
      final unusableAnchor = _cachedFace(
        media,
        'anchor-a-unusable',
        _basis(0),
        assetId: 'asset-a',
      ).anchor;
      final usableFace = _cachedFace(
        media,
        'anchor-b-usable',
        _basis(1),
        assetId: 'asset-a',
      );
      final unusableFace = PeopleCachedFace(
        anchor: unusableAnchor,
        sourceWidth: 1000,
        sourceHeight: 1000,
      );
      final cache = _FakePeopleCache()
        ..seedProjection(
          PeopleFaceAnalysisProjection(
            profileId: 'profile-a',
            assetId: 'asset-a',
            mediaId: media.mediaId,
            path: media.path,
            directoryId: media.directoryId,
            revision: media.revision,
            modelVersion: 'model-1',
            recipe: 'people-recipe-1',
            sourceWidth: 1000,
            sourceHeight: 1000,
            faces: <PeopleCachedFace>[unusableFace, usableFace],
            updatedAt: DateTime.utc(2026),
          ),
        );
      final people = _FakePeopleRepository()
        ..anchors.addAll(<String, FaceAnchor>{
          unusableAnchor.id: unusableAnchor,
          usableFace.anchor.id: usableFace.anchor,
        })
        ..assignments.addAll(<String, FaceAssignment>{
          for (final anchor in <FaceAnchor>[unusableAnchor, usableFace.anchor])
            anchor.id: FaceAssignment(
              anchorId: anchor.id,
              profileId: 'profile-a',
              personCollectionId: 'person-a',
              assignedAt: DateTime.utc(2026),
            ),
        });
      final collections = _PeopleCollectionsRepository(<CollectionEntity>[
        _person('person-a', 'Ada'),
      ]);
      final metadataReader =
          _FakeMetadataReader(<String, MediaAnalysisFileMetadata>{
            media.path: MediaAnalysisFileMetadata(
              size: media.size,
              lastModified: media.lastModified,
            ),
          });
      final bridge = _FakePeopleBridge();
      final service = _service(
        asset: media,
        bridge: bridge,
        cache: cache,
        assets: <LibraryCatalogAsset>[media],
        peopleRepository: people,
        collectionsRepository: collections,
        metadataReader: metadataReader,
      );

      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      final indexedIds = bridge.indexes.values
          .expand((shards) => shards.values)
          .expand((entries) => entries)
          .map((entry) => entry.faceId)
          .toSet();
      expect(indexedIds, contains(usableFace.anchor.id));
      expect(indexedIds, isNot(contains(unusableAnchor.id)));
      expect(metadataReader.readsByPath[media.path], 1);
    },
  );

  test(
    'physical replacement hides unnamed review and blocks confirmation',
    () async {
      final first = _assetFor(
        'media-a',
        'asset-a',
        'anchor-a',
        'revision-a',
        _basis(0),
      );
      final second = _assetFor(
        'media-b',
        'asset-b',
        'anchor-b',
        'revision-b',
        _basis(0),
      );
      final cache = _FakePeopleCache()..seed(<_SeededFace>[first, second]);
      final people = _FakePeopleRepository()
        ..anchors.addAll({
          first.face.anchor.id: first.face.anchor,
          second.face.anchor.id: second.face.anchor,
        });
      final analysis = FakeAnalysisRepository();
      final metadataReader = _FakeMetadataReader(
        <String, MediaAnalysisFileMetadata>{
          for (final asset in <_SeededFace>[first, second])
            asset.media.path: MediaAnalysisFileMetadata(
              size: asset.media.size,
              lastModified: asset.media.lastModified,
            ),
        },
      );
      final service = _service(
        asset: first.media,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: <LibraryCatalogAsset>[first.media, second.media],
        peopleRepository: people,
        analysisRepository: analysis,
        metadataReader: metadataReader,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      await service.finishJob(profileId: 'profile-a');
      final beforeReplacement = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      expect(beforeReplacement.items, hasLength(1));

      metadataReader.metadataByPath[second.media.path] = _metadataFor(
        'replaced-after-proposal',
      );
      final afterReplacement = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      expect(afterReplacement.items, isEmpty);
      await expectLater(
        service.confirmSuggestion(
          profileId: 'profile-a',
          suggestionId: beforeReplacement.items.single.projectionId,
          name: 'Stale group',
          rootDirectoryIds: const <String>[],
        ),
        throwsA(isA<StateError>()),
      );
      expect(people.confirmedCollectionId, isNull);
    },
  );

  test(
    'unnamed proposals require seed and representative consistency',
    () async {
      final assets = <_SeededFace>[
        _assetFor('media-a', 'asset-a', 'anchor-a', 'revision-1', _basis(0)),
        _assetFor(
          'media-b',
          'asset-b',
          'anchor-b',
          'revision-1',
          _mixThree(0.5, 0.8660254, 0),
        ),
        _assetFor(
          'media-c',
          'asset-c',
          'anchor-c',
          'revision-1',
          _mixThree(0.5, -0.17320508, 0.84852814),
        ),
      ];
      final cache = _FakePeopleCache()..seed(assets);
      final anchors = _FakePeopleRepository()
        ..anchors.addAll({
          for (final asset in assets) asset.face.anchor.id: asset.face.anchor,
        });
      final analysis = FakeAnalysisRepository();
      final service = _service(
        asset: assets.first.media,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: assets.map((item) => item.media).toList(),
        analysisRepository: analysis,
        peopleRepository: anchors,
      );

      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );
      await service.finishJob(profileId: 'profile-a');
      final page = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );

      expect(page.items, hasLength(1));
      expect(
        page.items.single.confidence,
        PeopleGroupSuggestionConfidence.possible,
      );
      expect(
        page.items.single.faces.map((face) => face.anchorId).toSet(),
        <String>{'anchor-a', 'anchor-b'},
      );
      expect(page.items.single.faces, hasLength(2));
      expect(
        page.items.single.faces.every(
          (face) => face.sourceWidth == 1200 && face.sourceHeight == 800,
        ),
        isTrue,
      );
    },
  );

  test(
    'folder filtering keeps globally qualified mixed groups and guards actions',
    () async {
      final first = _assetFor(
        'media-a',
        'asset-a',
        'anchor-a',
        'revision-1',
        _basis(0),
        path: '/root-a/selected/sub/photo-a.jpg',
      );
      final second = _assetFor(
        'media-b',
        'asset-b',
        'anchor-b',
        'revision-1',
        _basis(0),
        path: '/root-a/other/photo-b.jpg',
      );
      final cache = _FakePeopleCache()..seed(<_SeededFace>[first, second]);
      final people = _FakePeopleRepository()
        ..anchors.addAll(<String, FaceAnchor>{
          first.face.anchor.id: first.face.anchor,
          second.face.anchor.id: second.face.anchor,
        });
      final service = _service(
        asset: first.media,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: <LibraryCatalogAsset>[first.media, second.media],
        peopleRepository: people,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );
      await service.finishJob(profileId: 'profile-a');

      final allSuggestions = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );
      expect(allSuggestions.items, hasLength(1));
      expect(allSuggestions.items.single.faces, hasLength(2));

      final selectedFolder = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
        directoryPaths: const <String>['/root-a/selected'],
      );
      expect(selectedFolder.items, hasLength(1));
      expect(selectedFolder.items.single.faces, hasLength(1));
      expect(selectedFolder.items.single.faces.single.anchorId, 'anchor-a');
      expect(
        (await service.pageSuggestions(
          profileId: 'profile-a',
          rootDirectoryIds: const [],
          directoryPaths: const <String>['/root-a/no-matches'],
        )).items,
        isEmpty,
      );
      expect(
        await service.getFaceDetails(
          profileId: 'profile-a',
          anchorId: 'anchor-b',
          rootDirectoryIds: const [],
          directoryPaths: const <String>['/root-a/selected'],
        ),
        isNull,
      );

      await expectLater(
        service.confirmSuggestion(
          profileId: 'profile-a',
          suggestionId: selectedFolder.items.single.projectionId,
          name: 'Outside selection',
          rootDirectoryIds: const [],
          selectedAnchorIds: const <String>['anchor-a', 'anchor-b'],
          directoryPaths: const <String>['/root-a/selected'],
        ),
        throwsA(isA<StateError>()),
      );
      expect(people.confirmedCollectionId, isNull);

      await service.confirmSuggestion(
        profileId: 'profile-a',
        suggestionId: selectedFolder.items.single.projectionId,
        name: 'Selected face',
        rootDirectoryIds: const [],
        directoryPaths: const <String>['/root-a/selected'],
      );
      expect(people.confirmedAnchors.map((anchor) => anchor.id), <String>[
        'anchor-a',
      ]);
    },
  );

  test('folder dismissal only corrects visible current face pairs', () async {
    final selectedA = _assetFor(
      'media-a',
      'asset-a',
      'anchor-a',
      'revision-1',
      _basis(0),
      path: '/root-a/selected/a.jpg',
    );
    final selectedB = _assetFor(
      'media-b',
      'asset-b',
      'anchor-b',
      'revision-1',
      _basis(0),
      path: '/root-a/selected/b.jpg',
    );
    final hidden = _assetFor(
      'media-c',
      'asset-c',
      'anchor-c',
      'revision-1',
      _basis(0),
      path: '/root-a/hidden/c.jpg',
    );
    final cache = _FakePeopleCache()
      ..seed(<_SeededFace>[selectedA, selectedB, hidden]);
    final people = _FakePeopleRepository()
      ..anchors.addAll(<String, FaceAnchor>{
        selectedA.face.anchor.id: selectedA.face.anchor,
        selectedB.face.anchor.id: selectedB.face.anchor,
        hidden.face.anchor.id: hidden.face.anchor,
      });
    final review = _FakePeopleReviewDecisions();
    await review.dismissPairs(
      profileId: 'profile-a',
      suggestionId: 'older-correction',
      pairs: const <(String, String)>[('anchor-a', 'anchor-c')],
    );
    final service = _service(
      asset: selectedA.media,
      bridge: _FakePeopleBridge(),
      cache: cache,
      assets: <LibraryCatalogAsset>[
        selectedA.media,
        selectedB.media,
        hidden.media,
      ],
      peopleRepository: people,
      reviewDecisions: review,
    );
    await service.beginJob(profileId: 'profile-a', rootDirectoryIds: const []);
    await service.finishJob(profileId: 'profile-a');
    final suggestion = (await service.pageSuggestions(
      profileId: 'profile-a',
      rootDirectoryIds: const [],
    )).items.single;

    await service.dismissSuggestion(
      profileId: 'profile-a',
      suggestionId: suggestion.projectionId,
      directoryPaths: const <String>['/root-a/selected'],
    );

    expect(review.dismissedBySuggestion, hasLength(2));
    final scopedActionId = review.dismissedBySuggestion.keys.singleWhere(
      (key) => key.startsWith('${suggestion.projectionId}:directory:'),
    );
    expect(review.dismissedBySuggestion[scopedActionId], hasLength(1));
    expect(
      review.dismissedBySuggestion[scopedActionId],
      contains(_pairKey('anchor-a', 'anchor-b')),
    );
    expect(
      review.dismissedBySuggestion[scopedActionId],
      isNot(contains(_pairKey('anchor-a', 'anchor-c'))),
    );
    await service.restoreSuggestion(
      profileId: 'profile-a',
      suggestionId: suggestion.projectionId,
      directoryPaths: const <String>['/root-a/selected'],
    );
    expect(review.dismissedBySuggestion.keys, <String>['older-correction']);
    expect(
      review.dismissedBySuggestion['older-correction'],
      contains(_pairKey('anchor-a', 'anchor-c')),
    );
  });

  test(
    'person and collection removals do not globally suppress unnamed faces',
    () async {
      final first = _assetFor(
        'media-a',
        'asset-a',
        'anchor-a',
        'revision-1',
        _descriptor(),
      );
      final second = _assetFor(
        'media-b',
        'asset-b',
        'anchor-b',
        'revision-1',
        _descriptor(),
      );
      final collections = FakeCollectionsRepository()
        ..decisions.addAll(<CollectionDecision>[
          CollectionDecision(
            id: 'reject-current',
            profileId: 'profile-a',
            kind: CollectionDecisionKind.faceRejected,
            anchorId: 'anchor-b',
            collectionId: 'person-a',
            revision: second.face.anchor.revision,
            createdAt: DateTime.utc(2026),
          ),
          CollectionDecision(
            id: 'removed-subject',
            profileId: 'profile-a',
            kind: CollectionDecisionKind.photoRemoved,
            assetId: 'asset-a',
            collectionId: 'subject-cats',
            revision: first.face.anchor.revision,
            createdAt: DateTime.utc(2026),
          ),
          CollectionDecision(
            id: 'removed-manual',
            profileId: 'profile-a',
            kind: CollectionDecisionKind.photoRemoved,
            assetId: 'asset-b',
            collectionId: 'manual-album',
            revision: second.face.anchor.revision,
            createdAt: DateTime.utc(2026),
          ),
        ]);
      final cache = _FakePeopleCache()..seed(<_SeededFace>[first, second]);
      final anchors = _FakePeopleRepository()
        ..anchors.addAll({
          first.face.anchor.id: first.face.anchor,
          second.face.anchor.id: second.face.anchor,
        });
      final service = _service(
        asset: first.media,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: <LibraryCatalogAsset>[first.media, second.media],
        peopleRepository: anchors,
        collectionsRepository: collections,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );
      await service.finishJob(profileId: 'profile-a');

      final page = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      );
      expect(page.items, hasLength(1));
      expect(
        page.items.single.faces.map((face) => face.anchorId).toSet(),
        <String>{'anchor-a', 'anchor-b'},
      );
    },
  );

  test(
    'named rejection is target-scoped and face review pages are current',
    () async {
      final firstPersonFace = _assetFor(
        'media-a',
        'person-asset-a',
        'anchor-person-a',
        'revision-1',
        _basis(0),
      );
      final secondPersonFace = _assetFor(
        'media-b',
        'person-asset-b',
        'anchor-person-b',
        'revision-1',
        _basis(1),
      );
      final candidateAsset = _asset('revision-1');
      final candidateFirst = _cachedFace(
        candidateAsset,
        'anchor-candidate-a',
        _mixThree(0.5, 0.8, 0),
        assetId: 'asset-a',
      );
      final candidateSecond = _cachedFace(
        candidateAsset,
        'anchor-candidate-b',
        _basis(1),
        assetId: 'asset-a',
      );
      final cache = _FakePeopleCache()
        ..seed(<_SeededFace>[firstPersonFace, secondPersonFace])
        ..seedProjection(
          PeopleFaceAnalysisProjection(
            profileId: 'profile-a',
            assetId: 'asset-a',
            mediaId: candidateAsset.mediaId,
            path: candidateAsset.path,
            directoryId: candidateAsset.directoryId,
            revision: candidateAsset.revision,
            modelVersion: 'model-1',
            recipe: 'people-recipe-1',
            sourceWidth: 1200,
            sourceHeight: 800,
            faces: <PeopleCachedFace>[candidateFirst, candidateSecond],
            updatedAt: DateTime.utc(2026),
          ),
        );
      final anchors = _FakePeopleRepository()
        ..anchors.addAll({
          firstPersonFace.face.anchor.id: firstPersonFace.face.anchor,
          secondPersonFace.face.anchor.id: secondPersonFace.face.anchor,
          candidateFirst.anchor.id: candidateFirst.anchor,
          candidateSecond.anchor.id: candidateSecond.anchor,
        })
        ..assignments.addAll({
          firstPersonFace.face.anchor.id: FaceAssignment(
            anchorId: firstPersonFace.face.anchor.id,
            profileId: 'profile-a',
            personCollectionId: 'person-a',
            assignedAt: DateTime.utc(2026),
          ),
          secondPersonFace.face.anchor.id: FaceAssignment(
            anchorId: secondPersonFace.face.anchor.id,
            profileId: 'profile-a',
            personCollectionId: 'person-b',
            assignedAt: DateTime.utc(2026),
          ),
        });
      final collectionRepository =
          _PeopleCollectionsRepository(<CollectionEntity>[
              _person('person-a', 'Ada'),
              _person('person-b', 'Bea'),
            ])
            ..decisions.add(
              CollectionDecision(
                id: 'reject-only-a',
                profileId: 'profile-a',
                kind: CollectionDecisionKind.faceRejected,
                collectionId: 'person-a',
                anchorId: candidateFirst.anchor.id,
                revision: candidateAsset.revision,
                createdAt: DateTime.utc(2026),
              ),
            );
      final analysis = FakeAnalysisRepository();
      final bridge = _FakePeopleBridge();
      final service = _service(
        asset: candidateAsset,
        bridge: bridge,
        cache: cache,
        peopleRepository: anchors,
        collectionsRepository: collectionRepository,
        analysisRepository: analysis,
        assets: <LibraryCatalogAsset>[
          firstPersonFace.media,
          secondPersonFace.media,
          candidateAsset,
        ],
      );
      var runCurrent = true;
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        isStillCurrent: () => runCurrent,
      );
      await _analyze(service, candidateAsset);
      final replacementsBeforeReview = bridge.replacementHistory.length;
      runCurrent = false;
      final targetRows = await analysis.getCollectionProjectionPage(
        profileId: 'profile-a',
        collectionId: 'person-b',
        kind: CollectionProjectionKind.personSuggestion,
      );
      expect(
        targetRows.map((row) => row.payload),
        everyElement(contains('namedPersonMatch')),
      );

      final personA = await service.pageNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: 'person-a',
        rootDirectoryIds: const <String>[],
      );
      final personB = await service.pageNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: 'person-b',
        rootDirectoryIds: const <String>[],
      );

      expect(personA.items, isEmpty);
      expect(personB.items, hasLength(2));
      expect(bridge.replacementHistory.length, replacementsBeforeReview);
      expect(
        personB.items.map((suggestion) => suggestion.face.anchorId).toSet(),
        <String>{candidateFirst.anchor.id, candidateSecond.anchor.id},
      );
      expect(
        personB.items.every(
          (suggestion) =>
              suggestion.personName == 'Bea' &&
              suggestion.face.sourceWidth == 1200 &&
              suggestion.face.sourceHeight == 800,
        ),
        isTrue,
      );
    },
  );

  test(
    'a newly confirmed person is indexed before the next photo match',
    () async {
      final first = _assetFor(
        'media-first-person',
        'asset-first-person',
        'anchor-first-person',
        'revision-1',
        _basis(0),
      );
      final newlyConfirmed = _assetFor(
        'media-new-person',
        'asset-new-person',
        'anchor-new-person',
        'revision-1',
        _basis(1),
      );
      final candidate = _assetFor(
        'media-next-photo',
        'asset-next-photo',
        'anchor-next-photo',
        'revision-1',
        _basis(1),
      );
      final cache = _FakePeopleCache()
        ..seed(<_SeededFace>[first, newlyConfirmed]);
      final people = _FakePeopleRepository()
        ..anchors.addAll({
          first.face.anchor.id: first.face.anchor,
          newlyConfirmed.face.anchor.id: newlyConfirmed.face.anchor,
        })
        ..assignments[first.face.anchor.id] = FaceAssignment(
          anchorId: first.face.anchor.id,
          profileId: 'profile-a',
          personCollectionId: 'person-first',
          assignedAt: DateTime.utc(2026),
        );
      final collections = _PeopleCollectionsRepository(<CollectionEntity>[
        _person('person-first', 'First person'),
      ]);
      final analysis = FakeAnalysisRepository();
      final bridge = _FakePeopleBridge();
      final metadataReader = _FakeMetadataReader(
        <String, MediaAnalysisFileMetadata>{
          for (final media in <LibraryCatalogAsset>[
            first.media,
            newlyConfirmed.media,
            candidate.media,
          ])
            media.path: MediaAnalysisFileMetadata(
              size: media.size,
              lastModified: media.lastModified,
            ),
        },
      );
      final service = _service(
        asset: first.media,
        bridge: bridge,
        cache: cache,
        assets: <LibraryCatalogAsset>[
          first.media,
          newlyConfirmed.media,
          candidate.media,
        ],
        peopleRepository: people,
        collectionsRepository: collections,
        analysisRepository: analysis,
        metadataReader: metadataReader,
      );

      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      await service.finishJob(profileId: 'profile-a');
      final replacementsBeforeConfirmation = bridge.replacementHistory.length;
      await people.confirmPerson(
        profileId: 'profile-a',
        collectionId: 'person-new',
        name: 'New person',
        anchors: <FaceAnchor>[newlyConfirmed.face.anchor],
      );
      final newPerson = _person('person-new', 'New person');
      collections
        ..peopleById[newPerson.id] = newPerson
        ..collections[newPerson.id] = newPerson;
      bridge.faces = <PeopleDetectedFace>[_face(descriptor: _basis(1))];

      await service.analyzeAsset(
        profileId: 'profile-a',
        media: candidate.media,
        reference: CollectionAssetRef(
          assetId: candidate.face.anchor.assetId,
          profileId: 'profile-a',
          mediaId: candidate.media.mediaId,
          path: candidate.media.path,
          name: candidate.media.name,
          revision: candidate.media.revision,
          type: MediaType.image,
          size: candidate.media.size,
          lastModified: candidate.media.lastModified,
          directoryId: candidate.media.directoryId,
          availability: CollectionAssetAvailability.available,
          lastObservedAt: DateTime.utc(2026),
        ),
        cancellation: _TestCancellation(),
        isStillCurrent: () => true,
      );

      final matches = await analysis.getCollectionProjectionPage(
        profileId: 'profile-a',
        collectionId: 'person-new',
        kind: CollectionProjectionKind.personSuggestion,
      );
      expect(matches, hasLength(1));
      final matchPayload =
          jsonDecode(matches.single.payload) as Map<String, Object?>;
      expect(matchPayload['personCollectionId'], 'person-new');
      expect(matchPayload['similarity'], closeTo(1, 0.0001));
      expect(matchPayload['anchorId'], isNotEmpty);
      expect(bridge.analysisCalls, 1);
      expect(
        bridge.replacementHistory.length,
        replacementsBeforeConfirmation + 1,
        reason: 'The bounded aggregate is refreshed before the next match.',
      );
      metadataReader.metadataByPath[candidate.media.path] = _metadataFor(
        'replacement-after-named-match',
      );
      expect(
        (await service.pageNamedPersonSuggestions(
          profileId: 'profile-a',
          personCollectionId: 'person-new',
          rootDirectoryIds: const <String>[],
        )).items,
        isEmpty,
      );
    },
  );

  test('a corrupt named index is rebuilt and retried once', () async {
    final personFace = _assetFor(
      'media-confirmed',
      'asset-confirmed',
      'anchor-confirmed',
      'revision-1',
      _basis(0),
    );
    final candidate = _asset('revision-candidate');
    final cache = _FakePeopleCache()..seed(<_SeededFace>[personFace]);
    final people = _FakePeopleRepository()
      ..anchors[personFace.face.anchor.id] = personFace.face.anchor
      ..assignments[personFace.face.anchor.id] = FaceAssignment(
        anchorId: personFace.face.anchor.id,
        profileId: 'profile-a',
        personCollectionId: 'person-a',
        assignedAt: DateTime.utc(2026),
      );
    final collections = _PeopleCollectionsRepository(<CollectionEntity>[
      _person('person-a', 'Person A'),
    ]);
    final bridge = _FakePeopleBridge()
      ..faces = <PeopleDetectedFace>[_face(descriptor: _basis(0))];
    final analysis = FakeAnalysisRepository();
    final service = _service(
      asset: personFace.media,
      bridge: bridge,
      cache: cache,
      assets: <LibraryCatalogAsset>[personFace.media, candidate],
      peopleRepository: people,
      collectionsRepository: collections,
      analysisRepository: analysis,
    );
    await service.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    final replacementsBeforeCorruption = bridge.replacementHistory.length;
    bridge.corruptNextSearch = true;

    await _analyze(service, candidate);

    expect(bridge.searchCalls, 2);
    expect(bridge.replacementHistory.length, replacementsBeforeCorruption + 1);
    expect(
      analysis.projections.values.any(
        (projection) =>
            projection.kind == CollectionProjectionKind.personSuggestion,
      ),
      isTrue,
    );
  });

  test('cancellation during finish leaves unnamed index incomplete', () async {
    final asset = _asset('revision-1');
    final bridge = _FakePeopleBridge()..faces = <PeopleDetectedFace>[_face()];
    final cache = _FakePeopleCache();
    final analysis = FakeAnalysisRepository();
    final service = _service(
      asset: asset,
      bridge: bridge,
      cache: cache,
      analysisRepository: analysis,
    );
    var current = true;
    final cancellation = _TestCancellation();
    await service.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
      cancellation: cancellation,
      isStillCurrent: () => current,
    );
    await _analyze(service, asset);

    bridge
      ..blockNextReplacement = true
      ..replacementStarted = Completer<void>()
      ..releaseReplacement = Completer<void>();
    final finishing = service.finishJob(
      profileId: 'profile-a',
      cancellation: cancellation,
      isStillCurrent: () => current,
    );
    await bridge.replacementStarted!.future;
    current = false;
    bridge.releaseReplacement!.complete();

    await expectLater(
      finishing,
      throwsA(isA<MediaAnalysisCancelledException>()),
    );
    final manifest = analysis.projections.values.singleWhere(
      (projection) => projection.key == 'people-unnamed-index:all',
    );
    expect(jsonDecode(manifest.payload)['complete'], isFalse);
    expect(
      analysis.projections.values.where(
        (projection) =>
            projection.kind == CollectionProjectionKind.faceGroupSummary,
      ),
      isEmpty,
    );
    expect(bridge.replacementHistory, hasLength(1));
  });

  test(
    'pending unnamed assets reload face payloads instead of retaining vectors',
    () async {
      final existing = _assetFor(
        'media-existing',
        'asset-existing',
        'anchor-existing',
        'revision-existing',
        _basis(0),
      );
      final incoming = _assetFor(
        'media-incoming',
        'asset-incoming',
        'anchor-incoming',
        'revision-incoming',
        _basis(0),
      );
      final cache = _FakePeopleCache()..seed(<_SeededFace>[existing]);
      final people = _FakePeopleRepository()
        ..anchors[existing.face.anchor.id] = existing.face.anchor;
      final analysis = FakeAnalysisRepository();
      final bridge = _FakePeopleBridge();
      final service = _service(
        asset: existing.media,
        bridge: bridge,
        cache: cache,
        assets: <LibraryCatalogAsset>[existing.media, incoming.media],
        peopleRepository: people,
        analysisRepository: analysis,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      await service.finishJob(profileId: 'profile-a');
      final replacementCount = bridge.replacementHistory.length;

      cache.seed(<_SeededFace>[incoming]);
      people.anchors[incoming.face.anchor.id] = incoming.face.anchor;
      await _analyze(service, incoming.media, assetId: 'asset-incoming');
      cache.remove('profile-a', 'asset-incoming');
      await service.finishPage(profileId: 'profile-a');

      final directory = '/tmp/people-index/profile-a/all/anonymous';
      final indexed = bridge.indexes[directory]!.values
          .expand((entries) => entries)
          .map((entry) => entry.faceId)
          .toSet();
      expect(indexed, <String>{existing.face.anchor.id});
      expect(
        bridge.replacementHistory.length,
        greaterThan(replacementCount),
        reason: 'Missing pending payload forces safe reconstruction.',
      );
      expect(
        analysis.projections.values.where(
          (projection) =>
              projection.kind == CollectionProjectionKind.faceGroupSummary,
        ),
        isEmpty,
      );
    },
  );

  test(
    'new photo replaces only the mutable unnamed tail and restart reuses it',
    () async {
      final existing = _assetFor(
        'media-existing',
        'asset-existing',
        'anchor-existing',
        'existing-revision',
        _basis(0),
      );
      final existingTail = _assetFor(
        'media-tail',
        'asset-tail',
        'anchor-tail',
        'tail-revision',
        _basis(1),
      );
      final incoming = _asset('incoming-revision');
      final existingCache = _FakePeopleCache()
        ..seed(<_SeededFace>[existing, existingTail]);
      final people = _FakePeopleRepository()
        ..anchors[existing.face.anchor.id] = existing.face.anchor
        ..anchors[existingTail.face.anchor.id] = existingTail.face.anchor;
      final bridge = _FakePeopleBridge()
        ..faces = <PeopleDetectedFace>[_face(descriptor: _basis(0))];
      final analysis = FakeAnalysisRepository();
      const scopeKey = 'all';
      const directory = '/tmp/people-index/profile-a/all';
      final oldShardId =
          'people-unnamed-${sha256.convert(utf8.encode(scopeKey)).toString().substring(0, 16)}-0';
      final tailShardId =
          'people-unnamed-${sha256.convert(utf8.encode(scopeKey)).toString().substring(0, 16)}-1';
      final existingEntries = List<PeopleIndexEntry>.generate(
        50000,
        (index) => PeopleIndexEntry(
          faceId: index == 0 ? existing.face.anchor.id : 'unused-$index',
          descriptor: index == 0 ? _basis(0) : _basis(2),
        ),
        growable: false,
      );
      bridge.indexes['$directory/anonymous'] = <String, List<PeopleIndexEntry>>{
        oldShardId: existingEntries,
        tailShardId: <PeopleIndexEntry>[
          PeopleIndexEntry(
            faceId: existingTail.face.anchor.id,
            descriptor: existingTail.face.descriptor!,
          ),
        ],
      };
      analysis.projections['people-unnamed-index:all'] = CollectionProjection(
        id: 'people-unnamed-index:all',
        profileId: 'profile-a',
        kind: CollectionProjectionKind.peopleIndexMetadata,
        key: 'people-unnamed-index:all',
        recipe: 'model-1',
        payload: jsonEncode(<String, Object?>{
          'scopeKey': scopeKey,
          'shardCount': 2,
          'complete': true,
          'formatVersion': 1,
          'organizationGeneration': 0,
          'completedShardCount': 1,
          'tailEntryCount': 1,
        }),
        updatedAt: DateTime.utc(2026),
      );
      const assetKey = 'people-unnamed-asset:all:asset-existing';
      analysis.projections[assetKey] = CollectionProjection(
        id: assetKey,
        profileId: 'profile-a',
        kind: CollectionProjectionKind.peopleIndexMetadata,
        key: assetKey,
        recipe: 'model-1',
        payload: jsonEncode(<String, Object?>{
          'assetId': existing.face.anchor.assetId,
          'mediaId': existing.media.mediaId,
          'revision': existing.media.revision,
          'directoryId': existing.media.directoryId,
          'modelVersion': 'model-1',
          'recipe': 'people-recipe-1',
          'anchorIds': <String>[existing.face.anchor.id],
          'shardIndex': 0,
        }),
        updatedAt: DateTime.utc(2026),
      );
      const tailAssetKey = 'people-unnamed-asset:all:asset-tail';
      const tailShardAssetKey =
          'people-unnamed-shard-asset:all:00000001:asset-tail';
      final tailPayload = jsonEncode(<String, Object?>{
        'assetId': existingTail.face.anchor.assetId,
        'mediaId': existingTail.media.mediaId,
        'revision': existingTail.media.revision,
        'directoryId': existingTail.media.directoryId,
        'modelVersion': 'model-1',
        'recipe': 'people-recipe-1',
        'anchorIds': <String>[existingTail.face.anchor.id],
        'shardIndex': 1,
      });
      analysis.projections[tailAssetKey] = CollectionProjection(
        id: tailAssetKey,
        profileId: 'profile-a',
        kind: CollectionProjectionKind.peopleIndexMetadata,
        key: tailAssetKey,
        recipe: 'model-1',
        payload: tailPayload,
        updatedAt: DateTime.utc(2026),
      );
      analysis.projections[tailShardAssetKey] = CollectionProjection(
        id: tailShardAssetKey,
        profileId: 'profile-a',
        kind: CollectionProjectionKind.peopleIndexMetadata,
        key: tailShardAssetKey,
        recipe: 'model-1',
        payload: tailPayload,
        updatedAt: DateTime.utc(2026),
      );
      final service = _service(
        asset: incoming,
        bridge: bridge,
        cache: existingCache,
        assets: <LibraryCatalogAsset>[
          existing.media,
          existingTail.media,
          incoming,
        ],
        peopleRepository: people,
        analysisRepository: analysis,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      await _analyze(service, incoming, assetId: 'asset-incoming');
      await service.finishPage(profileId: 'profile-a');

      expect(bridge.replacementHistory, hasLength(1));
      expect(bridge.replacementHistory.single, endsWith('-1'));
      expect(
        bridge.indexes['$directory/anonymous']![tailShardId],
        hasLength(2),
      );
      final proposal = analysis.projections.values.singleWhere(
        (projection) =>
            projection.kind == CollectionProjectionKind.faceGroupSummary &&
            projection.key.startsWith('unnamed:all:'),
      );
      final proposedFaceIds =
          (jsonDecode(proposal.payload) as Map<String, dynamic>)['faces']
              as List<dynamic>;
      expect(
        proposedFaceIds.map(
          (face) => (face as Map<String, dynamic>)['anchorId'],
        ),
        contains(existing.face.anchor.id),
      );
      expect(proposedFaceIds, hasLength(2));

      final replacementsBeforeRestart = bridge.replacementHistory.length;
      final searchesBeforeRestart = bridge.searchCalls;
      final restarted = _service(
        asset: incoming,
        bridge: bridge,
        cache: existingCache,
        assets: <LibraryCatalogAsset>[
          existing.media,
          existingTail.media,
          incoming,
        ],
        peopleRepository: people,
        analysisRepository: analysis,
      );
      await restarted.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      await restarted.finishJob(profileId: 'profile-a');

      expect(bridge.replacementHistory, hasLength(replacementsBeforeRestart));
      expect(bridge.searchCalls, searchesBeforeRestart);
    },
  );

  test('source revision invalidates unnamed index and proposals', () async {
    final original = _assetFor(
      'media-a',
      'asset-a',
      'anchor-a',
      'revision-1',
      _basis(0),
    );
    final cache = _FakePeopleCache()..seed(<_SeededFace>[original]);
    final bridge = _FakePeopleBridge();
    final analysis = FakeAnalysisRepository();
    final people = _FakePeopleRepository()
      ..anchors[original.face.anchor.id] = original.face.anchor;
    final initial = _service(
      asset: original.media,
      bridge: bridge,
      cache: cache,
      peopleRepository: people,
      analysisRepository: analysis,
    );
    await initial.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    await initial.finishJob(profileId: 'profile-a');
    expect(
      bridge.indexes['/tmp/people-index/profile-a/all/anonymous'],
      isNotEmpty,
    );

    final changed = _asset('revision-2');
    final changedMetadata = _FakeMetadataReader(
      <String, MediaAnalysisFileMetadata>{
        changed.path: _metadataFor('revision-2'),
      },
    );
    final service = _service(
      asset: changed,
      bridge: bridge,
      cache: cache,
      assets: <LibraryCatalogAsset>[changed],
      peopleRepository: people,
      analysisRepository: analysis,
      metadataReader: changedMetadata,
    );
    await service.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    await service.finishJob(profileId: 'profile-a');

    expect(
      bridge.indexes['/tmp/people-index/profile-a/all/anonymous'],
      isEmpty,
    );
    expect(
      analysis.projections.values.where(
        (projection) =>
            projection.kind == CollectionProjectionKind.faceGroupSummary &&
            projection.key.startsWith('unnamed:all:'),
      ),
      isEmpty,
    );
  });

  test('assignment generation invalidates anonymous exemplars', () async {
    final face = _assetFor(
      'media-a',
      'asset-a',
      'anchor-a',
      'revision-1',
      _basis(0),
    );
    final cache = _FakePeopleCache()..seed(<_SeededFace>[face]);
    final bridge = _FakePeopleBridge();
    final analysis = FakeAnalysisRepository();
    final people = _FakePeopleRepository()
      ..anchors[face.face.anchor.id] = face.face.anchor;
    final initial = _service(
      asset: face.media,
      bridge: bridge,
      cache: cache,
      peopleRepository: people,
      analysisRepository: analysis,
    );
    await initial.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    await initial.finishJob(profileId: 'profile-a');
    expect(
      bridge.indexes['/tmp/people-index/profile-a/all/anonymous'],
      isNotEmpty,
    );

    people
      ..assignments[face.face.anchor.id] = FaceAssignment(
        anchorId: face.face.anchor.id,
        profileId: 'profile-a',
        personCollectionId: 'person-a',
        assignedAt: DateTime.utc(2026),
      )
      .._bump('person-a');
    final refreshed = _service(
      asset: face.media,
      bridge: bridge,
      cache: cache,
      peopleRepository: people,
      analysisRepository: analysis,
    );
    await refreshed.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    await refreshed.finishJob(profileId: 'profile-a');

    expect(
      bridge.indexes['/tmp/people-index/profile-a/all/anonymous'],
      isEmpty,
    );
    final manifest = analysis.projections['people-unnamed-index:all']!;
    expect(
      (jsonDecode(manifest.payload)
          as Map<String, dynamic>)['organizationGeneration'],
      1,
    );
  });

  test('root scope change builds an isolated anonymous index', () async {
    final seeded = _assetFor(
      'media-a',
      'asset-a',
      'anchor-a',
      'revision-1',
      _basis(0),
    );
    final cache = _FakePeopleCache()..seed(<_SeededFace>[seeded]);
    final bridge = _FakePeopleBridge();
    final analysis = FakeAnalysisRepository();
    final people = _FakePeopleRepository()
      ..anchors[seeded.face.anchor.id] = seeded.face.anchor;
    final service = _service(
      asset: seeded.media,
      bridge: bridge,
      cache: cache,
      peopleRepository: people,
      analysisRepository: analysis,
    );
    await service.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[],
    );
    await service.finishJob(profileId: 'profile-a');
    final oldDirectory = '/tmp/people-index/profile-a/all/anonymous';
    expect(bridge.indexes[oldDirectory], isNotEmpty);

    const rootId = 'root-a';
    final scopeKey = sha256.convert(utf8.encode(rootId)).toString();
    final newDirectory = '/tmp/people-index/profile-a/$scopeKey/anonymous';
    final scoped = _service(
      asset: seeded.media,
      bridge: bridge,
      cache: cache,
      peopleRepository: people,
      analysisRepository: analysis,
    );
    await scoped.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const <String>[rootId],
    );
    await scoped.finishJob(profileId: 'profile-a');

    expect(bridge.indexes[oldDirectory], isNotEmpty);
    expect(bridge.indexes[newDirectory], isNotEmpty);
    expect(bridge.replacementHistory, hasLength(2));
  });

  test(
    'named exemplars stream into aggregate shards capped at 50000',
    () async {
      const int personCount = 10001;
      const int exemplarsPerPerson = 5;
      final peopleEntities = <CollectionEntity>[];
      final assets = <LibraryCatalogAsset>[];
      final cachedFaces = <_SeededFace>[];
      final people = _FakePeopleRepository();
      for (var personIndex = 0; personIndex < personCount; personIndex++) {
        final personId = 'person-${personIndex.toString().padLeft(5, '0')}';
        peopleEntities.add(_person(personId, 'Person $personIndex'));
        for (var faceIndex = 0; faceIndex < exemplarsPerPerson; faceIndex++) {
          final token = 'asset-$personIndex-$faceIndex';
          final metadata = _metadataFor(token);
          final media = LibraryCatalogAsset(
            mediaId: 'media-$token',
            path: '/root-a/$token.jpg',
            name: '$token.jpg',
            revision: _revision(metadata),
            type: MediaType.image,
            size: metadata.size,
            lastModified: metadata.lastModified,
            directoryId: 'root-a',
          );
          final face = _cachedFace(
            media,
            'anchor-$token',
            _basis(faceIndex),
            assetId: token,
          );
          assets.add(media);
          cachedFaces.add(_SeededFace(media, face));
          people.anchors[face.anchor.id] = face.anchor;
          people.assignments[face.anchor.id] = FaceAssignment(
            anchorId: face.anchor.id,
            profileId: 'profile-a',
            personCollectionId: personId,
            assignedAt: DateTime.utc(2026),
          );
        }
      }
      final cache = _FakePeopleCache()..seed(cachedFaces);
      final bridge = _FakePeopleBridge();
      final analysis = FakeAnalysisRepository();
      final service = _service(
        asset: assets.first,
        bridge: bridge,
        cache: cache,
        assets: assets,
        peopleRepository: people,
        collectionsRepository: _PeopleCollectionsRepository(peopleEntities),
        analysisRepository: analysis,
      );

      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      final shards = bridge.indexes.values.single;
      final shardSizes = shards.values
          .map((entries) => entries.length)
          .toList();
      expect(shardSizes, hasLength(2));
      expect(shardSizes, everyElement(lessThanOrEqualTo(50000)));
      expect(shardSizes.fold<int>(0, (sum, size) => sum + size), 50005);
      final personManifests = analysis.projections.values
          .where(
            (projection) => projection.key.startsWith('people-index-person:'),
          )
          .toList();
      expect(personManifests, hasLength(personCount));
      expect(
        personManifests.map((projection) {
          final payload =
              jsonDecode(projection.payload) as Map<String, Object?>;
          return payload['shardIndex'];
        }).toSet(),
        <int>{0, 1},
      );
    },
  );

  test(
    'named face actions revalidate visible revisions before atomic writes',
    () async {
      final asset = _asset('revision-1');
      final anchorA = _cachedFace(asset, 'anchor-a', _descriptor()).anchor;
      final anchorB = _cachedFace(asset, 'anchor-b', _descriptor()).anchor;
      final anchorC = _cachedFace(asset, 'anchor-c', _descriptor()).anchor;
      final people = _FakePeopleRepository()
        ..anchors.addAll({
          anchorA.id: anchorA,
          anchorB.id: anchorB,
          anchorC.id: anchorC,
        })
        ..assignments[anchorC.id] = FaceAssignment(
          anchorId: anchorC.id,
          profileId: 'profile-a',
          personCollectionId: 'person-a',
          assignedAt: DateTime.utc(2026),
        );
      final collections = _PeopleCollectionsRepository(<CollectionEntity>[
        _person('person-a', 'Ada'),
        _person('person-b', 'Bea'),
      ]);
      final service = _service(
        asset: asset,
        bridge: _FakePeopleBridge(),
        cache: _FakePeopleCache(),
        peopleRepository: people,
        collectionsRepository: collections,
      );

      await service.confirmNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: 'person-b',
        anchorIds: <String>[anchorA.id],
        rootDirectoryIds: const <String>[],
      );
      await service.rejectNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: 'person-b',
        anchorIds: <String>[anchorB.id],
        rootDirectoryIds: const <String>[],
      );
      await service.moveFacesToPerson(
        profileId: 'profile-a',
        sourcePersonCollectionId: 'person-a',
        targetPersonCollectionId: 'person-b',
        anchorIds: <String>[anchorC.id],
        rootDirectoryIds: const <String>[],
      );

      expect(people.assignments[anchorA.id]?.personCollectionId, 'person-b');
      expect(people.rejectedFaceRevisions, <String, String>{
        anchorB.id: asset.revision,
      });
      expect(people.movedTargetCollectionId, 'person-b');
      expect(people.movedFaceRevisions, <String, String>{
        anchorC.id: asset.revision,
      });
    },
  );

  test('co-photo detections never make a group proposal', () async {
    final asset = _asset('revision-1');
    final first = _cachedFace(asset, 'anchor-a', _descriptor());
    final second = _cachedFace(asset, 'anchor-b', _descriptor());
    final cache = _FakePeopleCache()
      ..seedProjection(
        PeopleFaceAnalysisProjection(
          profileId: 'profile-a',
          assetId: 'asset-a',
          mediaId: 'media-a',
          path: asset.path,
          directoryId: asset.directoryId,
          revision: asset.revision,
          modelVersion: 'model-1',
          recipe: 'people-recipe-1',
          sourceWidth: 1000,
          sourceHeight: 1000,
          faces: <PeopleCachedFace>[first, second],
          updatedAt: DateTime.utc(2026),
        ),
      );
    final anchors = _FakePeopleRepository()
      ..anchors.addAll({
        first.anchor.id: first.anchor,
        second.anchor.id: second.anchor,
      });
    final service = _service(
      asset: asset,
      bridge: _FakePeopleBridge(),
      cache: cache,
      peopleRepository: anchors,
    );
    await service.beginJob(profileId: 'profile-a', rootDirectoryIds: const []);
    await service.finishJob(profileId: 'profile-a');

    final page = await service.pageSuggestions(
      profileId: 'profile-a',
      rootDirectoryIds: const [],
    );
    expect(page.items, isEmpty);
  });

  test(
    'review APIs guard source identity and support confirm, add, split',
    () async {
      final first = _assetFor(
        'media-a',
        'asset-a',
        'anchor-a',
        'revision-1',
        _basis(0),
      );
      final second = _assetFor(
        'media-b',
        'asset-b',
        'anchor-b',
        'revision-1',
        _basis(0),
      );
      final cache = _FakePeopleCache()..seed(<_SeededFace>[first, second]);
      final people = _FakePeopleRepository()
        ..anchors.addAll(<String, FaceAnchor>{
          'anchor-a': first.face.anchor,
          'anchor-b': second.face.anchor,
        });
      final person = CollectionEntity(
        id: 'person-existing',
        profileId: 'profile-a',
        kind: CollectionKind.person,
        name: 'Existing person',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final collections = _PeopleActionCollectionsRepository(person);
      final service = _service(
        asset: first.media,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: <LibraryCatalogAsset>[first.media, second.media],
        peopleRepository: people,
        collectionsRepository: collections,
      );
      await service.beginJob(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );
      await service.finishJob(profileId: 'profile-a');
      final suggestion = (await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      )).items.single;

      final details = await service.getFaceDetails(
        profileId: 'profile-a',
        anchorId: 'anchor-a',
        rootDirectoryIds: const <String>[],
      );
      expect(details?.sourceWidth, 1200);
      expect(details?.sourceHeight, 800);

      final createdPersonId = await service.confirmSuggestion(
        profileId: 'profile-a',
        suggestionId: suggestion.projectionId,
        name: 'Selected face person',
        rootDirectoryIds: const <String>[],
        selectedAnchorIds: const <String>['anchor-a'],
      );
      expect(people.confirmedAnchors.map((anchor) => anchor.id), <String>[
        'anchor-a',
      ]);
      expect(people.confirmedCollectionId, createdPersonId);

      await service.addSuggestionToPerson(
        profileId: 'profile-a',
        suggestionId: suggestion.projectionId,
        collectionId: person.id,
        rootDirectoryIds: const <String>[],
        selectedAnchorIds: const <String>['anchor-b'],
      );
      expect(people.confirmedCollectionId, person.id);
      expect(people.confirmedAnchors.map((anchor) => anchor.id), <String>[
        'anchor-b',
      ]);

      final splitPersonId = await service.splitPerson(
        profileId: 'profile-a',
        sourceCollectionId: person.id,
        newName: 'Split person',
        anchorIds: const <String>['anchor-b'],
        rootDirectoryIds: const <String>[],
      );
      expect(people.splitAnchorIds, <String>['anchor-b']);
      expect(people.splitNewCollectionId, splitPersonId);
    },
  );

  test('dismissal survives cache clear and a later recipe rebuild', () async {
    final assetA = _assetFor(
      'media-a',
      'asset-a',
      'anchor-a',
      'revision-1',
      _descriptor(),
    );
    final assetB = _assetFor(
      'media-b',
      'asset-b',
      'anchor-b',
      'revision-1',
      _descriptor(),
    );
    final cache = _FakePeopleCache()..seed(<_SeededFace>[assetA, assetB]);
    final anchors = _FakePeopleRepository()
      ..anchors.addAll({
        assetA.face.anchor.id: assetA.face.anchor,
        assetB.face.anchor.id: assetB.face.anchor,
      });
    final review = _FakePeopleReviewDecisions();
    final analysis = FakeAnalysisRepository();
    final bridge = _FakePeopleBridge();
    final service = _service(
      asset: assetA.media,
      bridge: bridge,
      cache: cache,
      assets: <LibraryCatalogAsset>[assetA.media, assetB.media],
      reviewDecisions: review,
      peopleRepository: anchors,
      analysisRepository: analysis,
    );
    await service.beginJob(profileId: 'profile-a', rootDirectoryIds: const []);
    await service.finishJob(profileId: 'profile-a');
    final initial = await service.pageSuggestions(
      profileId: 'profile-a',
      rootDirectoryIds: const [],
    );
    expect(initial.items, hasLength(1));
    await service.dismissSuggestion(
      profileId: 'profile-a',
      suggestionId: initial.items.single.projectionId,
    );
    await service.clearAnalysis(profileId: 'profile-a');

    cache
      ..seedProjection(_projectionFor(assetA, 'people-recipe-2'))
      ..seedProjection(_projectionFor(assetB, 'people-recipe-2'));
    bridge.recipe = 'people-recipe-2';
    final afterUpgrade = _service(
      asset: assetA.media,
      bridge: bridge,
      cache: cache,
      assets: <LibraryCatalogAsset>[assetA.media, assetB.media],
      reviewDecisions: review,
      peopleRepository: anchors,
      analysisRepository: analysis,
    );
    await afterUpgrade.beginJob(
      profileId: 'profile-a',
      rootDirectoryIds: const [],
    );
    await afterUpgrade.finishJob(profileId: 'profile-a');

    expect(
      (await afterUpgrade.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const [],
      )).items,
      isEmpty,
    );
    expect(review.dismissedBySuggestion, isNotEmpty);
  });

  test('named paging batches catalog resolution and validation work', () async {
    const photoCount = 20;
    const perPhoto = 5;
    const totalRows = photoCount * perPhoto;
    const personId = 'person-a';
    final assets = <LibraryCatalogAsset>[];
    final metadataByPath = <String, MediaAnalysisFileMetadata>{};
    final anchors = _FakePeopleRepository();
    final cache = _FakePeopleCache();
    final analysis = FakeAnalysisRepository();
    final anchorOrder = <String>[];
    for (var photo = 0; photo < photoCount; photo++) {
      final token = 'named-photo-$photo';
      final metadata = _metadataFor(token);
      final media = LibraryCatalogAsset(
        mediaId: 'media-named-$photo',
        path: '/root-a/named-$photo.jpg',
        name: 'named-$photo.jpg',
        revision: _revision(metadata),
        type: MediaType.image,
        size: metadata.size,
        lastModified: metadata.lastModified,
        directoryId: 'root-a',
      );
      assets.add(media);
      metadataByPath[media.path] = metadata;
      final faces = <PeopleCachedFace>[];
      for (var slot = 0; slot < perPhoto; slot++) {
        final anchorId = 'anchor-named-$photo-$slot';
        anchorOrder.add(anchorId);
        final face = _cachedFace(
          media,
          anchorId,
          _basis((photo + slot) % 128),
          assetId: 'asset-named-$photo',
        );
        faces.add(face);
        anchors.anchors[anchorId] = face.anchor;
      }
      cache.seedProjection(
        PeopleFaceAnalysisProjection(
          profileId: 'profile-a',
          assetId: 'asset-named-$photo',
          mediaId: media.mediaId,
          path: media.path,
          directoryId: media.directoryId,
          revision: media.revision,
          modelVersion: 'model-1',
          recipe: 'people-recipe-1',
          sourceWidth: 1200,
          sourceHeight: 800,
          faces: faces,
          updatedAt: DateTime.utc(2026),
        ),
      );
    }
    for (var index = 0; index < anchorOrder.length; index++) {
      final anchorId = anchorOrder[index];
      final anchor = anchors.anchors[anchorId]!;
      final id = 'named-${index.toString().padLeft(3, '0')}';
      analysis.projections[id] = CollectionProjection(
        id: id,
        profileId: 'profile-a',
        kind: CollectionProjectionKind.personSuggestion,
        key: id,
        recipe: 'people-recipe-1',
        collectionId: personId,
        assetId: anchor.assetId,
        revision: anchor.revision,
        payload: jsonEncode(<String, Object?>{
          'kind': 'namedPersonMatch',
          'anchorId': anchor.id,
          'assetId': anchor.assetId,
          'revision': anchor.revision,
          'personCollectionId': personId,
          'similarity': 0.9,
          'margin': 0.3,
          'confidence': 'strong',
        }),
        updatedAt: DateTime.utc(2026),
      );
    }
    final catalog = _CountingCatalog(assets);
    final metadataReader = _FakeMetadataReader(metadataByPath);
    final service = _service(
      asset: assets.first,
      bridge: _FakePeopleBridge(),
      cache: cache,
      assets: assets,
      peopleRepository: anchors,
      collectionsRepository: _PeopleCollectionsRepository(<CollectionEntity>[
        _person(personId, 'Ada'),
      ]),
      analysisRepository: analysis,
      metadataReader: metadataReader,
      catalog: catalog,
    );

    catalog.resolvedMediaIdBatches.clear();
    metadataReader.readsByPath.clear();
    cache.getCalls = 0;
    anchors.anchorReads = 0;
    anchors.assignmentReads = 0;

    final page = await service.pageNamedPersonSuggestions(
      profileId: 'profile-a',
      personCollectionId: personId,
      rootDirectoryIds: const <String>[],
      limit: 50,
    );

    expect(page.items, hasLength(50));
    expect(page.hasMore, isTrue);
    expect(page.nextCursor, isNotNull);
    expect(page.nextCursor, page.items.last.projectionId);
    expect(page.items.map((item) => item.projectionId).toList(), <String>[
      for (var index = 0; index < 50; index++)
        'named-${index.toString().padLeft(3, '0')}',
    ]);
    expect(
      page.items.map((item) => item.face.anchorId).toList(),
      anchorOrder.take(50).toList(),
    );
    expect(
      page.items.every(
        (item) =>
            item.confidence == PeopleNamedSuggestionConfidence.strong &&
            item.personName == 'Ada' &&
            item.personCollectionId == personId,
      ),
      isTrue,
    );
    expect(
      page.items.every(
        (item) =>
            item.face.sourceWidth == 1200 &&
            item.face.sourceHeight == 800 &&
            item.similarity == 0.9,
      ),
      isTrue,
    );
    expect(catalog.resolvedMediaIdBatches, hasLength(1));
    expect(
      catalog.resolvedMediaIdBatches.single.length,
      lessThanOrEqualTo(256),
    );
    final metadataReads = metadataReader.readsByPath.values.fold<int>(
      0,
      (sum, count) => sum + count,
    );
    expect(metadataReads, lessThanOrEqualTo(photoCount));
    expect(metadataReads, greaterThan(0));
    expect(cache.getCalls, lessThanOrEqualTo(photoCount));
    expect(cache.getCalls, greaterThan(0));
    expect(anchors.anchorReads, lessThanOrEqualTo(totalRows));
    expect(anchors.anchorReads, greaterThan(0));
    expect(anchors.assignmentReads, lessThanOrEqualTo(totalRows));
    expect(anchors.assignmentReads, greaterThan(0));

    final second = await service.pageNamedPersonSuggestions(
      profileId: 'profile-a',
      personCollectionId: personId,
      rootDirectoryIds: const <String>[],
      afterProjectionId: page.nextCursor,
      limit: 50,
    );
    expect(second.items, hasLength(50));
    expect(second.hasMore, isFalse);
    expect(second.nextCursor, isNull);
    expect(
      second.items.map((item) => item.face.anchorId).toList(),
      anchorOrder.skip(50).toList(),
    );
  });

  test(
    'unnamed paging batches catalog resolution and validation work',
    () async {
      const photoCount = 20;
      const groupCount = 51;
      final assets = <LibraryCatalogAsset>[];
      final metadataByPath = <String, MediaAnalysisFileMetadata>{};
      for (var photo = 0; photo < photoCount; photo++) {
        final token = 'unnamed-photo-$photo';
        final metadata = _metadataFor(token);
        final media = LibraryCatalogAsset(
          mediaId: 'media-unnamed-$photo',
          path: '/root-a/unnamed-$photo.jpg',
          name: 'unnamed-$photo.jpg',
          revision: _revision(metadata),
          type: MediaType.image,
          size: metadata.size,
          lastModified: metadata.lastModified,
          directoryId: 'root-a',
        );
        assets.add(media);
        metadataByPath[media.path] = metadata;
      }
      LibraryCatalogAsset mediaAt(int photo) => assets[photo % photoCount];
      final analysis = FakeAnalysisRepository();
      for (var group = 0; group < groupCount; group++) {
        final firstPhoto = group % photoCount;
        var secondPhoto = (group + 7) % photoCount;
        if (secondPhoto == firstPhoto) {
          secondPhoto = (secondPhoto + 1) % photoCount;
        }
        final firstMedia = mediaAt(firstPhoto);
        final secondMedia = mediaAt(secondPhoto);
        final seedId = 'u-anchor-$group-0';
        final otherId = 'u-anchor-$group-1';
        final id = 'ugroup-${group.toString().padLeft(3, '0')}';
        Map<String, Object?> faceJson(
          String anchorId,
          LibraryCatalogAsset media, {
          required double similarity,
        }) => <String, Object?>{
          'anchorId': anchorId,
          'assetId': 'asset-unnamed-${media.mediaId}',
          'mediaId': media.mediaId,
          'path': media.path,
          'revision': media.revision,
          'sourceWidth': 1200,
          'sourceHeight': 800,
          'left': 0.2,
          'top': 0.2,
          'width': 0.1,
          'height': 0.1,
          'similarity': similarity,
        };
        analysis.projections[id] = CollectionProjection(
          id: id,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.faceGroupSummary,
          key: 'unnamed:all:$seedId',
          recipe: 'people-recipe-1',
          payload: jsonEncode(<String, Object?>{
            'kind': 'unnamedFaceGroup',
            'scopeKey': 'all',
            'seedAnchorId': seedId,
            'confidence': 'strong',
            'faces': <Map<String, Object?>>[
              faceJson(seedId, firstMedia, similarity: 1),
              faceJson(otherId, secondMedia, similarity: 0.9),
            ],
          }),
          updatedAt: DateTime.utc(2026),
        );
      }
      final catalog = _CountingCatalog(assets);
      final metadataReader = _FakeMetadataReader(metadataByPath);
      final people = _FakePeopleRepository();
      final service = _service(
        asset: assets.first,
        bridge: _FakePeopleBridge(),
        cache: _FakePeopleCache(),
        assets: assets,
        peopleRepository: people,
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );

      catalog.resolvedMediaIdBatches.clear();
      metadataReader.readsByPath.clear();

      final page = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 50,
      );

      expect(page.items, hasLength(50));
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, isNotNull);
      expect(page.nextCursor, page.items.last.projectionId);
      expect(page.items.map((item) => item.projectionId).toList(), <String>[
        for (var group = 0; group < 50; group++)
          'ugroup-${group.toString().padLeft(3, '0')}',
      ]);
      expect(
        page.items.every(
          (item) =>
              item.confidence == PeopleGroupSuggestionConfidence.strong &&
              item.faces.length == 2,
        ),
        isTrue,
      );
      expect(
        page.items.first.faces.map((face) => face.anchorId).toList(),
        <String>['u-anchor-0-0', 'u-anchor-0-1'],
      );
      expect(catalog.resolvedMediaIdBatches, hasLength(1));
      expect(
        catalog.resolvedMediaIdBatches.single.length,
        lessThanOrEqualTo(256),
      );
      final metadataReads = metadataReader.readsByPath.values.fold<int>(
        0,
        (sum, count) => sum + count,
      );
      expect(metadataReads, lessThanOrEqualTo(photoCount));
      expect(metadataReads, greaterThan(0));
      expect(people.assignmentReads, lessThanOrEqualTo(groupCount * 2));
      expect(people.assignmentReads, greaterThan(0));

      final second = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        afterProjectionId: page.nextCursor,
        limit: 50,
      );
      expect(second.items, hasLength(1));
      expect(second.hasMore, isFalse);
      expect(second.nextCursor, isNull);
      expect(second.items.single.projectionId, 'ugroup-050');
    },
  );

  test(
    'overflowed unnamed page is discarded and retried on generation change',
    () async {
      // Two valid two-face groups with limit 1: the first attempt fills the
      // page exactly (overflow). A generation bump plus revoked visibility
      // for the second group lands mid-validation, so the overflowed page
      // must be discarded and retried without serving revoked faces.
      LibraryCatalogAsset mediaFor(String token) {
        final metadata = _metadataFor(token);
        return LibraryCatalogAsset(
          mediaId: 'media-overflow-$token',
          path: '/root-a/overflow-$token.jpg',
          name: 'overflow-$token.jpg',
          revision: _revision(metadata),
          type: MediaType.image,
          size: metadata.size,
          lastModified: metadata.lastModified,
          directoryId: 'root-a',
        );
      }

      final firstA = mediaFor('a');
      final firstB = mediaFor('b');
      final secondA = mediaFor('c');
      final secondB = mediaFor('d');
      final assets = <LibraryCatalogAsset>[firstA, firstB, secondA, secondB];
      final analysis = FakeAnalysisRepository();
      Map<String, Object?> faceJson(
        String anchorId,
        LibraryCatalogAsset media,
      ) => <String, Object?>{
        'anchorId': anchorId,
        'assetId': 'asset-overflow-${media.mediaId}',
        'mediaId': media.mediaId,
        'path': media.path,
        'revision': media.revision,
        'sourceWidth': 1200,
        'sourceHeight': 800,
        'left': 0.2,
        'top': 0.2,
        'width': 0.1,
        'height': 0.1,
        'similarity': 0.9,
      };
      for (final (index, pair) in <(LibraryCatalogAsset, LibraryCatalogAsset)>[
        (firstA, firstB),
        (secondA, secondB),
      ].indexed) {
        final id = 'ogroup-00$index';
        analysis.projections[id] = CollectionProjection(
          id: id,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.faceGroupSummary,
          key: 'unnamed:all:overflow-$index',
          recipe: 'people-recipe-1',
          payload: jsonEncode(<String, Object?>{
            'kind': 'unnamedFaceGroup',
            'scopeKey': 'all',
            'seedAnchorId': 'o-anchor-$index-0',
            'confidence': 'strong',
            'faces': <Map<String, Object?>>[
              faceJson('o-anchor-$index-0', pair.$1),
              faceJson('o-anchor-$index-1', pair.$2),
            ],
          }),
          updatedAt: DateTime.utc(2026),
        );
      }
      final catalog = _CountingCatalog(assets);
      var bumped = false;
      final metadataReader = _FakeMetadataReader(
        <String, MediaAnalysisFileMetadata>{
          for (final media in assets)
            media.path: MediaAnalysisFileMetadata(
              size: media.size,
              lastModified: media.lastModified,
            ),
        },
        // Stable for the first group's rows; bump the generation and revoke
        // the second group's visibility while its faces validate.
        onRead: (path) {
          if (!bumped && path == secondA.path) {
            bumped = true;
            catalog.hiddenMediaIds.add(secondA.mediaId);
            catalog.delegate.currentGeneration++;
          }
        },
      );
      final people = _FakePeopleRepository();
      final service = _service(
        asset: assets.first,
        bridge: _FakePeopleBridge(),
        cache: _FakePeopleCache(),
        assets: assets,
        peopleRepository: people,
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );

      catalog.resolvedMediaIdBatches.clear();
      metadataReader.readsByPath.clear();

      final page = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 1,
      );

      // The overflowed first attempt is discarded; the retry serves only the
      // still-visible first group — no revoked faces leak through.
      expect(bumped, isTrue);
      expect(page.items, hasLength(1));
      expect(page.items.single.projectionId, 'ogroup-000');
      expect(page.items.single.faces.map((face) => face.anchorId), <String>[
        'o-anchor-0-0',
        'o-anchor-0-1',
      ]);
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 'ogroup-000');
      // Batched resolution discipline holds: one bounded batch per attempt
      // (initial + retry), never per-face fan-out.
      expect(catalog.resolvedMediaIdBatches, hasLength(2));
      expect(
        catalog.resolvedMediaIdBatches.every((batch) => batch.length <= 256),
        isTrue,
      );
      for (final media in assets) {
        expect(catalog.resolveCallsForMediaId(media.mediaId), 2);
      }
      expect(
        metadataReader.readsByPath.values.fold<int>(
          0,
          (sum, count) => sum + count,
        ),
        greaterThan(0),
      );
      expect(people.assignmentReads, greaterThan(0));
    },
  );

  test(
    'stable overflow on retry is served with a cursor into served items',
    () async {
      // Two valid two-face groups with limit 1: the first attempt fills the
      // page exactly (overflow), and a catalog write lands mid-validation
      // WITHOUT revoking anything. The overflowed attempt is discarded, but
      // the retry revalidates against a stable generation and overflows
      // again — the final attempt must serve its freshly validated page
      // with a consistent hasMore/cursor instead of an empty page.
      LibraryCatalogAsset mediaFor(String token) {
        final metadata = _metadataFor(token);
        return LibraryCatalogAsset(
          mediaId: 'media-stable-$token',
          path: '/root-a/stable-$token.jpg',
          name: 'stable-$token.jpg',
          revision: _revision(metadata),
          type: MediaType.image,
          size: metadata.size,
          lastModified: metadata.lastModified,
          directoryId: 'root-a',
        );
      }

      final firstA = mediaFor('a');
      final firstB = mediaFor('b');
      final secondA = mediaFor('c');
      final secondB = mediaFor('d');
      final assets = <LibraryCatalogAsset>[firstA, firstB, secondA, secondB];
      final analysis = FakeAnalysisRepository();
      Map<String, Object?> faceJson(
        String anchorId,
        LibraryCatalogAsset media,
      ) => <String, Object?>{
        'anchorId': anchorId,
        'assetId': 'asset-stable-${media.mediaId}',
        'mediaId': media.mediaId,
        'path': media.path,
        'revision': media.revision,
        'sourceWidth': 1200,
        'sourceHeight': 800,
        'left': 0.2,
        'top': 0.2,
        'width': 0.1,
        'height': 0.1,
        'similarity': 0.9,
      };
      for (final (index, pair) in <(LibraryCatalogAsset, LibraryCatalogAsset)>[
        (firstA, firstB),
        (secondA, secondB),
      ].indexed) {
        final id = 'sgroup-00$index';
        analysis.projections[id] = CollectionProjection(
          id: id,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.faceGroupSummary,
          key: 'unnamed:all:stable-$index',
          recipe: 'people-recipe-1',
          payload: jsonEncode(<String, Object?>{
            'kind': 'unnamedFaceGroup',
            'scopeKey': 'all',
            'seedAnchorId': 's-anchor-$index-0',
            'confidence': 'strong',
            'faces': <Map<String, Object?>>[
              faceJson('s-anchor-$index-0', pair.$1),
              faceJson('s-anchor-$index-1', pair.$2),
            ],
          }),
          updatedAt: DateTime.utc(2026),
        );
      }
      final catalog = _CountingCatalog(assets);
      var bumped = false;
      final metadataReader = _FakeMetadataReader(
        <String, MediaAnalysisFileMetadata>{
          for (final media in assets)
            media.path: MediaAnalysisFileMetadata(
              size: media.size,
              lastModified: media.lastModified,
            ),
        },
        // Stable for the first group's faces; bump the generation (without
        // revoking anything) while the second group validates, so the
        // overflowed first attempt discards and the retry overflows again.
        onRead: (path) {
          if (!bumped && path == secondA.path) {
            bumped = true;
            catalog.delegate.currentGeneration++;
          }
        },
      );
      final people = _FakePeopleRepository();
      final service = _service(
        asset: assets.first,
        bridge: _FakePeopleBridge(),
        cache: _FakePeopleCache(),
        assets: assets,
        peopleRepository: people,
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );

      catalog.resolvedMediaIdBatches.clear();
      metadataReader.readsByPath.clear();

      final page = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 1,
      );

      // The discarded first attempt retries against a stable generation and
      // serves the overflowed page: one item, hasMore set, and the cursor
      // points at the served item (never null, never past unserved rows).
      expect(bumped, isTrue);
      expect(page.items, hasLength(1));
      expect(page.items.single.projectionId, 'sgroup-000');
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, isNotNull);
      expect(page.nextCursor, page.items.last.projectionId);
      expect(
        page.items.map((item) => item.projectionId),
        contains(page.nextCursor),
      );
      // One bounded batch per attempt (initial + retry), never per-face.
      expect(catalog.resolvedMediaIdBatches, hasLength(2));
      for (final media in assets) {
        expect(catalog.resolveCallsForMediaId(media.mediaId), 2);
      }
    },
  );

  test(
    'named page discard retries and serves a cursor into served items',
    () async {
      // Four valid named rows with limit 2: the first attempt overflows and
      // a catalog write lands mid-validation without revoking anything, so
      // the attempt discards and the retry serves. The cursor must stay
      // inside the served items on every path that reports hasMore.
      const personId = 'person-a';
      final assets = <LibraryCatalogAsset>[];
      final metadataByPath = <String, MediaAnalysisFileMetadata>{};
      final anchors = _FakePeopleRepository();
      final cache = _FakePeopleCache();
      final analysis = FakeAnalysisRepository();
      for (var index = 0; index < 4; index++) {
        final token = 'retry-$index';
        final metadata = _metadataFor(token);
        final media = LibraryCatalogAsset(
          mediaId: 'media-retry-$index',
          path: '/root-a/retry-$index.jpg',
          name: 'retry-$index.jpg',
          revision: _revision(metadata),
          type: MediaType.image,
          size: metadata.size,
          lastModified: metadata.lastModified,
          directoryId: 'root-a',
        );
        assets.add(media);
        metadataByPath[media.path] = metadata;
        final anchorId = 'anchor-retry-$index';
        final face = _cachedFace(
          media,
          anchorId,
          _basis(index),
          assetId: 'asset-retry-$index',
        );
        anchors.anchors[anchorId] = face.anchor;
        cache.seedProjection(
          PeopleFaceAnalysisProjection(
            profileId: 'profile-a',
            assetId: 'asset-retry-$index',
            mediaId: media.mediaId,
            path: media.path,
            directoryId: media.directoryId,
            revision: media.revision,
            modelVersion: 'model-1',
            recipe: 'people-recipe-1',
            sourceWidth: 1200,
            sourceHeight: 800,
            faces: <PeopleCachedFace>[face],
            updatedAt: DateTime.utc(2026),
          ),
        );
        final id = 'named-retry-00$index';
        analysis.projections[id] = CollectionProjection(
          id: id,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.personSuggestion,
          key: id,
          recipe: 'people-recipe-1',
          collectionId: personId,
          assetId: face.anchor.assetId,
          revision: face.anchor.revision,
          payload: jsonEncode(<String, Object?>{
            'kind': 'namedPersonMatch',
            'anchorId': anchorId,
            'assetId': face.anchor.assetId,
            'revision': face.anchor.revision,
            'personCollectionId': personId,
            'similarity': 0.9,
            'margin': 0.3,
            'confidence': 'strong',
          }),
          updatedAt: DateTime.utc(2026),
        );
      }
      final catalog = _CountingCatalog(assets);
      var bumped = false;
      final metadataReader = _FakeMetadataReader(
        metadataByPath,
        // One-shot generation write mid-validation, revoking nothing: the
        // first attempt discards and the retry serves the overflowed page.
        onRead: (path) {
          if (!bumped) {
            bumped = true;
            catalog.delegate.currentGeneration++;
          }
        },
      );
      final service = _service(
        asset: assets.first,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: assets,
        peopleRepository: anchors,
        collectionsRepository: _PeopleCollectionsRepository(<CollectionEntity>[
          _person(personId, 'Ada'),
        ]),
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );

      catalog.resolvedMediaIdBatches.clear();

      final page = await service.pageNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: personId,
        rootDirectoryIds: const <String>[],
        limit: 2,
      );

      expect(bumped, isTrue);
      expect(page.items, hasLength(2));
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, isNotNull);
      expect(page.nextCursor, page.items.last.projectionId);
      expect(
        page.items.map((item) => item.projectionId),
        contains(page.nextCursor),
      );
      // One bounded batch per attempt (initial + retry), never per-face.
      expect(catalog.resolvedMediaIdBatches, hasLength(2));
    },
  );

  test(
    'named retry-null restores the cursor and rescans to a served page',
    () async {
      // Four valid named rows with limit 2. The first attempt overflows and
      // discards on a mid-validation write; the retry re-resolution itself
      // observes two more writes (resolution null), so the page restores
      // the pre-page cursor and rescans, then serves the overflowed page.
      // The cursor never points into discarded rows and the call terminates.
      const personId = 'person-a';
      final assets = <LibraryCatalogAsset>[];
      final metadataByPath = <String, MediaAnalysisFileMetadata>{};
      final anchors = _FakePeopleRepository();
      final cache = _FakePeopleCache();
      final analysis = FakeAnalysisRepository();
      for (var index = 0; index < 4; index++) {
        final token = 'retry-null-$index';
        final metadata = _metadataFor(token);
        final media = LibraryCatalogAsset(
          mediaId: 'media-rs-$index',
          path: '/root-a/rs-$index.jpg',
          name: 'rs-$index.jpg',
          revision: _revision(metadata),
          type: MediaType.image,
          size: metadata.size,
          lastModified: metadata.lastModified,
          directoryId: 'root-a',
        );
        assets.add(media);
        metadataByPath[media.path] = metadata;
        final anchorId = 'anchor-rs-$index';
        final face = _cachedFace(
          media,
          anchorId,
          _basis(index),
          assetId: 'asset-rs-$index',
        );
        anchors.anchors[anchorId] = face.anchor;
        cache.seedProjection(
          PeopleFaceAnalysisProjection(
            profileId: 'profile-a',
            assetId: 'asset-rs-$index',
            mediaId: media.mediaId,
            path: media.path,
            directoryId: media.directoryId,
            revision: media.revision,
            modelVersion: 'model-1',
            recipe: 'people-recipe-1',
            sourceWidth: 1200,
            sourceHeight: 800,
            faces: <PeopleCachedFace>[face],
            updatedAt: DateTime.utc(2026),
          ),
        );
        final id = 'named-rs-00$index';
        analysis.projections[id] = CollectionProjection(
          id: id,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.personSuggestion,
          key: id,
          recipe: 'people-recipe-1',
          collectionId: personId,
          assetId: face.anchor.assetId,
          revision: face.anchor.revision,
          payload: jsonEncode(<String, Object?>{
            'kind': 'namedPersonMatch',
            'anchorId': anchorId,
            'assetId': face.anchor.assetId,
            'revision': face.anchor.revision,
            'personCollectionId': personId,
            'similarity': 0.9,
            'margin': 0.3,
            'confidence': 'strong',
          }),
          updatedAt: DateTime.utc(2026),
        );
      }
      final catalog = _CountingCatalog(assets);
      var validationBumped = false;
      var resolves = 0;
      final metadataReader = _FakeMetadataReader(
        metadataByPath,
        // One-shot write mid-validation discards the first attempt;
        // writes during both internal re-resolution attempts (resolves 2
        // and 3) force the retry resolution to null.
        onRead: (path) {
          if (!validationBumped) {
            validationBumped = true;
            catalog.delegate.currentGeneration++;
          }
        },
      );
      catalog.onResolve = (mediaIds) {
        resolves++;
        if (resolves == 2 || resolves == 3) {
          catalog.delegate.currentGeneration++;
        }
      };
      final service = _service(
        asset: assets.first,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: assets,
        peopleRepository: anchors,
        collectionsRepository: _PeopleCollectionsRepository(<CollectionEntity>[
          _person(personId, 'Ada'),
        ]),
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );

      catalog.resolvedMediaIdBatches.clear();

      final page = await service.pageNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: personId,
        rootDirectoryIds: const <String>[],
        limit: 2,
      );

      expect(validationBumped, isTrue);
      expect(resolves, 4);
      // The rescan serves the overflowed page with a cursor into served
      // items: no row was lost to the discards.
      expect(page.items, hasLength(2));
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, isNotNull);
      expect(page.nextCursor, page.items.last.projectionId);
      expect(page.nextCursor, 'named-rs-001');
      expect(
        page.items.map((item) => item.projectionId),
        contains(page.nextCursor),
      );
      // Initial resolve, two churned internal re-resolves, one clean rescan.
      expect(catalog.resolvedMediaIdBatches, hasLength(4));
    },
  );

  test(
    'unnamed retry-null restores the cursor and rescans to a served page',
    () async {
      // Two valid two-face groups with limit 1. The overflowing first
      // attempt discards on a mid-validation write; the retry re-resolution
      // observes two more writes (resolution null), so the page restores
      // the pre-page cursor and rescans instead of advancing past unserved
      // rows, then serves the overflowed page.
      LibraryCatalogAsset mediaFor(String token) {
        final metadata = _metadataFor(token);
        return LibraryCatalogAsset(
          mediaId: 'media-restable-$token',
          path: '/root-a/restable-$token.jpg',
          name: 'restable-$token.jpg',
          revision: _revision(metadata),
          type: MediaType.image,
          size: metadata.size,
          lastModified: metadata.lastModified,
          directoryId: 'root-a',
        );
      }

      final firstA = mediaFor('a');
      final firstB = mediaFor('b');
      final secondA = mediaFor('c');
      final secondB = mediaFor('d');
      final assets = <LibraryCatalogAsset>[firstA, firstB, secondA, secondB];
      final analysis = FakeAnalysisRepository();
      Map<String, Object?> faceJson(
        String anchorId,
        LibraryCatalogAsset media,
      ) => <String, Object?>{
        'anchorId': anchorId,
        'assetId': 'asset-restable-${media.mediaId}',
        'mediaId': media.mediaId,
        'path': media.path,
        'revision': media.revision,
        'sourceWidth': 1200,
        'sourceHeight': 800,
        'left': 0.2,
        'top': 0.2,
        'width': 0.1,
        'height': 0.1,
        'similarity': 0.9,
      };
      for (final (index, pair) in <(LibraryCatalogAsset, LibraryCatalogAsset)>[
        (firstA, firstB),
        (secondA, secondB),
      ].indexed) {
        final id = 'rgroup-00$index';
        analysis.projections[id] = CollectionProjection(
          id: id,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.faceGroupSummary,
          key: 'unnamed:all:restable-$index',
          recipe: 'people-recipe-1',
          payload: jsonEncode(<String, Object?>{
            'kind': 'unnamedFaceGroup',
            'scopeKey': 'all',
            'seedAnchorId': 'r-anchor-$index-0',
            'confidence': 'strong',
            'faces': <Map<String, Object?>>[
              faceJson('r-anchor-$index-0', pair.$1),
              faceJson('r-anchor-$index-1', pair.$2),
            ],
          }),
          updatedAt: DateTime.utc(2026),
        );
      }
      final catalog = _CountingCatalog(assets);
      var validationBumped = false;
      var resolves = 0;
      final metadataReader = _FakeMetadataReader(
        <String, MediaAnalysisFileMetadata>{
          for (final media in assets)
            media.path: MediaAnalysisFileMetadata(
              size: media.size,
              lastModified: media.lastModified,
            ),
        },
        onRead: (path) {
          if (!validationBumped && path == secondA.path) {
            validationBumped = true;
            catalog.delegate.currentGeneration++;
          }
        },
      );
      catalog.onResolve = (mediaIds) {
        resolves++;
        if (resolves == 2 || resolves == 3) {
          catalog.delegate.currentGeneration++;
        }
      };
      final service = _service(
        asset: assets.first,
        bridge: _FakePeopleBridge(),
        cache: _FakePeopleCache(),
        assets: assets,
        peopleRepository: _FakePeopleRepository(),
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );

      catalog.resolvedMediaIdBatches.clear();
      metadataReader.readsByPath.clear();

      final page = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 1,
      );

      expect(validationBumped, isTrue);
      expect(resolves, 4);
      // The rescan serves the overflowed page instead of dropping it: one
      // item, hasMore set, cursor into served items.
      expect(page.items, hasLength(1));
      expect(page.items.single.projectionId, 'rgroup-000');
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, isNotNull);
      expect(page.nextCursor, page.items.last.projectionId);
      expect(
        page.items.map((item) => item.projectionId),
        contains(page.nextCursor),
      );
      expect(catalog.resolvedMediaIdBatches, hasLength(4));
    },
  );

  test(
    'named pager degrades to a settled page when resolution never succeeds',
    () async {
      // A catalog that writes during every resolution forces every
      // re-resolution to null. The pager rescans the restored page a
      // bounded number of times and then returns what settled instead of
      // looping forever; completing this test IS the termination proof.
      const personId = 'person-a';
      final metadata = _metadataFor('churn');
      final media = LibraryCatalogAsset(
        mediaId: 'media-churn',
        path: '/root-a/churn.jpg',
        name: 'churn.jpg',
        revision: _revision(metadata),
        type: MediaType.image,
        size: metadata.size,
        lastModified: metadata.lastModified,
        directoryId: 'root-a',
      );
      final anchors = _FakePeopleRepository();
      final cache = _FakePeopleCache();
      final analysis = FakeAnalysisRepository();
      final anchorId = 'anchor-churn';
      final face = _cachedFace(
        media,
        anchorId,
        _basis(0),
        assetId: 'asset-churn',
      );
      anchors.anchors[anchorId] = face.anchor;
      cache.seedProjection(
        PeopleFaceAnalysisProjection(
          profileId: 'profile-a',
          assetId: 'asset-churn',
          mediaId: media.mediaId,
          path: media.path,
          directoryId: media.directoryId,
          revision: media.revision,
          modelVersion: 'model-1',
          recipe: 'people-recipe-1',
          sourceWidth: 1200,
          sourceHeight: 800,
          faces: <PeopleCachedFace>[face],
          updatedAt: DateTime.utc(2026),
        ),
      );
      analysis.projections['named-churn-000'] = CollectionProjection(
        id: 'named-churn-000',
        profileId: 'profile-a',
        kind: CollectionProjectionKind.personSuggestion,
        key: 'named-churn-000',
        recipe: 'people-recipe-1',
        collectionId: personId,
        assetId: face.anchor.assetId,
        revision: face.anchor.revision,
        payload: jsonEncode(<String, Object?>{
          'kind': 'namedPersonMatch',
          'anchorId': anchorId,
          'assetId': face.anchor.assetId,
          'revision': face.anchor.revision,
          'personCollectionId': personId,
          'similarity': 0.9,
          'margin': 0.3,
          'confidence': 'strong',
        }),
        updatedAt: DateTime.utc(2026),
      );
      final catalog = _CountingCatalog(<LibraryCatalogAsset>[media]);
      // Every resolution observes a concurrent write, so every
      // re-resolution returns null after its two internal attempts.
      catalog.onResolve = (mediaIds) {
        catalog.delegate.currentGeneration++;
      };
      final service = _service(
        asset: media,
        bridge: _FakePeopleBridge(),
        cache: cache,
        assets: <LibraryCatalogAsset>[media],
        peopleRepository: anchors,
        collectionsRepository: _PeopleCollectionsRepository(<CollectionEntity>[
          _person(personId, 'Ada'),
        ]),
        analysisRepository: analysis,
        catalog: catalog,
      );

      final page = await service.pageNamedPersonSuggestions(
        profileId: 'profile-a',
        personCollectionId: personId,
        rootDirectoryIds: const <String>[],
        limit: 50,
      );

      // Bounded rescans (initial fetch plus two rescans, two internal
      // resolves each), then the settled page: nothing served, hasMore
      // false, no cursor.
      expect(catalog.resolvedMediaIdBatches, hasLength(6));
      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
      expect(page.nextCursor, isNull);
    },
  );

  test('request cache eviction drops the oldest entry at the cap', () {
    // The shared oldest-first helper pins the memory bound directly:
    // inserting 600 keys through the production evict-then-insert order
    // keeps the size capped, drops the oldest keys, and retains the newest.
    final cache = <String, int>{};
    for (var index = 0; index < 600; index += 1) {
      PeopleGroupingServiceImpl.evictOldestIfFull(cache, 512);
      cache['key-$index'] = index;
    }
    expect(cache, hasLength(512));
    expect(cache.containsKey('key-0'), isFalse);
    expect(cache['key-599'], 599);
  });

  test(
    'request caches stay bounded and correct past 512 scanned entries',
    () async {
      // 600 fully-assigned groups: every face validates its source file and
      // performs an assignment lookup (populating both request caches) yet
      // yields no suggestion, so one call scans 1200 cache entries without
      // ever filling the page. Correctness plus single-read discipline pins
      // the oldest-first eviction contract: no corruption, no refetch storm.
      const groupCount = 600;
      final assets = <LibraryCatalogAsset>[];
      final metadataByPath = <String, MediaAnalysisFileMetadata>{};
      final people = _FakePeopleRepository();
      final analysis = FakeAnalysisRepository();
      for (var group = 0; group < groupCount; group++) {
        final revisions = <String>[];
        for (var slot = 0; slot < 2; slot++) {
          final token = 'cap-$group-$slot';
          final metadata = _metadataFor(token);
          final media = LibraryCatalogAsset(
            mediaId: 'media-cap-$token',
            path: '/root-a/cap-$token.jpg',
            name: 'cap-$token.jpg',
            revision: _revision(metadata),
            type: MediaType.image,
            size: metadata.size,
            lastModified: metadata.lastModified,
            directoryId: 'root-a',
          );
          assets.add(media);
          revisions.add(media.revision);
          metadataByPath[media.path] = metadata;
          people.assignments['c-anchor-$group-$slot'] = FaceAssignment(
            anchorId: 'c-anchor-$group-$slot',
            profileId: 'profile-a',
            personCollectionId: 'person-a',
            assignedAt: DateTime.utc(2026),
          );
        }
        final id = 'cgroup-${group.toString().padLeft(3, '0')}';
        analysis.projections[id] = CollectionProjection(
          id: id,
          profileId: 'profile-a',
          kind: CollectionProjectionKind.faceGroupSummary,
          key: 'unnamed:all:cap-$group',
          recipe: 'people-recipe-1',
          payload: jsonEncode(<String, Object?>{
            'kind': 'unnamedFaceGroup',
            'scopeKey': 'all',
            'seedAnchorId': 'c-anchor-$group-0',
            'confidence': 'strong',
            'faces': <Map<String, Object?>>[
              for (var slot = 0; slot < 2; slot++)
                <String, Object?>{
                  'anchorId': 'c-anchor-$group-$slot',
                  'assetId': 'asset-cap-$group-$slot',
                  'mediaId': 'media-cap-cap-$group-$slot',
                  'path': '/root-a/cap-cap-$group-$slot.jpg',
                  'revision': revisions[slot],
                  'sourceWidth': 1200,
                  'sourceHeight': 800,
                  'left': 0.2,
                  'top': 0.2,
                  'width': 0.1,
                  'height': 0.1,
                  'similarity': 0.9,
                },
            ],
          }),
          updatedAt: DateTime.utc(2026),
        );
      }
      final catalog = _CountingCatalog(assets);
      final metadataReader = _FakeMetadataReader(metadataByPath);
      final service = _service(
        asset: assets.first,
        bridge: _FakePeopleBridge(),
        cache: _FakePeopleCache(),
        assets: assets,
        peopleRepository: people,
        analysisRepository: analysis,
        metadataReader: metadataReader,
        catalog: catalog,
      );

      final page = await service.pageSuggestions(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 50,
      );

      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
      // 1200 distinct sources and 1200 distinct anchors scanned — well past
      // the 512-entry cap — each read exactly once: eviction never corrupts
      // a pending lookup and never triggers a refetch storm.
      final metadataReads = metadataReader.readsByPath.values.fold<int>(
        0,
        (sum, count) => sum + count,
      );
      expect(metadataReads, groupCount * 2);
      expect(metadataReader.readsByPath.length, groupCount * 2);
      expect(people.assignmentReads, groupCount * 2);
      // Resolution stays in bounded batches while the scan covers all 1200
      // distinct media.
      expect(
        catalog.resolvedMediaIdBatches.every((batch) => batch.length <= 256),
        isTrue,
      );
      expect(
        catalog.resolvedMediaIdBatches.expand((batch) => batch).toSet().length,
        groupCount * 2,
      );
    },
  );
}

PeopleGroupingServiceImpl _service({
  required LibraryCatalogAsset asset,
  required _FakePeopleBridge bridge,
  required _FakePeopleCache cache,
  PeopleGroupReviewDecisionRepository? reviewDecisions,
  _FakePeopleRepository? peopleRepository,
  List<LibraryCatalogAsset>? assets,
  FakeAnalysisRepository? analysisRepository,
  FakeCollectionsRepository? collectionsRepository,
  MediaAnalysisFileMetadataReader? metadataReader,
  LibraryMediaCatalog? catalog,
}) {
  final allAssets = assets ?? <LibraryCatalogAsset>[asset];
  return PeopleGroupingServiceImpl(
    bridge: bridge,
    faceCache: cache,
    reviewDecisions: reviewDecisions ?? _FakePeopleReviewDecisions(),
    peopleRepository: peopleRepository ?? _FakePeopleRepository(),
    collectionsRepository: collectionsRepository ?? FakeCollectionsRepository(),
    analysisRepository: analysisRepository ?? FakeAnalysisRepository(),
    catalog: catalog ?? FakeCatalog(allAssets),
    metadataReader:
        metadataReader ??
        _FakeMetadataReader(<String, MediaAnalysisFileMetadata>{
          for (final media in allAssets)
            media.path: MediaAnalysisFileMetadata(
              size: media.size,
              lastModified: media.lastModified,
            ),
        }),
    indexDirectoryResolver: (profileId, rootScopeKey) async =>
        '/tmp/people-index/$profileId/$rootScopeKey',
  );
}

Future<PeopleGroupingOutcome> _analyze(
  PeopleGroupingServiceImpl service,
  LibraryCatalogAsset asset, {
  String assetId = 'asset-a',
}) => service.analyzeAsset(
  profileId: 'profile-a',
  media: asset,
  reference: CollectionAssetRef(
    assetId: assetId,
    profileId: 'profile-a',
    mediaId: asset.mediaId,
    path: asset.path,
    name: asset.name,
    revision: asset.revision,
    type: MediaType.image,
    size: asset.size,
    lastModified: asset.lastModified,
    directoryId: asset.directoryId,
    availability: CollectionAssetAvailability.available,
    lastObservedAt: DateTime.utc(2026),
  ),
  cancellation: _TestCancellation(),
  isStillCurrent: () => true,
);

LibraryCatalogAsset _asset(String revision, {String? bookmarkData}) {
  final metadata = _metadataFor(revision);
  return LibraryCatalogAsset(
    mediaId: 'media-a',
    path: '/root-a/photo.jpg',
    name: 'photo.jpg',
    revision: _revision(metadata),
    type: MediaType.image,
    size: metadata.size,
    lastModified: metadata.lastModified,
    directoryId: 'root-a',
    bookmarkData: bookmarkData,
  );
}

CollectionEntity _person(String id, String name) => CollectionEntity(
  id: id,
  profileId: 'profile-a',
  kind: CollectionKind.person,
  name: name,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

_SeededFace _assetFor(
  String mediaId,
  String assetId,
  String anchorId,
  String revision,
  Float32List descriptor, {
  String? path,
}) {
  final metadata = _metadataFor(revision);
  final media = LibraryCatalogAsset(
    mediaId: mediaId,
    path: path ?? '/root-a/$mediaId.jpg',
    name: '$mediaId.jpg',
    revision: _revision(metadata),
    type: MediaType.image,
    size: metadata.size,
    lastModified: metadata.lastModified,
    directoryId: 'root-a',
  );
  return _SeededFace(
    media,
    _cachedFace(media, anchorId, descriptor, assetId: assetId),
  );
}

MediaAnalysisFileMetadata _metadataFor(String token) {
  final checksum = token.codeUnits.fold<int>(0, (sum, unit) => sum + unit);
  return MediaAnalysisFileMetadata(
    size: 1000 + checksum,
    lastModified: DateTime.utc(2026).add(Duration(milliseconds: checksum)),
  );
}

String _revision(MediaAnalysisFileMetadata metadata) => collectionAssetRevision(
  size: metadata.size,
  lastModified: metadata.lastModified,
);

String _pairKey(String first, String second) {
  final ordered = first.compareTo(second) <= 0
      ? (first, second)
      : (second, first);
  return sha256
      .convert(utf8.encode('${ordered.$1}\u0000${ordered.$2}'))
      .toString();
}

final class _FakeMetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  _FakeMetadataReader(this.metadataByPath, {this.onRead});

  final Map<String, MediaAnalysisFileMetadata> metadataByPath;
  final void Function(String path)? onRead;
  final Map<String, int> readsByPath = <String, int>{};
  int grantsStarted = 0;
  int grantsStopped = 0;
  int activeGrants = 0;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    readsByPath.update(path, (count) => count + 1, ifAbsent: () => 1);
    onRead?.call(path);
    if (bookmarkData != null && bookmarkData.isNotEmpty) {
      grantsStarted++;
      activeGrants++;
    }
    try {
      return metadataByPath[path];
    } finally {
      if (bookmarkData != null && bookmarkData.isNotEmpty) {
        activeGrants--;
        grantsStopped++;
      }
    }
  }
}

final class _CountingCatalog extends Fake implements LibraryMediaCatalog {
  _CountingCatalog(Iterable<LibraryCatalogAsset> assets)
    : delegate = FakeCatalog(assets);

  final FakeCatalog delegate;
  final List<Set<String>> resolvedMediaIdBatches = <Set<String>>[];
  final Set<String> hiddenMediaIds = <String>{};
  void Function(Set<String> mediaIds)? onResolve;

  @override
  int get generation => delegate.generation;

  int resolveCallsForMediaId(String mediaId) =>
      resolvedMediaIdBatches.where((batch) => batch.contains(mediaId)).length;

  @override
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  }) => delegate.pageVisibleMedia(
    profileId: profileId,
    rootDirectoryIds: rootDirectoryIds,
    after: after,
    limit: limit,
  );

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final requested = mediaIds.toSet();
    resolvedMediaIdBatches.add(requested);
    final visible = await delegate.resolveMediaIds(
      profileId: profileId,
      mediaIds: requested,
      rootDirectoryIds: rootDirectoryIds,
    );
    final result = <String, LibraryCatalogAsset>{
      for (final entry in visible.entries)
        if (!hiddenMediaIds.contains(entry.key)) entry.key: entry.value,
    };
    onResolve?.call(requested);
    return result;
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) => delegate.resolvePaths(
    profileId: profileId,
    paths: paths,
    rootDirectoryIds: rootDirectoryIds,
  );
}

PeopleCachedFace _cachedFace(
  LibraryCatalogAsset asset,
  String anchorId,
  Float32List descriptor, {
  String? assetId,
}) => PeopleCachedFace(
  anchor: FaceAnchor(
    id: anchorId,
    profileId: 'profile-a',
    assetId: assetId ?? 'asset-${asset.mediaId}',
    mediaId: asset.mediaId,
    path: asset.path,
    revision: asset.revision,
    modelVersion: 'model-1',
    left: 0.2,
    top: 0.2,
    width: 0.1,
    height: 0.1,
    createdAt: DateTime.utc(2026),
  ),
  descriptor: descriptor,
  sourceWidth: 1200,
  sourceHeight: 800,
);

Float32List _basis(int index) {
  final descriptor = Float32List(128);
  descriptor[index] = 1;
  return descriptor;
}

Float32List _mixThree(double first, double second, double third) {
  final descriptor = Float32List(128);
  descriptor[0] = first;
  descriptor[1] = second;
  descriptor[2] = third;
  return descriptor;
}

PeopleFaceAnalysisProjection _projectionFor(
  _SeededFace seeded,
  String recipe,
) => PeopleFaceAnalysisProjection(
  profileId: 'profile-a',
  assetId: seeded.face.anchor.assetId,
  mediaId: seeded.media.mediaId,
  path: seeded.media.path,
  directoryId: seeded.media.directoryId,
  revision: seeded.media.revision,
  modelVersion: 'model-1',
  recipe: recipe,
  sourceWidth: seeded.face.sourceWidth,
  sourceHeight: seeded.face.sourceHeight,
  faces: <PeopleCachedFace>[seeded.face],
  updatedAt: DateTime.utc(2026),
);

class _SeededFace {
  const _SeededFace(this.media, this.face);

  final LibraryCatalogAsset media;
  final PeopleCachedFace face;
}

PeopleDetectedFace _face({
  double width = 0.1,
  double height = 0.1,
  int detectionIndex = 0,
  Float32List? descriptor,
}) => PeopleDetectedFace(
  detectionIndex: detectionIndex,
  bounds: PeopleNormalizedRect(
    left: 0.2,
    top: 0.2,
    width: width,
    height: height,
  ),
  landmarks: const <PeopleNormalizedPoint>[
    PeopleNormalizedPoint(x: 0.3, y: 0.3),
    PeopleNormalizedPoint(x: 0.4, y: 0.3),
    PeopleNormalizedPoint(x: 0.35, y: 0.4),
    PeopleNormalizedPoint(x: 0.31, y: 0.46),
    PeopleNormalizedPoint(x: 0.39, y: 0.46),
  ],
  confidence: 0.9,
  descriptor: descriptor ?? _descriptor(),
);

Float32List _descriptor() {
  final descriptor = Float32List(128);
  descriptor[0] = 1;
  return descriptor;
}

final class _FakePeopleReviewDecisions extends Fake
    implements PeopleGroupReviewDecisionRepository {
  final Map<String, Set<String>> dismissedBySuggestion = {};

  @override
  Future<Set<String>> getDismissedPairKeys({required String profileId}) async =>
      dismissedBySuggestion.values.expand((keys) => keys).toSet();

  @override
  Future<void> dismissPairs({
    required String profileId,
    required String suggestionId,
    required Iterable<(String, String)> pairs,
  }) async {
    dismissedBySuggestion[suggestionId] = pairs
        .map((pair) => _pairKey(pair.$1, pair.$2))
        .toSet();
  }

  @override
  Future<void> restoreSuggestion({
    required String profileId,
    required String suggestionId,
  }) async {
    dismissedBySuggestion.remove(suggestionId);
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    dismissedBySuggestion.clear();
  }

  String _pairKey(String first, String second) {
    final ordered = first.compareTo(second) <= 0
        ? (first, second)
        : (second, first);
    return sha256
        .convert(utf8.encode('${ordered.$1}\u0000${ordered.$2}'))
        .toString();
  }
}

final class _TestCancellation implements MediaAnalysisCancellation {
  @override
  bool get isCancelled => false;

  @override
  void Function() addListener(void Function() listener) => () {};
}

final class _FakePeopleBridge extends Fake implements PeopleAnalysisBridge {
  List<PeopleDetectedFace> faces = <PeopleDetectedFace>[_face()];
  String? resultRevision;
  int analysisCalls = 0;
  int searchCalls = 0;
  bool corruptNextSearch = false;
  void Function()? onSearch;
  List<PeopleIndexNeighbor> Function(List<PeopleIndexQuery> queries)?
  searchResultOverride;
  String recipe = 'people-recipe-1';
  final Map<String, Map<String, List<PeopleIndexEntry>>> indexes = {};
  final List<String> replacementHistory = <String>[];
  bool blockNextReplacement = false;
  Completer<void>? replacementStarted;
  Completer<void>? releaseReplacement;

  @override
  Future<PeopleAnalysisCapabilities> capabilities() async =>
      PeopleAnalysisCapabilities(
        supported: true,
        modelVersion: 'model-1',
        recipe: recipe,
      );

  @override
  Future<PeopleAnalysisResult> analyze(PeopleAnalysisRequest request) async {
    analysisCalls++;
    return PeopleAnalysisResult(
      requestId: request.requestId,
      assetId: request.assetId,
      mediaId: request.mediaId,
      revision: resultRevision ?? request.revision,
      sourceWidth: 1000,
      sourceHeight: 1000,
      modelVersion: 'model-1',
      recipe: recipe,
      faces: faces,
    );
  }

  @override
  Future<void> cancel(String requestId) async {}

  @override
  Future<PeopleIndexShardMetadata> replaceIndexShard({
    required String directory,
    required String shardId,
    required String modelVersion,
    required List<PeopleIndexEntry> entries,
  }) async {
    if (blockNextReplacement) {
      blockNextReplacement = false;
      replacementStarted?.complete();
      await releaseReplacement?.future;
    }
    replacementHistory.add(shardId);
    indexes.putIfAbsent(
      directory,
      () => <String, List<PeopleIndexEntry>>{},
    )[shardId] = List<PeopleIndexEntry>.of(
      entries,
    );
    return PeopleIndexShardMetadata(
      shardId: shardId,
      modelVersion: modelVersion,
      entryCount: entries.length,
      contentHash: 'hash',
    );
  }

  @override
  Future<List<PeopleIndexNeighbor>> searchIndex({
    required String directory,
    required String modelVersion,
    required List<PeopleIndexQuery> queries,
    int limit = 50,
  }) async {
    searchCalls++;
    onSearch?.call();
    if (corruptNextSearch) {
      corruptNextSearch = false;
      throw const PeopleAnalysisException(
        'index_corrupt',
        'The persisted native index is corrupt.',
      );
    }
    final override = searchResultOverride;
    if (override != null) {
      return override(queries);
    }
    final entries =
        indexes[directory]?.values.expand((rows) => rows) ??
        const <PeopleIndexEntry>[];
    final neighbors = <PeopleIndexNeighbor>[];
    for (final query in queries) {
      final ranked = <(PeopleIndexEntry, double)>[
        for (final entry in entries)
          (entry, _dot(query.descriptor, entry.descriptor)),
      ]..sort((first, second) => second.$2.compareTo(first.$2));
      for (final (entry, similarity) in ranked.take(limit)) {
        neighbors.add(
          PeopleIndexNeighbor(
            queryId: query.queryId,
            faceId: entry.faceId,
            cosineSimilarity: similarity,
          ),
        );
      }
    }
    return neighbors;
  }

  @override
  Future<void> removeIndexShard({
    required String directory,
    required String shardId,
  }) async {
    indexes[directory]?.remove(shardId);
  }

  double _dot(Float32List first, Float32List second) {
    var value = 0.0;
    for (var index = 0; index < first.length; index++) {
      value += first[index] * second[index];
    }
    return value;
  }
}

final class _FakePeopleCache extends Fake implements PeopleFaceAnalysisCache {
  final Map<String, PeopleFaceAnalysisProjection> values = {};
  int getCalls = 0;
  final Map<String, int> getsByAsset = <String, int>{};

  String _key(String profileId, String assetId) => '$profileId\u0000$assetId';

  void seed(Iterable<_SeededFace> faces) {
    for (final face in faces) {
      seedProjection(_projectionFor(face, 'people-recipe-1'));
    }
  }

  void seedProjection(PeopleFaceAnalysisProjection projection) {
    values[_key(projection.profileId, projection.assetId)] = projection;
  }

  void remove(String profileId, String assetId) {
    values.remove(_key(profileId, assetId));
  }

  @override
  Future<PeopleFaceAnalysisProjection?> get({
    required String profileId,
    required String assetId,
    required String revision,
    required String modelVersion,
    required String recipe,
  }) async {
    getCalls++;
    getsByAsset.update(assetId, (count) => count + 1, ifAbsent: () => 1);
    final projection = values[_key(profileId, assetId)];
    if (projection == null ||
        projection.revision != revision ||
        projection.modelVersion != modelVersion ||
        projection.recipe != recipe) {
      return null;
    }
    return projection;
  }

  @override
  Future<void> put(PeopleFaceAnalysisProjection projection) async {
    values[_key(projection.profileId, projection.assetId)] = projection;
  }

  @override
  Future<PeopleFaceDescriptorPage> pageDirectoryDescriptors({
    required String profileId,
    required String directoryId,
    required String modelVersion,
    required String recipe,
    String? afterAssetId,
    int limit = 256,
  }) async {
    final rows =
        values.values
            .where(
              (row) =>
                  row.profileId == profileId &&
                  row.directoryId == directoryId &&
                  row.modelVersion == modelVersion &&
                  row.recipe == recipe &&
                  (afterAssetId == null ||
                      row.assetId.compareTo(afterAssetId) > 0),
            )
            .toList()
          ..sort((first, second) => first.assetId.compareTo(second.assetId));
    final visible = rows.take(limit).toList(growable: false);
    final hasMore = rows.length > visible.length;
    return PeopleFaceDescriptorPage(
      faces: <PeopleCachedFace>[
        for (final row in visible)
          ...row.faces.where((face) => face.descriptor != null),
      ],
      nextAssetId: visible.isEmpty ? null : visible.last.assetId,
      hasMore: hasMore,
    );
  }

  @override
  Future<void> deleteProfile({required String profileId}) async {
    values.removeWhere((_, row) => row.profileId == profileId);
  }
}

final class _FakePeopleRepository extends Fake
    implements PeopleOrganizationRepository {
  int reconcileCalls = 0;
  int anchorReads = 0;
  int assignmentReads = 0;
  int organizationGeneration = 0;
  final Map<String, FaceAnchor> anchors = {};
  final Map<String, FaceAssignment> assignments = {};
  final Map<String, int> personGenerations = <String, int>{};
  final Set<String> deletedPeople = <String>{};
  String? confirmedCollectionId;
  List<FaceAnchor> confirmedAnchors = <FaceAnchor>[];
  String? splitNewCollectionId;
  List<String> splitAnchorIds = <String>[];
  Map<String, String> rejectedFaceRevisions = <String, String>{};
  Map<String, String> movedFaceRevisions = <String, String>{};
  String? movedTargetCollectionId;
  Map<String, List<FaceAssignment>>? _assignmentsByPerson;

  void _bump(String personCollectionId) {
    _assignmentsByPerson = null;
    organizationGeneration++;
    personGenerations.update(
      personCollectionId,
      (generation) => generation + 1,
      ifAbsent: () => 1,
    );
    deletedPeople.remove(personCollectionId);
  }

  @override
  Future<int> getPeopleOrganizationGeneration({
    required String profileId,
  }) async => organizationGeneration;

  @override
  Future<PeopleOrganizationGenerationPage> pagePeopleOrganizationGenerations({
    required String profileId,
    String? afterPersonCollectionId,
    int limit = 256,
  }) async {
    final ids = <String>{...personGenerations.keys, ...deletedPeople}.toList()
      ..sort();
    final candidates = ids
        .where(
          (id) =>
              afterPersonCollectionId == null ||
              id.compareTo(afterPersonCollectionId) > 0,
        )
        .toList(growable: false);
    final visible = candidates.take(limit).toList(growable: false);
    final last = visible.isEmpty ? null : visible.last;
    final hasMore = candidates.length > visible.length;
    return PeopleOrganizationGenerationPage(
      generations: <String, int>{
        for (final id in visible)
          if (personGenerations[id] case final generation?) id: generation,
      },
      deletedPersonCollectionIds: <String>{
        for (final id in visible)
          if (deletedPeople.contains(id)) id,
      },
      nextCursor: hasMore ? last : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<void> confirmPerson({
    required String profileId,
    required String collectionId,
    required String name,
    required List<FaceAnchor> anchors,
    List<String> directoryPaths = const <String>[],
  }) async {
    confirmedCollectionId = collectionId;
    confirmedAnchors = List<FaceAnchor>.of(anchors);
    for (final anchor in anchors) {
      assignments[anchor.id] = FaceAssignment(
        anchorId: anchor.id,
        profileId: profileId,
        personCollectionId: collectionId,
        assignedAt: DateTime.utc(2026),
      );
    }
    _bump(collectionId);
  }

  @override
  Future<List<FaceAnchor>> reconcileFaceAnchors({
    required String profileId,
    required String assetId,
    required String mediaId,
    required String path,
    required String revision,
    required String modelVersion,
    required List<FaceAnchor> detectedAnchors,
  }) async {
    reconcileCalls++;
    for (final anchor in detectedAnchors) {
      final previous = anchors[anchor.id];
      final assignment = assignments[anchor.id];
      anchors[anchor.id] = anchor;
      if (assignment != null &&
          previous != null &&
          (previous.revision != anchor.revision ||
              previous.path != anchor.path ||
              previous.mediaId != anchor.mediaId ||
              previous.left != anchor.left ||
              previous.top != anchor.top ||
              previous.width != anchor.width ||
              previous.height != anchor.height)) {
        _bump(assignment.personCollectionId);
      }
    }
    return detectedAnchors;
  }

  @override
  Future<FaceAssignment?> getFaceAssignment({
    required String profileId,
    required String anchorId,
  }) async {
    assignmentReads++;
    return assignments[anchorId];
  }

  @override
  Future<FaceAnchor?> getFaceAnchor({
    required String profileId,
    required String anchorId,
  }) async {
    anchorReads++;
    return anchors[anchorId];
  }

  @override
  Future<List<FaceAssignment>> pageFaceAssignments({
    required String profileId,
    required String personCollectionId,
    String? afterAnchorId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  }) async {
    final assignmentsByPerson = _assignmentsByPerson ??= _indexAssignments(
      profileId,
    );
    final matches =
        (assignmentsByPerson[personCollectionId] ?? const <FaceAssignment>[])
            .where(
              (assignment) =>
                  afterAnchorId == null ||
                  assignment.anchorId.compareTo(afterAnchorId) > 0,
            )
            .toList()
          ..sort((first, second) => first.anchorId.compareTo(second.anchorId));
    return matches.take(limit).toList(growable: false);
  }

  Map<String, List<FaceAssignment>> _indexAssignments(String profileId) {
    final grouped = <String, List<FaceAssignment>>{};
    for (final assignment in assignments.values) {
      if (assignment.profileId != profileId) {
        continue;
      }
      grouped
          .putIfAbsent(assignment.personCollectionId, () => <FaceAssignment>[])
          .add(assignment);
    }
    return grouped;
  }

  @override
  Future<void> splitPerson({
    required String profileId,
    required String sourceCollectionId,
    required String newCollectionId,
    required String newName,
    required List<String> anchorIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    splitNewCollectionId = newCollectionId;
    splitAnchorIds = List<String>.of(anchorIds);
    for (final anchorId in anchorIds) {
      assignments[anchorId] = FaceAssignment(
        anchorId: anchorId,
        profileId: profileId,
        personCollectionId: newCollectionId,
        assignedAt: DateTime.utc(2026),
      );
    }
    _bump(sourceCollectionId);
    _bump(newCollectionId);
  }

  @override
  Future<void> rejectFaces({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAnchorId,
    List<String> directoryPaths = const <String>[],
  }) async {
    rejectedFaceRevisions = Map<String, String>.of(revisionsByAnchorId);
    var changed = false;
    for (final anchorId in revisionsByAnchorId.keys) {
      if (assignments[anchorId]?.personCollectionId == collectionId) {
        assignments.remove(anchorId);
        changed = true;
      }
    }
    if (changed) {
      _bump(collectionId);
    }
  }

  @override
  Future<void> moveFaceAnchorsToPerson({
    required String profileId,
    required String sourceCollectionId,
    required String targetCollectionId,
    required Map<String, String> revisionsByAnchorId,
    bool overrideDifferentPersonConflict = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    movedFaceRevisions = Map<String, String>.of(revisionsByAnchorId);
    movedTargetCollectionId = targetCollectionId;
    for (final entry in revisionsByAnchorId.entries) {
      assignments[entry.key] = FaceAssignment(
        anchorId: entry.key,
        profileId: profileId,
        personCollectionId: targetCollectionId,
        assignedAt: DateTime.utc(2026),
      );
    }
    _bump(sourceCollectionId);
    _bump(targetCollectionId);
  }
}

final class _PeopleActionCollectionsRepository
    extends FakeCollectionsRepository {
  _PeopleActionCollectionsRepository(this.person) {
    collections[person.id] = person;
  }

  final CollectionEntity person;

  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async => profileId == person.profileId && collectionId == person.id
      ? person
      : null;
}

final class _PeopleCollectionsRepository extends FakeCollectionsRepository {
  _PeopleCollectionsRepository(Iterable<CollectionEntity> people)
    : peopleById = <String, CollectionEntity>{
        for (final person in people) person.id: person,
      } {
    collections.addAll(peopleById);
  }

  final Map<String, CollectionEntity> peopleById;

  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async {
    final collection = peopleById[collectionId];
    return collection?.profileId == profileId ? collection : null;
  }
}
