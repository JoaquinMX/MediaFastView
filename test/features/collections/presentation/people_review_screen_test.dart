import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/collections/presentation/screens/people_review_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_summary_card.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/people_face_preview.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

void main() {
  testWidgets(
    'new face groups offer explicit refresh without replacing loaded cards',
    (tester) async {
      final grouping = _Grouping();
      final generations = StreamController<int>();
      addTearDown(generations.close);
      await _pumpPeopleReview(
        tester,
        grouping: grouping,
        suggestionGenerations: generations.stream,
      );

      generations.add(0);
      await tester.pumpAndSettle();
      expect(grouping.suggestionPageRequests, 1);
      expect(find.text('New suggestions available · Refresh'), findsNothing);

      generations.add(1);
      await tester.pumpAndSettle();
      expect(grouping.suggestionPageRequests, 1);
      expect(
        find.byKey(const Key('new-people-suggestions-refresh')),
        findsOneWidget,
      );
      expect(find.text('Strong match · 4 faces'), findsOneWidget);

      await tester.tap(find.byKey(const Key('new-people-suggestions-refresh')));
      await tester.pumpAndSettle();
      expect(grouping.suggestionPageRequests, 2);
      expect(find.text('New suggestions available · Refresh'), findsNothing);
      expect(find.text('Strong match · 4 faces'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('suggestion review starts with no face selected', (tester) async {
    final grouping = _Grouping();
    await _pumpPeopleReview(tester, grouping: grouping);

    expect(find.textContaining('Strong match'), findsOneWidget);
    expect(find.text('Nothing selected automatically.'), findsOneWidget);
    await _openReviewDialog(tester);

    final checkbox = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey<String>('review-face-anchor-1')),
    );
    expect(checkbox.value, isFalse);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey<String>('review-face-anchor-2')),
          )
          .value,
      isFalse,
    );
    final continueButton = tester.widget<FilledButton>(
      find.byKey(const Key('continue-with-selected-faces')),
    );
    expect(continueButton.onPressed, isNull);
    expect(grouping.confirmedAnchorIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('folder filter limits review faces and anchors submitted', (
    tester,
  ) async {
    final grouping = _Grouping();
    await _pumpPeopleReview(
      tester,
      grouping: grouping,
      directoryPaths: const <String>['/private/profile-one/x'],
    );

    expect(find.text('Strong match · 1 face'), findsOneWidget);
    expect(
      find.byKey(const Key('people-suggestion-actions-proposal-1')),
      findsNothing,
    );
    expect(grouping.requestedDirectoryPaths, <String>[
      '/private/profile-one/x',
    ]);
    await _openReviewDialog(tester);
    expect(
      find.byKey(const ValueKey<String>('review-face-anchor-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('review-face-anchor-2')),
      findsNothing,
    );
    await tester.tap(find.byKey(const Key('select-strong-matches')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('continue-with-selected-faces')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a person'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('keep-person-unnamed')));
    await tester.pumpAndSettle();

    expect(grouping.confirmedAnchorIds, <String>['anchor-1']);
    expect(grouping.confirmedDirectoryPaths, <String>[
      '/private/profile-one/x',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dismiss and undo receive the active folder filter', (
    tester,
  ) async {
    final grouping = _Grouping();
    const directoryPaths = <String>['/private/profile-one'];
    await _pumpPeopleReview(
      tester,
      grouping: grouping,
      directoryPaths: directoryPaths,
    );

    await tester.tap(
      find.byKey(const Key('people-suggestion-actions-proposal-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not the same person'));
    await tester.pumpAndSettle();
    expect(grouping.dismissedDirectoryPaths, directoryPaths);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(grouping.restoredDirectoryPaths, directoryPaths);
    expect(tester.takeException(), isNull);
  });

  testWidgets('named people grid shares responsive portrait columns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final collections = _Collections()
      ..peopleSummaries = <CollectionSummary>[
        CollectionSummary(
          collection: CollectionEntity(
            id: 'person-grid-1',
            profileId: 'profile-1',
            kind: CollectionKind.person,
            name: 'Long named person',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
          memberCount: 987,
          availableCount: 987,
        ),
      ];
    await _pumpPeopleReview(
      tester,
      collections: collections,
      directoryPaths: const <String>['/private/profile-one/x'],
      preferredColumns: 6,
    );
    await tester.tap(find.text('Named people'));
    await tester.pumpAndSettle();

    final grid = tester.widget<GridView>(
      find.byKey(const Key('people-grid-1')),
    );
    expect(
      (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      6,
    );
    expect(collections.requestedPeopleDirectoryPaths, <String>[
      '/private/profile-one/x',
    ]);
    final card = find.descendant(
      of: find.byKey(const ValueKey<String>('person-grid-1')),
      matching: find.byType(Card),
    );
    expect(
      tester.getSize(card).width / tester.getSize(card).height,
      closeTo(0.8, 0.01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 px and 2x text scale keep one-column portrait cards', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final collections = _Collections()
      ..peopleSummaries = <CollectionSummary>[
        CollectionSummary(
          collection: CollectionEntity(
            id: 'person-narrow-1',
            profileId: 'profile-1',
            kind: CollectionKind.person,
            name: 'A long named person who needs safe clipping',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
          memberCount: 987654,
          availableCount: 987654,
        ),
      ];
    await _pumpPeopleReview(tester, collections: collections, textScale: 2);
    await tester.tap(find.text('Named people'));
    await tester.pumpAndSettle();

    final grid = tester.widget<GridView>(
      find.byKey(const Key('people-grid-1')),
    );
    expect(
      (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      1,
    );
    final card = find.descendant(
      of: find.byKey(const ValueKey<String>('person-narrow-1')),
      matching: find.byType(Card),
    );
    expect(
      tester.getSize(card).width / tester.getSize(card).height,
      closeTo(0.8, 0.01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('face suggestion cards keep 4:5 cells at 320 px and 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpPeopleReview(tester, textScale: 2);

    final grid = tester.widget<GridView>(
      find.byKey(const Key('people-suggestion-page-1')),
    );
    expect(
      (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      1,
    );
    final card = find.descendant(
      of: find.byKey(const ValueKey<String>('proposal-1')),
      matching: find.byType(Card),
    );
    expect(
      tester.getSize(card).width / tester.getSize(card).height,
      closeTo(0.8, 0.01),
    );
    final buttonLabel = tester.renderObject<RenderParagraph>(
      find.text('Review faces'),
    );
    expect(
      buttonLabel.size.height,
      greaterThanOrEqualTo(
        buttonLabel.getMinIntrinsicHeight(buttonLabel.size.width),
      ),
    );
    final collageRect = tester.getRect(
      find.byKey(const Key('people-face-collage')),
    );
    for (var index = 0; index < 4; index += 1) {
      final tile = find.byKey(
        ValueKey<String>('people-face-collage-tile-$index'),
      );
      final tileRect = tester.getRect(tile);
      expect(tileRect.width, greaterThan(0));
      expect(tileRect.height, greaterThan(0));
      expect(tileRect.top, greaterThanOrEqualTo(collageRect.top));
      expect(tileRect.bottom, lessThanOrEqualTo(collageRect.bottom));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('select strong matches is explicit and excludes possible faces', (
    tester,
  ) async {
    final grouping = _Grouping();
    final collections = _Collections();
    await _pumpPeopleReview(
      tester,
      grouping: grouping,
      collections: collections,
    );
    await _openReviewDialog(tester);

    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey<String>('review-face-anchor-1')),
          )
          .value,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('select-strong-matches')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey<String>('review-face-anchor-1')),
          )
          .value,
      isTrue,
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey<String>('review-face-anchor-2')),
          )
          .value,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('continue-with-selected-faces')));
    await tester.pumpAndSettle();
    expect(find.text('1 face selected'), findsOneWidget);
    await tester.tap(find.text('Create a person'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('keep-person-unnamed')));
    await tester.pumpAndSettle();

    expect(grouping.confirmedAnchorIds, <String>['anchor-1']);
    expect(grouping.confirmedName, 'Unnamed person');
    expect(collections.coverFaceAnchorId, 'anchor-1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('canceling face or name review leaves the group unchanged', (
    tester,
  ) async {
    final grouping = _Grouping();
    final collections = _Collections();
    await _pumpPeopleReview(
      tester,
      grouping: grouping,
      collections: collections,
    );

    await _openReviewDialog(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(grouping.confirmedAnchorIds, isEmpty);

    await _openReviewDialog(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('review-face-anchor-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('continue-with-selected-faces')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a person'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();

    expect(grouping.confirmedAnchorIds, isEmpty);
    expect(collections.coverFaceAnchorId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only explicitly selected faces can create a named person', (
    tester,
  ) async {
    final grouping = _Grouping();
    final collections = _Collections();
    await _pumpPeopleReview(
      tester,
      grouping: grouping,
      collections: collections,
    );
    await _openReviewDialog(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('review-face-anchor-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('continue-with-selected-faces')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a person'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Jordan');
    await tester.tap(find.text('Create person').last);
    await tester.pumpAndSettle();

    expect(grouping.confirmedAnchorIds, <String>['anchor-1']);
    expect(grouping.confirmedName, 'Jordan');
    expect(collections.coverAssetId, 'asset-1');
    expect(collections.coverFaceAnchorId, 'anchor-1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('face review dialog stays usable at 320 px width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpPeopleReview(tester);

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Review faces'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review faces'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Select only faces you have reviewed'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('named people supports a manual person without a photo', (
    tester,
  ) async {
    final collections = _Collections();
    await _pumpPeopleReview(tester, collections: collections);
    await tester.tap(find.text('Named people'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('create-person-without-exemplar')),
      findsOneWidget,
    );
    expect(
      find.textContaining('No named people yet. Add a person manually'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'equivalent named refresh skips replacement while edits propagate',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final catalog = _Catalog();
      final collections = _Collections()
        ..freshCopies = true
        ..peopleSummaries = <CollectionSummary>[
          _namedPerson('person-jordan', 'Jordan'),
          _namedPerson('person-alex', 'Alex'),
        ];
      await _pumpPeopleReview(
        tester,
        collections: collections,
        catalog: catalog,
        preferredColumns: 6,
      );
      await tester.tap(find.text('Named people'));
      await tester.pumpAndSettle();
      expect(find.text('Jordan'), findsOneWidget);

      Map<String, CollectionSummaryCard> cardsById() =>
          <String, CollectionSummaryCard>{
            for (final card in tester.widgetList<CollectionSummaryCard>(
              find.byType(CollectionSummaryCard),
            ))
              card.summary.collection.id: card,
          };
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PeopleReviewScreen)),
      );
      final before = cardsById();
      expect(before.keys.toSet(), <String>{'person-jordan', 'person-alex'});
      final memberCalls = collections.memberCalls;
      final resolveCalls = catalog.resolveCalls;
      final pageRequests = collections.peopleCollectionsRequests;

      container.read(peopleNamedSummaryRefreshProvider.notifier).state++;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final afterEquivalent = cardsById();
      for (final id in before.keys) {
        expect(identical(before[id], afterEquivalent[id]), isTrue, reason: id);
      }
      expect(collections.memberCalls, memberCalls);
      expect(
        collections.peopleCollectionsRequests,
        pageRequests + 1,
        reason: 'the refresh still checks the repository for changes',
      );
      expect(find.text('Jordan'), findsOneWidget);

      collections.renamePeopleSummary('person-jordan', 'Jordan Renamed');
      container.read(peopleNamedSummaryRefreshProvider.notifier).state++;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Jordan Renamed'), findsOneWidget);
      expect(find.text('Alex'), findsOneWidget);
      expect(collections.memberCalls, memberCalls);
      expect(catalog.resolveCalls, resolveCalls);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _pumpPeopleReview(
  WidgetTester tester, {
  _Grouping? grouping,
  _Collections? collections,
  Stream<int>? suggestionGenerations,
  Stream<int>? namedSuggestionGenerations,
  List<String> directoryPaths = const <String>[],
  int preferredColumns = 1,
  double textScale = 1,
  LibraryMediaCatalog? catalog,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        collectionsRepositoryProvider.overrideWithValue(
          collections ?? _Collections(),
        ),
        peopleGroupingServiceProvider.overrideWithValue(
          grouping ?? _Grouping(),
        ),
        collectionAnalysisCoordinatorProvider.overrideWithValue(_Coordinator()),
        peopleAnalysisBridgeProvider.overrideWithValue(_PeopleBridge()),
        peopleAnalysisCapabilitiesProvider.overrideWith(
          (ref) async => const PeopleAnalysisCapabilities(
            supported: true,
            modelVersion: 'test-model',
            recipe: 'test-recipe',
          ),
        ),
        collectionLifecycleStatusProvider.overrideWith(
          (ref) => Stream<CollectionLifecycleState>.value(
            const CollectionLifecycleState(profileId: 'profile-1', ready: true),
          ),
        ),
        libraryMediaCatalogProvider.overrideWithValue(catalog ?? _Catalog()),
        peopleFaceCatalogGenerationProvider.overrideWith(
          (ref) => Stream<int>.value(0),
        ),
        peopleSuggestionGenerationProvider(
          'profile-1',
        ).overrideWith((ref) => suggestionGenerations ?? Stream<int>.value(0)),
        peopleNamedSuggestionGenerationProvider('profile-1').overrideWith(
          (ref) => namedSuggestionGenerations ?? Stream<int>.value(0),
        ),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: PeopleReviewScreen(
              directoryPaths: directoryPaths,
              preferredColumns: preferredColumns,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openReviewDialog(WidgetTester tester) async {
  final reviewButton = find.text('Review faces');
  await tester.ensureVisible(reviewButton);
  await tester.pumpAndSettle();
  await tester.tap(reviewButton);
  await tester.pumpAndSettle();
}

final class _Coordinator extends Fake implements CollectionAnalysisCoordinator {
  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => const CollectionAnalysisSelection(
    peopleEnabled: true,
    rootDirectoryIds: <String>[],
  );
}

final class _Grouping extends Fake implements PeopleGroupingService {
  List<String> confirmedAnchorIds = <String>[];
  List<String> requestedDirectoryPaths = <String>[];
  List<String> confirmedDirectoryPaths = <String>[];
  List<String> dismissedDirectoryPaths = <String>[];
  List<String> restoredDirectoryPaths = <String>[];
  String? confirmedName;
  int suggestionPageRequests = 0;

  @override
  Future<PeopleGroupSuggestionPage> pageSuggestions({
    required String profileId,
    required List<String> rootDirectoryIds,
    String? afterProjectionId,
    int limit = 50,
    bool strongOnly = false,
    List<String> directoryPaths = const <String>[],
  }) async {
    suggestionPageRequests++;
    requestedDirectoryPaths = List<String>.of(directoryPaths);
    return PeopleGroupSuggestionPage(
      items: <PeopleGroupSuggestion>[
        PeopleGroupSuggestion(
          projectionId: 'proposal-1',
          recipe: 'test-recipe',
          confidence: PeopleGroupSuggestionConfidence.strong,
          faces: const <PeopleGroupSuggestionFace>[
            PeopleGroupSuggestionFace(
              anchorId: 'anchor-1',
              assetId: 'asset-1',
              mediaId: 'media-1',
              path: '/private/profile-one/x/photo.jpg',
              revision: 'revision-1',
              sourceWidth: 1000,
              sourceHeight: 800,
              left: 0.2,
              top: 0.2,
              width: 0.3,
              height: 0.3,
              similarity: 0.92,
            ),
            PeopleGroupSuggestionFace(
              anchorId: 'anchor-2',
              assetId: 'asset-2',
              mediaId: 'media-2',
              path: '/private/profile-one/y/possible.jpg',
              revision: 'revision-1',
              sourceWidth: 1000,
              sourceHeight: 800,
              left: 0.5,
              top: 0.2,
              width: 0.2,
              height: 0.2,
              similarity: 0.54,
            ),
            PeopleGroupSuggestionFace(
              anchorId: 'anchor-3',
              assetId: 'asset-3',
              mediaId: 'media-3',
              path: '/private/profile-one/y/possible-2.jpg',
              revision: 'revision-1',
              sourceWidth: 1000,
              sourceHeight: 800,
              left: 0.3,
              top: 0.2,
              width: 0.2,
              height: 0.2,
              similarity: 0.53,
            ),
            PeopleGroupSuggestionFace(
              anchorId: 'anchor-4',
              assetId: 'asset-4',
              mediaId: 'media-4',
              path: '/private/profile-one/y/possible-3.jpg',
              revision: 'revision-1',
              sourceWidth: 1000,
              sourceHeight: 800,
              left: 0.4,
              top: 0.2,
              width: 0.2,
              height: 0.2,
              similarity: 0.52,
            ),
          ],
        ),
      ],
      nextCursor: null,
      hasMore: false,
    );
  }

  @override
  Future<String> confirmSuggestion({
    required String profileId,
    required String suggestionId,
    required String name,
    required List<String> rootDirectoryIds,
    List<String>? selectedAnchorIds,
    List<String> directoryPaths = const <String>[],
  }) async {
    confirmedAnchorIds = selectedAnchorIds ?? <String>[];
    confirmedDirectoryPaths = List<String>.of(directoryPaths);
    confirmedName = name;
    return 'person-1';
  }

  @override
  Future<void> dismissSuggestion({
    required String profileId,
    required String suggestionId,
    List<String> directoryPaths = const <String>[],
  }) async {
    dismissedDirectoryPaths = List<String>.of(directoryPaths);
  }

  @override
  Future<void> restoreSuggestion({
    required String profileId,
    required String suggestionId,
    List<String> directoryPaths = const <String>[],
  }) async {
    restoredDirectoryPaths = List<String>.of(directoryPaths);
  }
}

final class _PeopleBridge extends Fake implements PeopleAnalysisBridge {
  @override
  Future<PeopleAnalysisCapabilities> capabilities() async =>
      const PeopleAnalysisCapabilities(
        supported: true,
        modelVersion: 'test-model',
        recipe: 'test-recipe',
      );
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  int resolveCalls = 0;

  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    resolveCalls++;
    return const <String, LibraryCatalogAsset>{};
  }
}

final class _Collections extends Fake implements CollectionsRepository {
  String? coverAssetId;
  String? coverFaceAnchorId;
  List<CollectionSummary> peopleSummaries = <CollectionSummary>[];
  List<String> requestedPeopleDirectoryPaths = <String>[];
  int memberCalls = 0;
  int peopleCollectionsRequests = 0;

  /// When true, page methods return equal-but-fresh summary objects,
  /// simulating a real repository that materializes new rows per read.
  bool freshCopies = false;

  void renamePeopleSummary(String collectionId, String name) {
    peopleSummaries = peopleSummaries
        .map(
          (summary) => summary.collection.id == collectionId
              ? CollectionSummary(
                  collection: CollectionEntity(
                    id: summary.collection.id,
                    profileId: summary.collection.profileId,
                    kind: summary.collection.kind,
                    name: name,
                    coverAssetId: summary.collection.coverAssetId,
                    coverFaceAnchorId: summary.collection.coverFaceAnchorId,
                    subjectRule: summary.collection.subjectRule,
                    createdAt: summary.collection.createdAt,
                    updatedAt: summary.collection.updatedAt,
                  ),
                  memberCount: summary.memberCount,
                  availableCount: summary.availableCount,
                  pendingCount: summary.pendingCount + 1,
                  unavailableCount: summary.unavailableCount,
                )
              : summary,
        )
        .toList(growable: false);
  }

  CollectionSummary _freshCopy(CollectionSummary summary) {
    final collection = summary.collection;
    return CollectionSummary(
      collection: CollectionEntity(
        id: collection.id,
        profileId: collection.profileId,
        kind: collection.kind,
        name: collection.name,
        coverAssetId: collection.coverAssetId,
        coverFaceAnchorId: collection.coverFaceAnchorId,
        subjectRule: collection.subjectRule,
        createdAt: collection.createdAt,
        updatedAt: collection.updatedAt,
      ),
      memberCount: summary.memberCount,
      availableCount: summary.availableCount,
      pendingCount: summary.pendingCount,
      unavailableCount: summary.unavailableCount,
    );
  }

  @override
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async {
    memberCalls++;
    return CollectionMember(
      asset: CollectionAssetRef(
        assetId: assetId,
        profileId: profileId,
        mediaId: 'media-$collectionId',
        path: '/profile-1/$assetId.jpg',
        name: '$assetId.jpg',
        revision: 'r1',
        type: MediaType.image,
        size: 100,
        lastModified: DateTime.utc(2026),
        directoryId: 'root-1',
        availability: CollectionAssetAvailability.available,
        lastObservedAt: DateTime.utc(2026),
        bookmarkData: 'test-bookmark',
      ),
      contributions: const <CollectionMembershipContribution>[],
    );
  }

  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async => const CollectionSummaryPage(
    collections: <CollectionSummary>[],
    nextCursor: null,
    hasMore: false,
  );

  @override
  Future<CollectionSummaryPage> pagePeopleCollections({
    required String profileId,
    String? afterCollectionId,
    String? nameQuery,
    int limit = 100,
    List<String> directoryPaths = const <String>[],
  }) async {
    peopleCollectionsRequests++;
    requestedPeopleDirectoryPaths = List<String>.of(directoryPaths);
    var visible = peopleSummaries;
    if (nameQuery case final query? when query.isNotEmpty) {
      visible = visible
          .where(
            (summary) => summary.collection.name.toLowerCase().contains(
              query.toLowerCase(),
            ),
          )
          .toList(growable: false);
    }
    final page = visible.take(limit).toList(growable: false);
    return CollectionSummaryPage(
      collections: freshCopies
          ? page.map(_freshCopy).toList(growable: false)
          : page,
      nextCursor: null,
      hasMore: false,
    );
  }

  @override
  Future<CollectionEntity> createCollection({
    required String profileId,
    required String name,
    required CollectionKind kind,
    SubjectCollectionRule? subjectRule,
    String? subjectRecipe,
    String? subjectRootScopeKey,
  }) async => CollectionEntity(
    id: 'person-1',
    profileId: profileId,
    kind: kind,
    name: name,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  @override
  Future<void> setCoverAsset({
    required String profileId,
    required String collectionId,
    required String? assetId,
    String? faceAnchorId,
  }) async {
    coverAssetId = assetId;
    coverFaceAnchorId = faceAnchorId;
  }
}

CollectionSummary _namedPerson(String id, String name) => CollectionSummary(
  collection: CollectionEntity(
    id: id,
    profileId: 'profile-1',
    kind: CollectionKind.person,
    name: name,
    coverAssetId: 'asset-$id',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  ),
  memberCount: 2,
  availableCount: 2,
);
