// Collections rebuild benchmark (P3).
//
// BEFORE (pre-fix, measured 2026-11-09 on d0caa06+5a08083 baseline) vs AFTER:
// | scenario                              | BEFORE | AFTER (asserted) |
// |---------------------------------------|--------|------------------|
// | A progress-only: card rebuilds       | 20     | 0                |
// | A cover lookups (getMember/resolve)   | 0      | 0 additional     |
// | A face-detail lookups                 | 0      | 0 additional     |
// | A pageCollections requests            | 0      | 0                |
// | B equivalent refresh: card rebuilds   | 4      | 0                |
// | B cover lookups                       | 0      | 0 additional     |
// | B pageCollections requests            | 1      | 1                |
// | C real change visible                 | yes    | yes              |
// | D insert: new cover lookups           | 1      | 1 (new card)     |
// | D unaffected elements preserved       | 0/0*   | all mounted      |
// | D scroll offset preserved             | yes    | yes              |
// *Pre-fix cards have no stable outer key, so no element is comparable;
// every mounted card rebuilt positionally instead.
// The BEFORE cells were recorded from a run of this file against the pre-fix
// screens (git stash the screen edits, keep this file, flutter test).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collections_screen.dart';
import 'package:media_fast_view/features/collections/presentation/screens/people_review_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_summary_card.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/people_face_preview.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

// Recorded BEFORE numbers (pre-fix run). AFTER assertions below require
// strictly lower rebuild counts for progress-only events.
const int kBeforeProgressRebuilds = 20; // scenario A: 4 cards x 5 events
const int kBeforeEquivalentRebuilds = 4; // scenario B: full page rebuilt
const int kBeforeInsertCoverCalls = 1; // scenario D: exactly-once new cover

void main() {
  testWidgets('collections rebuild benchmark: progress/refresh/insert churn', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const cardCount = 4;
    const progressEvents = 5;
    final progress = StreamController<CollectionAnalysisProgress>.broadcast();
    addTearDown(progress.close);
    final repository = _BenchmarkCollections(cardCount);
    addTearDown(repository.dispose);
    final catalog = _BenchmarkCatalog();
    final grouping = _BenchmarkGrouping();
    final people = _BenchmarkPeople();

    await _pumpBenchmark(
      tester,
      repository: repository,
      catalog: catalog,
      grouping: grouping,
      people: people,
      progress: progress.stream,
    );

    progress.add(_progress(scanned: 10, path: '/lib/a.jpg'));
    await tester.pumpAndSettle();
    expect(find.text('Album 00'), findsOneWidget);

    Map<String, CollectionSummaryCard> cardsById() {
      final found = <String, CollectionSummaryCard>{};
      for (final card in tester.widgetList<CollectionSummaryCard>(
        find.byType(CollectionSummaryCard),
      )) {
        found[card.summary.collection.id] = card;
      }
      return found;
    }

    Element? tryElement(Finder finder) =>
        finder.evaluate().isEmpty ? null : tester.element(finder);
    Finder outerKey(String id) =>
        find.byKey(ValueKey<String>('collection-card-$id'));

    final baseMembers = repository.memberCalls;
    final baseResolves = catalog.resolveCalls;
    final baseFaces = grouping.faceDetailsCalls;
    final basePages = repository.pageCollectionsRequests;

    // Scenario A: progress-only events (same statuses, new counters/paths).
    var progressRebuilds = 0;
    var previous = cardsById();
    expect(previous.length, cardCount);
    for (var i = 1; i <= progressEvents; i++) {
      progress.add(_progress(scanned: 10 + i, path: '/lib/file-$i.jpg'));
      await tester.pumpAndSettle();
      final current = cardsById();
      for (final id in previous.keys) {
        if (!identical(previous[id], current[id])) {
          progressRebuilds++;
        }
      }
      previous = current;
    }
    final progressMemberDelta = repository.memberCalls - baseMembers;
    final progressResolveDelta = catalog.resolveCalls - baseResolves;
    final progressFaceDelta = grouping.faceDetailsCalls - baseFaces;
    final progressPageDelta = repository.pageCollectionsRequests - basePages;
    debugPrint(
      'BENCH A progress-only: rebuilds=$progressRebuilds '
      '(cards=$cardCount events=$progressEvents) '
      'memberDelta=$progressMemberDelta resolveDelta=$progressResolveDelta '
      'faceDelta=$progressFaceDelta pageDelta=$progressPageDelta',
    );

    // Scenario B: equivalent background refresh (same canonical content).
    final beforeB = cardsById();
    final pagesBeforeB = repository.pageCollectionsRequests;
    repository.notifyChange();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final afterB = cardsById();
    var equivalentRebuilds = 0;
    for (final id in beforeB.keys) {
      if (!identical(beforeB[id], afterB[id])) {
        equivalentRebuilds++;
      }
    }
    final equivalentMemberDelta = repository.memberCalls - baseMembers;
    final equivalentResolveDelta = catalog.resolveCalls - baseResolves;
    final equivalentPageDelta =
        repository.pageCollectionsRequests - pagesBeforeB;
    debugPrint(
      'BENCH B equivalent refresh: rebuilds=$equivalentRebuilds '
      'memberDeltaTotal=$equivalentMemberDelta '
      'resolveDeltaTotal=$equivalentResolveDelta '
      'pageDelta=$equivalentPageDelta',
    );

    // Scenario C: real change (rename + new cover) propagates visibly.
    repository.rename(
      'album-01',
      'Renamed Album',
      coverAssetId: 'asset-new-01',
    );
    repository.notifyChange();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final renamedVisible = find.text('Renamed Album').evaluate().isNotEmpty;
    final membersAfterC = repository.memberCalls;
    debugPrint(
      'BENCH C real change: renamedVisible=$renamedVisible '
      'memberCalls=$membersAfterC',
    );

    // Scenario D: insert at front preserves unaffected cards + scroll.
    // Grow the page so the grid scrolls, then scroll before measuring.
    repository.addCards(8);
    repository.notifyChange();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    Finder gridScrollable() => find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    );
    await tester.drag(gridScrollable(), const Offset(0, -400));
    await tester.pumpAndSettle();
    double scrollPixels() =>
        tester.state<ScrollableState>(gridScrollable()).position.pixels;
    final scrollBefore = scrollPixels();
    final membersBeforeD = repository.memberCalls;
    final allIds = repository.ids;
    final preservedBefore = <String, Element?>{};
    for (final id in allIds) {
      preservedBefore[id] = tryElement(outerKey(id));
    }
    repository.insertFront('a-new', 'Brand New');
    repository.notifyChange();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final scrollAfter = scrollPixels();
    final insertMemberDelta = repository.memberCalls - membersBeforeD;
    var preservedCount = 0;
    var commonCount = 0;
    var missingKeys = 0;
    for (final id in allIds) {
      if (id == 'a-new') {
        continue;
      }
      final after = tryElement(outerKey(id));
      if (after == null) {
        // Not mounted after (or outer keys absent pre-fix): not comparable.
        if (preservedBefore[id] != null) {
          missingKeys++;
        }
      } else if (preservedBefore[id] != null) {
        commonCount++;
        if (identical(preservedBefore[id], after)) {
          preservedCount++;
        }
      }
    }
    final newCardVisible = find.text('Brand New').evaluate().isNotEmpty;
    debugPrint(
      'BENCH D insert: insertMemberDelta=$insertMemberDelta '
      'preserved=$preservedCount/common=$commonCount missingKeys=$missingKeys '
      'total=${allIds.length} '
      'newCardVisible=$newCardVisible '
      'scrollBefore=$scrollBefore scrollAfter=$scrollAfter',
    );

    debugPrint(
      'BENCH SUMMARY A=$progressRebuilds B=$equivalentRebuilds '
      'Dmembers=$insertMemberDelta Dpreserved=$preservedCount',
    );

    // AFTER assertions: strictly lower than the recorded BEFORE numbers.
    expect(progressRebuilds, 0);
    expect(progressMemberDelta, 0);
    expect(progressResolveDelta, 0);
    expect(progressFaceDelta, 0);
    expect(progressPageDelta, 0);
    expect(equivalentRebuilds, 0);
    expect(equivalentPageDelta, 1);
    expect(renamedVisible, isTrue);
    expect(newCardVisible, isTrue);
    expect(commonCount, greaterThan(0));
    expect(missingKeys, 0);
    expect(preservedCount, commonCount);
    expect(insertMemberDelta, 1);
    expect(scrollAfter, scrollBefore);
    // Documentation asserts kept intentionally: they always pass once the
    // AFTER asserts above pass, recording the BEFORE baseline for readers.
    expect(kBeforeProgressRebuilds, greaterThan(progressRebuilds));
    expect(kBeforeEquivalentRebuilds, greaterThan(equivalentRebuilds));
    // New covers resolve exactly once (parity with BEFORE: no extra churn).
    expect(insertMemberDelta, kBeforeInsertCoverCalls);
    expect(tester.takeException(), isNull);
  });
}

CollectionAnalysisProgress _progress({
  required int scanned,
  required String path,
}) => CollectionAnalysisProgress(
  profileId: 'profile-1',
  jobs: <CollectionAnalysisJobProgress>[
    CollectionAnalysisJobProgress(
      jobId: 'job-1',
      profileId: 'profile-1',
      kind: CollectionAnalysisJobKind.subjects,
      status: CollectionAnalysisJobStatus.running,
      rootDirectoryIds: const <String>['root-1'],
      counters: CollectionAnalysisCounters(scanned: scanned),
      currentPath: path,
      currentStage: 'Indexing',
    ),
  ],
);

Future<void> _pumpBenchmark(
  WidgetTester tester, {
  required _BenchmarkCollections repository,
  required _BenchmarkCatalog catalog,
  required _BenchmarkGrouping grouping,
  required _BenchmarkPeople people,
  required Stream<CollectionAnalysisProgress> progress,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        collectionsRepositoryProvider.overrideWithValue(repository),
        isarCollectionsRepositoryProvider.overrideWithValue(
          _EmptyAnalysisRepository(),
        ),
        libraryMediaCatalogProvider.overrideWithValue(catalog),
        peopleOrganizationRepositoryProvider.overrideWithValue(people),
        peopleGroupingServiceProvider.overrideWithValue(grouping),
        collectionLifecycleStatusProvider.overrideWith(
          (ref) => Stream<CollectionLifecycleState>.value(
            const CollectionLifecycleState(profileId: 'profile-1', ready: true),
          ),
        ),
        collectionAnalysisProgressProvider.overrideWith((ref) => progress),
        collectionAnalysisSelectionProvider(
          'profile-1',
        ).overrideWith((ref) async => null),
        peopleFaceCatalogGenerationProvider.overrideWith(
          (ref) => Stream<int>.value(0),
        ),
        trackedDirectoriesProvider.overrideWith((ref) async => const []),
        peopleSuggestionGenerationProvider(
          'profile-1',
        ).overrideWith((ref) => Stream<int>.value(0)),
        peopleNamedSuggestionGenerationProvider(
          'profile-1',
        ).overrideWith((ref) => Stream<int>.value(0)),
        thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
        thumbnailProvider.overrideWith(
          (ref, request) async => throw StateError('No decoder in test'),
        ),
      ],
      child: const MaterialApp(home: CollectionsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

final class _BenchmarkCollections extends Fake
    implements CollectionsRepository {
  _BenchmarkCollections(int count) {
    for (var i = 0; i < count; i++) {
      final id = 'album-${i.toString().padLeft(2, '0')}';
      _names[id] = 'Album ${i.toString().padLeft(2, '0')}';
      _covers[id] = 'asset-$id';
    }
  }

  final Map<String, String> _names = <String, String>{};
  final Map<String, String> _covers = <String, String>{};
  final List<String> _order = <String>[];
  final StreamController<void> _changes = StreamController<void>.broadcast();
  int memberCalls = 0;
  int pageCollectionsRequests = 0;
  bool _orderDirty = true;

  List<String> get _ids {
    if (_orderDirty) {
      _order
        ..clear()
        ..addAll(_names.keys.toList()..sort());
      _orderDirty = false;
    }
    return _order;
  }

  List<String> get ids => _ids.toList(growable: false);

  void addCards(int count) {
    final start = _names.length;
    for (var i = 0; i < count; i++) {
      final n = start + i;
      final id = 'album-${n.toString().padLeft(2, '0')}';
      _names[id] = 'Album ${n.toString().padLeft(2, '0')}';
      _covers[id] = 'asset-$id';
    }
    _orderDirty = true;
  }

  Future<void> dispose() => _changes.close();
  void notifyChange() => _changes.add(null);

  void rename(String id, String name, {String? coverAssetId}) {
    _names[id] = name;
    if (coverAssetId != null) {
      _covers[id] = coverAssetId;
    }
  }

  void insertFront(String id, String name) {
    // Caller uses an id that sorts before existing ids ('a-new').
    _names[id] = name;
    _covers[id] = 'asset-$id';
    _orderDirty = true;
  }

  CollectionSummary _fresh(String id) => CollectionSummary(
    collection: CollectionEntity(
      id: id,
      profileId: 'profile-1',
      kind: CollectionKind.manual,
      name: _names[id]!,
      coverAssetId: _covers[id],
      coverFaceAnchorId: 'anchor-$id',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
    memberCount: 3,
    availableCount: 3,
  );

  @override
  Stream<void> watchCollectionChanges({required String profileId}) async* {
    yield null;
    yield* _changes.stream;
  }

  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async {
    pageCollectionsRequests++;
    var result = _ids.map(_fresh).toList(growable: false);
    if (afterCollectionId != null) {
      result = result
          .where((s) => s.collection.id.compareTo(afterCollectionId) > 0)
          .toList(growable: false);
    }
    final page = result.take(limit).toList(growable: false);
    return CollectionSummaryPage(
      collections: page,
      nextCursor: result.length > limit ? page.last.collection.id : null,
      hasMore: result.length > limit,
    );
  }

  @override
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async {
    memberCalls++;
    final id = collectionId;
    return CollectionMember(
      asset: CollectionAssetRef(
        assetId: assetId,
        profileId: profileId,
        mediaId: 'media-$id',
        path: '/profile-1/$assetId.jpg',
        name: '$assetId.jpg',
        revision: 'r1',
        type: MediaType.image,
        size: 100,
        lastModified: DateTime.utc(2026),
        directoryId: 'root-1',
        availability: CollectionAssetAvailability.available,
        lastObservedAt: DateTime.utc(2026),
        bookmarkData: 'old-bookmark',
      ),
      contributions: const <CollectionMembershipContribution>[],
    );
  }

  @override
  Future<List<CollectionDecision>> getDecisions({
    required String profileId,
    CollectionDecisionKind? kind,
  }) async => const <CollectionDecision>[];
}

final class _BenchmarkCatalog extends Fake implements LibraryMediaCatalog {
  int resolveCalls = 0;

  @override
  int get generation => 1;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    resolveCalls++;
    return <String, LibraryCatalogAsset>{
      for (final path in paths)
        path: LibraryCatalogAsset(
          mediaId: 'current-$path',
          path: path,
          name: path.split('/').last,
          revision: 'r1',
          type: MediaType.image,
          size: 120,
          lastModified: DateTime.utc(2026, 2),
          directoryId: 'root-1',
          bookmarkData: 'fresh-profile-bookmark',
        ),
    };
  }
}

final class _BenchmarkPeople extends Fake
    implements PeopleOrganizationRepository {
  @override
  Future<FaceAssignment?> getFaceAssignment({
    required String profileId,
    required String anchorId,
  }) async {
    final collectionId = anchorId.startsWith('anchor-')
        ? anchorId.substring('anchor-'.length)
        : anchorId;
    return FaceAssignment(
      anchorId: anchorId,
      profileId: profileId,
      personCollectionId: collectionId,
      assignedAt: DateTime.utc(2026),
    );
  }
}

final class _BenchmarkGrouping extends Fake implements PeopleGroupingService {
  int faceDetailsCalls = 0;

  @override
  Future<PeopleGroupSuggestionFace?> getFaceDetails({
    required String profileId,
    required String anchorId,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    faceDetailsCalls++;
    final id = anchorId.startsWith('anchor-')
        ? anchorId.substring('anchor-'.length)
        : anchorId;
    final assetId = 'asset-$id';
    // The renamed card uses a fresh asset; resolve it from the anchor map.
    final resolvedAsset = assetId;
    return PeopleGroupSuggestionFace(
      anchorId: anchorId,
      assetId: resolvedAsset,
      mediaId: 'media-$id',
      path: '/profile-1/$resolvedAsset.jpg',
      revision: 'r1',
      sourceWidth: 1600,
      sourceHeight: 900,
      left: 0.6,
      top: 0.12,
      width: 0.16,
      height: 0.36,
      similarity: 1,
    );
  }
}

final class _EmptyAnalysisRepository extends Fake
    implements IsarCollectionsRepository {
  @override
  Future<List<CollectionProjection>> getProjectionPage({
    required String profileId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 256,
  }) async => const <CollectionProjection>[];
}
