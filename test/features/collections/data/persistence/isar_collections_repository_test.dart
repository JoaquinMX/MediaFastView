import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/data/analysis/subject_evidence_record.dart';
import 'package:media_fast_view/features/collections/data/grouping/isar_people_face_analysis_cache.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_face_analysis.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_transfer_journal_entry.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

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
    'manual saves are atomic, unique, profile-scoped and retain provenance',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-persistence-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final Isar isar = database.instance;
      await isar.writeTxn(() async {
        await isar.collection<TagCollection>().putAll(<TagCollection>[
          _tag('tag-profile-a', 'profile-a'),
          _tag('tag-profile-b', 'profile-b'),
        ]);
      });

      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final CollectionAsset selected = _asset(
        mediaId: 'media-1',
        path: '/library/one.mp4',
        revision: 'r1',
        type: MediaType.video,
        tagIds: const <String>['tag-profile-a', 'tag-profile-b'],
      );
      final CollectionEntity saved = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Road trip',
        assets: <CollectionAsset>[selected, selected],
        provenance: 'selection-dialog',
        videoTimestampMillisecondsByPath: const <String, int>{
          '/library/one.mp4': 1200,
        },
      );

      final CollectionMemberPage firstPage = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
      );
      expect(firstPage.totalCount, 1);
      expect(firstPage.members, hasLength(1));
      expect(firstPage.members.single.asset.tagIds, <String>['tag-profile-a']);
      expect(firstPage.members.single.contributions, hasLength(1));
      expect(
        firstPage.members.single.contributions.single.provenance,
        contains('"videoTimestampMs":1200'),
      );

      await expectLater(
        repository.renameCollection(
          profileId: 'profile-b',
          collectionId: saved.id,
          name: 'Foreign write',
        ),
        throwsStateError,
      );
      expect(
        await repository.getCollection(
          profileId: 'profile-b',
          collectionId: saved.id,
        ),
        isNull,
      );

      await expectLater(
        repository.saveManualCollection(
          profileId: 'profile-a',
          name: 'Must roll back',
          assets: <CollectionAsset>[
            selected,
            _asset(
              mediaId: 'bad-media',
              path: '/library/not-a-media-file.txt',
              revision: 'r1',
              type: MediaType.text,
            ),
          ],
          provenance: 'test-invalid-kind',
        ),
        throwsArgumentError,
      );
      final CollectionSummaryPage afterRollback = await repository
          .pageCollections(profileId: 'profile-a');
      expect(afterRollback.collections, hasLength(1));

      final CollectionEntity updated = await repository.saveManualCollection(
        profileId: 'profile-a',
        collectionId: saved.id,
        name: 'Updated trip',
        assets: <CollectionAsset>[
          _asset(mediaId: 'media-2', path: '/library/two.jpg', revision: 'r2'),
        ],
        provenance: 'second-selection',
      );
      expect(updated.name, 'Updated trip');
      final CollectionSummaryPage summary = await repository.pageCollections(
        profileId: 'profile-a',
      );
      expect(summary.collections.single.memberCount, 2);
      expect(summary.collections.single.availableCount, 2);

      await repository.removeExplicitMember(
        profileId: 'profile-a',
        collectionId: saved.id,
        assetId: firstPage.members.single.asset.assetId,
      );
      expect(
        await repository.getMember(
          profileId: 'profile-a',
          collectionId: saved.id,
          assetId: firstPage.members.single.asset.assetId,
        ),
        isNull,
      );
      final CollectionMemberPage remainingMembers = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
      );
      await repository.removeMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
        revisionsByAssetId: <String, String>{
          for (final member in remainingMembers.members)
            member.asset.assetId: member.asset.revision,
        },
      );
      expect(
        (await repository.getMembers(
          profileId: 'profile-a',
          collectionId: saved.id,
        )).totalCount,
        0,
      );
      expect(
        await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.photoRemoved,
        ),
        hasLength(remainingMembers.members.length),
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'paged manual saves persist bounded pages and roll back a later failure',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-paged-save-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final Isar isar = database.instance;
      final DateTime lastModified = DateTime.utc(2026, 1, 1);
      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().put(
          DirectoryCollection(
            directoryId: 'root-a',
            path: '/library',
            name: 'Library',
            tagIds: <String>[],
            profileIds: <String>['profile-a'],
            lastModified: lastModified,
          ),
        );
        await isar.collection<MediaCollection>().putAll(<MediaCollection>[
          for (final entry in <(String, String)>[
            ('paged-one', '/library/one.mp4'),
            ('paged-two', '/library/two.mp4'),
          ])
            MediaCollection(
              mediaId: entry.$1,
              path: entry.$2,
              name: entry.$2.split('/').last,
              type: MediaType.video,
              size: 1024,
              lastModified: lastModified,
              tagIds: <String>[],
              directoryId: 'root-a',
            ),
        ]);
      });

      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      CollectionAsset catalogAsset(String mediaId, String path) =>
          CollectionAsset(
            mediaId: mediaId,
            path: path,
            revision: collectionAssetRevision(
              size: 1024,
              lastModified: lastModified,
            ),
            type: MediaType.video,
            size: 1024,
            lastModified: lastModified,
            directoryId: 'root-a',
          );
      final CollectionAsset first = catalogAsset(
        'paged-one',
        '/library/one.mp4',
      );
      final CollectionAsset second = catalogAsset(
        'paged-two',
        '/library/two.mp4',
      );
      final CollectionEntity saved = await repository.saveManualCollectionPages(
        profileId: 'profile-a',
        name: 'Paged videos',
        pages: Stream<ManualCollectionSavePage>.fromIterable(
          <ManualCollectionSavePage>[
            ManualCollectionSavePage(
              assets: <CollectionAsset>[first],
              videoTimestampMillisecondsByPath: <String, int>{first.path: 1200},
            ),
            ManualCollectionSavePage(
              assets: <CollectionAsset>[second],
              videoTimestampMillisecondsByPath: <String, int>{
                second.path: 8000,
              },
            ),
          ],
        ),
        expectedAssetCount: 2,
        provenance: 'paged-selection',
        isSnapshotCurrent: () => true,
      );
      final CollectionMemberPage members = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: saved.id,
      );
      expect(members.totalCount, 2);
      expect(
        members.members
            .map((member) => member.contributions.single.provenance)
            .join(' '),
        allOf(
          contains('"videoTimestampMs":1200'),
          contains('"videoTimestampMs":8000'),
        ),
      );

      final CollectionAsset unsupported = _asset(
        mediaId: 'unsupported',
        path: '/library/not-a-video.txt',
        revision: 'unused',
        type: MediaType.text,
      );
      await expectLater(
        repository.saveManualCollectionPages(
          profileId: 'profile-a',
          name: 'Must roll back',
          pages: Stream<ManualCollectionSavePage>.fromIterable(
            <ManualCollectionSavePage>[
              ManualCollectionSavePage(assets: <CollectionAsset>[first]),
              ManualCollectionSavePage(assets: <CollectionAsset>[unsupported]),
            ],
          ),
          expectedAssetCount: 2,
          provenance: 'later-page-failure',
          isSnapshotCurrent: () => true,
        ),
        throwsArgumentError,
      );
      final CollectionSummaryPage collections = await repository
          .pageCollections(profileId: 'profile-a');
      expect(collections.collections, hasLength(1));
      expect(collections.collections.single.collection.id, saved.id);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'subject confirmation pages evidence and rolls back partial writes',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-subject-confirm-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final List<CollectionAsset> assets = <CollectionAsset>[
        for (var index = 0; index < 260; index += 1)
          _asset(
            mediaId: 'subject-$index',
            path: '/library/subject-$index.jpg',
            revision: 'r-$index',
          ),
      ];
      final CollectionEntity manual = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Source assets',
        assets: assets,
        provenance: 'test-seed',
      );
      final List<CollectionAssetRef> references = <CollectionAssetRef>[];
      String? cursor;
      do {
        final page = await repository.getMembers(
          profileId: 'profile-a',
          collectionId: manual.id,
          afterAssetId: cursor,
          limit: 100,
        );
        references.addAll(page.members.map((member) => member.asset));
        cursor = page.nextCursor;
      } while (cursor != null);
      expect(references, hasLength(260));

      await database.instance.writeTxn(() async {
        await database.instance
            .collection<SubjectEvidenceRecord>()
            .putAll(<SubjectEvidenceRecord>[
              for (var index = 0; index < references.length; index += 1)
                SubjectEvidenceRecord(
                  evidenceId: 'evidence-$index',
                  profileId: 'profile-a',
                  assetId: references[index].assetId,
                  assetEvidenceKey: 'asset-evidence-$index',
                  scopeLabelKey: 'scope-label-cat',
                  mediaId: references[index].mediaId,
                  revision: references[index].revision,
                  recipe: 'vision-recipe',
                  rootScopeKey: 'scope-a',
                  visionLabel: 'cat',
                  confidence: 0.75,
                  isStrong: true,
                  isPossible: true,
                  updatedAt: DateTime.utc(2026, 1, 1),
                ),
            ]);
      });

      await repository.confirmSubjectSuggestionFromEvidence(
        profileId: 'profile-a',
        collectionId: 'subject-complete',
        name: 'Cats',
        rule: const SubjectCollectionRule(
          visionLabel: 'cat',
          strongConfidence: 0.5,
          possibleConfidence: 0.2,
          minimumStrongFiles: 3,
        ),
        recipe: 'vision-recipe',
        rootScopeKey: 'scope-a',
      );
      final CollectionMemberPage confirmed = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: 'subject-complete',
        limit: 100,
      );
      expect(confirmed.totalCount, 260);
      expect(confirmed.members, hasLength(100));
      expect(confirmed.hasMore, isTrue);

      await expectLater(
        repository.confirmSubjectSuggestionFromEvidence(
          profileId: 'profile-a',
          collectionId: 'subject-too-small',
          name: 'Not enough',
          rule: const SubjectCollectionRule(
            visionLabel: 'cat',
            strongConfidence: 0.5,
            possibleConfidence: 0.2,
            minimumStrongFiles: 500,
          ),
          recipe: 'vision-recipe',
          rootScopeKey: 'scope-a',
        ),
        throwsStateError,
      );
      expect(
        await repository.getCollection(
          profileId: 'profile-a',
          collectionId: 'subject-too-small',
        ),
        isNull,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'saved subject pending counts follow current per-file review rows',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-subject-candidates-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      const rule = SubjectCollectionRule(
        visionLabel: 'cat',
        strongConfidence: 0.75,
        possibleConfidence: 0.20,
        minimumStrongFiles: 1,
      );
      await repository.confirmSubjectSuggestion(
        profileId: 'profile-a',
        collectionId: 'cats',
        name: 'Cats',
        rule: rule,
        assets: <CollectionAsset>[
          for (var index = 0; index < 3; index += 1)
            _asset(
              mediaId: 'confirmed-$index',
              path: '/library/confirmed-$index.jpg',
              revision: 'r1',
            ),
        ],
        recipe: 'vision-v1',
      );
      final CollectionEntity collection = (await repository.getCollection(
        profileId: 'profile-a',
        collectionId: 'cats',
      ))!;
      final references = <CollectionAssetRef>[];
      for (var index = 0; index < 2; index += 1) {
        references.add(
          await repository.ensureAsset(
            profileId: 'profile-a',
            asset: _asset(
              mediaId: 'pending-$index',
              path: '/library/pending-$index.jpg',
              revision: 'r2',
            ),
          ),
        );
      }
      await database.instance.writeTxn(() async {
        await database.instance
            .collection<SubjectEvidenceRecord>()
            .putAll(<SubjectEvidenceRecord>[
              for (var index = 0; index < references.length; index += 1)
                SubjectEvidenceRecord(
                  evidenceId: 'candidate-evidence-$index',
                  profileId: 'profile-a',
                  assetId: references[index].assetId,
                  assetEvidenceKey: 'candidate-asset-key-$index',
                  scopeLabelKey: 'candidate-scope-label-$index',
                  mediaId: references[index].mediaId,
                  revision: references[index].revision,
                  recipe: 'vision-v1',
                  rootScopeKey: 'roots-a',
                  visionLabel: 'cat',
                  confidence: index == 0 ? 0.90 : 0.40,
                  isStrong: index == 0,
                  isPossible: true,
                  updatedAt: DateTime.utc(2026, 1, 3),
                ),
            ]);
      });
      for (var index = 0; index < references.length; index += 1) {
        final reference = references[index];
        await repository.reconcileSubjectCandidatesForAsset(
          evidence: SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: reference.assetId,
            mediaId: reference.mediaId,
            revision: reference.revision,
            recipe: 'vision-v1',
            rootScopeKey: 'roots-a',
            labels: <SubjectLabelEvidence>[
              SubjectLabelEvidence(
                visionLabel: 'cat',
                confidence: index == 0 ? 0.90 : 0.40,
              ),
            ],
            updatedAt: DateTime.utc(2026, 1, 3),
          ),
        );
      }

      CollectionSummary summary = (await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.subject,
      )).collections.single;
      expect(summary.memberCount, 3);
      expect(summary.pendingCount, 2);

      await repository.confirmSubjectCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: 'vision-v1',
        rootScopeKey: 'roots-a',
        visionLabel: 'cat',
        candidates: <SubjectEvidenceSelection>[
          SubjectEvidenceSelection(
            assetId: references.first.assetId,
            revision: references.first.revision,
            confidence: 0.90,
          ),
        ],
      );
      summary = (await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.subject,
      )).collections.single;
      expect(summary.memberCount, 4);
      expect(summary.pendingCount, 1);

      await repository.rejectSubjectCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        visionLabel: 'cat',
        revisionsByAssetId: <String, String>{
          references.last.assetId: references.last.revision,
        },
      );
      summary = (await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.subject,
      )).collections.single;
      expect(summary.pendingCount, 0);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'subject candidate cleanup scopes recipe and root and remains paged',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-subject-candidate-cleanup-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final List<CollectionProjectionRecord> candidates =
          <CollectionProjectionRecord>[
            for (var index = 0; index < 1024; index += 1)
              CollectionProjectionRecord(
                projectionId: 'candidate-profile-a-$index',
                profileId: 'profile-a',
                kind: CollectionProjectionKind.collectionCandidate,
                key: 'candidate-key-a-$index',
                recipe: index.isEven ? 'recipe-a' : 'recipe-b',
                payload: jsonEncode(<String, Object>{
                  'rootScopeKey': (index ~/ 2).isEven ? 'scope-a' : 'scope-b',
                }),
                assetId: 'asset-shared',
                collectionId: 'subject-a-$index',
                revision: 'r1',
                updatedAt: DateTime.utc(
                  2026,
                  1,
                  1,
                ).add(Duration(seconds: index)),
              ),
            CollectionProjectionRecord(
              projectionId: 'candidate-profile-b',
              profileId: 'profile-b',
              kind: CollectionProjectionKind.collectionCandidate,
              key: 'candidate-key-profile-b',
              recipe: 'recipe-a',
              payload: jsonEncode(<String, Object>{'rootScopeKey': 'scope-a'}),
              assetId: 'asset-shared',
              collectionId: 'subject-profile-b',
              revision: 'r1',
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          ];
      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionProjectionRecord>().putAll(
          candidates,
        );
      });

      await repository.removeSubjectCandidatesForAsset(
        profileId: 'profile-a',
        assetId: 'asset-shared',
        recipe: 'recipe-a',
        rootScopeKey: 'scope-a',
      );

      final scopedRows = await database.instance
          .collection<CollectionProjectionRecord>()
          .where()
          .findAll();
      final scopedProfileA = scopedRows
          .where((row) => row.profileId == 'profile-a')
          .toList(growable: false);
      expect(scopedProfileA, hasLength(768));
      expect(
        scopedProfileA.where((row) {
          final payload = jsonDecode(row.payload) as Map<String, dynamic>;
          return row.recipe == 'recipe-a' &&
              payload['rootScopeKey'] == 'scope-a';
        }),
        isEmpty,
      );
      expect(
        scopedRows.singleWhere((row) => row.profileId == 'profile-b').recipe,
        'recipe-a',
      );

      await repository.removeSubjectCandidatesForAsset(
        profileId: 'profile-a',
        assetId: 'asset-shared',
      );

      final remainingRows = await database.instance
          .collection<CollectionProjectionRecord>()
          .where()
          .findAll();
      expect(remainingRows, hasLength(1));
      expect(remainingRows.single.profileId, 'profile-b');
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'People pending counts deduplicate a photo and prune assigned faces',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-people-proposals-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final CollectionAssetRef asset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'people-photo',
          path: '/library/people-photo.jpg',
          revision: 'r1',
        ),
      );
      final CollectionEntity person = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Alex',
        kind: CollectionKind.person,
      );
      final List<FaceAnchor> anchors = await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: asset.assetId,
        mediaId: asset.mediaId,
        path: asset.path,
        revision: asset.revision,
        modelVersion: 'model-1',
        detectedAnchors: <FaceAnchor>[
          _face(
            id: 'alex-face-one',
            assetId: asset.assetId,
            mediaId: asset.mediaId,
            path: asset.path,
            revision: asset.revision,
            left: 0.1,
            top: 0.2,
          ),
          _face(
            id: 'alex-face-two',
            assetId: asset.assetId,
            mediaId: asset.mediaId,
            path: asset.path,
            revision: asset.revision,
            left: 0.6,
            top: 0.2,
          ),
        ],
      );
      for (final anchor in anchors) {
        await repository.upsertProjection(
          CollectionProjection(
            id: 'proposal-${anchor.id}',
            profileId: 'profile-a',
            kind: CollectionProjectionKind.personSuggestion,
            key: 'proposal-${anchor.id}',
            recipe: 'people-v1',
            payload: jsonEncode(<String, Object?>{
              'kind': 'namedPersonMatch',
              'anchorId': anchor.id,
              'assetId': asset.assetId,
              'revision': asset.revision,
              'mediaId': asset.mediaId,
            }),
            assetId: asset.assetId,
            revision: asset.revision,
            collectionId: person.id,
            updatedAt: DateTime.utc(2026, 1, 3),
          ),
        );
      }

      CollectionSummary summary = (await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.person,
      )).collections.single;
      expect(summary.pendingCount, 1);
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: person.name,
        anchors: <FaceAnchor>[anchors.first],
      );
      summary = (await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.person,
      )).collections.single;
      expect(summary.pendingCount, 1);
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: person.name,
        anchors: <FaceAnchor>[anchors.last],
      );
      summary = (await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.person,
      )).collections.single;
      expect(summary.pendingCount, 0);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'People summary scans bounded per-photo proposal pages',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-people-summary-bounded-',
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
      final CollectionAssetRef firstAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'many-face-photo',
          path: '/library/many-face-photo.jpg',
          revision: 'current-r1',
        ),
      );
      final CollectionAssetRef secondAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'next-photo',
          path: '/library/next-photo.jpg',
          revision: 'current-r2',
        ),
      );
      final List<FaceAnchor> firstAnchors = await repository
          .reconcileFaceAnchors(
            profileId: 'profile-a',
            assetId: firstAsset.assetId,
            mediaId: firstAsset.mediaId,
            path: firstAsset.path,
            revision: firstAsset.revision,
            modelVersion: 'model-1',
            detectedAnchors: <FaceAnchor>[
              _face(
                id: 'late-valid-anchor',
                assetId: firstAsset.assetId,
                mediaId: firstAsset.mediaId,
                path: firstAsset.path,
                revision: firstAsset.revision,
                left: 0.1,
                top: 0.1,
              ),
            ],
          );
      final List<FaceAnchor> secondAnchors = await repository
          .reconcileFaceAnchors(
            profileId: 'profile-a',
            assetId: secondAsset.assetId,
            mediaId: secondAsset.mediaId,
            path: secondAsset.path,
            revision: secondAsset.revision,
            modelVersion: 'model-1',
            detectedAnchors: <FaceAnchor>[
              _face(
                id: 'next-photo-anchor',
                assetId: secondAsset.assetId,
                mediaId: secondAsset.mediaId,
                path: secondAsset.path,
                revision: secondAsset.revision,
                left: 0.2,
                top: 0.2,
              ),
            ],
          );

      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionProjectionRecord>().putAll(
          <CollectionProjectionRecord>[
            for (var index = 0; index < 260; index += 1)
              CollectionProjectionRecord(
                projectionId:
                    'proposal-stale-${index.toString().padLeft(3, '0')}',
                profileId: 'profile-a',
                kind: CollectionProjectionKind.personSuggestion,
                key: 'stale-$index',
                recipe: 'people-v1',
                payload: '{}',
                assetId: firstAsset.assetId,
                revision: 'old-revision',
                collectionId: person.id,
                updatedAt: DateTime.utc(2026, 1, 4),
              ),
            CollectionProjectionRecord(
              projectionId: 'proposal-stale-z-malformed',
              profileId: 'profile-a',
              kind: CollectionProjectionKind.personSuggestion,
              key: 'malformed',
              recipe: 'people-v1',
              payload: '{malformed json',
              assetId: firstAsset.assetId,
              revision: firstAsset.revision,
              collectionId: person.id,
              updatedAt: DateTime.utc(2026, 1, 4),
            ),
            CollectionProjectionRecord(
              projectionId: 'proposal-valid-first',
              profileId: 'profile-a',
              kind: CollectionProjectionKind.personSuggestion,
              key: 'valid-first',
              recipe: 'people-v1',
              payload: jsonEncode(<String, Object?>{
                'kind': 'namedPersonMatch',
                'anchorId': firstAnchors.single.id,
                'assetId': firstAsset.assetId,
                'revision': firstAsset.revision,
              }),
              assetId: firstAsset.assetId,
              revision: firstAsset.revision,
              collectionId: person.id,
              updatedAt: DateTime.utc(2026, 1, 4),
            ),
            CollectionProjectionRecord(
              projectionId: 'proposal-valid-second',
              profileId: 'profile-a',
              kind: CollectionProjectionKind.personSuggestion,
              key: 'valid-second',
              recipe: 'people-v1',
              payload: jsonEncode(<String, Object?>{
                'kind': 'namedPersonMatch',
                'anchorId': secondAnchors.single.id,
                'assetId': secondAsset.assetId,
                'revision': secondAsset.revision,
              }),
              assetId: secondAsset.assetId,
              revision: secondAsset.revision,
              collectionId: person.id,
              updatedAt: DateTime.utc(2026, 1, 4),
            ),
          ],
        );
      });

      final CollectionSummary summary = (await repository.pageCollections(
        profileId: 'profile-a',
        kind: CollectionKind.person,
      )).collections.single;
      expect(summary.pendingCount, 2);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'filtered people summaries and assignments stay inside selected folders',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-filtered-people-summary-',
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
      final CollectionEntity hiddenPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Hidden Alex',
        kind: CollectionKind.person,
      );
      await repository.createCollection(
        profileId: 'profile-a',
        name: 'Empty Alex',
        kind: CollectionKind.person,
      );

      final CollectionAssetRef selectedConfirmedAsset = await repository
          .ensureAsset(
            profileId: 'profile-a',
            asset: _asset(
              mediaId: 'selected-confirmed',
              path: '/library/selected/sub/confirmed.jpg',
              revision: 'selected-confirmed-r1',
            ),
          );
      final CollectionAssetRef selectedPendingAsset = await repository
          .ensureAsset(
            profileId: 'profile-a',
            asset: _asset(
              mediaId: 'selected-pending',
              path: '/library/selected/pending.jpg',
              revision: 'selected-pending-r1',
            ),
          );
      final CollectionAssetRef otherConfirmedAsset = await repository
          .ensureAsset(
            profileId: 'profile-a',
            asset: _asset(
              mediaId: 'other-confirmed',
              path: '/library/other/confirmed.jpg',
              revision: 'other-confirmed-r1',
            ),
          );
      final CollectionAssetRef otherPendingAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'other-pending',
          path: '/library/other/pending.jpg',
          revision: 'other-pending-r1',
        ),
      );
      final CollectionAssetRef hiddenAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'hidden-only',
          path: '/library/other/hidden-person.jpg',
          revision: 'hidden-only-r1',
        ),
      );

      Future<FaceAnchor> addAnchor(
        CollectionAssetRef asset, {
        required String anchorId,
      }) async {
        final anchors = await repository.reconcileFaceAnchors(
          profileId: 'profile-a',
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          path: asset.path,
          revision: asset.revision,
          modelVersion: 'model-1',
          detectedAnchors: <FaceAnchor>[
            _face(
              id: anchorId,
              assetId: asset.assetId,
              mediaId: asset.mediaId,
              path: asset.path,
              revision: asset.revision,
              left: 0.1,
              top: 0.1,
            ),
          ],
        );
        return anchors.single;
      }

      final FaceAnchor selectedConfirmedAnchor = await addAnchor(
        selectedConfirmedAsset,
        anchorId: 'selected-confirmed-anchor',
      );
      final FaceAnchor selectedPendingAnchor = await addAnchor(
        selectedPendingAsset,
        anchorId: 'selected-pending-anchor',
      );
      final FaceAnchor otherConfirmedAnchor = await addAnchor(
        otherConfirmedAsset,
        anchorId: 'other-confirmed-anchor',
      );
      final FaceAnchor otherPendingAnchor = await addAnchor(
        otherPendingAsset,
        anchorId: 'other-pending-anchor',
      );
      final FaceAnchor hiddenAnchor = await addAnchor(
        hiddenAsset,
        anchorId: 'hidden-anchor',
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: person.name,
        anchors: <FaceAnchor>[selectedConfirmedAnchor, otherConfirmedAnchor],
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: hiddenPerson.id,
        name: hiddenPerson.name,
        anchors: <FaceAnchor>[hiddenAnchor],
      );
      await database.instance.writeTxn(() async {
        final record = await database.instance
            .collection<CollectionRecord>()
            .filter()
            .collectionIdEqualTo(person.id)
            .findFirst();
        record!
          ..coverAssetId = otherConfirmedAsset.assetId
          ..coverFaceAnchorId = otherConfirmedAnchor.id;
        await database.instance.collection<CollectionRecord>().put(record);
      });

      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionProjectionRecord>().putAll(
          <CollectionProjectionRecord>[
            for (final (asset, anchor, suffix)
                in <(CollectionAssetRef, FaceAnchor, String)>[
                  (selectedPendingAsset, selectedPendingAnchor, 'selected'),
                  (otherPendingAsset, otherPendingAnchor, 'other'),
                ])
              CollectionProjectionRecord(
                projectionId: 'pending-$suffix',
                profileId: 'profile-a',
                kind: CollectionProjectionKind.personSuggestion,
                key: 'pending-$suffix',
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

      final generationBefore = await repository.getPeopleOrganizationGeneration(
        profileId: 'profile-a',
      );
      final page = await repository.pagePeopleCollections(
        profileId: 'profile-a',
        directoryPaths: const <String>['/library/selected'],
      );
      final generationAfter = await repository.getPeopleOrganizationGeneration(
        profileId: 'profile-a',
      );
      expect(page.collections, hasLength(1));
      expect(page.collections.single.collection.id, person.id);
      expect(page.collections.single.memberCount, 1);
      expect(page.collections.single.availableCount, 1);
      expect(page.collections.single.pendingCount, 1);
      expect(
        page.collections.single.collection.coverAssetId,
        selectedConfirmedAsset.assetId,
      );
      expect(page.collections.single.collection.coverFaceAnchorId, isNull);
      expect(generationAfter, generationBefore);

      final assignments = await repository.pageFaceAssignments(
        profileId: 'profile-a',
        personCollectionId: person.id,
        limit: 10,
        directoryPaths: const <String>['/library/selected'],
      );
      expect(assignments.map((assignment) => assignment.anchorId), <String>[
        selectedConfirmedAnchor.id,
      ]);
      final persistedPerson = await repository.getCollection(
        profileId: 'profile-a',
        collectionId: person.id,
      );
      expect(persistedPerson?.coverAssetId, otherConfirmedAsset.assetId);
      expect(persistedPerson?.coverFaceAnchorId, otherConfirmedAnchor.id);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'filtered empty People pages advance their raw keyset cursor',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-filtered-empty-people-pages-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      await database.instance.writeTxn(() async {
        await database.instance
            .collection<CollectionRecord>()
            .putAll(<CollectionRecord>[
              for (var index = 0; index < 257; index++)
                CollectionRecord(
                  collectionId:
                      'hidden-person-${index.toString().padLeft(3, '0')}',
                  profileId: 'profile-a',
                  kind: CollectionKind.person,
                  name: 'Hidden person $index',
                  createdAt: DateTime.utc(2026),
                  updatedAt: DateTime.utc(2026),
                ),
            ]);
      });

      final firstPage = await repository.pagePeopleCollections(
        profileId: 'profile-a',
        directoryPaths: const <String>['/library/selected'],
      );
      expect(firstPage.collections, isEmpty);
      expect(firstPage.hasMore, isTrue);
      expect(firstPage.nextCursor, isNotNull);

      final secondPage = await repository.pagePeopleCollections(
        profileId: 'profile-a',
        afterCollectionId: firstPage.nextCursor,
        directoryPaths: const <String>['/library/selected'],
      );
      expect(secondPage.collections, isEmpty);
      expect(secondPage.hasMore, isFalse);
      expect(secondPage.nextCursor, isNull);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'same media id at a different path receives an independent asset identity',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-asset-identity-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );

      final CollectionAssetRef first = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'same-hash',
          path: '/library/first.jpg',
          revision: 'r1',
        ),
      );
      final CollectionAssetRef second = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'same-hash',
          path: '/library/copy.jpg',
          revision: 'r1',
        ),
      );
      final CollectionAssetRef reindexed = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'new-index-id',
          path: '/library/first.jpg',
          revision: 'r1',
        ),
      );

      expect(first.assetId, isNot(second.assetId));
      expect(reindexed.assetId, first.assetId);

      final CollectionEntity collection = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Copies',
        assets: <CollectionAsset>[
          _asset(
            mediaId: 'same-hash',
            path: '/library/first.jpg',
            revision: 'r1',
          ),
          _asset(
            mediaId: 'same-hash',
            path: '/library/copy.jpg',
            revision: 'r1',
          ),
        ],
        provenance: 'selection-dialog',
      );
      final CollectionMemberPage members = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: collection.id,
      );
      expect(members.totalCount, 2);
      expect(members.members, hasLength(2));
      expect(
        members.members.map((member) => member.asset.assetId).toSet(),
        <String>{first.assetId, second.assetId},
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'case-distinct paths remain distinct in collections and scoped pages',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-case-paths-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final CollectionEntity collection = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Case-distinct files',
        assets: <CollectionAsset>[
          _asset(
            mediaId: 'same-media-id',
            path: '/root/A.jpg',
            revision: 'upper-same-id',
          ),
          _asset(
            mediaId: 'same-media-id',
            path: '/root/a.jpg',
            revision: 'lower-same-id',
          ),
          _asset(
            mediaId: 'upper-media-id',
            path: '/root/B.jpg',
            revision: 'upper-distinct-id',
          ),
          _asset(
            mediaId: 'lower-media-id',
            path: '/root/b.jpg',
            revision: 'lower-distinct-id',
          ),
          _asset(
            mediaId: 'upper-child-id',
            path: '/root/A/child.jpg',
            revision: 'upper-child',
          ),
          _asset(
            mediaId: 'lower-child-id',
            path: '/root/a/child.jpg',
            revision: 'lower-child',
          ),
        ],
        provenance: 'case-identity-test',
      );

      final CollectionMemberPage members = await repository.getMembers(
        profileId: 'profile-a',
        collectionId: collection.id,
      );
      expect(members.totalCount, 6);
      expect(
        members.members.map((member) => member.asset.path).toSet(),
        <String>{
          '/root/A.jpg',
          '/root/a.jpg',
          '/root/B.jpg',
          '/root/b.jpg',
          '/root/A/child.jpg',
          '/root/a/child.jpg',
        },
      );
      final upperExact = await repository.pageAssetRefs(
        path: '/root/A.jpg',
        limit: 10,
      );
      expect(upperExact.references.map((reference) => reference.path), <String>[
        '/root/A.jpg',
      ]);
      final upperSubtree = await repository.pageAssetRefs(
        path: '/root/A',
        includeDescendants: true,
        limit: 10,
      );
      expect(
        upperSubtree.references.map((reference) => reference.path),
        <String>['/root/A/child.jpg'],
      );
      final lowerSubtree = await repository.pageAssetRefs(
        path: '/root/a',
        includeDescendants: true,
        limit: 10,
      );
      expect(
        lowerSubtree.references.map((reference) => reference.path),
        <String>['/root/a/child.jpg'],
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'member windows page both directions at middle and collection edges',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-member-window-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final collection = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Window test',
        assets: <CollectionAsset>[
          for (var index = 0; index < 320; index += 1)
            _asset(
              mediaId: 'window-$index',
              path: '/library/window-$index.jpg',
              revision: 'revision-$index',
            ),
        ],
        provenance: 'window-test',
      );

      final allAssetIds = <String>[];
      String? cursor;
      do {
        final page = await repository.getMembers(
          profileId: 'profile-a',
          collectionId: collection.id,
          afterAssetId: cursor,
          limit: 100,
        );
        allAssetIds.addAll(page.members.map((member) => member.asset.assetId));
        cursor = page.nextCursor;
      } while (cursor != null);
      expect(allAssetIds, hasLength(320));

      final middle = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: collection.id,
        anchorAssetId: allAssetIds[160],
        before: 100,
        after: 100,
      );
      expect(
        (
          middle.members.length,
          middle.anchorIndex,
          middle.hasEarlier,
          middle.hasLater,
        ),
        (201, 100, true, true),
      );
      expect(
        middle.members[middle.anchorIndex].asset.assetId,
        allAssetIds[160],
      );

      final first = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: collection.id,
        anchorAssetId: allAssetIds.first,
        before: 100,
        after: 100,
      );
      expect(first.members, hasLength(101));
      expect(first.anchorIndex, 0);
      expect(first.hasEarlier, isFalse);
      expect(first.hasLater, isTrue);

      final last = await repository.getMemberWindow(
        profileId: 'profile-a',
        collectionId: collection.id,
        anchorAssetId: allAssetIds.last,
        before: 100,
        after: 100,
      );
      expect(last.members, hasLength(101));
      expect(last.anchorIndex, 100);
      expect(last.hasEarlier, isTrue);
      expect(last.hasLater, isFalse);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'face anchors retain unique IoU identity and photo exclusions are revision scoped',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-people-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final IsarPeopleFaceAnalysisCache faceCache = IsarPeopleFaceAnalysisCache(
        database: database,
      );
      final CollectionAssetRef asset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'photo-1',
          path: '/people/one.jpg',
          revision: 'revision-1',
        ),
      );
      final person = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Alex',
        kind: CollectionKind.person,
      );
      final firstDetection = _face(
        id: 'detected-1',
        assetId: asset.assetId,
        mediaId: asset.mediaId,
        path: asset.path,
        revision: 'revision-1',
        left: 0.20,
        top: 0.20,
      );
      final first = await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: asset.assetId,
        mediaId: asset.mediaId,
        path: asset.path,
        revision: 'revision-1',
        modelVersion: 'model-1',
        detectedAnchors: <FaceAnchor>[firstDetection],
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: 'Alex',
        anchors: first,
      );
      await faceCache.put(
        PeopleFaceAnalysisProjection(
          profileId: 'profile-a',
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          path: asset.path,
          directoryId: asset.directoryId,
          revision: 'revision-1',
          modelVersion: 'model-1',
          recipe: 'people-recipe',
          sourceWidth: 1000,
          sourceHeight: 800,
          faces: <PeopleCachedFace>[
            PeopleCachedFace(
              anchor: first.single,
              descriptor: Float32List.fromList(List<double>.filled(128, 0.25)),
            ),
          ],
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      );

      final initialMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: person.id,
        assetId: asset.assetId,
      );
      expect(initialMember?.hasStaleDerivedEvidence, isFalse);
      await repository.updateAssetRefs(
        profileId: 'profile-a',
        references: <CollectionAssetRef>[
          _reference(
            asset,
            mediaId: 'photo-reindexed',
            path: '/people/moved.jpg',
            revision: 'revision-move',
          ),
        ],
      );
      final staleMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: person.id,
        assetId: asset.assetId,
      );
      expect(staleMember?.hasStaleDerivedEvidence, isTrue);
      expect(
        (await repository.getFaceAnchor(
          profileId: 'profile-a',
          anchorId: first.single.id,
        ))?.revision,
        'revision-1',
      );
      await repository.updateAssetRefs(
        profileId: 'profile-a',
        references: <CollectionAssetRef>[
          _reference(
            asset,
            mediaId: 'photo-reindexed-preserved',
            path: '/people/moved-preserved.jpg',
            revision: 'revision-preserved',
          ),
        ],
        preserveEvidence: true,
      );
      final preservedMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: person.id,
        assetId: asset.assetId,
      );
      expect(preservedMember?.hasStaleDerivedEvidence, isFalse);
      expect(
        preservedMember?.contributions.single.revision,
        'revision-preserved',
      );
      expect(
        (await repository.getFaceAnchor(
          profileId: 'profile-a',
          anchorId: first.single.id,
        ))?.path,
        '/people/moved-preserved.jpg',
      );
      final cachedAfterMove = await faceCache.get(
        profileId: 'profile-a',
        assetId: asset.assetId,
        revision: 'revision-preserved',
        modelVersion: 'model-1',
        recipe: 'people-recipe',
      );
      expect(cachedAfterMove?.mediaId, 'photo-reindexed-preserved');
      expect(cachedAfterMove?.path, '/people/moved-preserved.jpg');
      expect(
        cachedAfterMove?.faces.single.anchor.revision,
        'revision-preserved',
      );
      expect(cachedAfterMove?.faces.single.descriptor, hasLength(128));

      final secondDetection = _face(
        id: 'detected-2',
        assetId: asset.assetId,
        mediaId: 'photo-reindexed-preserved',
        path: '/people/moved-preserved.jpg',
        revision: 'revision-3',
        left: 0.205,
        top: 0.20,
        modelVersion: 'model-2',
      );
      final second = await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: asset.assetId,
        mediaId: 'photo-reindexed-preserved',
        path: '/people/moved-preserved.jpg',
        revision: 'revision-3',
        modelVersion: 'model-2',
        detectedAnchors: <FaceAnchor>[secondDetection],
      );
      expect(second.single.id, first.single.id);
      expect(second.single.revision, 'revision-3');
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: first.single.id,
        ))?.personCollectionId,
        person.id,
      );

      await repository.removePhotoFromPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        assetId: asset.assetId,
        revision: 'revision-3',
      );
      expect(
        (await repository.getMembers(
          profileId: 'profile-a',
          collectionId: person.id,
        )).totalCount,
        0,
      );
      final decisions = await repository.getDecisions(
        profileId: 'profile-a',
        kind: CollectionDecisionKind.photoRemoved,
      );
      expect(decisions.single.revision, 'revision-3');
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'subject review confirms selected evidence atomically and preserves cover',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-subject-review-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final CollectionEntity collection = await repository.createCollection(
        profileId: 'profile-a',
        name: 'My cats',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(
          visionLabel: 'cat',
          minimumStrongFiles: 1,
        ),
      );
      final cover = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'cover',
          path: '/library/cover.jpg',
          revision: 'cover-rev',
        ),
      );
      final first = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'cat-1',
          path: '/library/cat-1.jpg',
          revision: 'r1',
        ),
      );
      final second = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'cat-2',
          path: '/library/cat-2.jpg',
          revision: 'r2',
        ),
      );
      final third = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'cat-3',
          path: '/library/cat-3.jpg',
          revision: 'r3',
        ),
      );
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: collection.id,
        assetId: cover.assetId,
      );
      await database.instance.writeTxn(() async {
        await database.instance.collection<SubjectEvidenceRecord>().putAll(
          <SubjectEvidenceRecord>[
            for (final (index, asset, confidence)
                in <(int, CollectionAssetRef, double)>[
                  (0, first, 0.8),
                  (1, second, 0.4),
                  (2, third, 0.2),
                ])
              SubjectEvidenceRecord(
                evidenceId: 'review-$index',
                profileId: 'profile-a',
                assetId: asset.assetId,
                assetEvidenceKey: 'review-evidence-$index',
                scopeLabelKey: 'review-scope-label',
                mediaId: asset.mediaId,
                revision: asset.revision,
                recipe: 'vision-recipe',
                rootScopeKey: 'scope-a',
                visionLabel: 'cat',
                confidence: confidence,
                isStrong: confidence >= 0.5,
                isPossible: confidence >= 0.2,
                bestVideoTimestampMs: index == 1 ? 1200 : null,
                updatedAt: DateTime.utc(2026, 1, 1),
              ),
          ],
        );
      });

      await expectLater(
        repository.confirmSubjectCandidates(
          profileId: 'profile-a',
          collectionId: collection.id,
          recipe: 'vision-recipe',
          rootScopeKey: 'scope-a',
          visionLabel: 'cat',
          candidates: <SubjectEvidenceSelection>[
            SubjectEvidenceSelection(
              assetId: first.assetId,
              revision: 'r1',
              confidence: 0.8,
            ),
            SubjectEvidenceSelection(
              assetId: second.assetId,
              revision: 'stale-r2',
              confidence: 0.4,
            ),
          ],
        ),
        throwsStateError,
      );
      expect(
        (await repository.getMembers(
          profileId: 'profile-a',
          collectionId: collection.id,
        )).totalCount,
        0,
      );

      await repository.confirmSubjectCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        recipe: 'vision-recipe',
        rootScopeKey: 'scope-a',
        visionLabel: 'cat',
        candidates: <SubjectEvidenceSelection>[
          SubjectEvidenceSelection(
            assetId: first.assetId,
            revision: 'r1',
            confidence: 0.8,
          ),
          SubjectEvidenceSelection(
            assetId: second.assetId,
            revision: 'r2',
            confidence: 0.4,
            bestVideoTimestampMs: 1200,
          ),
        ],
      );
      final CollectionEntity? saved = await repository.getCollection(
        profileId: 'profile-a',
        collectionId: collection.id,
      );
      expect(saved?.name, 'My cats');
      expect(saved?.coverAssetId, cover.assetId);
      expect(saved?.subjectRule?.visionLabel, 'cat');
      expect(
        (await repository.getMembers(
          profileId: 'profile-a',
          collectionId: collection.id,
        )).totalCount,
        2,
      );
      final confirmedSecond = await repository.getMember(
        profileId: 'profile-a',
        collectionId: collection.id,
        assetId: second.assetId,
      );
      expect(
        confirmedSecond?.contributions.single.provenance,
        contains('"bestVideoTimestampMs":1200'),
      );

      await repository.rejectSubjectCandidates(
        profileId: 'profile-a',
        collectionId: collection.id,
        visionLabel: 'cat',
        revisionsByAssetId: <String, String>{third.assetId: 'r3'},
      );
      expect(
        await repository.getRejectedSubjectAssetIds(
          profileId: 'profile-a',
          collectionId: collection.id,
          revisionsByAssetId: <String, String>{
            third.assetId: 'r3',
            first.assetId: 'r1',
            second.assetId: 'r2',
          },
        ),
        <String>{third.assetId},
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'people organization generations track assignments, anchor changes and tombstones',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-people-generation-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final asset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'generation-photo',
          path: '/people/generation.jpg',
          revision: 'r1',
        ),
      );
      final firstPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Person A',
        kind: CollectionKind.person,
      );
      final secondPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Person B',
        kind: CollectionKind.person,
      );
      final firstAnchor = (await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: asset.assetId,
        mediaId: asset.mediaId,
        path: asset.path,
        revision: asset.revision,
        modelVersion: 'model-1',
        detectedAnchors: <FaceAnchor>[
          _face(
            id: 'detected-v1',
            assetId: asset.assetId,
            mediaId: asset.mediaId,
            path: asset.path,
            revision: asset.revision,
            left: 0.1,
            top: 0.1,
          ),
        ],
      )).single;

      expect(
        await repository.getPeopleOrganizationGeneration(
          profileId: 'profile-a',
        ),
        0,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        name: firstPerson.name,
        anchors: <FaceAnchor>[firstAnchor],
      );
      var firstGeneration = await repository.getPeopleOrganizationGeneration(
        profileId: 'profile-a',
      );
      expect(firstGeneration, 1);

      final currentAsset = _reference(
        asset,
        mediaId: 'generation-photo-relocated',
        path: '/people/generation-relocated.jpg',
        revision: asset.revision,
      );
      await repository.updateAssetRefs(
        profileId: 'profile-a',
        references: <CollectionAssetRef>[currentAsset],
      );
      firstGeneration = await repository.getPeopleOrganizationGeneration(
        profileId: 'profile-a',
      );
      expect(firstGeneration, 2);

      final reanalyzedAnchor = (await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: currentAsset.assetId,
        mediaId: currentAsset.mediaId,
        path: currentAsset.path,
        revision: currentAsset.revision,
        modelVersion: 'model-2',
        detectedAnchors: <FaceAnchor>[
          _face(
            id: 'detected-v2',
            assetId: currentAsset.assetId,
            mediaId: currentAsset.mediaId,
            path: currentAsset.path,
            revision: currentAsset.revision,
            modelVersion: 'model-2',
            left: 0.11,
            top: 0.1,
          ),
        ],
      )).single;
      expect(reanalyzedAnchor.id, firstAnchor.id);
      expect(
        await repository.getPeopleOrganizationGeneration(
          profileId: 'profile-a',
        ),
        firstGeneration + 1,
      );

      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: secondPerson.id,
        name: secondPerson.name,
        anchors: <FaceAnchor>[reanalyzedAnchor],
      );
      await repository.markAssetUnavailable(
        profileId: 'profile-a',
        assetId: currentAsset.assetId,
        reason: CollectionAssetAvailability.accessDenied,
      );
      await repository.updateAssetRefs(
        profileId: 'profile-a',
        references: <CollectionAssetRef>[currentAsset],
      );
      expect(
        await repository.getPeopleOrganizationGeneration(
          profileId: 'profile-a',
        ),
        6,
      );
      expect(
        await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: firstAnchor.id,
        ),
        isNotNull,
      );
      await repository.removePersonPhotos(
        profileId: 'profile-a',
        collectionId: secondPerson.id,
        revisionsByAssetId: <String, String>{
          currentAsset.assetId: currentAsset.revision,
        },
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: secondPerson.id,
        name: secondPerson.name,
        anchors: <FaceAnchor>[reanalyzedAnchor],
      );
      await repository.deleteCollection(
        profileId: 'profile-a',
        collectionId: secondPerson.id,
      );
      expect(
        await repository.getPeopleOrganizationGeneration(
          profileId: 'profile-a',
        ),
        9,
      );

      final firstPage = await repository.pagePeopleOrganizationGenerations(
        profileId: 'profile-a',
        limit: 1,
      );
      expect(firstPage.generations, hasLength(1));
      expect(firstPage.hasMore, isTrue);
      final generations = <String, int>{...firstPage.generations};
      final deletedPersonIds = <String>{
        ...firstPage.deletedPersonCollectionIds,
      };
      var cursor = firstPage.nextCursor;
      while (cursor != null) {
        final page = await repository.pagePeopleOrganizationGenerations(
          profileId: 'profile-a',
          afterPersonCollectionId: cursor,
          limit: 1,
        );
        generations.addAll(page.generations);
        deletedPersonIds.addAll(page.deletedPersonCollectionIds);
        expect(page.generations, hasLength(1));
        cursor = page.nextCursor;
      }
      expect(generations[firstPerson.id], 4);
      expect(generations[secondPerson.id], 6);
      expect(deletedPersonIds, <String>{secondPerson.id});
      expect(
        await repository.getPeopleOrganizationGeneration(
          profileId: 'profile-b',
        ),
        0,
      );
      expect(
        (await repository.pagePeopleOrganizationGenerations(
          profileId: 'profile-b',
        )).generations,
        isEmpty,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'filtered People transactions recheck current paths and preserve relocated anchors',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-filtered-person-commit-guard-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final sourcePerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Source person',
        kind: CollectionKind.person,
      );
      final targetPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Target person',
        kind: CollectionKind.person,
      );

      final refs = <String, CollectionAssetRef>{
        for (final name in <String>[
          'confirm',
          'reject',
          'move',
          'split',
          'inside',
        ])
          name: await repository.ensureAsset(
            profileId: 'profile-a',
            asset: _asset(
              mediaId: '$name-media',
              path: '/library/selected/$name.jpg',
              revision: '$name-r1',
            ),
          ),
      };
      Future<FaceAnchor> addAnchor(
        String name, {
        required String anchorId,
      }) async {
        final asset = refs[name]!;
        final anchors = await repository.reconcileFaceAnchors(
          profileId: 'profile-a',
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          path: asset.path,
          revision: asset.revision,
          modelVersion: 'model-1',
          detectedAnchors: <FaceAnchor>[
            _face(
              id: anchorId,
              assetId: asset.assetId,
              mediaId: asset.mediaId,
              path: asset.path,
              revision: asset.revision,
              left: 0.15,
              top: 0.2,
            ),
          ],
        );
        return anchors.single;
      }

      final confirmAnchor = await addAnchor(
        'confirm',
        anchorId: 'commit-confirm-anchor',
      );
      final rejectAnchor = await addAnchor(
        'reject',
        anchorId: 'commit-reject-anchor',
      );
      final moveAnchor = await addAnchor(
        'move',
        anchorId: 'commit-move-anchor',
      );
      final splitAnchor = await addAnchor(
        'split',
        anchorId: 'commit-split-anchor',
      );
      final insideAnchor = await addAnchor(
        'inside',
        anchorId: 'commit-inside-anchor',
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: sourcePerson.id,
        name: sourcePerson.name,
        anchors: <FaceAnchor>[rejectAnchor, moveAnchor, splitAnchor],
      );

      final movedRefs = <String, CollectionAssetRef>{
        'confirm': _reference(
          refs['confirm']!,
          mediaId: refs['confirm']!.mediaId,
          path: '/library/other/confirm.jpg',
          revision: refs['confirm']!.revision,
        ),
        'reject': _reference(
          refs['reject']!,
          mediaId: refs['reject']!.mediaId,
          path: '/library/other/reject.jpg',
          revision: refs['reject']!.revision,
        ),
        'move': _reference(
          refs['move']!,
          mediaId: refs['move']!.mediaId,
          path: '/library/other/move.jpg',
          revision: refs['move']!.revision,
        ),
        'split': _reference(
          refs['split']!,
          mediaId: refs['split']!.mediaId,
          path: '/library/other/split.jpg',
          revision: refs['split']!.revision,
        ),
        'inside': _reference(
          refs['inside']!,
          mediaId: 'inside-media-relocated',
          path: '/library/selected/renamed/inside.jpg',
          revision: refs['inside']!.revision,
        ),
      };
      await repository.updateAssetRefs(
        profileId: 'profile-a',
        references: movedRefs.values.toList(growable: false),
      );

      const selectedDirectory = <String>['/library/selected'];
      const rejectedConfirmId = 'filtered-confirm-must-not-exist';
      await expectLater(
        repository.confirmPerson(
          profileId: 'profile-a',
          collectionId: rejectedConfirmId,
          name: 'Rejected confirmation',
          anchors: <FaceAnchor>[confirmAnchor],
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      expect(
        await repository.getCollection(
          profileId: 'profile-a',
          collectionId: rejectedConfirmId,
        ),
        isNull,
      );
      expect(
        await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: confirmAnchor.id,
        ),
        isNull,
      );
      final unchangedConfirmAnchor = await repository.getFaceAnchor(
        profileId: 'profile-a',
        anchorId: confirmAnchor.id,
      );
      expect(unchangedConfirmAnchor?.path, movedRefs['confirm']!.path);
      expect(unchangedConfirmAnchor?.mediaId, movedRefs['confirm']!.mediaId);
      expect(
        await database.instance
            .collection<CollectionContributionRecord>()
            .filter()
            .profileIdEqualTo('profile-a')
            .and()
            .collectionIdEqualTo(rejectedConfirmId)
            .count(),
        0,
      );

      await expectLater(
        repository.rejectFaces(
          profileId: 'profile-a',
          collectionId: sourcePerson.id,
          revisionsByAnchorId: <String, String>{
            rejectAnchor.id: rejectAnchor.revision,
          },
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: rejectAnchor.id,
        ))?.personCollectionId,
        sourcePerson.id,
      );

      await expectLater(
        repository.moveFaceAnchorsToPerson(
          profileId: 'profile-a',
          sourceCollectionId: sourcePerson.id,
          targetCollectionId: targetPerson.id,
          revisionsByAnchorId: <String, String>{
            moveAnchor.id: moveAnchor.revision,
          },
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: moveAnchor.id,
        ))?.personCollectionId,
        sourcePerson.id,
      );

      await expectLater(
        repository.splitPerson(
          profileId: 'profile-a',
          sourceCollectionId: sourcePerson.id,
          newCollectionId: 'filtered-split-must-not-exist',
          newName: 'Rejected split',
          anchorIds: <String>[splitAnchor.id],
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      expect(
        await repository.getCollection(
          profileId: 'profile-a',
          collectionId: 'filtered-split-must-not-exist',
        ),
        isNull,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: splitAnchor.id,
        ))?.personCollectionId,
        sourcePerson.id,
      );

      final relocatedPersonId = 'filtered-confirm-within-selection';
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: relocatedPersonId,
        name: 'Relocated in selection',
        anchors: <FaceAnchor>[insideAnchor],
        directoryPaths: selectedDirectory,
      );
      final relocatedAnchor = await repository.getFaceAnchor(
        profileId: 'profile-a',
        anchorId: insideAnchor.id,
      );
      expect(relocatedAnchor?.path, movedRefs['inside']!.path);
      expect(relocatedAnchor?.mediaId, movedRefs['inside']!.mediaId);
      expect(relocatedAnchor?.revision, insideAnchor.revision);
      expect(relocatedAnchor?.left, insideAnchor.left);
      expect(relocatedAnchor?.top, insideAnchor.top);
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: insideAnchor.id,
        ))?.personCollectionId,
        relocatedPersonId,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'filtered person photo removal and rejection batches roll back on stale or hidden files',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-filtered-person-removal-guard-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final person = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Selected person',
        kind: CollectionKind.person,
      );
      final manual = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Manual membership',
        assets: <CollectionAsset>[
          _asset(
            mediaId: 'manual-media',
            path: '/library/selected/manual.jpg',
            revision: 'manual-r1',
          ),
        ],
        provenance: 'manual-membership-test',
      );
      final manualMember = (await repository.getMembers(
        profileId: 'profile-a',
        collectionId: manual.id,
      )).members.single.asset;
      final selectedAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'selected-media',
          path: '/library/selected/selected.jpg',
          revision: 'selected-r1',
        ),
      );
      final hiddenAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'hidden-media',
          path: '/library/other/hidden.jpg',
          revision: 'hidden-r1',
        ),
      );

      Future<FaceAnchor> addAnchor(
        CollectionAssetRef asset, {
        required String anchorId,
      }) async {
        final anchors = await repository.reconcileFaceAnchors(
          profileId: 'profile-a',
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          path: asset.path,
          revision: asset.revision,
          modelVersion: 'model-1',
          detectedAnchors: <FaceAnchor>[
            _face(
              id: anchorId,
              assetId: asset.assetId,
              mediaId: asset.mediaId,
              path: asset.path,
              revision: asset.revision,
              left: 0.2,
              top: 0.2,
            ),
          ],
        );
        return anchors.single;
      }

      final selectedAnchor = await addAnchor(
        selectedAsset,
        anchorId: 'selected-removal-anchor',
      );
      final hiddenAnchor = await addAnchor(
        hiddenAsset,
        anchorId: 'hidden-removal-anchor',
      );
      final manualAnchor = await addAnchor(
        manualMember,
        anchorId: 'manual-removal-anchor',
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: person.name,
        anchors: <FaceAnchor>[selectedAnchor, hiddenAnchor, manualAnchor],
      );

      const selectedDirectory = <String>['/library/selected'];
      await expectLater(
        repository.removePersonPhotos(
          profileId: 'profile-a',
          collectionId: person.id,
          revisionsByAssetId: <String, String>{
            selectedAsset.assetId: selectedAsset.revision,
            hiddenAsset.assetId: hiddenAsset.revision,
          },
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.removePhotoFromPerson(
          profileId: 'profile-a',
          collectionId: person.id,
          assetId: hiddenAsset.assetId,
          revision: hiddenAsset.revision,
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      for (final anchor in <FaceAnchor>[selectedAnchor, hiddenAnchor]) {
        expect(
          (await repository.getFaceAssignment(
            profileId: 'profile-a',
            anchorId: anchor.id,
          ))?.personCollectionId,
          person.id,
        );
        expect(
          (await repository.getMember(
            profileId: 'profile-a',
            collectionId: person.id,
            assetId: anchor.assetId,
          ))?.contributions,
          hasLength(1),
        );
      }
      expect(
        await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.photoRemoved,
        ),
        isEmpty,
      );

      await expectLater(
        repository.rejectFaces(
          profileId: 'profile-a',
          collectionId: person.id,
          revisionsByAnchorId: <String, String>{
            selectedAnchor.id: selectedAnchor.revision,
            hiddenAnchor.id: hiddenAnchor.revision,
          },
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.rejectFace(
          profileId: 'profile-a',
          collectionId: person.id,
          anchorId: hiddenAnchor.id,
          revision: hiddenAnchor.revision,
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      for (final anchor in <FaceAnchor>[selectedAnchor, hiddenAnchor]) {
        expect(
          (await repository.getFaceAssignment(
            profileId: 'profile-a',
            anchorId: anchor.id,
          ))?.personCollectionId,
          person.id,
        );
      }
      expect(
        await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.faceRejected,
        ),
        isEmpty,
      );

      await repository.updateAssetRefs(
        profileId: 'profile-a',
        references: <CollectionAssetRef>[
          _reference(
            manualMember,
            mediaId: manualMember.mediaId,
            path: manualMember.path,
            revision: 'manual-r2',
          ),
        ],
      );
      await expectLater(
        repository.removePersonPhotos(
          profileId: 'profile-a',
          collectionId: person.id,
          revisionsByAssetId: <String, String>{
            manualMember.assetId: manualMember.revision,
          },
          directoryPaths: selectedDirectory,
        ),
        throwsStateError,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: manualAnchor.id,
        ))?.personCollectionId,
        person.id,
      );
      final retainedManualMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: manual.id,
        assetId: manualMember.assetId,
      );
      expect(retainedManualMember, isNotNull);
      expect(
        retainedManualMember!.contributions.single.source,
        CollectionContributionSource.explicit,
      );
      expect(
        await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.photoRemoved,
        ),
        isEmpty,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'unfiltered People transactions recheck sources and rebase relocated anchors',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-unfiltered-person-commit-guard-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final source = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Existing person',
        kind: CollectionKind.person,
      );
      final names = <String>[
        'confirm-good',
        'confirm-changed',
        'confirm-unavailable',
        'split-good',
        'split-changed',
        'split-unavailable',
        'relocate',
      ];
      final refs = <String, CollectionAssetRef>{
        for (final name in names)
          name: await repository.ensureAsset(
            profileId: 'profile-a',
            asset: _asset(
              mediaId: '$name-media',
              path: '/library/people/$name.jpg',
              revision: '$name-r1',
            ),
          ),
      };
      Future<FaceAnchor> addAnchor(String name, String anchorId) async {
        final asset = refs[name]!;
        return (await repository.reconcileFaceAnchors(
          profileId: 'profile-a',
          assetId: asset.assetId,
          mediaId: asset.mediaId,
          path: asset.path,
          revision: asset.revision,
          modelVersion: 'model-1',
          detectedAnchors: <FaceAnchor>[
            _face(
              id: anchorId,
              assetId: asset.assetId,
              mediaId: asset.mediaId,
              path: asset.path,
              revision: asset.revision,
              left: 0.2,
              top: 0.3,
            ),
          ],
        )).single;
      }

      final confirmGood = await addAnchor(
        'confirm-good',
        'unfiltered-confirm-good',
      );
      final confirmChanged = await addAnchor(
        'confirm-changed',
        'unfiltered-confirm-changed',
      );
      final confirmUnavailable = await addAnchor(
        'confirm-unavailable',
        'unfiltered-confirm-unavailable',
      );
      final splitGood = await addAnchor('split-good', 'unfiltered-split-good');
      final splitChanged = await addAnchor(
        'split-changed',
        'unfiltered-split-changed',
      );
      final splitUnavailable = await addAnchor(
        'split-unavailable',
        'unfiltered-split-unavailable',
      );
      final relocated = await addAnchor('relocate', 'unfiltered-relocated');
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: source.id,
        name: source.name,
        anchors: <FaceAnchor>[splitGood, splitChanged, splitUnavailable],
      );

      final currentRefs = <String, CollectionAssetRef>{
        'confirm-changed': _reference(
          refs['confirm-changed']!,
          mediaId: refs['confirm-changed']!.mediaId,
          path: refs['confirm-changed']!.path,
          revision: 'confirm-changed-r2',
        ),
        'split-changed': _reference(
          refs['split-changed']!,
          mediaId: refs['split-changed']!.mediaId,
          path: refs['split-changed']!.path,
          revision: 'split-changed-r2',
        ),
        'relocate': _reference(
          refs['relocate']!,
          mediaId: 'relocated-current-media',
          path: '/library/people/relocated/current.jpg',
          revision: refs['relocate']!.revision,
        ),
      };
      await repository.updateAssetRefs(
        profileId: 'profile-a',
        references: currentRefs.values.toList(growable: false),
      );
      for (final name in <String>['confirm-unavailable', 'split-unavailable']) {
        await repository.markAssetUnavailable(
          profileId: 'profile-a',
          assetId: refs[name]!.assetId,
          reason: CollectionAssetAvailability.missing,
        );
      }

      const staleConfirmId = 'unfiltered-stale-confirm';
      await expectLater(
        repository.confirmPerson(
          profileId: 'profile-a',
          collectionId: staleConfirmId,
          name: 'Stale confirmation',
          anchors: <FaceAnchor>[confirmGood, confirmChanged],
        ),
        throwsStateError,
      );
      const unavailableConfirmId = 'unfiltered-unavailable-confirm';
      await expectLater(
        repository.confirmPerson(
          profileId: 'profile-a',
          collectionId: unavailableConfirmId,
          name: 'Unavailable confirmation',
          anchors: <FaceAnchor>[confirmUnavailable],
        ),
        throwsStateError,
      );
      for (final collectionId in <String>[
        staleConfirmId,
        unavailableConfirmId,
      ]) {
        expect(
          await repository.getCollection(
            profileId: 'profile-a',
            collectionId: collectionId,
          ),
          isNull,
        );
      }
      for (final anchor in <FaceAnchor>[
        confirmGood,
        confirmChanged,
        confirmUnavailable,
      ]) {
        expect(
          await repository.getFaceAssignment(
            profileId: 'profile-a',
            anchorId: anchor.id,
          ),
          isNull,
        );
      }
      expect(
        await database.instance
            .collection<CollectionContributionRecord>()
            .filter()
            .profileIdEqualTo('profile-a')
            .and()
            .collectionIdEqualTo(staleConfirmId)
            .count(),
        0,
      );

      for (final (collectionId, anchorIds) in <(String, List<String>)>[
        ('unfiltered-stale-split', <String>[splitGood.id, splitChanged.id]),
        (
          'unfiltered-unavailable-split',
          <String>[splitGood.id, splitUnavailable.id],
        ),
      ]) {
        await expectLater(
          repository.splitPerson(
            profileId: 'profile-a',
            sourceCollectionId: source.id,
            newCollectionId: collectionId,
            newName: 'Rejected split',
            anchorIds: anchorIds,
          ),
          throwsStateError,
        );
        expect(
          await repository.getCollection(
            profileId: 'profile-a',
            collectionId: collectionId,
          ),
          isNull,
        );
      }
      for (final anchor in <FaceAnchor>[
        splitGood,
        splitChanged,
        splitUnavailable,
      ]) {
        expect(
          (await repository.getFaceAssignment(
            profileId: 'profile-a',
            anchorId: anchor.id,
          ))?.personCollectionId,
          source.id,
        );
      }
      expect(
        (await repository.getMember(
          profileId: 'profile-a',
          collectionId: source.id,
          assetId: refs['split-good']!.assetId,
        ))?.contributions.map((contribution) => contribution.sourceId),
        contains(splitGood.id),
      );

      const relocatedPersonId = 'unfiltered-relocated-confirm';
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: relocatedPersonId,
        name: 'Relocated confirmation',
        anchors: <FaceAnchor>[relocated],
      );
      final rebased = await repository.getFaceAnchor(
        profileId: 'profile-a',
        anchorId: relocated.id,
      );
      expect(rebased?.path, currentRefs['relocate']!.path);
      expect(rebased?.mediaId, currentRefs['relocate']!.mediaId);
      expect(rebased?.revision, relocated.revision);
      expect(rebased?.left, relocated.left);
      expect(rebased?.top, relocated.top);
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: relocated.id,
        ))?.personCollectionId,
        relocatedPersonId,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'person photo removal keeps other people and explicit membership intact',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-person-remove-scope-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final asset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'shared-photo',
          path: '/people/shared.jpg',
          revision: 'r1',
        ),
      );
      final firstPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Person A',
        kind: CollectionKind.person,
      );
      final secondPerson = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Person B',
        kind: CollectionKind.person,
      );
      final manualCollection = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Also saved manually',
        assets: <CollectionAsset>[
          _asset(
            mediaId: 'shared-photo',
            path: '/people/shared.jpg',
            revision: 'r1',
          ),
        ],
        provenance: 'manual-photo',
      );
      final detections = await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: asset.assetId,
        mediaId: asset.mediaId,
        path: asset.path,
        revision: 'r1',
        modelVersion: 'model-1',
        detectedAnchors: <FaceAnchor>[
          _face(
            id: 'face-a',
            assetId: asset.assetId,
            mediaId: asset.mediaId,
            path: asset.path,
            revision: 'r1',
            left: 0.1,
            top: 0.1,
          ),
          _face(
            id: 'face-b',
            assetId: asset.assetId,
            mediaId: asset.mediaId,
            path: asset.path,
            revision: 'r1',
            left: 0.5,
            top: 0.1,
          ),
        ],
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        name: 'Person A',
        anchors: <FaceAnchor>[detections.first],
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: secondPerson.id,
        name: 'Person B',
        anchors: <FaceAnchor>[detections.last],
      );

      await repository.removeMembers(
        profileId: 'profile-a',
        collectionId: firstPerson.id,
        revisionsByAssetId: <String, String>{asset.assetId: 'r1'},
      );

      expect(
        await repository.getMember(
          profileId: 'profile-a',
          collectionId: firstPerson.id,
          assetId: asset.assetId,
        ),
        isNull,
      );
      expect(
        await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: 'face-a',
        ),
        isNull,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: 'face-b',
        ))?.personCollectionId,
        secondPerson.id,
      );
      expect(
        (await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.faceRejected,
        )).map((decision) => (decision.collectionId, decision.anchorId)),
        contains((firstPerson.id, 'face-a')),
      );
      expect(
        await repository.getMember(
          profileId: 'profile-a',
          collectionId: secondPerson.id,
          assetId: asset.assetId,
        ),
        isNotNull,
      );
      expect(
        await repository.getMember(
          profileId: 'profile-a',
          collectionId: manualCollection.id,
          assetId: asset.assetId,
        ),
        isNotNull,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'locating a file merges stable identities and preserves stale evidence',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-locate-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final oldAsset = _asset(
        mediaId: 'old-media-id',
        path: '/library/old.jpg',
        revision: 'old-revision',
      );
      final currentAsset = _asset(
        mediaId: 'reindexed-media-id',
        path: '/library/replacement.jpg',
        revision: 'new-revision',
      );
      final manual = await repository.saveManualCollection(
        profileId: 'profile-a',
        name: 'Favorites',
        assets: <CollectionAsset>[oldAsset, currentAsset],
        provenance: 'manual-selection',
      );
      final oldRef =
          (await repository.getMembers(
                profileId: 'profile-a',
                collectionId: manual.id,
              )).members
              .firstWhere((member) => member.asset.path == oldAsset.path)
              .asset;
      final destinationRef =
          (await repository.getMembers(
                profileId: 'profile-a',
                collectionId: manual.id,
              )).members
              .firstWhere((member) => member.asset.path == currentAsset.path)
              .asset;
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: manual.id,
        assetId: oldRef.assetId,
      );
      final subject = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Old subject',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(
          visionLabel: 'cat',
          minimumStrongFiles: 1,
        ),
      );
      await repository.confirmSubjectSuggestion(
        profileId: 'profile-a',
        collectionId: subject.id,
        name: 'Ignored rename',
        rule: const SubjectCollectionRule(
          visionLabel: 'cat',
          minimumStrongFiles: 1,
        ),
        assets: <CollectionAsset>[oldAsset],
        recipe: 'vision-recipe',
      );
      final person = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Person with old face',
        kind: CollectionKind.person,
      );
      final oldFace = _face(
        id: 'located-face',
        assetId: oldRef.assetId,
        mediaId: oldRef.mediaId,
        path: oldRef.path,
        revision: oldRef.revision,
        left: 0.2,
        top: 0.2,
        modelVersion: 'model-1',
      );
      final anchors = await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: oldRef.assetId,
        mediaId: oldRef.mediaId,
        path: oldRef.path,
        revision: oldRef.revision,
        modelVersion: 'model-1',
        detectedAnchors: <FaceAnchor>[oldFace],
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: person.id,
        name: person.name,
        anchors: anchors,
      );
      await repository.markAssetUnavailable(
        profileId: 'profile-a',
        assetId: oldRef.assetId,
        reason: CollectionAssetAvailability.missing,
      );

      final remappedId = await repository.locateAsset(
        profileId: 'profile-a',
        assetId: oldRef.assetId,
        currentAsset: currentAsset,
      );

      expect(remappedId, destinationRef.assetId);
      final manualMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: manual.id,
        assetId: destinationRef.assetId,
      );
      expect(manualMember?.contributions, hasLength(2));
      expect(
        manualMember?.contributions.every(
          (contribution) =>
              contribution.source == CollectionContributionSource.explicit,
        ),
        isTrue,
      );
      final savedManual = await repository.getCollection(
        profileId: 'profile-a',
        collectionId: manual.id,
      );
      expect(savedManual?.coverAssetId, destinationRef.assetId);
      final subjectMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: subject.id,
        assetId: destinationRef.assetId,
      );
      expect(subjectMember?.hasStaleDerivedEvidence, isTrue);
      final personMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: person.id,
        assetId: destinationRef.assetId,
      );
      expect(personMember?.hasStaleDerivedEvidence, isTrue);
      final remappedFace = await repository.getFaceAnchor(
        profileId: 'profile-a',
        anchorId: oldFace.id,
      );
      expect(remappedFace?.assetId, destinationRef.assetId);
      expect(remappedFace?.revision, oldRef.revision);
      expect(
        await repository.getMember(
          profileId: 'profile-a',
          collectionId: manual.id,
          assetId: oldRef.assetId,
        ),
        isNull,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'moving selected faces to an existing person preserves both collections',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-move-faces-existing-person-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final asset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'pair-photo',
          path: '/people/pair.jpg',
          revision: 'r1',
        ),
      );
      final source = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Source person',
        kind: CollectionKind.person,
      );
      final target = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Existing target',
        kind: CollectionKind.person,
      );
      await repository.addExplicitMembers(
        profileId: 'profile-a',
        collectionId: source.id,
        assets: <CollectionAsset>[
          _asset(
            mediaId: asset.mediaId,
            path: asset.path,
            revision: asset.revision,
          ),
        ],
        provenance: 'source-manual-member',
      );
      await repository.addExplicitMembers(
        profileId: 'profile-a',
        collectionId: target.id,
        assets: <CollectionAsset>[
          _asset(
            mediaId: asset.mediaId,
            path: asset.path,
            revision: asset.revision,
          ),
        ],
        provenance: 'target-manual-member',
      );
      await repository.setCoverAsset(
        profileId: 'profile-a',
        collectionId: target.id,
        assetId: asset.assetId,
      );
      final face = (await repository.reconcileFaceAnchors(
        profileId: 'profile-a',
        assetId: asset.assetId,
        mediaId: asset.mediaId,
        path: asset.path,
        revision: asset.revision,
        modelVersion: 'model-1',
        detectedAnchors: <FaceAnchor>[
          _face(
            id: 'move-face',
            assetId: asset.assetId,
            mediaId: asset.mediaId,
            path: asset.path,
            revision: asset.revision,
            left: 0.1,
            top: 0.1,
          ),
        ],
      )).single;
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: source.id,
        name: source.name,
        anchors: <FaceAnchor>[face],
      );
      await repository.markDifferentPeople(
        profileId: 'profile-a',
        firstCollectionId: source.id,
        secondCollectionId: target.id,
      );

      await expectLater(
        repository.moveFaceAnchorsToPerson(
          profileId: 'profile-a',
          sourceCollectionId: source.id,
          targetCollectionId: target.id,
          revisionsByAnchorId: <String, String>{face.id: asset.revision},
        ),
        throwsStateError,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: face.id,
        ))?.personCollectionId,
        source.id,
      );

      await repository.moveFaceAnchorsToPerson(
        profileId: 'profile-a',
        sourceCollectionId: source.id,
        targetCollectionId: target.id,
        revisionsByAnchorId: <String, String>{face.id: asset.revision},
        overrideDifferentPersonConflict: true,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: face.id,
        ))?.personCollectionId,
        target.id,
      );
      final sourceMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: source.id,
        assetId: asset.assetId,
      );
      expect(sourceMember?.contributions, hasLength(1));
      expect(
        sourceMember?.contributions.single.source,
        CollectionContributionSource.explicit,
      );
      final targetMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: target.id,
        assetId: asset.assetId,
      );
      expect(targetMember?.contributions, hasLength(2));
      expect(
        targetMember?.contributions.map((item) => item.source).toSet(),
        <CollectionContributionSource>{
          CollectionContributionSource.explicit,
          CollectionContributionSource.face,
        },
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: target.id,
        ))?.name,
        'Existing target',
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: target.id,
        ))?.coverAssetId,
        asset.assetId,
      );
      expect(
        (await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.differentPeople,
        )).any(
          (decision) =>
              (decision.collectionId == source.id &&
                  decision.relatedCollectionId == target.id) ||
              (decision.collectionId == target.id &&
                  decision.relatedCollectionId == source.id),
        ),
        isTrue,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'different-person conflicts guard reassignment and merge, with atomic override and split',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-person-conflicts-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final CollectionAssetRef firstAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'person-photo-1',
          path: '/people/first.jpg',
          revision: 'r1',
        ),
      );
      final source = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Source',
        kind: CollectionKind.person,
      );
      final target = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Target',
        kind: CollectionKind.person,
      );
      final firstFace = _face(
        id: 'face-conflict',
        assetId: firstAsset.assetId,
        mediaId: firstAsset.mediaId,
        path: firstAsset.path,
        revision: firstAsset.revision,
        left: 0.2,
        top: 0.2,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: source.id,
        name: source.name,
        anchors: <FaceAnchor>[firstFace],
      );
      await repository.markDifferentPeople(
        profileId: 'profile-a',
        firstCollectionId: source.id,
        secondCollectionId: target.id,
      );
      await expectLater(
        repository.confirmPerson(
          profileId: 'profile-a',
          collectionId: target.id,
          name: target.name,
          anchors: <FaceAnchor>[firstFace],
        ),
        throwsStateError,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: firstFace.id,
        ))?.personCollectionId,
        source.id,
      );
      await expectLater(
        repository.mergePeople(
          profileId: 'profile-a',
          sourceCollectionId: source.id,
          targetCollectionId: target.id,
          overrideDifferentPersonConflicts: false,
        ),
        throwsStateError,
      );
      expect(
        await repository.getCollection(
          profileId: 'profile-a',
          collectionId: source.id,
        ),
        isNotNull,
      );
      await repository.mergePeople(
        profileId: 'profile-a',
        sourceCollectionId: source.id,
        targetCollectionId: target.id,
        overrideDifferentPersonConflicts: true,
      );
      expect(
        await repository.getCollection(
          profileId: 'profile-a',
          collectionId: source.id,
        ),
        isNull,
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: firstFace.id,
        ))?.personCollectionId,
        target.id,
      );

      final CollectionAssetRef secondAsset = await repository.ensureAsset(
        profileId: 'profile-a',
        asset: _asset(
          mediaId: 'person-photo-2',
          path: '/people/second.jpg',
          revision: 'r2',
        ),
      );
      final FaceAnchor secondFace = _face(
        id: 'face-split',
        assetId: secondAsset.assetId,
        mediaId: secondAsset.mediaId,
        path: secondAsset.path,
        revision: secondAsset.revision,
        left: 0.5,
        top: 0.2,
      );
      await repository.confirmPerson(
        profileId: 'profile-a',
        collectionId: target.id,
        name: target.name,
        anchors: <FaceAnchor>[secondFace],
      );
      final other = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Other',
        kind: CollectionKind.person,
      );
      await repository.markDifferentPeople(
        profileId: 'profile-a',
        firstCollectionId: target.id,
        secondCollectionId: other.id,
      );
      await repository.splitPerson(
        profileId: 'profile-a',
        sourceCollectionId: target.id,
        newCollectionId: 'person-split',
        newName: 'Split person',
        anchorIds: <String>[secondFace.id],
      );
      expect(
        (await repository.getFaceAssignment(
          profileId: 'profile-a',
          anchorId: secondFace.id,
        ))?.personCollectionId,
        'person-split',
      );
      final CollectionMember? splitMember = await repository.getMember(
        profileId: 'profile-a',
        collectionId: 'person-split',
        assetId: secondAsset.assetId,
      );
      expect(splitMember?.contributions.single.sourceId, secondFace.id);
      expect(
        splitMember?.contributions.single.provenance,
        contains(secondFace.id),
      );
      expect(
        await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.differentPeople,
        ),
        hasLength(3),
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'clearing derived work pauses jobs, and profile deletion retains another profile transfer',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'collections-lifecycle-',
      );
      final IsarDatabase database = await _openDatabase(directory);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      await repository.dismissSubjectSuggestion(
        profileId: 'profile-a',
        visionLabel: 'Cat',
        recipe: 'recipe-1',
      );
      await repository.dismissSubjectSuggestion(
        profileId: 'profile-a',
        visionLabel: 'Cat',
        recipe: 'recipe-2',
      );
      await repository.dismissSubjectSuggestion(
        profileId: 'profile-b',
        visionLabel: 'Cat',
        recipe: 'recipe-2',
      );
      await repository.restoreSubjectSuggestion(
        profileId: 'profile-a',
        visionLabel: 'Cat',
      );
      expect(
        await repository.getDecisions(
          profileId: 'profile-a',
          kind: CollectionDecisionKind.subjectDismissed,
        ),
        isEmpty,
      );
      expect(
        await repository.getDecisions(
          profileId: 'profile-b',
          kind: CollectionDecisionKind.subjectDismissed,
        ),
        hasLength(1),
      );
      final DateTime now = DateTime.utc(2026, 1, 1);
      final collection = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Keep me',
        kind: CollectionKind.manual,
      );
      await repository.saveAnalysisJob(
        CollectionAnalysisJob(
          id: 'job-a',
          profileId: 'profile-a',
          kind: CollectionAnalysisJobKind.people,
          status: CollectionAnalysisJobStatus.running,
          createdAt: now,
          updatedAt: now,
          scannedCount: 12,
        ),
      );
      await repository.upsertProjection(
        CollectionProjection(
          id: 'projection-a',
          profileId: 'profile-a',
          kind: CollectionProjectionKind.personSuggestion,
          key: 'proposal-a',
          recipe: 'recipe-a',
          payload: '{"group":1}',
          collectionId: collection.id,
          updatedAt: now,
        ),
      );
      await repository.clearDerivedData(profileId: 'profile-a');
      expect(
        (await repository.getAnalysisJob(
          profileId: 'profile-a',
          jobId: 'job-a',
        ))?.status,
        CollectionAnalysisJobStatus.paused,
      );
      expect(
        await repository.getProjectionPage(
          profileId: 'profile-a',
          kind: CollectionProjectionKind.personSuggestion,
        ),
        isEmpty,
      );
      expect(
        await repository.getCollection(
          profileId: 'profile-a',
          collectionId: collection.id,
        ),
        isNotNull,
      );
      await repository.deleteAnalysisJobs(profileId: 'profile-a');
      expect(
        await repository.getAnalysisJob(profileId: 'profile-a', jobId: 'job-a'),
        isNull,
      );

      await repository.beginTransfer(
        CollectionTransferJournalEntry(
          id: 'operation-a',
          initiatingProfileId: 'profile-a',
          profileIds: const <String>['profile-a', 'profile-b'],
          sourcePath: '/shared/source.jpg',
          destinationPath: '/shared/destination.jpg',
          transferKind: CollectionTransferKind.file,
          status: CollectionTransferStatus.prepared,
          createdAt: now,
          updatedAt: now,
          sourceMetadata: '{"size":10}',
          sourceBookmarkData: 'bookmark-source',
        ),
      );
      await repository.beginTransfer(
        CollectionTransferJournalEntry(
          id: 'operation-failed',
          initiatingProfileId: 'profile-a',
          profileIds: const <String>['profile-a', 'profile-b'],
          sourcePath: '/shared/failed-source.jpg',
          destinationPath: '/shared/failed-destination.jpg',
          transferKind: CollectionTransferKind.file,
          status: CollectionTransferStatus.failed,
          createdAt: now,
          updatedAt: now,
          lastError: 'The filesystem move failed.',
        ),
      );
      await repository.deleteProfile(profileId: 'profile-a');
      final pending = await repository.pagePendingTransfers(
        profileId: 'profile-b',
      );
      expect(pending.entries, hasLength(1));
      expect(pending.entries.single.id, 'operation-a');
      expect(pending.entries.single.initiatingProfileId, 'profile-b');
      expect(pending.entries.single.sourceBookmarkData, 'bookmark-source');
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

Future<IsarDatabase> _openDatabase(Directory directory) async {
  final database = IsarDatabase(
    schemas: isarCollectionSchemas,
    name: 'collections_${DateTime.now().microsecondsSinceEpoch}',
    directoryResolver: () async => directory,
  );
  await database.open();
  return database;
}

TagCollection _tag(String id, String profileId) => TagCollection(
  tagId: id,
  profileId: profileId,
  name: id,
  color: 0xff123456,
  createdAt: DateTime.utc(2026),
);

CollectionAsset _asset({
  required String mediaId,
  required String path,
  required String revision,
  MediaType type = MediaType.image,
  List<String> tagIds = const <String>[],
}) => CollectionAsset(
  mediaId: mediaId,
  path: path,
  revision: revision,
  type: type,
  size: 1024,
  lastModified: DateTime.utc(2026, 1, 1),
  directoryId: 'root-a',
  tagIds: tagIds,
);

CollectionAssetRef _reference(
  CollectionAssetRef asset, {
  required String mediaId,
  required String path,
  required String revision,
}) => CollectionAssetRef(
  assetId: asset.assetId,
  profileId: asset.profileId,
  mediaId: mediaId,
  path: path,
  name: path.split('/').last,
  revision: revision,
  type: asset.type,
  size: asset.size,
  lastModified: asset.lastModified,
  directoryId: asset.directoryId,
  tagIds: asset.tagIds,
  availability: CollectionAssetAvailability.available,
  lastObservedAt: DateTime.utc(2026, 1, 2),
  bookmarkData: asset.bookmarkData,
);

FaceAnchor _face({
  required String id,
  required String assetId,
  required String mediaId,
  required String path,
  required String revision,
  required double left,
  required double top,
  String modelVersion = 'model-1',
}) => FaceAnchor(
  id: id,
  profileId: 'profile-a',
  assetId: assetId,
  mediaId: mediaId,
  path: path,
  revision: revision,
  modelVersion: modelVersion,
  left: left,
  top: top,
  width: 0.2,
  height: 0.2,
  createdAt: DateTime.utc(2026, 1, 1),
);
