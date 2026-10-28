import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/data/analysis/indexed_subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/data/analysis/subject_evidence_record.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_collection_review_panel.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';
const String _profileId = 'profile-a';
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
    'subject bootstrap commits bounded recoverable pages without confirming',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'subject-suggestion-bootstrap-',
      );
      final database = IsarDatabase(
        schemas: isarCollectionSchemas,
        name: 'subject_bootstrap_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      final evidenceIndex = IsarSubjectEvidenceIndex(database: database);
      late IsarLibraryMediaCatalog catalog;
      catalog = IsarLibraryMediaCatalog(database);
      addTearDown(() async {
        await catalog.dispose();
        await database.close();
        await directory.delete(recursive: true);
      });

      await database.instance.writeTxn(() async {
        await database.instance.collection<DirectoryCollection>().put(
          DirectoryCollection(
            directoryId: 'root-a',
            path: '/library',
            name: 'Library',
            tagIds: <String>[],
            profileIds: <String>[_profileId],
            lastModified: _modifiedAt,
          ),
        );
        await database.instance
            .collection<MediaCollection>()
            .putAll(<MediaCollection>[
              for (var index = 0; index < 600; index += 1) _media(index),
              _media(600, name: 'excluded-scope.jpg'),
            ]);
      });

      final assets = <CollectionAssetRef>[];
      final assetRecords = <CollectionAssetRecord>[];
      final evidenceRecords = <SubjectEvidenceRecord>[];
      for (var index = 0; index < 600; index += 1) {
        final reference = _assetReference(index);
        assets.add(reference);
        assetRecords.add(_assetRecord(reference));
        evidenceRecords.add(_evidenceRecord(reference));
      }
      final excludedScopeReference = _assetReference(
        600,
        name: 'excluded-scope.jpg',
      );
      assetRecords.add(_assetRecord(excludedScopeReference));
      evidenceRecords.add(
        _evidenceRecord(
          excludedScopeReference,
          rootScopeKey: 'different-scope',
        ),
      );
      await database.instance.writeTxn(() async {
        await database.instance.collection<CollectionAssetRecord>().putAll(
          assetRecords,
        );
        await database.instance.collection<SubjectEvidenceRecord>().putAll(
          evidenceRecords,
        );
      });

      final repositoryFailureReached = Completer<void>();
      final firstPageCommitted = Completer<void>();
      final allowSecondPage = Completer<void>();
      final failedRepository = IsarCollectionsRepository(
        database,
        afterSubjectCandidateBootstrapPage: (pageNumber) async {
          if (pageNumber == 1) {
            firstPageCommitted.complete();
            await allowSecondPage.future;
          } else if (pageNumber == 2) {
            repositoryFailureReached.complete();
            throw StateError('Simulated process failure after page two.');
          }
        },
      );

      final collection = await failedRepository.createCollection(
        profileId: _profileId,
        name: 'Mountains',
        kind: CollectionKind.subject,
        subjectRule: const SubjectCollectionRule(visionLabel: 'mountain'),
        subjectRecipe: _recipe,
        subjectRootScopeKey: _rootScopeKey,
      );
      expect(collection.isInitializingSubjectCandidates, isTrue);
      await firstPageCommitted.future.timeout(const Duration(seconds: 10));
      final firstPageSummary = await failedRepository.pageCollections(
        profileId: _profileId,
      );
      expect(
        firstPageSummary.collections.single.pendingCount,
        256,
        reason: 'The first durable transaction must be bounded to one page.',
      );
      expect(
        firstPageSummary
            .collections
            .single
            .collection
            .isInitializingSubjectCandidates,
        isTrue,
      );
      expect(firstPageSummary.collections.single.memberCount, 0);

      final bootstrapRows = database.instance
          .collection<SubjectCandidateBootstrapRecord>();
      final firstCursor = await bootstrapRows
          .filter()
          .collectionIdEqualTo(collection.id)
          .findFirst();
      expect(firstCursor?.afterAssetId, isNotNull);

      allowSecondPage.complete();
      await repositoryFailureReached.future.timeout(
        const Duration(seconds: 10),
      );
      CollectionEntity? failedCollection;
      for (var attempt = 0; attempt < 100; attempt += 1) {
        failedCollection = await failedRepository.getCollection(
          profileId: _profileId,
          collectionId: collection.id,
        );
        if (failedCollection?.subjectCandidateBootstrapError != null) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(failedCollection?.subjectCandidateBootstrapError, isNotNull);
      final failedSummary = await failedRepository.pageCollections(
        profileId: _profileId,
      );
      expect(failedSummary.collections.single.pendingCount, 512);
      expect(
        failedSummary
            .collections
            .single
            .collection
            .subjectCandidateBootstrapError,
        isNotNull,
      );
      expect(
        failedSummary
            .collections
            .single
            .collection
            .isInitializingSubjectCandidates,
        isTrue,
      );
      final durableCursor = await bootstrapRows
          .filter()
          .collectionIdEqualTo(collection.id)
          .findFirst();
      expect(durableCursor?.afterAssetId, isNotNull);
      expect(durableCursor?.afterAssetId, isNot(firstCursor?.afterAssetId));
      final failedCursor = durableCursor?.afterAssetId;

      // A closed and reopened database models a process restart. Resume reads
      // the durable cursor rather than reseeding already committed candidates.
      await catalog.dispose();
      await database.close();
      await database.open();
      catalog = IsarLibraryMediaCatalog(database);
      final resumedBootstrapRows = database.instance
          .collection<SubjectCandidateBootstrapRecord>();
      final restartedRepository = IsarCollectionsRepository(database);
      final cursorBeforeResume = await resumedBootstrapRows
          .filter()
          .collectionIdEqualTo(collection.id)
          .findFirst();
      expect(cursorBeforeResume?.afterAssetId, failedCursor);
      await restartedRepository.resumePendingSubjectCandidateBootstraps(
        profileId: _profileId,
      );
      CollectionEntity? resumedCollection;
      for (var attempt = 0; attempt < 200; attempt += 1) {
        resumedCollection = await restartedRepository.getCollection(
          profileId: _profileId,
          collectionId: collection.id,
        );
        if (resumedCollection != null &&
            !resumedCollection.isInitializingSubjectCandidates) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(resumedCollection?.isInitializingSubjectCandidates, isFalse);
      expect(resumedCollection?.subjectCandidateBootstrapError, isNull);

      final finalSummary = await restartedRepository.pageCollections(
        profileId: _profileId,
      );
      expect(finalSummary.collections.single.pendingCount, 600);
      expect(finalSummary.collections.single.memberCount, 0);
      expect(
        finalSummary
            .collections
            .single
            .collection
            .isInitializingSubjectCandidates,
        isFalse,
      );
      expect(
        await resumedBootstrapRows
            .filter()
            .collectionIdEqualTo(collection.id)
            .findFirst(),
        isNull,
      );
      final confirmed = await restartedRepository.getMembers(
        profileId: _profileId,
        collectionId: collection.id,
      );
      expect(confirmed.totalCount, 0);

      final engine = IndexedSubjectSuggestionEngine(
        projections: restartedRepository,
        analysis: restartedRepository,
        collections: restartedRepository,
        catalog: catalog,
        evidenceIndex: evidenceIndex,
        metadataReader: _MetadataReader(<String, MediaAnalysisFileMetadata>{
          for (final source in <CollectionAsset>[
            for (var index = 0; index < 600; index += 1) _asset(index),
          ])
            source.path: MediaAnalysisFileMetadata(
              size: source.size,
              lastModified: source.lastModified,
            ),
        }),
      );
      final panelPage = await engine.pageCollectionCandidates(
        profileId: _profileId,
        collectionId: collection.id,
        recipe: _recipe,
        rootDirectoryIds: const <String>[],
        limit: 20,
      );
      expect(panelPage.items, hasLength(20));
      expect(panelPage.hasMore, isTrue);
    },
    skip: !canRun,
  );

  testWidgets('canceling subject review leaves candidates pending', (
    tester,
  ) async {
    final state = _ReviewState();
    final engine = _CancelReviewEngine(state);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          subjectSuggestionEngineProvider.overrideWithValue(engine),
          collectionAnalysisCoordinatorProvider.overrideWithValue(
            _Coordinator(),
          ),
          libraryMediaCatalogProvider.overrideWithValue(_ReviewCatalog()),
          collectionLifecycleStatusProvider.overrideWith(
            (ref) => Stream<CollectionLifecycleState>.value(
              const CollectionLifecycleState(
                profileId: _profileId,
                ready: true,
              ),
            ),
          ),
          subjectSuggestionGenerationProvider(
            _profileId,
          ).overrideWith((ref) => Stream<int>.value(0)),
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          thumbnailProvider.overrideWith(
            (ref, request) async => throw StateError('No decoder in test'),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const Key('open-subject-review'),
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(
                          title: const Text('Review'),
                          leading: IconButton(
                            key: const Key('cancel-subject-review'),
                            tooltip: 'Cancel review',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back),
                          ),
                        ),
                        body: SubjectCollectionReviewPanel(
                          profileId: _profileId,
                          collection: _subjectCollection(),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Review suggestion'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-subject-review')));
    await tester.pumpAndSettle();

    expect(find.text('Strong matches'), findsOneWidget);
    final checkbox = tester.widget<CheckboxListTile>(
      find.byType(CheckboxListTile).first,
    );
    expect(checkbox.value, isFalse);
    await tester.tap(find.byKey(const ValueKey<String>('subject-asset-1')));
    await tester.pumpAndSettle();
    expect(state.pendingCount, 35);
    expect(state.confirmedAssetIds, isEmpty);

    await tester.tap(find.byKey(const Key('cancel-subject-review')));
    await tester.pumpAndSettle();

    expect(state.pendingCount, 35);
    expect(state.confirmedAssetIds, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

CollectionEntity _subjectCollection() => CollectionEntity(
  id: 'subject-review',
  profileId: _profileId,
  kind: CollectionKind.subject,
  name: 'Mountains',
  subjectRule: const SubjectCollectionRule(visionLabel: 'mountain'),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

MediaCollection _media(int index, {String? name}) => MediaCollection(
  mediaId: 'media-$index',
  path: '/library/${name ?? 'mountain-$index.jpg'}',
  name: name ?? 'mountain-$index.jpg',
  type: MediaType.image,
  size: 1000,
  lastModified: _modifiedAt,
  tagIds: <String>[],
  directoryId: 'root-a',
  bookmarkData: 'profile-bookmark',
);

CollectionAsset _asset(int index, {String? name}) => CollectionAsset(
  mediaId: 'media-$index',
  path: '/library/${name ?? 'mountain-$index.jpg'}',
  revision: collectionAssetRevision(size: 1000, lastModified: _modifiedAt),
  type: MediaType.image,
  size: 1000,
  lastModified: _modifiedAt,
  directoryId: 'root-a',
  bookmarkData: 'profile-bookmark',
);

CollectionAssetRef _assetReference(int index, {String? name}) {
  final source = _asset(index, name: name);
  return CollectionAssetRef(
    assetId: 'asset-$index',
    profileId: _profileId,
    mediaId: source.mediaId,
    path: source.path,
    name: source.path.split('/').last,
    revision: source.revision,
    type: source.type,
    size: source.size,
    lastModified: source.lastModified,
    directoryId: source.directoryId,
    availability: CollectionAssetAvailability.available,
    lastObservedAt: _modifiedAt,
    bookmarkData: source.bookmarkData,
  );
}

CollectionAssetRecord _assetRecord(CollectionAssetRef reference) =>
    CollectionAssetRecord(
      assetId: reference.assetId,
      profileId: reference.profileId,
      mediaId: reference.mediaId,
      path: reference.path,
      name: reference.name,
      revision: reference.revision,
      type: reference.type,
      size: reference.size,
      lastModified: reference.lastModified,
      directoryId: reference.directoryId,
      tagIds: reference.tagIds,
      availability: reference.availability,
      lastObservedAt: reference.lastObservedAt,
      bookmarkData: reference.bookmarkData,
    );

SubjectEvidenceRecord _evidenceRecord(
  CollectionAssetRef asset, {
  String rootScopeKey = _rootScopeKey,
}) {
  final assetEvidenceKey = sha256
      .convert(
        utf8.encode(
          '${asset.profileId}\u0000${asset.assetId}'
          '\u0000$_recipe\u0000$rootScopeKey',
        ),
      )
      .toString();
  final scopeLabelKey = sha256
      .convert(
        utf8.encode(
          '${asset.profileId}\u0000$_recipe\u0000$rootScopeKey\u0000mountain',
        ),
      )
      .toString();
  final evidenceId = sha256
      .convert(
        utf8.encode(
          '${asset.profileId}\u0000${asset.assetId}\u0000$_recipe'
          '\u0000$rootScopeKey\u0000mountain',
        ),
      )
      .toString();
  return SubjectEvidenceRecord(
    evidenceId: evidenceId,
    profileId: asset.profileId,
    assetId: asset.assetId,
    assetEvidenceKey: assetEvidenceKey,
    scopeLabelKey: scopeLabelKey,
    mediaId: asset.mediaId,
    revision: asset.revision,
    recipe: _recipe,
    rootScopeKey: rootScopeKey,
    visionLabel: 'mountain',
    confidence: 0.91,
    isStrong: true,
    isPossible: true,
    updatedAt: _modifiedAt,
  );
}

final class _Coordinator extends Fake implements CollectionAnalysisCoordinator {
  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => const CollectionAnalysisSelection(
    subjectsEnabled: true,
    rootDirectoryIds: <String>[],
  );
}

final class _MetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  _MetadataReader(this._metadataByPath);

  final Map<String, MediaAnalysisFileMetadata> _metadataByPath;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async => _metadataByPath[path];
}

final class _ReviewState {
  int pendingCount = 35;
  final List<String> confirmedAssetIds = <String>[];
}

final class _CancelReviewEngine extends Fake
    implements SubjectSuggestionEngine {
  _CancelReviewEngine(this._state);

  final _ReviewState _state;

  @override
  Future<SubjectCollectionCandidatePage> pageCollectionCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    String? afterAssetId,
    int limit = 50,
  }) async => SubjectCollectionCandidatePage(
    items: <SubjectCollectionCandidate>[_candidate],
    nextCursor: null,
    hasMore: false,
  );

  @override
  Future<void> confirmSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  }) async {
    _state.confirmedAssetIds.addAll(
      candidates.map((candidate) => candidate.assetId),
    );
    _state.pendingCount -= candidates.length;
  }

  SubjectCollectionCandidate get _candidate => SubjectCollectionCandidate(
    assetId: 'asset-1',
    mediaId: 'media-1',
    path: '/library/mountain-1.jpg',
    revision: collectionAssetRevision(size: 1000, lastModified: _modifiedAt),
    type: MediaType.image,
    size: 1000,
    lastModified: _modifiedAt,
    directoryId: 'root-a',
    bookmarkData: 'profile-bookmark',
    visionLabel: 'mountain',
    recipe: _recipe,
    confidence: 0.91,
    strength: SubjectCandidateStrength.strong,
    bestVideoTimestampMs: null,
  );
}

final class _ReviewCatalog extends Fake implements LibraryMediaCatalog {
  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async => <String, LibraryCatalogAsset>{
    if (paths.contains('/library/mountain-1.jpg'))
      '/library/mountain-1.jpg': LibraryCatalogAsset(
        mediaId: 'media-1',
        path: '/library/mountain-1.jpg',
        name: 'mountain-1.jpg',
        revision: collectionAssetRevision(
          size: 1000,
          lastModified: _modifiedAt,
        ),
        type: MediaType.image,
        size: 1000,
        lastModified: _modifiedAt,
        directoryId: 'root-a',
        bookmarkData: 'profile-bookmark',
      ),
  };
}
