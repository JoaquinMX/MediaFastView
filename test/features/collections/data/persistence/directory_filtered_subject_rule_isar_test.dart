import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _isarCorePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';
const String _profileId = 'profile-a';
const String _recipe = 'vision-v1';
const String _rootScopeKey = 'all';
final DateTime _modifiedAt = DateTime.utc(2026, 10, 20, 12);

void main() {
  final bool canRun = Platform.isMacOS && File(_isarCorePath).existsSync();

  setUpAll(() async {
    if (canRun) {
      await Isar.initializeIsarCore(
        libraries: <Abi, String>{
          Abi.macosArm64: File(_isarCorePath).absolute.path,
          Abi.macosX64: File(_isarCorePath).absolute.path,
        },
      );
    }
  });

  test(
    'directory-scoped rules persist, suppress by scope, and constrain review',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'directory-filtered-subject-rule-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'directory_filter_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      final IsarSubjectEvidenceIndex evidenceIndex = IsarSubjectEvidenceIndex(
        database: database,
      );
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });

      final CollectionAssetRef assetX = await _registerAsset(
        repository,
        path: '/library/X/Nested/one.jpg',
        key: 'x-one',
      );
      final CollectionAssetRef assetOther = await _registerAsset(
        repository,
        path: '/library/Other/two.jpg',
        key: 'other-two',
      );
      final CollectionAssetRef assetY = await _registerAsset(
        repository,
        path: '/library/Y/three.jpg',
        key: 'y-three',
      );
      final CollectionAssetRef assetPrefixSibling = await _registerAsset(
        repository,
        path: '/library/XYZ/four.jpg',
        key: 'xyz-four',
      );
      final CollectionAssetRef assetCaseSibling = await _registerAsset(
        repository,
        path: '/library/x/five.jpg',
        key: 'lower-x-five',
      );
      await _replaceEvidence(evidenceIndex, assetX);
      await _replaceEvidence(evidenceIndex, assetOther);

      final SubjectCollectionRule rule = SubjectCollectionRule(
        visionLabel: 'cats',
        minimumStrongFiles: 2,
        directoryPaths: const <String>[
          '/library/X/child',
          '/library/Other',
          '/library/X',
        ],
      );
      final CollectionEntity collection = await repository.createCollection(
        profileId: _profileId,
        name: 'Cats in selected folders',
        kind: CollectionKind.subject,
        subjectRule: rule,
        subjectRecipe: _recipe,
        subjectRootScopeKey: _rootScopeKey,
      );
      expect(collection.subjectRule!.directoryPaths, <String>[
        '/library/Other',
        '/library/X',
      ]);
      await _waitForBootstrap(repository, collection.id);

      final CollectionSummary initialSummary =
          (await repository.pageCollections(
            profileId: _profileId,
          )).collections.single;
      expect(initialSummary.pendingCount, 2);
      expect(initialSummary.memberCount, 0);
      expect(
        await repository.hasSavedSubjectRule(
          profileId: _profileId,
          visionLabel: 'cats',
        ),
        isFalse,
        reason: 'A scoped rule does not suppress the global aggregate.',
      );
      expect(
        await repository.hasSavedSubjectRule(
          profileId: _profileId,
          visionLabel: 'cats',
          directoryPaths: const <String>[
            '/library/X',
            '/library/X/child',
            '/library/Other',
            '/library/Other',
          ],
        ),
        isTrue,
        reason: 'Canonical ordering, duplicates, and nested paths share scope.',
      );
      for (final outsidePath in <String>[
        '/library/Y',
        '/library/XYZ',
        '/library/x',
      ]) {
        expect(
          await repository.hasSavedSubjectRule(
            profileId: _profileId,
            visionLabel: 'cats',
            directoryPaths: <String>[outsidePath],
          ),
          isFalse,
          reason: 'A differently scoped saved rule must remain offerable.',
        );
      }

      for (final reference in <CollectionAssetRef>[
        assetY,
        assetPrefixSibling,
        assetCaseSibling,
      ]) {
        final SubjectAssetEvidence evidence = _evidence(reference);
        await evidenceIndex.replaceAssetEvidence(evidence);
        await repository.reconcileSubjectCandidatesForAsset(evidence: evidence);
      }
      final CollectionSummary afterIncrementalEvidence =
          (await repository.pageCollections(
            profileId: _profileId,
          )).collections.single;
      expect(afterIncrementalEvidence.pendingCount, 2);

      await repository.addExplicitMembers(
        profileId: _profileId,
        collectionId: collection.id,
        assets: <CollectionAsset>[_asset(assetX), _asset(assetY)],
        provenance: 'manual selection',
      );
      await repository.confirmSubjectSuggestionFromEvidence(
        profileId: _profileId,
        collectionId: collection.id,
        name: collection.name,
        rule: rule,
        recipe: _recipe,
        rootScopeKey: _rootScopeKey,
      );

      final CollectionMember xMember = (await repository.getMember(
        profileId: _profileId,
        collectionId: collection.id,
        assetId: assetX.assetId,
      ))!;
      expect(
        xMember.contributions.map((contribution) => contribution.source),
        unorderedEquals(<CollectionContributionSource>[
          CollectionContributionSource.explicit,
          CollectionContributionSource.subject,
        ]),
      );
      final CollectionMember yMember = (await repository.getMember(
        profileId: _profileId,
        collectionId: collection.id,
        assetId: assetY.assetId,
      ))!;
      expect(
        yMember.contributions.map((contribution) => contribution.source),
        <CollectionContributionSource>[CollectionContributionSource.explicit],
      );

      final CollectionEntity atomicSelectionCollection = await repository
          .createCollection(
            profileId: _profileId,
            name: 'Atomic selection',
            kind: CollectionKind.subject,
            subjectRule: rule,
          );
      await expectLater(
        repository.confirmSubjectCandidates(
          profileId: _profileId,
          collectionId: atomicSelectionCollection.id,
          recipe: _recipe,
          rootScopeKey: _rootScopeKey,
          visionLabel: 'cats',
          candidates: <SubjectEvidenceSelection>[
            SubjectEvidenceSelection(
              assetId: assetX.assetId,
              revision: assetX.revision,
              confidence: 0.91,
            ),
            SubjectEvidenceSelection(
              assetId: assetY.assetId,
              revision: assetY.revision,
              confidence: 0.91,
            ),
          ],
        ),
        throwsStateError,
      );
      expect(
        (await repository.getMembers(
          profileId: _profileId,
          collectionId: atomicSelectionCollection.id,
        )).totalCount,
        0,
        reason:
            'The earlier in-scope selection rolls back with the outside one.',
      );
      await expectLater(
        repository.confirmSubjectSuggestion(
          profileId: _profileId,
          collectionId: collection.id,
          name: collection.name,
          rule: rule,
          assets: <CollectionAsset>[_asset(assetOther), _asset(assetY)],
          recipe: _recipe,
        ),
        throwsStateError,
      );
      final CollectionMember yAfterRejectedConfirm = (await repository
          .getMember(
            profileId: _profileId,
            collectionId: collection.id,
            assetId: assetY.assetId,
          ))!;
      expect(
        yAfterRejectedConfirm.contributions.map(
          (contribution) => contribution.source,
        ),
        <CollectionContributionSource>[CollectionContributionSource.explicit],
      );
      final CollectionMember otherAfterRollback = (await repository.getMember(
        profileId: _profileId,
        collectionId: collection.id,
        assetId: assetOther.assetId,
      ))!;
      expect(
        otherAfterRollback.contributions
            .where(
              (contribution) =>
                  contribution.source == CollectionContributionSource.subject,
            )
            .map((contribution) => contribution.sourceId),
        <String>['$_recipe\u001fcats'],
        reason: 'The in-scope contribution added before rejection rolls back.',
      );

      await repository.clearDerivedData(profileId: _profileId);
      await database.close();
      await database.open();
      repository = IsarCollectionsRepository(database);

      final CollectionEntity? reopened = await repository.getCollection(
        profileId: _profileId,
        collectionId: collection.id,
      );
      expect(reopened!.subjectRule!.directoryPaths, <String>[
        '/library/Other',
        '/library/X',
      ]);
      expect(
        (await repository.getMembers(
          profileId: _profileId,
          collectionId: collection.id,
        )).totalCount,
        3,
      );
      await repository.updateAssetRefs(
        profileId: _profileId,
        references: <CollectionAssetRef>[
          _atPath(assetX, '/library/Elsewhere/one.jpg'),
        ],
      );
      final CollectionMember xAfterMove = (await repository.getMember(
        profileId: _profileId,
        collectionId: collection.id,
        assetId: assetX.assetId,
      ))!;
      expect(
        xAfterMove.contributions.map((contribution) => contribution.source),
        unorderedEquals(<CollectionContributionSource>[
          CollectionContributionSource.explicit,
          CollectionContributionSource.subject,
        ]),
        reason: 'A path change cannot remove confirmed member contributions.',
      );
      expect(
        await repository.hasSavedSubjectRule(
          profileId: _profileId,
          visionLabel: 'cats',
          directoryPaths: const <String>['/library/Y'],
        ),
        isFalse,
      );

      final SubjectCollectionRule legacyRule = const SubjectCollectionRule(
        visionLabel: 'cats',
      );
      expect(legacyRule.directoryPaths, isEmpty);
      final CollectionEntity unrestricted = await repository.createCollection(
        profileId: _profileId,
        name: 'All cats',
        kind: CollectionKind.subject,
        subjectRule: legacyRule,
      );
      expect(unrestricted.subjectRule!.directoryPaths, isEmpty);
      expect(
        await repository.hasSavedSubjectRule(
          profileId: _profileId,
          visionLabel: 'cats',
        ),
        isTrue,
        reason: 'An unrestricted saved rule suppresses every directory view.',
      );
      expect(
        await repository.hasSavedSubjectRule(
          profileId: _profileId,
          visionLabel: 'cats',
          directoryPaths: const <String>['/library/Y'],
        ),
        isTrue,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'directory rule remapping is nested, cross-profile, and replay-safe',
    () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'directory-filter-rule-remap-',
      );
      final IsarDatabase database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'directory_filter_remap_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      final IsarCollectionsRepository repository = IsarCollectionsRepository(
        database,
      );
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });

      final CollectionEntity parentRule = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Parent scope',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(
          visionLabel: 'cats',
          directoryPaths: <String>['/library/Old'],
        ),
      );
      final CollectionEntity nestedRule = await repository.createCollection(
        profileId: 'profile-b',
        name: 'Nested scope',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(
          visionLabel: 'cats',
          directoryPaths: <String>['/library/Old/Album/Day', '/library/Other'],
        ),
      );
      final CollectionEntity unrelatedRule = await repository.createCollection(
        profileId: 'profile-a',
        name: 'Unrelated scope',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(
          visionLabel: 'dogs',
          directoryPaths: <String>['/library/Older'],
        ),
      );
      final CollectionEntity unrestrictedRule = await repository
          .createCollection(
            profileId: 'profile-b',
            name: 'Unrestricted scope',
            kind: CollectionKind.subject,
            subjectRule: const SubjectCollectionRule(visionLabel: 'birds'),
          );

      for (var attempt = 0; attempt < 2; attempt += 1) {
        await repository.remapSubjectDirectoryPaths(
          sourcePath: '/library/Old',
          destinationPath: '/library/New',
        );
      }

      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: parentRule.id,
        ))!.subjectRule!.directoryPaths,
        <String>['/library/New'],
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-b',
          collectionId: nestedRule.id,
        ))!.subjectRule!.directoryPaths,
        <String>['/library/New/Album/Day', '/library/Other'],
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-a',
          collectionId: unrelatedRule.id,
        ))!.subjectRule!.directoryPaths,
        <String>['/library/Older'],
      );
      expect(
        (await repository.getCollection(
          profileId: 'profile-b',
          collectionId: unrestrictedRule.id,
        ))!.subjectRule!.directoryPaths,
        isEmpty,
      );
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );
}

Future<CollectionAssetRef> _registerAsset(
  IsarCollectionsRepository repository, {
  required String path,
  required String key,
}) => repository.ensureAsset(
  profileId: _profileId,
  asset: CollectionAsset(
    mediaId: 'media-$key',
    path: path,
    revision: 'revision-$key',
    type: MediaType.image,
    size: key.length + 100,
    lastModified: _modifiedAt,
  ),
);

CollectionAsset _asset(CollectionAssetRef reference) => CollectionAsset(
  mediaId: reference.mediaId,
  path: reference.path,
  revision: reference.revision,
  type: reference.type,
  size: reference.size,
  lastModified: reference.lastModified,
  directoryId: reference.directoryId,
  tagIds: reference.tagIds,
  assetId: reference.assetId,
  bookmarkData: reference.bookmarkData,
);

CollectionAssetRef _atPath(CollectionAssetRef reference, String path) =>
    CollectionAssetRef(
      assetId: reference.assetId,
      profileId: reference.profileId,
      mediaId: reference.mediaId,
      path: path,
      name: reference.name,
      revision: reference.revision,
      type: reference.type,
      size: reference.size,
      lastModified: reference.lastModified,
      directoryId: reference.directoryId,
      tagIds: reference.tagIds,
      availability: reference.availability,
      lastObservedAt: DateTime.now(),
      bookmarkData: reference.bookmarkData,
    );

SubjectAssetEvidence _evidence(CollectionAssetRef reference) =>
    SubjectAssetEvidence(
      profileId: reference.profileId,
      assetId: reference.assetId,
      mediaId: reference.mediaId,
      revision: reference.revision,
      recipe: _recipe,
      rootScopeKey: _rootScopeKey,
      labels: const <SubjectLabelEvidence>[
        SubjectLabelEvidence(visionLabel: 'cats', confidence: 0.91),
      ],
      updatedAt: _modifiedAt,
    );

Future<void> _replaceEvidence(
  IsarSubjectEvidenceIndex evidenceIndex,
  CollectionAssetRef reference,
) async {
  await evidenceIndex.replaceAssetEvidence(_evidence(reference));
}

Future<void> _waitForBootstrap(
  IsarCollectionsRepository repository,
  String collectionId,
) async {
  for (var attempt = 0; attempt < 200; attempt += 1) {
    final collection = await repository.getCollection(
      profileId: _profileId,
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
