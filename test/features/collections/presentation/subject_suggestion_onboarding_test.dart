import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collections_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/directory_thumbnail.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

void main() {
  testWidgets(
    'preview must be created explicitly before unselected review begins',
    (tester) async {
      final collections = _Collections();
      final engine = _SubjectEngine();
      await _pumpCollections(tester, collections: collections, engine: engine);

      await _openSuggestionAndCreate(tester);

      expect(collections.created, hasLength(1));
      expect(collections.created.single.kind, CollectionKind.subject);
      expect(collections.created.single.subjectRule?.visionLabel, 'mountain');
      expect(collections.createdSubjectRecipes, <String?>['vision-recipe']);
      expect(collections.createdSubjectRootScopes, <String?>['root-scope']);
      expect(collections.bulkConfirmCalls, 0);
      expect(engine.confirmedAssetIds, isEmpty);
      expect(find.text('Strong matches'), findsOneWidget);
      expect(find.text('Possible matches · verify carefully'), findsOneWidget);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.descendant(
                of: find.byKey(const ValueKey<String>('subject-asset-strong')),
                matching: find.byType(CheckboxListTile),
              ),
            )
            .value,
        isFalse,
      );
      expect(engine.requestedLimits, isNotEmpty);
      expect(engine.requestedLimits, everyElement(lessThanOrEqualTo(50)));
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.byKey(const ValueKey<String>('subject-asset-strong')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('subject-confirm-selected')), findsOneWidget);
      await tester.tap(find.byKey(const Key('subject-confirm-selected')));
      await tester.pumpAndSettle();

      expect(engine.confirmedAssetIds, <String>['asset-strong']);
      expect(collections.bulkConfirmCalls, 0);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Review and create'), findsNothing);
      expect(find.text('No subject suggestions to review'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('saved rule filters a stale cached aggregate projection', (
    tester,
  ) async {
    final collections = _Collections()
      ..created.add(
        CollectionEntity(
          id: 'saved-crowd-rule',
          profileId: 'profile-1',
          kind: CollectionKind.subject,
          name: 'Crowd',
          subjectRule: const SubjectCollectionRule(visionLabel: 'mountain'),
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
    await _pumpCollections(
      tester,
      collections: collections,
      engine: _SubjectEngine(),
    );

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();

    expect(find.text('No subject suggestions to review'), findsOneWidget);
    expect(find.text('Review and create'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'folder selection filters counts and preview and saves scope on create',
    (tester) async {
      final collections = _Collections();
      final engine = _SubjectEngine();
      await _pumpCollections(
        tester,
        collections: collections,
        engine: engine,
        trackedDirectories: <DirectoryEntity>[_libraryRoot],
        childDirectories: <String, List<String>>{
          '/library': <String>['/library/X', '/library/Y'],
          '/library/Y': <String>['/library/Y/Inside'],
        },
      );
      await tester.tap(find.text('Suggestions'));
      await tester.pumpAndSettle();
      await _chooseFolders(tester, <String>['/library/X', '/library/Y/Inside']);

      expect(find.text('1 strong · 1 possible'), findsOneWidget);
      expect(engine.countDirectoryRequests, <List<String>>[
        <String>['/library/X', '/library/Y/Inside'],
      ]);

      await _tapReviewAndCreate(tester);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('subject-preview-directory-scope')),
        findsOneWidget,
      );
      expect(find.text('mountain-strong.jpg'), findsOneWidget);
      expect(find.text('mountain-video.mp4'), findsOneWidget);
      expect(find.text('mountain-possible.jpg'), findsNothing);
      expect(
        engine.suggestionDirectoryRequests.any(
          (paths) =>
              listEquals(paths, <String>['/library/X', '/library/Y/Inside']),
        ),
        isTrue,
      );

      await tester.tap(
        find.byKey(const Key('subject-suggestion-create-collection')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect(collections.created.single.subjectRule?.directoryPaths, <String>[
        '/library/X',
        '/library/Y/Inside',
      ]);
      expect(collections.createdSubjectRecipes, <String?>['vision-recipe']);
      expect(collections.createdSubjectRootScopes, <String?>['root-scope']);
      expect(
        find.byKey(const Key('subject-review-directory-scope')),
        findsOneWidget,
      );
      expect(find.text('Needs review'), findsOneWidget);
      expect(engine.confirmedAssetIds, isEmpty);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Review and create'), findsNothing);

      await _removeSelectedFolder(tester, '/library/Y/Inside');
      expect(find.text('1 strong · 0 possible'), findsOneWidget);
      expect(find.text('Review and create'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('subject-suggestion-directory-filter-clear')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Review and create'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'zero-match directory filter hides the card and clear restores it',
    (tester) async {
      final collections = _Collections();
      final engine = _SubjectEngine();
      await _pumpCollections(
        tester,
        collections: collections,
        engine: engine,
        trackedDirectories: <DirectoryEntity>[_libraryRoot],
        childDirectories: const <String, List<String>>{
          '/library': <String>['/library/empty', '/library/X'],
        },
      );
      await tester.tap(find.text('Suggestions'));
      await tester.pumpAndSettle();
      await _chooseFolders(tester, <String>['/library/empty']);

      expect(
        find.text('No suggestions match this folder filter'),
        findsOneWidget,
      );
      expect(find.text('Review and create'), findsNothing);
      expect(collections.created, isEmpty);

      await tester.tap(
        find.byKey(const Key('subject-suggestion-directory-filter-clear')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Review and create'), findsOneWidget);
      await _chooseFolders(tester, <String>['/library/X']);
      expect(find.text('1 strong · 0 possible'), findsOneWidget);
      expect(find.text('Review and create'), findsOneWidget);
      expect(engine.countDirectoryRequests.last, <String>['/library/X']);
      expect(collections.created, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow folder picker can cancel and closes across profiles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpCollections(
      tester,
      collections: _Collections(),
      engine: _SubjectEngine(),
      trackedDirectories: <DirectoryEntity>[_libraryRoot],
      childDirectories: const <String, List<String>>{
        '/library': <String>['/library/X'],
      },
    );
    await tester.ensureVisible(find.text('Suggestions'));
    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('subject-suggestion-directory-filter')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Filter suggestions by folder'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Review and create'), findsOneWidget);
    expect(find.text('All folders'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('subject-suggestion-directory-filter')),
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(
      tester.element(find.byType(CollectionsScreen)),
    ).read(activeProfileIdProvider.notifier).state = 'profile-2';
    await tester.pump();

    expect(find.textContaining('active profile changed'), findsOneWidget);
    expect(
      find.byKey(const Key('subject-directory-filter-apply')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('canceling the name prompt stays in preview without writes', (
    tester,
  ) async {
    final collections = _Collections();
    final engine = _SubjectEngine();
    await _pumpCollections(tester, collections: collections, engine: engine);

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(find.text('Create collection for “mountain”'), findsNothing);
    expect(collections.created, isEmpty);

    await tester.tap(
      find.byKey(const Key('subject-suggestion-create-collection')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Create collection for “mountain”'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(collections.created, isEmpty);
    expect(collections.bulkConfirmCalls, 0);
    expect(engine.confirmedAssetIds, isEmpty);
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('suggestion collage opens the browsable preview first', (
    tester,
  ) async {
    final collections = _Collections();
    final engine = _SubjectEngine();
    await _pumpCollections(tester, collections: collections, engine: engine);

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DirectoryPreviewCollage).first);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(find.text('Current matches'), findsOneWidget);
    expect(find.text('Video · 02:03'), findsOneWidget);
    expect(
      find.byKey(const Key('subject-suggestion-create-collection')),
      findsOneWidget,
    );
    expect(find.text('Create collection for “mountain”'), findsNothing);
    expect(collections.created, isEmpty);
    expect(engine.confirmedAssetIds, isEmpty);
    expect(engine.suggestionLimits, containsAll(<int>[4, 50]));
    expect(engine.suggestionLimits, everyElement(lessThanOrEqualTo(50)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('backing out of the preview creates and reviews nothing', (
    tester,
  ) async {
    final collections = _Collections();
    final engine = _SubjectEngine();
    await _pumpCollections(tester, collections: collections, engine: engine);

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('Review and create'), findsOneWidget);
    expect(collections.created, isEmpty);
    expect(collections.bulkConfirmCalls, 0);
    expect(engine.confirmedAssetIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Escape returns from the unsaved preview without writes', (
    tester,
  ) async {
    final collections = _Collections();
    final engine = _SubjectEngine();
    await _pumpCollections(tester, collections: collections, engine: engine);

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('Review and create'), findsOneWidget);
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsNothing,
    );
    expect(collections.created, isEmpty);
    expect(collections.bulkConfirmCalls, 0);
    expect(engine.confirmedAssetIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Enter opens naming, and Escape leaves the preview unsaved', (
    tester,
  ) async {
    final collections = _Collections();
    final engine = _SubjectEngine();
    await _pumpCollections(tester, collections: collections, engine: engine);

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Create collection for “mountain”'), findsOneWidget);
    expect(collections.created, isEmpty);
    expect(collections.bulkConfirmCalls, 0);
    expect(engine.confirmedAssetIds, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('Create collection for “mountain”'), findsNothing);
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(find.text('Review and create'), findsNothing);
    expect(collections.created, isEmpty);
    expect(collections.bulkConfirmCalls, 0);
    expect(engine.confirmedAssetIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview fits a narrow 320 logical pixel window', (tester) async {
    final collections = _Collections();
    await _pumpCollections(
      tester,
      collections: collections,
      engine: _SubjectEngine(),
    );

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pump();

    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('subject-suggestion-create-collection')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('lifecycle gate leaves a failed create in the preview', (
    tester,
  ) async {
    final collections = _Collections();
    await _pumpCollections(
      tester,
      collections: collections,
      engine: _SubjectEngine(),
      lifecycleReady: false,
      lifecycleIssues: const <String>['Move recovery pending'],
    );

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('subject-suggestion-create-collection')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(collections.created, isEmpty);
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(find.text('Move recovery pending'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty continuation page keeps the next search reachable', (
    tester,
  ) async {
    final collections = _Collections();
    final engine = _SubjectEngine(emptyFirstGridContinuation: true);
    await _pumpCollections(tester, collections: collections, engine: engine);

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('subject-suggestion-preview-empty-next-page')),
      findsOneWidget,
    );
    expect(collections.created, isEmpty);
    await tester.tap(
      find.byKey(const Key('subject-suggestion-preview-empty-next-page')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Page 2'), findsOneWidget);
    expect(find.text('mountain-video.mp4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('candidate page error can be retried without leaving preview', (
    tester,
  ) async {
    final collections = _Collections();
    final engine = _SubjectEngine(failFirstGridRequest: true);
    await _pumpCollections(tester, collections: collections, engine: engine);

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load this page of current matches.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('mountain-video.mp4'), findsOneWidget);
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(collections.created, isEmpty);
    expect(engine.gridRequestCount, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('write failure leaves the preview and suggestion available', (
    tester,
  ) async {
    final collections = _Collections()..failCreate = true;
    await _pumpCollections(
      tester,
      collections: collections,
      engine: _SubjectEngine(),
    );

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('subject-suggestion-create-collection')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(collections.created, isEmpty);
    expect(
      find.byKey(const Key('subject-suggestion-preview-scroll-view')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('subject-suggestion-create-collection')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Review and create'), findsOneWidget);
  });

  testWidgets('profile change hides preview and prevents file review', (
    tester,
  ) async {
    final collections = _Collections();
    await _pumpCollections(
      tester,
      collections: collections,
      engine: _SubjectEngine(),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CollectionsScreen)),
    );

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await _tapReviewAndCreate(tester);
    await tester.pumpAndSettle();
    container.read(activeProfileIdProvider.notifier).state = 'profile-2';
    await tester.pumpAndSettle();

    expect(
      find.text(
        'The active profile changed. This preview is closed to protect its files.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('subject-suggestion-create-collection')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('subject-suggestion-candidate-asset-strong')),
      findsNothing,
    );
    expect(collections.created, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpCollections(
  WidgetTester tester, {
  required _Collections collections,
  required _SubjectEngine engine,
  List<DirectoryEntity> trackedDirectories = const <DirectoryEntity>[],
  Map<String, List<String>> childDirectories = const <String, List<String>>{},
  bool lifecycleReady = true,
  List<String> lifecycleIssues = const <String>[],
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{'gridColumns': 3});
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        collectionsRepositoryProvider.overrideWithValue(collections),
        isarCollectionsRepositoryProvider.overrideWithValue(
          _SuggestionProjectionRepository(collections),
        ),
        subjectSuggestionEngineProvider.overrideWithValue(engine),
        trackedDirectoriesProvider.overrideWith(
          (ref) async => trackedDirectories,
        ),
        subdirectoriesProvider.overrideWith(
          (ref, query) async =>
              childDirectories[query.path] ?? const <String>[],
        ),
        collectionAnalysisCoordinatorProvider.overrideWithValue(_Coordinator()),
        libraryMediaCatalogProvider.overrideWithValue(_Catalog()),
        collectionLifecycleStatusProvider.overrideWith(
          (ref) => Stream<CollectionLifecycleState>.value(
            CollectionLifecycleState(
              profileId: 'profile-1',
              ready: lifecycleReady,
              issues: lifecycleIssues,
            ),
          ),
        ),
        collectionAnalysisProgressProvider.overrideWith(
          (ref) => Stream<CollectionAnalysisProgress>.value(
            const CollectionAnalysisProgress(
              profileId: 'profile-1',
              jobs: <CollectionAnalysisJobProgress>[],
            ),
          ),
        ),
        subjectSuggestionGenerationProvider(
          'profile-1',
        ).overrideWith((ref) => Stream<int>.value(0)),
        subjectSuggestionGenerationProvider(
          'profile-2',
        ).overrideWith((ref) => Stream<int>.value(0)),
        thumbnailProvider.overrideWith(
          (ref, request) async => ThumbnailResult(
            payload: MemoryThumbnailPayload(Uint8List.fromList(_pixel)),
            isCacheHit: true,
          ),
        ),
      ],
      child: const MaterialApp(home: CollectionsScreen()),
    ),
  );
  await tester.pumpAndSettle();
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

Future<void> _chooseFolders(WidgetTester tester, List<String> paths) async {
  await tester.tap(
    find.byKey(const Key('subject-suggestion-directory-filter')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Browse subfolders of Library'));
  await tester.pumpAndSettle();
  for (final path in paths) {
    if (path == '/library/Y/Inside') {
      await tester.tap(find.byTooltip('Browse subfolders of Y'));
      await tester.pumpAndSettle();
    }
    await tester.tap(
      find.byKey(ValueKey<String>('subject-directory-filter-folder-$path')),
    );
    await tester.pump();
  }
  await tester.tap(find.byKey(const Key('subject-directory-filter-apply')));
  await tester.pumpAndSettle();
}

Future<void> _removeSelectedFolder(WidgetTester tester, String path) async {
  await tester.tap(
    find.byKey(const Key('subject-suggestion-directory-filter')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Browse subfolders of Library'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Browse subfolders of Y'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(ValueKey<String>('subject-directory-filter-folder-$path')),
  );
  await tester.tap(find.byKey(const Key('subject-directory-filter-apply')));
  await tester.pumpAndSettle();
}

Future<void> _openSuggestionAndCreate(WidgetTester tester) async {
  await tester.tap(find.text('Suggestions'));
  await tester.pumpAndSettle();
  await _tapReviewAndCreate(tester);
  await tester.pumpAndSettle();
  expect(
    find.byKey(const Key('subject-suggestion-preview-scroll-view')),
    findsOneWidget,
  );
  expect(find.text('Create collection for “mountain”'), findsNothing);
  await tester.tap(
    find.byKey(const Key('subject-suggestion-create-collection')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Create'));
  await tester.pumpAndSettle();
}

Future<void> _tapReviewAndCreate(WidgetTester tester) async {
  final reviewButton = find.text('Review and create');
  await tester.ensureVisible(reviewButton);
  await tester.pumpAndSettle();
  await tester.tap(reviewButton);
}

final class _Collections extends Fake implements CollectionsRepository {
  final List<CollectionEntity> created = <CollectionEntity>[];
  final List<String?> createdSubjectRecipes = <String?>[];
  final List<String?> createdSubjectRootScopes = <String?>[];
  bool failCreate = false;
  int bulkConfirmCalls = 0;

  @override
  Future<bool> hasSavedSubjectRule({
    required String profileId,
    required String visionLabel,
    List<String> directoryPaths = const <String>[],
  }) async => created.any((collection) {
    final rule = collection.subjectRule;
    if (collection.profileId != profileId ||
        collection.kind != CollectionKind.subject ||
        rule == null ||
        rule.visionLabel != visionLabel) {
      return false;
    }
    final savedPaths = canonicalSubjectDirectoryPaths(rule.directoryPaths);
    final requestedPaths = canonicalSubjectDirectoryPaths(directoryPaths);
    return savedPaths.isEmpty || listEquals(savedPaths, requestedPaths);
  });

  @override
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  }) async {
    final summaries = created
        .where((collection) => collection.profileId == profileId)
        .where((collection) => kind == null || collection.kind == kind)
        .map(
          (collection) => CollectionSummary(
            collection: collection,
            memberCount: 0,
            availableCount: 0,
          ),
        )
        .toList(growable: false);
    return CollectionSummaryPage(
      collections: summaries,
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
  }) async {
    if (failCreate) {
      throw StateError('simulated collection write failure');
    }
    createdSubjectRecipes.add(subjectRecipe);
    createdSubjectRootScopes.add(subjectRootScopeKey);
    final collection = CollectionEntity(
      id: 'subject-${created.length + 1}',
      profileId: profileId,
      kind: kind,
      name: name,
      subjectRule: subjectRule,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    created.add(collection);
    return collection;
  }

  @override
  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  }) async => created.cast<CollectionEntity?>().firstWhere(
    (collection) =>
        collection?.id == collectionId && collection?.profileId == profileId,
    orElse: () => null,
  );

  @override
  Future<CollectionMemberPage> getMembers({
    required String profileId,
    required String collectionId,
    String? afterAssetId,
    int limit = 100,
  }) async => const CollectionMemberPage(
    members: <CollectionMember>[],
    nextCursor: null,
    hasMore: false,
    totalCount: 0,
    availableCount: 0,
  );

  @override
  Future<List<CollectionDecision>> getDecisions({
    required String profileId,
    CollectionDecisionKind? kind,
  }) async => const <CollectionDecision>[];

  @override
  Future<void> confirmSubjectSuggestionFromEvidence({
    required String profileId,
    required String collectionId,
    required String name,
    required SubjectCollectionRule rule,
    required String recipe,
    required String rootScopeKey,
  }) async {
    bulkConfirmCalls++;
  }
}

final class _SuggestionProjectionRepository extends Fake
    implements IsarCollectionsRepository {
  _SuggestionProjectionRepository(this._collections);

  final _Collections _collections;

  @override
  Future<CollectionEntity> createCollection({
    required String profileId,
    required String name,
    required CollectionKind kind,
    SubjectCollectionRule? subjectRule,
    String? subjectRecipe,
    String? subjectRootScopeKey,
  }) => _collections.createCollection(
    profileId: profileId,
    name: name,
    kind: kind,
    subjectRule: subjectRule,
    subjectRecipe: subjectRecipe,
    subjectRootScopeKey: subjectRootScopeKey,
  );

  @override
  Future<List<CollectionProjection>> getProjectionPage({
    required String profileId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    if (profileId != 'profile-1' ||
        kind != CollectionProjectionKind.subjectSuggestion) {
      return const <CollectionProjection>[];
    }
    return <CollectionProjection>[
      CollectionProjection(
        id: 'proposal-1',
        profileId: profileId,
        kind: kind,
        key: 'mountain',
        recipe: 'vision-recipe',
        payload: jsonEncode(<String, Object>{
          'visionLabel': 'mountain',
          'rootScopeKey': 'root-scope',
          'strongFileCount': 1,
          'possibleFileCount': 1,
        }),
        updatedAt: DateTime.utc(2026),
      ),
    ];
  }
}

final class _Coordinator extends Fake implements CollectionAnalysisCoordinator {
  @override
  Stream<CollectionAnalysisProgress> watchProgress(String profileId) =>
      Stream<CollectionAnalysisProgress>.value(
        CollectionAnalysisProgress(
          profileId: profileId,
          jobs: const <CollectionAnalysisJobProgress>[],
        ),
      );

  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => const CollectionAnalysisSelection(
    subjectsEnabled: true,
    rootDirectoryIds: <String>['root-1'],
  );
}

final class _Catalog extends Fake implements LibraryMediaCatalog {
  final Map<String, LibraryCatalogAsset> _assets =
      <String, LibraryCatalogAsset>{
        for (final item in <({String id, String path})>[
          (id: 'asset-strong', path: '/library/X/mountain-strong.jpg'),
          (id: 'asset-possible', path: '/library/Y/mountain-possible.jpg'),
          (id: 'asset-video', path: '/library/Y/Inside/mountain-video.mp4'),
        ])
          item.path: LibraryCatalogAsset(
            mediaId: 'media-${item.id}',
            path: item.path,
            name: item.path.split('/').last,
            revision: 'revision-1',
            type: item.path.endsWith('.mp4')
                ? MediaType.video
                : MediaType.image,
            size: 100,
            lastModified: DateTime.utc(2026),
            bookmarkData: 'current-profile-bookmark',
          ),
      };

  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async => <String, LibraryCatalogAsset>{
    for (final path in paths)
      if (_assets[path] case final asset?) path: asset,
  };
}

final class _SubjectEngine extends Fake implements SubjectSuggestionEngine {
  _SubjectEngine({
    this.emptyFirstGridContinuation = false,
    this.failFirstGridRequest = false,
  });

  final bool emptyFirstGridContinuation;
  final bool failFirstGridRequest;
  final List<String> confirmedAssetIds = <String>[];
  final List<int> requestedLimits = <int>[];
  final List<int> suggestionLimits = <int>[];
  final List<List<String>> countDirectoryRequests = <List<String>>[];
  final List<List<String>> suggestionDirectoryRequests = <List<String>>[];
  int gridRequestCount = 0;

  @override
  Future<SubjectCollectionCandidatePage> pageCollectionCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    String? afterAssetId,
    int limit = 50,
  }) async {
    requestedLimits.add(limit);
    return SubjectCollectionCandidatePage(
      items: <SubjectCollectionCandidate>[
        _candidate('asset-strong', SubjectCandidateStrength.strong, 0.84),
        _candidate('asset-possible', SubjectCandidateStrength.possible, 0.31),
      ],
      nextCursor: null,
      hasMore: false,
    );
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
  }) async {
    suggestionLimits.add(limit);
    suggestionDirectoryRequests.add(List<String>.unmodifiable(directoryPaths));
    if (limit == 50) {
      gridRequestCount++;
      if (failFirstGridRequest && gridRequestCount == 1) {
        throw StateError('simulated candidate page failure');
      }
      if (emptyFirstGridContinuation && afterAssetId == null) {
        return const SubjectCollectionCandidatePage(
          items: <SubjectCollectionCandidate>[],
          nextCursor: 'stale-evidence-page',
          hasMore: true,
        );
      }
    }
    final allCandidates = _suggestionCandidates()
        .where(
          (candidate) =>
              isPathInSubjectDirectoryFilter(candidate.path, directoryPaths),
        )
        .toList(growable: false);
    final startIndex = afterAssetId == null
        ? 0
        : allCandidates.indexWhere(
                (candidate) => candidate.assetId == afterAssetId,
              ) +
              1;
    final start = startIndex.clamp(0, allCandidates.length);
    final end = (start + limit).clamp(start, allCandidates.length);
    final items = allCandidates.sublist(start, end);
    final hasMore = end < allCandidates.length;
    return SubjectCollectionCandidatePage(
      items: items,
      nextCursor: hasMore ? items.last.assetId : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<SubjectLabelTally> countSuggestionCandidates({
    required String profileId,
    required String visionLabel,
    required String recipe,
    required String rootScopeKey,
    List<String> directoryPaths = const <String>[],
  }) async {
    countDirectoryRequests.add(List<String>.unmodifiable(directoryPaths));
    final candidates = _suggestionCandidates().where(
      (candidate) =>
          isPathInSubjectDirectoryFilter(candidate.path, directoryPaths),
    );
    return SubjectLabelTally(
      strongFiles: candidates
          .where(
            (candidate) =>
                candidate.strength == SubjectCandidateStrength.strong,
          )
          .length,
      possibleFiles: candidates
          .where(
            (candidate) =>
                candidate.strength == SubjectCandidateStrength.possible,
          )
          .length,
    );
  }

  List<SubjectCollectionCandidate> _suggestionCandidates() =>
      <SubjectCollectionCandidate>[
        _candidate('asset-strong', SubjectCandidateStrength.strong, 0.84),
        _candidate('asset-possible', SubjectCandidateStrength.possible, 0.31),
        _candidate(
          'asset-video',
          SubjectCandidateStrength.possible,
          0.31,
          type: MediaType.video,
          bestVideoTimestampMs: 123000,
        ),
      ];

  @override
  Future<void> confirmSelectedCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required List<String> rootDirectoryIds,
    required List<SubjectCollectionCandidate> candidates,
  }) async {
    confirmedAssetIds.addAll(candidates.map((candidate) => candidate.assetId));
  }

  SubjectCollectionCandidate _candidate(
    String assetId,
    SubjectCandidateStrength strength,
    double confidence, {
    MediaType type = MediaType.image,
    int? bestVideoTimestampMs,
  }) {
    final path = assetId == 'asset-strong'
        ? '/library/X/mountain-strong.jpg'
        : type == MediaType.video
        ? '/library/Y/Inside/mountain-video.mp4'
        : '/library/Y/mountain-possible.jpg';
    return SubjectCollectionCandidate(
      assetId: assetId,
      mediaId: 'media-$assetId',
      path: path,
      revision: 'revision-1',
      type: type,
      size: 100,
      lastModified: DateTime.utc(2026),
      directoryId: 'directory-1',
      bookmarkData: 'current-profile-bookmark',
      visionLabel: 'mountain',
      recipe: 'vision-recipe',
      confidence: confidence,
      strength: strength,
      bestVideoTimestampMs: bestVideoTimestampMs,
    );
  }
}

const List<int> _pixel = <int>[
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0x00,
  0x00,
  0x00,
  0x0d,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1f,
  0x15,
  0xc4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0b,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9c,
  0x63,
  0x00,
  0x02,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0xa5,
  0xf6,
  0x45,
  0x40,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4e,
  0x44,
  0xae,
  0x42,
  0x60,
  0x82,
];
