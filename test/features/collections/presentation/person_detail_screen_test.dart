import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/screens/person_detail_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/named_person_suggestion_generation.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

void main() {
  testWidgets('named review separates matches and confirms only selected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final grouping = _Grouping();
    final generations = StreamController<int>();
    addTearDown(generations.close);
    generations.add(0);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          collectionsRepositoryProvider.overrideWithValue(_Collections()),
          peopleOrganizationRepositoryProvider.overrideWithValue(_PeopleRepo()),
          peopleGroupingServiceProvider.overrideWithValue(grouping),
          collectionAnalysisCoordinatorProvider.overrideWithValue(
            _Coordinator(),
          ),
          libraryMediaCatalogProvider.overrideWithValue(_Catalog()),
          collectionLifecycleStatusProvider.overrideWith(
            (ref) => Stream<CollectionLifecycleState>.value(
              const CollectionLifecycleState(
                profileId: 'profile-1',
                ready: true,
              ),
            ),
          ),
          namedPersonSuggestionGenerationProvider((
            profileId: 'profile-1',
            collectionId: 'person-1',
          )).overrideWith((ref) => generations.stream),
        ],
        child: const MaterialApp(
          home: PersonDetailScreen(
            collectionId: 'person-1',
            directoryPaths: <String>['/profile-1'],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Needs review'));
    await tester.pumpAndSettle();
    expect(find.text('Strong matches'), findsOneWidget);
    expect(find.text('Possible matches · verify carefully'), findsOneWidget);
    expect(grouping.pageCalls, 1);

    generations.add(1);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const Key('named-person-new-suggestions')),
          )
          .onPressed,
      isNotNull,
    );
    expect(grouping.pageCalls, 1);
    await tester.tap(find.byKey(const Key('named-person-new-suggestions')));
    await tester.pumpAndSettle();
    expect(grouping.pageCalls, 2);

    await tester.tap(
      find.byKey(const ValueKey<String>('named-match-anchor-strong-person-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('named-person-confirm-selected')));
    await tester.pumpAndSettle();

    expect(grouping.confirmedAnchorIds, <String>['anchor-strong']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('folder scope reaches confirmed and needs-review pages', (
    tester,
  ) async {
    const directoryPaths = <String>['/profile-1'];
    final grouping = _Grouping();
    final people = _PeopleRepo(includeAssignedFace: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          collectionsRepositoryProvider.overrideWithValue(_Collections()),
          peopleOrganizationRepositoryProvider.overrideWithValue(people),
          peopleGroupingServiceProvider.overrideWithValue(grouping),
          collectionAnalysisCoordinatorProvider.overrideWithValue(
            _Coordinator(),
          ),
          libraryMediaCatalogProvider.overrideWithValue(_Catalog()),
          collectionLifecycleStatusProvider.overrideWith(
            (ref) => Stream<CollectionLifecycleState>.value(
              const CollectionLifecycleState(
                profileId: 'profile-1',
                ready: true,
              ),
            ),
          ),
          namedPersonSuggestionGenerationProvider((
            profileId: 'profile-1',
            collectionId: 'person-1',
          )).overrideWith((ref) => Stream<int>.value(0)),
        ],
        child: const MaterialApp(
          home: PersonDetailScreen(
            collectionId: 'person-1',
            directoryPaths: directoryPaths,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(people.requestedDirectoryPaths, directoryPaths);
    expect(grouping.faceDetailsDirectoryPaths, directoryPaths);
    await tester.tap(find.text('Needs review'));
    await tester.pumpAndSettle();
    expect(grouping.namedSuggestionDirectoryPaths, directoryPaths);
    await tester.tap(
      find.byKey(const ValueKey<String>('named-match-anchor-strong-person-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('named-person-confirm-selected')));
    await tester.pumpAndSettle();
    expect(grouping.confirmedNamedSuggestionDirectoryPaths, directoryPaths);
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirmed face can move to an existing person without merging', (
    tester,
  ) async {
    final grouping = _Grouping();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          collectionsRepositoryProvider.overrideWithValue(_Collections()),
          peopleOrganizationRepositoryProvider.overrideWithValue(
            _PeopleRepo(includeAssignedFace: true),
          ),
          peopleGroupingServiceProvider.overrideWithValue(grouping),
          collectionAnalysisCoordinatorProvider.overrideWithValue(
            _Coordinator(),
          ),
          libraryMediaCatalogProvider.overrideWithValue(_Catalog()),
          collectionLifecycleStatusProvider.overrideWith(
            (ref) => Stream<CollectionLifecycleState>.value(
              const CollectionLifecycleState(
                profileId: 'profile-1',
                ready: true,
              ),
            ),
          ),
          namedPersonSuggestionGenerationProvider((
            profileId: 'profile-1',
            collectionId: 'person-1',
          )).overrideWith((ref) => Stream<int>.value(0)),
        ],
        child: const MaterialApp(
          home: PersonDetailScreen(
            collectionId: 'person-1',
            directoryPaths: <String>['/profile-1'],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('person-face-anchor-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('move-selected-existing-person')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Taylor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move selected faces'));
    await tester.pumpAndSettle();

    expect(grouping.movedFrom, 'person-1');
    expect(grouping.movedTo, 'person-2');
    expect(grouping.movedAnchorIds, <String>['anchor-1']);
    expect(grouping.movedDirectoryPaths, <String>['/profile-1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('removal submits one batch with the captured folder scope', (
    tester,
  ) async {
    final people = _PeopleRepo(
      includeAssignedFace: true,
      assignedAnchorIds: const <String>['anchor-1', 'anchor-2'],
    );
    await _pumpActionDetail(tester, people: people);

    await tester.tap(find.byKey(const Key('person-face-anchor-1')));
    await tester.tap(find.byKey(const Key('person-face-anchor-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from person'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove photos'));
    await tester.pumpAndSettle();

    expect(people.removePhotosCalls, 1);
    expect(people.removedRevisionsByAssetId, <String, String>{
      'asset-anchor-1': 'revision-anchor-1',
      'asset-anchor-2': 'revision-anchor-2',
    });
    expect(people.removeDirectoryPaths, <String>['/profile-1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejection submits one batch with the captured folder scope', (
    tester,
  ) async {
    final people = _PeopleRepo(
      includeAssignedFace: true,
      assignedAnchorIds: const <String>['anchor-1', 'anchor-2'],
    );
    await _pumpActionDetail(tester, people: people);

    await tester.tap(find.byKey(const Key('person-face-anchor-1')));
    await tester.tap(find.byKey(const Key('person-face-anchor-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('These are not this person'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct assignments'));
    await tester.pumpAndSettle();

    expect(people.rejectFacesCalls, 1);
    expect(people.rejectedRevisionsByAnchorId, <String, String>{
      'anchor-1': 'revision-anchor-1',
      'anchor-2': 'revision-anchor-2',
    });
    expect(people.rejectDirectoryPaths, <String>['/profile-1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filter change during removal confirmation skips the batch', (
    tester,
  ) async {
    final people = _PeopleRepo(includeAssignedFace: true);
    final hostKey = GlobalKey<_PersonDetailHarnessState>();
    final container = await _pumpActionDetail(
      tester,
      people: people,
      hostKey: hostKey,
    );
    final revisionBefore = container.read(collectionsRevisionProvider);

    await tester.tap(find.byKey(const Key('person-face-anchor-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from person'));
    await tester.pumpAndSettle();
    hostKey.currentState!.updateDirectoryPaths(const <String>[
      '/profile-1/subfolder',
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove photos'));
    await tester.pumpAndSettle();

    expect(people.removePhotosCalls, 0);
    expect(container.read(collectionsRevisionProvider), revisionBefore);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile change during rejection confirmation skips the batch', (
    tester,
  ) async {
    final people = _PeopleRepo(includeAssignedFace: true);
    final container = await _pumpActionDetail(tester, people: people);
    final revisionBefore = container.read(collectionsRevisionProvider);

    await tester.tap(find.byKey(const Key('person-face-anchor-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('These are not this person'));
    await tester.pumpAndSettle();
    container.read(activeProfileIdProvider.notifier).state = 'profile-2';
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct assignments'));
    await tester.pumpAndSettle();

    expect(people.rejectFacesCalls, 0);
    expect(container.read(collectionsRevisionProvider), revisionBefore);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<ProviderContainer> _pumpActionDetail(
  WidgetTester tester, {
  required _PeopleRepo people,
  GlobalKey<_PersonDetailHarnessState>? hostKey,
}) async {
  final grouping = _Grouping();
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        collectionsRepositoryProvider.overrideWithValue(_Collections()),
        peopleOrganizationRepositoryProvider.overrideWithValue(people),
        peopleGroupingServiceProvider.overrideWithValue(grouping),
        collectionAnalysisCoordinatorProvider.overrideWithValue(_Coordinator()),
        libraryMediaCatalogProvider.overrideWithValue(_Catalog()),
        collectionLifecycleStatusProvider.overrideWith(
          (ref) => Stream<CollectionLifecycleState>.value(
            const CollectionLifecycleState(profileId: 'profile-1', ready: true),
          ),
        ),
        namedPersonSuggestionGenerationProvider((
          profileId: 'profile-1',
          collectionId: 'person-1',
        )).overrideWith((ref) => Stream<int>.value(0)),
      ],
      child: MaterialApp(
        home: _PersonDetailHarness(
          key: hostKey,
          directoryPaths: const <String>['/profile-1'],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(PersonDetailScreen)),
  );
}

class _PersonDetailHarness extends StatefulWidget {
  const _PersonDetailHarness({super.key, required this.directoryPaths});

  final List<String> directoryPaths;

  @override
  State<_PersonDetailHarness> createState() => _PersonDetailHarnessState();
}

class _PersonDetailHarnessState extends State<_PersonDetailHarness> {
  late List<String> _directoryPaths = List<String>.unmodifiable(
    widget.directoryPaths,
  );

  void updateDirectoryPaths(List<String> directoryPaths) {
    setState(() {
      _directoryPaths = List<String>.unmodifiable(directoryPaths);
    });
  }

  @override
  Widget build(BuildContext context) => PersonDetailScreen(
    collectionId: 'person-1',
    directoryPaths: _directoryPaths,
  );
}

CollectionEntity _person() => CollectionEntity(
  id: 'person-1',
  profileId: 'profile-1',
  kind: CollectionKind.person,
  name: 'Avery',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

final class _Coordinator extends Fake implements CollectionAnalysisCoordinator {
  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => const CollectionAnalysisSelection(
    peopleEnabled: true,
    rootDirectoryIds: <String>[],
  );
}

final class _Collections extends Fake implements CollectionsRepository {
  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async => collectionId == 'person-1' ? _person() : null;

  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async => CollectionSummaryPage(
    collections: <CollectionSummary>[
      CollectionSummary(
        collection: CollectionEntity(
          id: 'person-2',
          profileId: profileId,
          kind: CollectionKind.person,
          name: 'Taylor',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
        memberCount: 0,
        availableCount: 0,
      ),
    ],
    nextCursor: null,
    hasMore: false,
  );
}

final class _PeopleRepo extends Fake implements PeopleOrganizationRepository {
  _PeopleRepo({
    this.includeAssignedFace = false,
    this.assignedAnchorIds = const <String>['anchor-1'],
  });

  final bool includeAssignedFace;
  final List<String> assignedAnchorIds;
  List<String> requestedDirectoryPaths = <String>[];
  int removePhotosCalls = 0;
  Map<String, String> removedRevisionsByAssetId = const <String, String>{};
  List<String> removeDirectoryPaths = <String>[];
  int rejectFacesCalls = 0;
  Map<String, String> rejectedRevisionsByAnchorId = const <String, String>{};
  List<String> rejectDirectoryPaths = <String>[];

  @override
  Future<List<FaceAssignment>> pageFaceAssignments({
    required String profileId,
    required String personCollectionId,
    String? afterAnchorId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  }) async {
    requestedDirectoryPaths = List<String>.of(directoryPaths);
    return includeAssignedFace
        ? assignedAnchorIds
              .map(
                (anchorId) => FaceAssignment(
                  anchorId: anchorId,
                  profileId: profileId,
                  personCollectionId: personCollectionId,
                  assignedAt: DateTime.utc(2026),
                ),
              )
              .toList(growable: false)
        : const <FaceAssignment>[];
  }

  @override
  Future<void> removePersonPhotos({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
    List<String> directoryPaths = const <String>[],
  }) async {
    removePhotosCalls++;
    removedRevisionsByAssetId = Map<String, String>.of(revisionsByAssetId);
    removeDirectoryPaths = List<String>.of(directoryPaths);
  }

  @override
  Future<void> rejectFaces({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAnchorId,
    List<String> directoryPaths = const <String>[],
  }) async {
    rejectFacesCalls++;
    rejectedRevisionsByAnchorId = Map<String, String>.of(revisionsByAnchorId);
    rejectDirectoryPaths = List<String>.of(directoryPaths);
  }
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async => const <String, LibraryCatalogAsset>{};
}

final class _Grouping extends Fake implements PeopleGroupingService {
  final List<String> confirmedAnchorIds = <String>[];
  int pageCalls = 0;
  String? movedFrom;
  String? movedTo;
  List<String> movedAnchorIds = <String>[];
  List<String> faceDetailsDirectoryPaths = <String>[];
  List<String> namedSuggestionDirectoryPaths = <String>[];
  List<String> movedDirectoryPaths = <String>[];
  List<String> confirmedNamedSuggestionDirectoryPaths = <String>[];

  @override
  Future<PeopleGroupSuggestionFace?> getFaceDetails({
    required String profileId,
    required String anchorId,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    faceDetailsDirectoryPaths = List<String>.of(directoryPaths);
    return _face(anchorId);
  }

  @override
  Future<PeopleNamedPersonSuggestionPage> pageNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 50,
    bool strongOnly = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    namedSuggestionDirectoryPaths = List<String>.of(directoryPaths);
    pageCalls++;
    return PeopleNamedPersonSuggestionPage(
      items: <PeopleNamedPersonSuggestion>[
        _suggestion('anchor-strong', PeopleNamedSuggestionConfidence.strong),
        _suggestion(
          'anchor-possible',
          PeopleNamedSuggestionConfidence.possible,
        ),
      ],
      nextCursor: null,
      hasMore: false,
    );
  }

  @override
  Future<void> confirmNamedPersonSuggestions({
    required String profileId,
    required String personCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    confirmedAnchorIds.addAll(anchorIds);
    confirmedNamedSuggestionDirectoryPaths = List<String>.of(directoryPaths);
  }

  @override
  Future<void> moveFacesToPerson({
    required String profileId,
    required String sourcePersonCollectionId,
    required String targetPersonCollectionId,
    required List<String> anchorIds,
    required List<String> rootDirectoryIds,
    bool overrideDifferentPersonConflict = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    movedDirectoryPaths = List<String>.of(directoryPaths);
    movedFrom = sourcePersonCollectionId;
    movedTo = targetPersonCollectionId;
    movedAnchorIds = List<String>.of(anchorIds);
  }

  PeopleNamedPersonSuggestion _suggestion(
    String anchorId,
    PeopleNamedSuggestionConfidence confidence,
  ) => PeopleNamedPersonSuggestion(
    projectionId: 'proposal-$anchorId',
    personCollectionId: 'person-1',
    personName: 'Avery',
    confidence: confidence,
    similarity: confidence == PeopleNamedSuggestionConfidence.strong
        ? 0.92
        : 0.68,
    margin: confidence == PeopleNamedSuggestionConfidence.strong ? 0.30 : 0.09,
    face: PeopleGroupSuggestionFace(
      anchorId: anchorId,
      assetId: 'asset-$anchorId',
      mediaId: 'media-$anchorId',
      path: '/profile-1/$anchorId.jpg',
      revision: 'revision-$anchorId',
      sourceWidth: 1200,
      sourceHeight: 800,
      left: 0.2,
      top: 0.2,
      width: 0.3,
      height: 0.3,
      similarity: 0.92,
    ),
  );
}

PeopleGroupSuggestionFace _face(String anchorId) => PeopleGroupSuggestionFace(
  anchorId: anchorId,
  assetId: 'asset-$anchorId',
  mediaId: 'media-$anchorId',
  path: '/profile-1/$anchorId.jpg',
  revision: 'revision-$anchorId',
  sourceWidth: 1200,
  sourceHeight: 800,
  left: 0.2,
  top: 0.2,
  width: 0.3,
  height: 0.3,
  similarity: 0.92,
);
