import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:media_fast_view/core/constants/ui_constants.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collections_screen.dart';
import 'package:media_fast_view/features/collections/presentation/providers/subject_suggestion_preview_providers.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

void main() {
  test('candidate page requests compare canonical folder scopes by value', () {
    final parentScope = SubjectSuggestionCandidatePageRequest(
      profileId: 'profile-1',
      visionLabel: 'mountain',
      recipe: 'vision-v1',
      rootScopeKey: 'all',
      limit: 4,
      directoryPaths: <String>['/library/X', '/library/X/child'],
    );
    final sameScope = SubjectSuggestionCandidatePageRequest(
      profileId: 'profile-1',
      visionLabel: 'mountain',
      recipe: 'vision-v1',
      rootScopeKey: 'all',
      limit: 4,
      directoryPaths: <String>['/library/X'],
    );

    expect(parentScope, sameScope);
    expect(parentScope.hashCode, sameScope.hashCode);
  });

  testWidgets(
    'persisted subject opt-in survives screen restart after completion',
    (tester) async {
      final coordinator = _AnalysisCoordinator(
        <String, CollectionAnalysisSelection?>{
          'profile-1': const CollectionAnalysisSelection(
            subjectsEnabled: true,
            rootDirectoryIds: <String>['root-1'],
          ),
        },
      );
      final completed = _progress(
        'profile-1',
        CollectionAnalysisJobStatus.completed,
        kind: CollectionAnalysisJobKind.subjects,
      );

      await _pumpCollections(
        tester,
        coordinator: coordinator,
        progress: <String, CollectionAnalysisProgress>{'profile-1': completed},
      );
      await _openSuggestions(tester);

      expect(
        find.textContaining('Subject analysis has completed.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
      expect(
        find.byKey(const Key('configure-analysis-button')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _pumpCollections(
        tester,
        coordinator: coordinator,
        progress: <String, CollectionAnalysisProgress>{'profile-1': completed},
      );
      await _openSuggestions(tester);

      expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
      expect(
        find.byKey(const Key('configure-analysis-button')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('paused subject analysis remains opted in', (tester) async {
    await _pumpCollections(
      tester,
      coordinator: _AnalysisCoordinator(<String, CollectionAnalysisSelection?>{
        'profile-1': const CollectionAnalysisSelection(
          subjectsEnabled: true,
          subjectsPaused: true,
        ),
      }),
      progress: <String, CollectionAnalysisProgress>{
        'profile-1': _progress(
          'profile-1',
          CollectionAnalysisJobStatus.paused,
          kind: CollectionAnalysisJobKind.subjects,
        ),
      },
    );
    await _openSuggestions(tester);

    expect(find.textContaining('Subject analysis is paused.'), findsOneWidget);
    expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
    expect(find.byKey(const Key('configure-analysis-button')), findsOneWidget);
  });

  testWidgets(
    'All empty state keeps Create and offers configuration when enabled',
    (tester) async {
      await _pumpCollections(
        tester,
        coordinator:
            _AnalysisCoordinator(<String, CollectionAnalysisSelection?>{
              'profile-1': const CollectionAnalysisSelection(
                subjectsEnabled: true,
                peopleEnabled: true,
              ),
            }),
        peopleAnalysisAvailable: true,
      );

      expect(find.text('No collections yet'), findsOneWidget);
      expect(find.byKey(const Key('create-collection-button')), findsOneWidget);
      expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
      expect(
        find.byKey(const Key('configure-analysis-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('review-people-suggestions-button')),
        findsOneWidget,
      );
    },
  );

  testWidgets('successful setup refreshes the persisted opt-in state', (
    tester,
  ) async {
    final coordinator = _AnalysisCoordinator(
      <String, CollectionAnalysisSelection?>{'profile-1': null},
    );
    await _pumpCollections(
      tester,
      coordinator: coordinator,
      onEnableSuggestions: (_) async {
        coordinator.selections['profile-1'] = const CollectionAnalysisSelection(
          subjectsEnabled: true,
        );
      },
    );
    await _openSuggestions(tester);

    await tester.tap(find.byKey(const Key('enable-suggestions-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
    expect(find.byKey(const Key('configure-analysis-button')), findsOneWidget);
  });

  testWidgets(
    'People-only opt-in points to People review without claiming none exist',
    (tester) async {
      await _pumpCollections(
        tester,
        coordinator: _AnalysisCoordinator(
          <String, CollectionAnalysisSelection?>{
            'profile-1': const CollectionAnalysisSelection(peopleEnabled: true),
          },
        ),
        peopleAnalysisAvailable: true,
      );
      await _openSuggestions(tester);

      expect(find.text('No subject suggestions to review'), findsOneWidget);
      expect(
        find.textContaining('reviewed separately in People'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
      expect(
        find.byKey(const Key('review-people-suggestions-button')),
        findsOneWidget,
      );
    },
  );

  testWidgets('analysis settings errors are visible and never imply opt-out', (
    tester,
  ) async {
    await _pumpCollections(
      tester,
      coordinator: _AnalysisCoordinator(
        const <String, CollectionAnalysisSelection?>{},
        selectionError: StateError('preferences unavailable'),
      ),
    );
    await _openSuggestions(tester);

    expect(
      find.textContaining('Could not load saved analysis settings'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
  });

  testWidgets(
    'late subject projections are discoverable with the refresh control',
    (tester) async {
      final generations = StreamController<int>.broadcast();
      final projections = _ProjectionRepository();
      addTearDown(() async => generations.close());
      await _pumpCollections(
        tester,
        coordinator: _AnalysisCoordinator(
          const <String, CollectionAnalysisSelection?>{},
        ),
        projections: projections,
        generationStreams: <String, Stream<int>>{
          'profile-1': generations.stream,
        },
      );
      generations.add(0);
      await tester.pump();
      await _openSuggestions(tester);

      projections.add(_projection('profile-1', 'proposal-1', 'mountain'));
      generations.add(1);
      await tester.pumpAndSettle();

      expect(find.text('mountain'), findsNothing);
      expect(find.byKey(const Key('new-suggestions-refresh')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new-suggestions-refresh')));
      await tester.pumpAndSettle();

      expect(find.text('mountain'), findsOneWidget);
      expect(find.byKey(const Key('new-suggestions-refresh')), findsNothing);
    },
  );

  testWidgets(
    'first generation and projection arrivals during an empty read are preserved',
    (tester) async {
      final generations = StreamController<int>.broadcast();
      final projections = _ProjectionRepository()..blockNextRead();
      addTearDown(() async => generations.close());
      await _pumpCollections(
        tester,
        coordinator: _AnalysisCoordinator(
          const <String, CollectionAnalysisSelection?>{},
        ),
        projections: projections,
        generationStreams: <String, Stream<int>>{
          'profile-1': generations.stream,
        },
      );

      await tester.tap(find.text('Suggestions'));
      await tester.pump();
      expect(projections.readCount, 1);

      generations.add(0);
      await tester.pump();
      projections.add(_projection('profile-1', 'proposal-1', 'mountain'));
      generations.add(1);
      await tester.pump();
      projections.releaseBlockedRead();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(projections.readCount, 2);
      expect(find.text('mountain'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved selection refreshes on job status changes, not file counters',
    (tester) async {
      final progress = StreamController<CollectionAnalysisProgress>.broadcast();
      addTearDown(() async => progress.close());
      final coordinator = _AnalysisCoordinator(
        <String, CollectionAnalysisSelection?>{'profile-1': null},
      );
      await _pumpCollections(
        tester,
        coordinator: coordinator,
        progressUpdates: progress.stream,
      );
      await _openSuggestions(tester);

      expect(
        find.byKey(const Key('enable-suggestions-button')),
        findsOneWidget,
      );
      final readsBeforeStatusChange = coordinator.selectionReads;
      coordinator.selections['profile-1'] = const CollectionAnalysisSelection(
        subjectsEnabled: true,
      );
      progress.add(
        _progress(
          'profile-1',
          CollectionAnalysisJobStatus.running,
          kind: CollectionAnalysisJobKind.subjects,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('enable-suggestions-button')), findsNothing);
      expect(
        find.byKey(const Key('configure-analysis-button')),
        findsOneWidget,
      );
      final readsAfterStatusChange = coordinator.selectionReads;
      expect(readsAfterStatusChange, greaterThan(readsBeforeStatusChange));

      progress.add(
        _progress(
          'profile-1',
          CollectionAnalysisJobStatus.running,
          kind: CollectionAnalysisJobKind.subjects,
          counters: const CollectionAnalysisCounters(scanned: 42),
        ),
      );
      await tester.pumpAndSettle();
      expect(coordinator.selectionReads, readsAfterStatusChange);
    },
  );

  testWidgets(
    'new projections do not reorder or replace a populated review page',
    (tester) async {
      final generations = StreamController<int>.broadcast();
      final projections = _ProjectionRepository()
        ..add(_projection('profile-1', 'proposal-a', 'mountain'));
      addTearDown(() async => generations.close());
      await _pumpCollections(
        tester,
        coordinator: _AnalysisCoordinator(
          const <String, CollectionAnalysisSelection?>{},
        ),
        projections: projections,
        generationStreams: <String, Stream<int>>{
          'profile-1': generations.stream,
        },
      );
      await _openSuggestions(tester);

      projections.add(_projection('profile-1', 'proposal-b', 'lake'));
      generations.add(1);
      await tester.pumpAndSettle();

      expect(find.text('mountain'), findsOneWidget);
      expect(find.text('lake'), findsNothing);
      expect(find.byKey(const Key('new-suggestions-refresh')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new-suggestions-refresh')));
      await tester.pumpAndSettle();

      expect(find.text('mountain'), findsOneWidget);
      expect(find.text('lake'), findsOneWidget);
    },
  );

  testWidgets(
    'pagination advances past pages fully filtered by saved and dismissed labels',
    (tester) async {
      final projections = _ProjectionRepository();
      for (var index = 0; index < 100; index += 1) {
        projections.add(
          _projection(
            'profile-1',
            'proposal-${index.toString().padLeft(3, '0')}',
            index.isEven ? 'saved-label' : 'dismissed-label',
          ),
        );
      }
      projections.add(_projection('profile-1', 'proposal-100', 'fresh-label'));
      await _pumpCollections(
        tester,
        coordinator: _AnalysisCoordinator(
          const <String, CollectionAnalysisSelection?>{},
        ),
        projections: projections,
        savedLabels: const <String>{'saved-label'},
        dismissedLabels: const <String>{'dismissed-label'},
      );
      await _openSuggestions(tester);

      expect(find.text('No suggestions to review'), findsOneWidget);
      expect(find.text('Load more suggestions'), findsOneWidget);
      await tester.tap(find.text('Load more suggestions'));
      await tester.pumpAndSettle();

      expect(find.text('fresh-label'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
    },
  );

  testWidgets('profile switch supersedes an in-flight next page', (
    tester,
  ) async {
    final profile = _SwitchableProfile();
    final projections = _ProjectionRepository();
    for (var index = 0; index < 101; index += 1) {
      projections.add(
        _projection(
          'profile-1',
          'proposal-${index.toString().padLeft(3, '0')}',
          'profile-one-$index',
        ),
      );
    }
    projections.add(_projection('profile-2', 'proposal-000', 'profile-two'));
    final generations = <String, StreamController<int>>{
      'profile-1': StreamController<int>.broadcast(),
      'profile-2': StreamController<int>.broadcast(),
    };
    addTearDown(() async {
      for (final controller in generations.values) {
        await controller.close();
      }
    });
    await _pumpCollections(
      tester,
      coordinator: _AnalysisCoordinator(
        const <String, CollectionAnalysisSelection?>{},
      ),
      projections: projections,
      profile: profile,
      generationStreams: <String, Stream<int>>{
        for (final entry in generations.entries) entry.key: entry.value.stream,
      },
    );
    generations['profile-1']!.add(0);
    await tester.pump();
    await _openSuggestions(tester);
    projections.blockNextRead();
    await tester.tap(find.byKey(const Key('suggestions-next-page')));
    await tester.pump();
    expect(projections.readCount, 2);

    await profile.switchTo('profile-2');
    await tester.pump();
    generations['profile-2']!.add(0);
    await tester.pump();
    await tester.pumpAndSettle();
    projections.releaseBlockedRead();
    await tester.pumpAndSettle();

    expect(find.text('profile-two'), findsOneWidget);
    expect(find.text('profile-one-100'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('suggestions use the shared grid preference and 4:5 cards', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final projections = _ProjectionRepository();
    for (var index = 0; index < 6; index += 1) {
      projections.add(
        _projection('profile-1', 'proposal-$index', 'category-$index'),
      );
    }
    await _pumpCollections(
      tester,
      coordinator: _AnalysisCoordinator(
        const <String, CollectionAnalysisSelection?>{},
      ),
      projections: projections,
      initialGridColumns: 6,
    );

    expect(find.byTooltip('Change grid columns'), findsNothing);
    await _openSuggestions(tester);
    expect(find.byTooltip('Change grid columns'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('subject-suggestions-page-1')),
      findsOneWidget,
    );

    final initialRects = <Rect>[];
    for (var index = 0; index < 6; index += 1) {
      final card = find.byKey(
        ValueKey<String>('subject-suggestion-card-proposal-$index'),
      );
      final rect = tester.getRect(card);
      expect(rect.width / rect.height, closeTo(UiGrid.childAspectRatio, 0.001));
      initialRects.add(rect);
    }
    for (var index = 1; index < initialRects.length; index += 1) {
      expect(initialRects[index].top, initialRects.first.top);
      expect(initialRects[index - 1].left, lessThan(initialRects[index].left));
    }

    await tester.tap(find.byTooltip('Change grid columns'));
    await tester.pumpAndSettle();
    expect(find.text('Select Columns'), findsOneWidget);
    await tester.tap(find.text('2 Columns'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getInt('gridColumns'), 2);
    final firstAfterChange = tester.getRect(
      find.byKey(const ValueKey<String>('subject-suggestion-card-proposal-0')),
    );
    final secondAfterChange = tester.getRect(
      find.byKey(const ValueKey<String>('subject-suggestion-card-proposal-1')),
    );
    expect(firstAfterChange.top, secondAfterChange.top);
    expect(firstAfterChange.left, lessThan(secondAfterChange.left));

    await tester.tap(find.byTooltip('Change grid columns'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 Columns'));
    await tester.pumpAndSettle();

    expect(preferences.getInt('gridColumns'), 3);
    final firstThreeColumnCards = <Rect>[
      for (var index = 0; index < 3; index += 1)
        tester.getRect(
          find.byKey(
            ValueKey<String>('subject-suggestion-card-proposal-$index'),
          ),
        ),
    ];
    expect(firstThreeColumnCards[0].top, firstThreeColumnCards[1].top);
    expect(firstThreeColumnCards[1].top, firstThreeColumnCards[2].top);
    expect(
      firstThreeColumnCards[0].left,
      lessThan(firstThreeColumnCards[1].left),
    );
    expect(
      firstThreeColumnCards[1].left,
      lessThan(firstThreeColumnCards[2].left),
    );
    expect(
      tester
          .getRect(
            find.byKey(
              const ValueKey<String>('subject-suggestion-card-proposal-3'),
            ),
          )
          .top,
      greaterThan(firstThreeColumnCards.first.top),
    );
    expect(
      find.byKey(const ValueKey<String>('subject-suggestions-page-1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow suggestions clamp columns and keep card actions usable', (
    tester,
  ) async {
    final longLabel =
        'An extremely long Vision category label that must still remain reviewable';
    final projections = _ProjectionRepository()
      ..add(
        _projection(
          'profile-1',
          'proposal-long',
          longLabel,
          strongFiles: 987654321,
          possibleFiles: 123456789,
        ),
      );
    await _pumpCollections(
      tester,
      coordinator: _AnalysisCoordinator(
        const <String, CollectionAnalysisSelection?>{},
      ),
      projections: projections,
      initialGridColumns: 12,
    );
    await _openSuggestions(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();

    final card = find.byKey(
      const ValueKey<String>('subject-suggestion-card-proposal-long'),
    );
    final cardRect = tester.getRect(card);
    expect(
      cardRect.width / cardRect.height,
      closeTo(UiGrid.childAspectRatio, 0.001),
    );
    expect(cardRect.width, greaterThan(250));
    expect(
      find.byKey(
        const ValueKey<String>('subject-suggestion-label-proposal-long'),
      ),
      findsOneWidget,
    );
    final dismissMenu = find.byKey(
      const ValueKey<String>('subject-suggestion-actions-proposal-long'),
    );
    expect(dismissMenu, findsOneWidget);
    await tester.tap(dismissMenu);
    await tester.pumpAndSettle();
    expect(find.text('Dismiss'), findsOneWidget);
    await tester.tapAt(const Offset(10, 880));
    await tester.pumpAndSettle();
    expect(find.text('Review and create'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Change grid columns'));
    await tester.pumpAndSettle();
    expect(find.text('12 Columns'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fully filtered raw page keeps its next-page cursor', (
    tester,
  ) async {
    final projections = _ProjectionRepository();
    for (var index = 0; index < 101; index += 1) {
      projections.add(
        _projection(
          'profile-1',
          'proposal-${index.toString().padLeft(3, '0')}',
          'label-$index',
        ),
      );
    }
    final engine = _EmptySubjectSuggestionEngine();
    await _pumpCollections(
      tester,
      coordinator: _AnalysisCoordinator(
        const <String, CollectionAnalysisSelection?>{},
      ),
      projections: projections,
      subjectEngine: engine,
      trackedDirectories: <DirectoryEntity>[_libraryRoot],
      childDirectories: const <String, List<String>>{
        '/library': <String>['/library/empty'],
      },
    );
    await _openSuggestions(tester);
    await _chooseEmptyFolder(tester);

    expect(
      find.text('No suggestions match this folder filter'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('suggestions-load-more')), findsOneWidget);
    expect(engine.countCalls, 100);

    await tester.ensureVisible(find.byKey(const Key('suggestions-load-more')));
    await tester.tap(find.byKey(const Key('suggestions-load-more')));
    await tester.pumpAndSettle();

    expect(engine.countCalls, 101);
    expect(
      find.text('No suggestions match this folder filter'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('suggestions-load-more')), findsNothing);
    expect(
      find.byKey(const Key('suggestions-previous-page-empty')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('stale folder count cannot replace a cleared filter result', (
    tester,
  ) async {
    final projections = _ProjectionRepository()
      ..add(_projection('profile-1', 'proposal-1', 'mountain'));
    final engine = _EmptySubjectSuggestionEngine(blockFirstCount: true);
    await _pumpCollections(
      tester,
      coordinator: _AnalysisCoordinator(
        const <String, CollectionAnalysisSelection?>{},
      ),
      projections: projections,
      subjectEngine: engine,
      trackedDirectories: <DirectoryEntity>[_libraryRoot],
      childDirectories: const <String, List<String>>{
        '/library': <String>['/library/empty'],
      },
    );
    await _openSuggestions(tester);
    await _chooseEmptyFolder(tester, waitForResults: false);
    await tester.pump();
    expect(engine.countCalls, 1);

    await tester.tap(
      find.byKey(const Key('subject-suggestion-directory-filter-clear')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Review and create'), findsOneWidget);

    engine.releaseBlockedCount();
    await tester.pumpAndSettle();
    expect(find.text('Review and create'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

final DirectoryEntity _libraryRoot = DirectoryEntity(
  id: 'library-root',
  path: '/library',
  name: 'Library',
  thumbnailPath: null,
  tagIds: const <String>[],
  profileIds: const <String>['profile-1'],
  lastModified: DateTime.utc(2026),
  bookmarkData: 'library-bookmark',
);

Future<void> _chooseEmptyFolder(
  WidgetTester tester, {
  bool waitForResults = true,
}) async {
  await tester.tap(
    find.byKey(const Key('subject-suggestion-directory-filter')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Browse subfolders of Library'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(
      const ValueKey<String>('subject-directory-filter-folder-/library/empty'),
    ),
  );
  await tester.tap(find.byKey(const Key('subject-directory-filter-apply')));
  if (waitForResults) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _openSuggestions(WidgetTester tester) async {
  await tester.tap(find.text('Suggestions'));
  await tester.pumpAndSettle();
}

Future<void> _pumpCollections(
  WidgetTester tester, {
  required _AnalysisCoordinator coordinator,
  _ProjectionRepository? projections,
  _EmptySubjectSuggestionEngine? subjectEngine,
  List<DirectoryEntity> trackedDirectories = const <DirectoryEntity>[],
  Map<String, List<String>> childDirectories = const <String, List<String>>{},
  Map<String, CollectionAnalysisProgress> progress =
      const <String, CollectionAnalysisProgress>{},
  Map<String, Stream<int>> generationStreams = const <String, Stream<int>>{},
  Stream<CollectionAnalysisProgress>? progressUpdates,
  Set<String> savedLabels = const <String>{},
  Set<String> dismissedLabels = const <String>{},
  bool peopleAnalysisAvailable = false,
  _SwitchableProfile? profile,
  Future<void> Function(BuildContext context)? onEnableSuggestions,
  int initialGridColumns = 3,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'gridColumns': initialGridColumns,
  });
  final repository = _TestCollectionsRepository(
    savedLabels: savedLabels,
    dismissedLabels: dismissedLabels,
  );
  final profileNotifier = profile ?? _SwitchableProfile();
  final profiles = <String>{
    'profile-1',
    'profile-2',
    ...generationStreams.keys,
  };
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(() => profileNotifier),
        collectionsRepositoryProvider.overrideWithValue(repository),
        isarCollectionsRepositoryProvider.overrideWithValue(
          projections ?? _ProjectionRepository(),
        ),
        collectionAnalysisCoordinatorProvider.overrideWithValue(coordinator),
        subjectSuggestionEngineProvider.overrideWithValue(
          subjectEngine ?? _EmptySubjectSuggestionEngine(),
        ),
        trackedDirectoriesProvider.overrideWith(
          (ref) async => trackedDirectories,
        ),
        subdirectoriesProvider.overrideWith(
          (ref, query) async =>
              childDirectories[query.path] ?? const <String>[],
        ),
        collectionLifecycleStatusProvider.overrideWith(
          (ref) => Stream<CollectionLifecycleState>.value(
            CollectionLifecycleState(
              profileId: ref.watch(activeProfileIdProvider),
              ready: true,
            ),
          ),
        ),
        collectionAnalysisProgressProvider.overrideWith((ref) {
          if (progressUpdates != null) {
            return progressUpdates;
          }
          return Stream<CollectionAnalysisProgress>.value(
            progress[ref.watch(activeProfileIdProvider)] ??
                CollectionAnalysisProgress(
                  profileId: ref.watch(activeProfileIdProvider),
                  jobs: const <CollectionAnalysisJobProgress>[],
                ),
          );
        }),
        for (final profileId in profiles)
          subjectSuggestionGenerationProvider(profileId).overrideWith(
            (ref) => generationStreams[profileId] ?? Stream<int>.value(0),
          ),
      ],
      child: MaterialApp(
        home: CollectionsScreen(
          onEnableSuggestions: onEnableSuggestions,
          peopleAnalysisAvailable: peopleAnalysisAvailable,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

CollectionAnalysisProgress _progress(
  String profileId,
  CollectionAnalysisJobStatus status, {
  required CollectionAnalysisJobKind kind,
  CollectionAnalysisCounters counters = const CollectionAnalysisCounters(),
}) => CollectionAnalysisProgress(
  profileId: profileId,
  jobs: <CollectionAnalysisJobProgress>[
    CollectionAnalysisJobProgress(
      jobId: 'job-${kind.name}',
      profileId: profileId,
      kind: kind,
      status: status,
      rootDirectoryIds: const <String>[],
      counters: counters,
    ),
  ],
);

CollectionProjection _projection(
  String profileId,
  String id,
  String label, {
  int strongFiles = 1,
  int possibleFiles = 0,
}) => CollectionProjection(
  id: id,
  profileId: profileId,
  kind: CollectionProjectionKind.subjectSuggestion,
  key: label,
  recipe: 'vision-v1',
  payload: jsonEncode(<String, Object>{
    'visionLabel': label,
    'rootScopeKey': 'all',
    'strongFileCount': strongFiles,
    'possibleFileCount': possibleFiles,
  }),
  updatedAt: DateTime.utc(2026),
);

final class _AnalysisCoordinator extends Fake
    implements CollectionAnalysisCoordinator {
  _AnalysisCoordinator(this.selections, {this.selectionError});

  final Map<String, CollectionAnalysisSelection?> selections;
  final Object? selectionError;
  int selectionReads = 0;

  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async {
    selectionReads++;
    if (selectionError case final error?) {
      throw error;
    }
    return selections[profileId];
  }
}

final class _EmptySubjectSuggestionEngine extends Fake
    implements SubjectSuggestionEngine {
  _EmptySubjectSuggestionEngine({this.blockFirstCount = false});

  final bool blockFirstCount;
  Completer<void>? _countGate;
  int countCalls = 0;

  void releaseBlockedCount() {
    final gate = _countGate;
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
  }

  @override
  Future<SubjectCollectionCandidatePage> pageSuggestionCandidates({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required String rootScopeKey,
    String? afterAssetId,
    int limit = 50,
    List<String> directoryPaths = const <String>[],
  }) async => const SubjectCollectionCandidatePage(
    items: <SubjectCollectionCandidate>[],
    nextCursor: null,
    hasMore: false,
  );

  @override
  Future<SubjectLabelTally> countSuggestionCandidates({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required String rootScopeKey,
    List<String> directoryPaths = const <String>[],
  }) async {
    countCalls += 1;
    if (blockFirstCount && countCalls == 1) {
      _countGate = Completer<void>();
      await _countGate!.future;
    }
    return const SubjectLabelTally(strongFiles: 0, possibleFiles: 0);
  }
}

final class _SwitchableProfile extends ActiveProfileIdNotifier {
  _SwitchableProfile() : super('profile-1');

  @override
  Future<void> switchTo(String profileId) async {
    state = profileId;
  }
}

final class _TestCollectionsRepository extends Fake
    implements CollectionsRepository {
  _TestCollectionsRepository({
    required this.savedLabels,
    required this.dismissedLabels,
  });

  final Set<String> savedLabels;
  final Set<String> dismissedLabels;

  @override
  Future<bool> hasSavedSubjectRule({
    required String profileId,
    required String visionLabel,
    List<String> directoryPaths = const <String>[],
  }) async => savedLabels.contains(visionLabel);

  @override
  Future<List<CollectionDecision>> getDecisions({
    required String profileId,
    CollectionDecisionKind? kind,
  }) async => <CollectionDecision>[
    for (final label in dismissedLabels)
      CollectionDecision(
        id: 'dismissed-$label',
        profileId: profileId,
        kind: CollectionDecisionKind.subjectDismissed,
        createdAt: DateTime.utc(2026),
        reason: label,
      ),
  ];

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
  Stream<void> watchCollectionChanges({required String profileId}) =>
      const Stream<void>.empty();
}

final class _ProjectionRepository extends Fake
    implements IsarCollectionsRepository {
  final List<CollectionProjection> _projections = <CollectionProjection>[];
  Completer<void>? _blockedRead;
  bool _blockNext = false;
  int readCount = 0;

  void add(CollectionProjection projection) {
    _projections.add(projection);
  }

  void blockNextRead() {
    _blockNext = true;
    _blockedRead = Completer<void>();
  }

  void releaseBlockedRead() {
    final blockedRead = _blockedRead;
    if (blockedRead != null && !blockedRead.isCompleted) {
      blockedRead.complete();
    }
  }

  @override
  Future<List<CollectionProjection>> getProjectionPage({
    required String profileId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    readCount++;
    final page =
        _projections
            .where(
              (projection) =>
                  projection.profileId == profileId && projection.kind == kind,
            )
            .where(
              (projection) =>
                  afterProjectionId == null ||
                  projection.id.compareTo(afterProjectionId) > 0,
            )
            .toList(growable: false)
          ..sort((left, right) => left.id.compareTo(right.id));
    final boundedPage = page.take(limit).toList(growable: false);
    if (_blockNext) {
      _blockNext = false;
      await _blockedRead!.future;
    }
    return boundedPage;
  }
}
