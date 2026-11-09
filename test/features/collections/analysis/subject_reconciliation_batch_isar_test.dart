import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/services/isar_schemas.dart';
import 'package:media_fast_view/features/collections/data/analysis/indexed_subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collection_projection_repository.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const String _corePath =
    'macos/Flutter/ephemeral/.symlinks/plugins/'
    'isar_flutter_libs/macos/libisar.dylib';
const String _recipe = 'batch-reconcile-v1';

/// Delegates to the real catalog while counting bulk reads.
/// Production behavior is preserved; only call counts are observed.
final class _CountingCatalog implements LibraryMediaCatalog {
  _CountingCatalog(this._inner);

  final LibraryMediaCatalog _inner;
  int resolveCalls = 0;
  final List<int> distinctIdCounts = <int>[];

  @override
  int get generation => _inner.generation;

  @override
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  }) => _inner.pageVisibleMedia(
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
    resolveCalls++;
    distinctIdCounts.add(mediaIds.toSet().length);
    return _inner.resolveMediaIds(
      profileId: profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: rootDirectoryIds,
    );
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) => _inner.resolvePaths(
    profileId: profileId,
    paths: paths,
    rootDirectoryIds: rootDirectoryIds,
  );

  @override
  Future<LibraryCatalogDirectoryResolution?> resolveDestinationDirectory({
    required String path,
    String? bookmarkData,
  }) => _inner.resolveDestinationDirectory(
    path: path,
    bookmarkData: bookmarkData,
  );
}

/// Forces the engine's generation re-validation path while delegating
/// every read to the real catalog.
final class _GenerationBumpCatalog extends _CountingCatalog {
  _GenerationBumpCatalog(super.inner, this._sequence);

  final List<int> _sequence;
  var _reads = 0;

  @override
  int get generation {
    final value = _sequence[_reads.clamp(0, _sequence.length - 1)];
    _reads++;
    return value;
  }
}

/// Deletes one media row before delegating, simulating a catalog mutation
/// that lands during resolution. The bulk read then observes post-mutation
/// state, so the engine must prune rather than persist stale evidence.
final class _MutatingCatalog extends _CountingCatalog {
  _MutatingCatalog(super.inner, this._isar, this._victimMediaId);

  final Isar _isar;
  final String _victimMediaId;
  var _mutated = false;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    if (!_mutated) {
      _mutated = true;
      await _isar.writeTxn(() async {
        final id = mediaCollectionIdFromMediaId(_victimMediaId);
        await _isar.collection<MediaCollection>().delete(id);
      });
    }
    return super.resolveMediaIds(
      profileId: profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: rootDirectoryIds,
    );
  }
}

/// Mutates AFTER the bulk map is returned, hiding the generation bump until
/// the per-row loop: the first generation read after the mutation (the
/// engine's immediate post-bulk check) still sees the pre-mutation value,
/// simulating an Isar watch event that arrives asynchronously. Later reads
/// reveal the bump, so only per-row revalidation can catch the victim.
/// Delegates every read to the real catalog; only mutation timing is staged.
///
/// The hiding is keyed on mutation phase, not on a raw generation-read
/// count: exactly the next generation read after the staged mutation (the
/// engine's post-bulk check) is hidden, and every later read reveals the
/// bump. This stays correct regardless of how many generation reads the
/// engine issues around the second bulk read.
final class _PostBulkMutatingCatalog extends _CountingCatalog {
  _PostBulkMutatingCatalog(super.inner, this._isar, this._victimMediaId);

  final Isar _isar;
  final String _victimMediaId;
  var _mutated = false;
  // One-shot arm: the staged mutation fires on the FIRST resolveMediaIds
  // call regardless of how many ids it carries, so a future one-row page
  // still arms the mutation instead of passing vacuously. Later single-row
  // revalidations must not re-arm (guarded by _mutated).
  var _sawFirstResolve = false;
  var _hideNextGenerationRead = false;
  int? _preGeneration;

  @override
  int get generation {
    if (!_mutated) {
      return super.generation;
    }
    // Hide exactly the engine's post-bulk check following the staged
    // mutation; every per-row read afterwards observes the bump.
    if (_hideNextGenerationRead) {
      _hideNextGenerationRead = false;
      return _preGeneration ?? super.generation;
    }
    return (_preGeneration ?? super.generation) + 1;
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    // Stage on the first resolve call, not on id count: the engine always
    // issues the page-level bulk read first, and every later single-row
    // revalidation must observe (not re-arm) the staged mutation.
    final isFirstResolve = !_sawFirstResolve;
    _sawFirstResolve = true;
    final result = await super.resolveMediaIds(
      profileId: profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: rootDirectoryIds,
    );
    if (isFirstResolve && !_mutated) {
      _mutated = true;
      _preGeneration = super.generation;
      // Hide the engine's immediate post-bulk generation check so the
      // mutation is only observable once the per-row loop is running.
      _hideNextGenerationRead = true;
      await _isar.writeTxn(() async {
        final id = mediaCollectionIdFromMediaId(_victimMediaId);
        await _isar.collection<MediaCollection>().delete(id);
      });
    }
    return result;
  }
}

/// Forces BOTH generation revalidation paths in one run: the first bulk read
/// stages a bump that the engine's pre-second-resolve check observes (forcing
/// a second bulk read), and the second bulk read deletes the victim AFTER its
/// map snapshot while bumping again, so only per-row revalidation can catch
/// the stale victim entry. Phases are keyed on resolve call index (the engine
/// always issues the page bulk first, then at most one second bulk, then
/// per-row singles), never on id count. Delegates every read to the real
/// catalog; only mutation timing and the generation signal are staged.
final class _SecondResolveMutatingCatalog extends _CountingCatalog {
  _SecondResolveMutatingCatalog(super.inner, this._isar, this._victimMediaId);

  final Isar _isar;
  final String _victimMediaId;
  var _resolvesSeen = 0;
  var _bulksCompleted = 0;
  int? _baseGeneration;

  @override
  int get generation {
    final base = _baseGeneration ?? super.generation;
    if (_bulksCompleted == 0) {
      return base;
    }
    if (_bulksCompleted == 1) {
      return base + 1;
    }
    return base + 2;
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final callIndex = _resolvesSeen;
    _resolvesSeen++;
    if (callIndex == 0) {
      _baseGeneration ??= super.generation;
      final result = await super.resolveMediaIds(
        profileId: profileId,
        mediaIds: mediaIds,
        rootDirectoryIds: rootDirectoryIds,
      );
      // Bump once without touching Isar state: the pre-second-resolve check
      // observes the move and re-reads the page in bulk.
      _bulksCompleted = 1;
      return result;
    }
    if (callIndex == 1) {
      final result = await super.resolveMediaIds(
        profileId: profileId,
        mediaIds: mediaIds,
        rootDirectoryIds: rootDirectoryIds,
      );
      // Delete AFTER the second map snapshot so it goes stale, then bump
      // again: the engine already absorbed the first bump into its observed
      // generation, so only per-row revalidation observes this move.
      await _isar.writeTxn(() async {
        final id = mediaCollectionIdFromMediaId(_victimMediaId);
        await _isar.collection<MediaCollection>().delete(id);
      });
      _bulksCompleted = 2;
      return result;
    }
    return super.resolveMediaIds(
      profileId: profileId,
      mediaIds: mediaIds,
      rootDirectoryIds: rootDirectoryIds,
    );
  }
}

final class _MapMetadataReader extends Fake
    implements MediaAnalysisFileMetadataReader {
  _MapMetadataReader(this.metadataByPath);

  final Map<String, MediaAnalysisFileMetadata> metadataByPath;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async => metadataByPath[path];
}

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
    'stable 256-projection page resolves the catalog exactly once',
    () async {
      final fixture = await _Fixture.open(count: 256);
      addTearDown(fixture.close);
      final catalog = _CountingCatalog(fixture.catalog);
      final engine = fixture.engine(catalog);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      expect(result.processed, 256);
      expect(result.failed, 0);
      expect(catalog.resolveCalls, 1);
      expect(catalog.distinctIdCounts.single, 256);
      expect(catalog.distinctIdCounts.single, lessThanOrEqualTo(256));
      expect(result.hasMore, isTrue);
      expect(result.nextProjectionId, isNotNull);
      final tally = await fixture.evidenceIndex.countLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 256);
      expect(tally.possibleFiles, 256);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'repeated media IDs collapse into a single bounded bulk read',
    () async {
      final fixture = await _Fixture.open(count: 3);
      addTearDown(fixture.close);
      // Ten projections sharing three media rows.
      for (var index = 3; index < 10; index++) {
        await fixture.addProjection(index: index, mediaIndex: index % 3);
      }
      final catalog = _CountingCatalog(fixture.catalog);
      final engine = fixture.engine(catalog);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      expect(result.processed, 10);
      expect(result.failed, 0);
      expect(catalog.resolveCalls, 1);
      expect(catalog.distinctIdCounts.single, 3);
      final tally = await fixture.evidenceIndex.countLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 10);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'stale revisions prune evidence without persisting replacements',
    () async {
      final fixture = await _Fixture.open(count: 2);
      addTearDown(fixture.close);
      // Seed index rows at the old revision, then the catalog holds the
      // current revision while projections still carry the stale one.
      for (var index = 0; index < 2; index++) {
        await fixture.evidenceIndex.replaceAssetEvidence(
          SubjectAssetEvidence(
            profileId: 'profile-a',
            assetId: 'stable-$index',
            mediaId: 'media-$index',
            revision: 'stale-revision-$index',
            recipe: _recipe,
            rootScopeKey: 'all',
            labels: const <SubjectLabelEvidence>[
              SubjectLabelEvidence(visionLabel: 'tree', confidence: 0.9),
            ],
            updatedAt: DateTime.utc(2026),
          ),
        );
        await fixture.repository.upsertSubjectProjection(
          SubjectClassificationProjection(
            profileId: 'profile-a',
            assetId: 'stable-$index-stale',
            mediaId: 'media-$index',
            revision: 'stale-revision-$index',
            recipe: _recipe,
            updatedAt: DateTime.utc(2026),
            payload: jsonEncode(<String, Object?>{
              'subjects': <String, double>{'tree': 0.9},
            }),
          ),
        );
      }
      final catalog = _CountingCatalog(fixture.catalog);
      final engine = fixture.engine(catalog);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 256,
      );

      expect(catalog.resolveCalls, 1);
      expect(result.failed, 0);
      expect(result.processed, 4);
      final tally = await fixture.evidenceIndex.countLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      // The two pre-seeded stale rows are gone; only stable rows remain.
      expect(tally.strongFiles, 2);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'malformed payloads fail while siblings still reconcile in one read',
    () async {
      final fixture = await _Fixture.open(count: 2);
      addTearDown(fixture.close);
      await fixture.repository.upsertSubjectProjection(
        SubjectClassificationProjection(
          profileId: 'profile-a',
          assetId: 'stable-malformed',
          mediaId: 'media-0',
          revision: fixture.revisionOf(0),
          recipe: _recipe,
          updatedAt: DateTime.utc(2026),
          payload: 'not-json{{{',
        ),
      );
      final catalog = _CountingCatalog(fixture.catalog);
      final engine = fixture.engine(catalog);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 256,
      );

      expect(catalog.resolveCalls, 1);
      expect(result.failed, 1);
      expect(result.processed, 2);
      final tally = await fixture.evidenceIndex.countLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 2);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'hidden files and physical replacements prune in one bulk read',
    () async {
      final fixture = await _Fixture.open(count: 2);
      addTearDown(fixture.close);
      // Projection for a media row outside every visible root.
      await fixture.addHiddenMedia(index: 90);
      await fixture.repository.upsertSubjectProjection(
        SubjectClassificationProjection(
          profileId: 'profile-a',
          assetId: 'stable-hidden',
          mediaId: 'media-hidden-90',
          revision: fixture.revisionOfHidden(90),
          recipe: _recipe,
          updatedAt: DateTime.utc(2026),
          payload: jsonEncode(<String, Object?>{
            'subjects': <String, double>{'tree': 0.9},
          }),
        ),
      );
      // Physical replacement: catalog revision matches the projection, but
      // the file on disk changed, so the engine must prune.
      fixture.metadataByPath['/batch-lib/file-1.jpg'] =
          MediaAnalysisFileMetadata(
            size: 999999,
            lastModified: DateTime.utc(2026, 5, 5),
          );
      final catalog = _CountingCatalog(fixture.catalog);
      final engine = fixture.engine(catalog);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
        limit: 256,
      );

      expect(catalog.resolveCalls, 1);
      expect(result.failed, 0);
      // Two stable rows plus one hidden prune; the physically-replaced
      // file-1 prunes instead of indexing.
      expect(result.processed, 3);
      final tally = await fixture.evidenceIndex.countLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 1);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'catalog mutation during resolution never persists stale evidence',
    () async {
      final fixture = await _Fixture.open(count: 4);
      addTearDown(fixture.close);
      final mutating = _MutatingCatalog(
        fixture.catalog,
        fixture.isar,
        'media-2',
      );
      final engine = fixture.engine(mutating);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      expect(mutating.resolveCalls, 1);
      expect(result.failed, 0);
      expect(result.processed, 4);
      final page = await fixture.evidenceIndex.pageAssetsForLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
        minimumConfidence: 0.20,
      );
      expect(
        page.evidence.map((item) => item.assetId),
        isNot(contains('stable-2')),
      );
      expect(page.evidence, hasLength(3));
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'catalog mutation after the bulk read never persists stale evidence',
    () async {
      final fixture = await _Fixture.open(count: 4);
      addTearDown(fixture.close);
      // Deletes media-2 AFTER the bulk map is returned but hides the
      // generation bump through the engine's immediate post-bulk check, so
      // only per-row revalidation can observe the vanished row.
      final mutating = _PostBulkMutatingCatalog(
        fixture.catalog,
        fixture.isar,
        'media-2',
      );
      final engine = fixture.engine(mutating);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      expect(result.failed, 0);
      expect(result.processed, 4);
      // One bulk read plus one single-row revalidation per persist-candidate
      // row once the move is observed.
      expect(mutating.resolveCalls, 5);
      final page = await fixture.evidenceIndex.pageAssetsForLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
        minimumConfidence: 0.20,
      );
      expect(
        page.evidence.map((item) => item.assetId),
        isNot(contains('stable-2')),
      );
      expect(page.evidence, hasLength(3));
      // The victim's subject candidates must not be reconciled either.
      final victimEvidence = await fixture.evidenceIndex.getAssetForLabel(
        profileId: 'profile-a',
        assetId: 'stable-2',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(victimEvidence, isNull);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'generation change during resolution revalidates with a second read',
    () async {
      final fixture = await _Fixture.open(count: 4);
      addTearDown(fixture.close);
      final catalog = _GenerationBumpCatalog(fixture.catalog, const <int>[
        10,
        11,
        11,
      ]);
      final engine = fixture.engine(catalog);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      expect(catalog.resolveCalls, 2);
      expect(result.processed, 4);
      expect(result.failed, 0);
      final tally = await fixture.evidenceIndex.countLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(tally.strongFiles, 4);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test(
    'second resolve observes a newer generation and revalidates every row',
    () async {
      final fixture = await _Fixture.open(count: 4);
      addTearDown(fixture.close);
      // First bulk stages a generation bump (forcing the engine's second bulk
      // read); the second bulk deletes media-2 after its map snapshot and
      // bumps again, so only per-row single-row revalidation can prune the
      // stale victim entry.
      final mutating = _SecondResolveMutatingCatalog(
        fixture.catalog,
        fixture.isar,
        'media-2',
      );
      final engine = fixture.engine(mutating);

      final result = await engine.reconcilePage(
        profileId: 'profile-a',
        rootDirectoryIds: const <String>[],
      );

      expect(result.failed, 0);
      expect(result.processed, 4);
      // Two page-level bulk reads plus one single-row revalidation per
      // persist-candidate row once the second move is observed.
      expect(mutating.resolveCalls, 6);
      expect(mutating.distinctIdCounts.take(2), everyElement(4));
      expect(mutating.distinctIdCounts.skip(2), everyElement(1));
      final page = await fixture.evidenceIndex.pageAssetsForLabel(
        profileId: 'profile-a',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
        minimumConfidence: 0.20,
      );
      expect(
        page.evidence.map((item) => item.assetId),
        isNot(contains('stable-2')),
      );
      expect(page.evidence, hasLength(3));
      // The victim's subject candidates must not be reconciled either.
      final victimEvidence = await fixture.evidenceIndex.getAssetForLabel(
        profileId: 'profile-a',
        assetId: 'stable-2',
        recipe: _recipe,
        rootScopeKey: 'all',
        visionLabel: 'tree',
      );
      expect(victimEvidence, isNull);
    },
    skip: canRun ? false : 'Requires the bundled macOS Isar core.',
  );

  test('member page uniformity guard rejects mixed profiles/collections', () {
    CollectionMemberRecord row({
      required String profileId,
      required String collectionId,
      required String assetId,
    }) => CollectionMemberRecord(
      memberId: '$collectionId:$assetId',
      profileId: profileId,
      collectionId: collectionId,
      assetId: assetId,
      contributionCount: 0,
      availability: CollectionAssetAvailability.available,
    );
    expect(
      () => IsarCollectionsRepository.assertUniformMemberPage(
        <CollectionMemberRecord>[
          row(profileId: 'p', collectionId: 'c', assetId: 'a1'),
          row(profileId: 'p', collectionId: 'c', assetId: 'a2'),
        ],
        'p',
        'c',
      ),
      returnsNormally,
    );
    expect(
      () => IsarCollectionsRepository.assertUniformMemberPage(
        <CollectionMemberRecord>[
          row(profileId: 'p', collectionId: 'c', assetId: 'a1'),
          row(profileId: 'p', collectionId: 'other', assetId: 'a2'),
        ],
        'p',
        'c',
      ),
      throwsStateError,
    );
    expect(
      () => IsarCollectionsRepository.assertUniformMemberPage(
        <CollectionMemberRecord>[
          row(profileId: 'p', collectionId: 'c', assetId: 'a1'),
          row(profileId: 'other', collectionId: 'c', assetId: 'a2'),
        ],
        'p',
        'c',
      ),
      throwsStateError,
    );
  });
}

final class _Fixture {
  _Fixture._(
    this.directory,
    this.database,
    this.isar,
    this.catalog,
    this.repository,
    this.evidenceIndex,
    this.metadataByPath,
    this.revisions,
  );

  final Directory directory;
  final IsarDatabase database;
  final Isar isar;
  final IsarLibraryMediaCatalog catalog;
  final IsarCollectionsRepository repository;
  final IsarSubjectEvidenceIndex evidenceIndex;
  final Map<String, MediaAnalysisFileMetadata> metadataByPath;
  final Map<int, String> revisions;

  static Future<_Fixture> open({required int count}) async {
    final directory = await Directory.systemTemp.createTemp(
      'subject-reconcile-batch-',
    );
    final database = IsarDatabase(
      schemas: isarCollectionSchemas,
      name: 'reconcile_batch_${DateTime.now().microsecondsSinceEpoch}',
      directoryResolver: () async => directory,
    );
    await database.open();
    final isar = database.instance;
    final stamp = DateTime.utc(2026, 1, 1);
    await isar.writeTxn(() async {
      await isar.collection<DirectoryCollection>().put(
        DirectoryCollection(
          directoryId: 'batch-root',
          path: '/batch-lib',
          name: 'batch-lib',
          tagIds: const <String>[],
          profileIds: const <String>['profile-a'],
          lastModified: stamp,
        ),
      );
      await isar.collection<MediaCollection>().putAll(<MediaCollection>[
        for (var index = 0; index < count; index++)
          MediaCollection(
            mediaId: 'media-$index',
            path: '/batch-lib/file-$index.jpg',
            name: 'file-$index.jpg',
            type: MediaType.image,
            size: 1000 + index,
            lastModified: stamp,
            tagIds: const <String>[],
            directoryId: 'batch-root',
          ),
      ]);
    });
    final catalog = IsarLibraryMediaCatalog(database);
    final repository = IsarCollectionsRepository(database);
    final evidenceIndex = IsarSubjectEvidenceIndex(database: database);
    final metadataByPath = <String, MediaAnalysisFileMetadata>{
      for (var index = 0; index < count; index++)
        '/batch-lib/file-$index.jpg': MediaAnalysisFileMetadata(
          size: 1000 + index,
          lastModified: stamp,
        ),
    };
    final revisions = <int, String>{
      for (var index = 0; index < count; index++)
        index: collectionAssetRevision(size: 1000 + index, lastModified: stamp),
    };
    final fixture = _Fixture._(
      directory,
      database,
      isar,
      catalog,
      repository,
      evidenceIndex,
      metadataByPath,
      revisions,
    );
    for (var index = 0; index < count; index++) {
      await fixture.addProjection(index: index, mediaIndex: index);
    }
    return fixture;
  }

  String revisionOf(int mediaIndex) => revisions[mediaIndex]!;

  String revisionOfHidden(int index) =>
      collectionAssetRevision(size: 1000, lastModified: DateTime.utc(2026));

  Future<void> addProjection({
    required int index,
    required int mediaIndex,
  }) async {
    await repository.upsertSubjectProjection(
      SubjectClassificationProjection(
        profileId: 'profile-a',
        assetId: 'stable-$index',
        mediaId: 'media-$mediaIndex',
        revision: revisions[mediaIndex]!,
        recipe: _recipe,
        updatedAt: DateTime.utc(2026),
        payload: jsonEncode(<String, Object?>{
          'subjects': <String, double>{'tree': 0.9},
        }),
      ),
    );
  }

  Future<void> addHiddenMedia({required int index}) async {
    final stamp = DateTime.utc(2026, 1, 1);
    await isar.writeTxn(() async {
      await isar.collection<MediaCollection>().put(
        MediaCollection(
          mediaId: 'media-hidden-$index',
          path: '/outside/hidden-$index.jpg',
          name: 'hidden-$index.jpg',
          type: MediaType.image,
          size: 1000,
          lastModified: stamp,
          tagIds: const <String>[],
          directoryId: 'outside',
        ),
      );
    });
  }

  IndexedSubjectSuggestionEngine engine(LibraryMediaCatalog catalog) =>
      IndexedSubjectSuggestionEngine(
        projections: repository,
        analysis: repository,
        collections: repository,
        catalog: catalog,
        evidenceIndex: evidenceIndex,
        metadataReader: _MapMetadataReader(metadataByPath),
      );

  Future<void> close() async {
    await catalog.dispose();
    await database.close();
    await directory.delete(recursive: true);
  }
}
