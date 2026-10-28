import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collections_screen.dart';
import 'package:media_fast_view/features/collections/presentation/screens/people_review_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_cover_preview.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_summary_card.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/people_face_preview.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';

void main() {
  testWidgets('empty collections offers create and explicit opt-in', (
    tester,
  ) async {
    var enableTapped = false;
    await _pumpCollections(
      tester,
      const <CollectionSummary>[],
      onEnableSuggestions: (_) async {
        enableTapped = true;
      },
    );

    expect(find.text('No collections yet'), findsOneWidget);
    expect(find.byKey(const Key('create-collection-button')), findsOneWidget);
    expect(find.byKey(const Key('enable-suggestions-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('enable-suggestions-button')));
    await tester.pumpAndSettle();
    expect(enableTapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one folder filter is shared by Suggestions and People', (
    tester,
  ) async {
    const folderPath = '/private/profile-one/x';
    final grouping = _PeopleGrouping();
    final repository = _Collections(<CollectionSummary>[]);
    await _pumpCollections(
      tester,
      const <CollectionSummary>[],
      collectionsRepository: repository,
      peopleAnalysisAvailable: true,
      peopleGrouping: grouping,
      analysisCoordinator: _PeopleCoordinator(),
      trackedDirectories: <DirectoryEntity>[
        DirectoryEntity(
          id: 'folder-x',
          path: folderPath,
          name: 'x',
          thumbnailPath: null,
          tagIds: const <String>[],
          lastModified: DateTime.utc(2026),
        ),
      ],
    );

    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('subject-suggestion-directory-filter')),
    );
    await tester.pumpAndSettle();
    final folderTile = find.byKey(
      const ValueKey<String>('subject-directory-filter-folder-$folderPath'),
    );
    final folderCheckbox = find.descendant(
      of: folderTile,
      matching: find.byType(Checkbox),
    );
    expect(tester.widget<Checkbox>(folderCheckbox).value, isFalse);
    await tester.tap(folderCheckbox);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('subject-directory-filter-apply')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    expect(grouping.requestedDirectoryPaths, <String>[folderPath]);
    await tester.tap(find.text('Named people'));
    await tester.pumpAndSettle();
    expect(repository.requestedPeopleDirectoryPaths, <String>[folderPath]);

    await tester.tap(
      find.byKey(const Key('subject-suggestion-directory-filter')),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(folderCheckbox).value, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('subject-suggestion-directory-filter-clear')),
    );
    await tester.pumpAndSettle();

    expect(repository.requestedPeopleDirectoryPaths, isEmpty);
    await tester.tap(find.text('Review groups'));
    await tester.pumpAndSettle();
    expect(grouping.requestedDirectoryPaths, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unrelated collection notifications leave loaded People suggestions visible',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final grouping = _PeopleGrouping()
        ..suggestions = const <PeopleGroupSuggestion>[
          PeopleGroupSuggestion(
            projectionId: 'stable-proposal',
            recipe: 'test-recipe',
            confidence: PeopleGroupSuggestionConfidence.strong,
            faces: <PeopleGroupSuggestionFace>[
              PeopleGroupSuggestionFace(
                anchorId: 'stable-anchor',
                assetId: 'stable-asset',
                mediaId: 'stable-media',
                path: '/private/profile-one/photo.jpg',
                revision: 'revision-1',
                sourceWidth: 1000,
                sourceHeight: 800,
                left: 0.2,
                top: 0.2,
                width: 0.3,
                height: 0.3,
                similarity: 0.92,
              ),
            ],
          ),
        ];
      final repository = _Collections(<CollectionSummary>[]);
      addTearDown(repository.dispose);
      await _pumpCollections(
        tester,
        const <CollectionSummary>[],
        collectionsRepository: repository,
        peopleAnalysisAvailable: true,
        peopleGrouping: grouping,
        analysisCoordinator: _PeopleCoordinator(),
        progress: Stream<CollectionAnalysisProgress>.value(
          const CollectionAnalysisProgress(
            profileId: 'profile-1',
            jobs: <CollectionAnalysisJobProgress>[
              CollectionAnalysisJobProgress(
                jobId: 'people-paused',
                profileId: 'profile-1',
                kind: CollectionAnalysisJobKind.people,
                status: CollectionAnalysisJobStatus.paused,
                rootDirectoryIds: <String>[],
                counters: CollectionAnalysisCounters(),
              ),
            ],
          ),
        ),
      );

      await tester.tap(find.text('People').first);
      await tester.pumpAndSettle();
      expect(grouping.suggestionPageRequests, 1);
      expect(
        find.byKey(const ValueKey<String>('stable-proposal')),
        findsOneWidget,
      );

      for (var index = 0; index < 4; index += 1) {
        repository.notifyChange();
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(grouping.suggestionPageRequests, 1);
      expect(
        find.byKey(const ValueKey<String>('stable-proposal')),
        findsOneWidget,
      );
      expect(find.textContaining('Strong match'), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CollectionsScreen)),
      );
      container.read(collectionsRevisionProvider.notifier).state++;
      await tester.pumpAndSettle();

      expect(grouping.suggestionPageRequests, 2);
      expect(
        find.byKey(const ValueKey<String>('stable-proposal')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unrelated collection notifications do not reload subject suggestions',
    (tester) async {
      final repository = _Collections(<CollectionSummary>[]);
      final analysisRepository = _EmptyAnalysisRepository(
        projections: <CollectionProjection>[
          CollectionProjection(
            id: 'subject-proposal',
            profileId: 'profile-1',
            kind: CollectionProjectionKind.subjectSuggestion,
            key: 'mountain',
            recipe: 'vision-v1',
            payload:
                '{"visionLabel":"mountain","rootScopeKey":"all",'
                '"strongFileCount":1,"possibleFileCount":0}',
            updatedAt: DateTime.utc(2026),
          ),
        ],
      );
      addTearDown(repository.dispose);
      await _pumpCollections(
        tester,
        const <CollectionSummary>[],
        collectionsRepository: repository,
        analysisRepository: analysisRepository,
        subjectSuggestionEngine: _EmptySubjectSuggestionEngine(),
      );

      await tester.tap(find.text('Suggestions'));
      await tester.pumpAndSettle();
      expect(analysisRepository.readCount, 1);
      expect(
        find.byKey(
          const ValueKey<String>('subject-suggestion-card-subject-proposal'),
        ),
        findsOneWidget,
      );

      for (var index = 0; index < 4; index += 1) {
        repository.notifyChange();
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(analysisRepository.readCount, 1);
      expect(find.text('mountain'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'named summaries refresh after repository changes without clearing cards',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final grouping = _PeopleGrouping();
      final person = CollectionEntity(
        id: 'named-person',
        profileId: 'profile-1',
        kind: CollectionKind.person,
        name: 'Jordan',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final repository = _Collections(<CollectionSummary>[])
        ..peopleSummaries = <CollectionSummary>[
          CollectionSummary(
            collection: person,
            memberCount: 2,
            availableCount: 2,
            pendingCount: 1,
          ),
        ];
      addTearDown(repository.dispose);
      await _pumpCollections(
        tester,
        const <CollectionSummary>[],
        collectionsRepository: repository,
        peopleAnalysisAvailable: true,
        peopleGrouping: grouping,
        analysisCoordinator: _PeopleCoordinator(),
      );

      await tester.tap(find.text('People').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Named people'));
      await tester.pumpAndSettle();
      expect(grouping.suggestionPageRequests, 1);
      expect(repository.peopleCollectionsRequests, 1);
      expect(
        find.byKey(const ValueKey<String>('collection-named-person')),
        findsOneWidget,
      );
      expect(find.text('1 pending'), findsOneWidget);

      final updatedPage = Completer<CollectionSummaryPage>();
      repository.nextPeopleCollectionsPage = updatedPage;
      repository.peopleSummaries = <CollectionSummary>[
        CollectionSummary(
          collection: person,
          memberCount: 3,
          availableCount: 2,
          pendingCount: 2,
        ),
      ];
      repository.notifyChange();
      await tester.pump(const Duration(milliseconds: 500));

      expect(repository.peopleCollectionsRequests, 2);
      expect(grouping.suggestionPageRequests, 1);
      expect(
        find.byKey(const ValueKey<String>('collection-named-person')),
        findsOneWidget,
      );
      expect(find.text('1 pending'), findsOneWidget);
      expect(find.text('2 pending'), findsNothing);

      updatedPage.complete(
        CollectionSummaryPage(
          collections: repository.peopleSummaries,
          nextCursor: null,
          hasMore: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(repository.peopleCollectionsRequests, 2);
      expect(grouping.suggestionPageRequests, 1);
      expect(
        find.byKey(const ValueKey<String>('collection-named-person')),
        findsOneWidget,
      );
      expect(find.text('1 pending'), findsNothing);
      expect(find.text('2 pending'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('320 px collection grid safely lays out long names and counts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const longName =
        'A collection name with a very long title that should be clipped safely';
    await _pumpCollections(tester, <CollectionSummary>[
      CollectionSummary(
        collection: _collection(longName),
        memberCount: 17,
        availableCount: 14,
        pendingCount: 2,
        unavailableCount: 1,
      ),
    ]);

    expect(
      find.byKey(const ValueKey<String>('collection-collection-1')),
      findsOneWidget,
    );
    expect(find.text('17 items'), findsOneWidget);
    expect(find.text('2 pending'), findsOneWidget);
    expect(find.text('1 unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'committed asset changes refresh saved cards after returning from Library',
    (tester) async {
      final collection = _collection('Shared album');
      final repository = _Collections(<CollectionSummary>[
        CollectionSummary(
          collection: collection,
          memberCount: 36,
          availableCount: 36,
        ),
      ]);
      addTearDown(repository.dispose);
      await _pumpCollections(
        tester,
        repository.summaries,
        collectionsRepository: repository,
      );

      expect(find.text('36 items'), findsOneWidget);
      expect(find.text('1 unavailable'), findsNothing);

      final screenContext = tester.element(find.byType(CollectionsScreen));
      final libraryRoute = Navigator.of(screenContext).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Center(child: Text('Library'))),
        ),
      );
      await tester.pumpAndSettle();

      repository.replaceSummary(
        CollectionSummary(
          collection: collection,
          memberCount: 36,
          availableCount: 35,
          unavailableCount: 1,
        ),
      );
      await tester.pump(const Duration(milliseconds: 140));
      await tester.pumpAndSettle();

      Navigator.of(tester.element(find.text('Library'))).pop();
      await tester.pumpAndSettle();
      await libraryRoute;

      expect(find.text('36 items'), findsOneWidget);
      expect(find.text('1 unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved summary refresh keeps loaded cards visible until the page resolves',
    (tester) async {
      final collection = _collection('Shared album');
      final repository = _Collections(<CollectionSummary>[
        CollectionSummary(
          collection: collection,
          memberCount: 36,
          availableCount: 36,
        ),
      ]);
      addTearDown(repository.dispose);
      await _pumpCollections(
        tester,
        repository.summaries,
        collectionsRepository: repository,
      );
      expect(find.text('36 items'), findsOneWidget);

      final updatedPage = Completer<CollectionSummaryPage>();
      repository.nextCollectionsPage = updatedPage;
      repository.replaceSummaryWithoutNotify(
        CollectionSummary(
          collection: collection,
          memberCount: 37,
          availableCount: 37,
        ),
      );
      repository.notifyChange();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('36 items'), findsOneWidget);
      expect(find.text('37 items'), findsNothing);

      updatedPage.complete(
        CollectionSummaryPage(
          collections: repository.summaries,
          nextCursor: null,
          hasMore: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('36 items'), findsNothing);
      expect(find.text('37 items'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'background summary notifications coalesce around a slow page request',
    (tester) async {
      final collection = _collection('Shared album');
      final repository = _Collections(<CollectionSummary>[
        CollectionSummary(
          collection: collection,
          memberCount: 36,
          availableCount: 36,
        ),
      ]);
      addTearDown(repository.dispose);
      await _pumpCollections(
        tester,
        repository.summaries,
        collectionsRepository: repository,
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final requestsBeforeBackgroundRefresh =
          repository.pageCollectionsRequests;

      final delayedPage = Completer<CollectionSummaryPage>();
      repository.nextCollectionsPage = delayedPage;
      repository.replaceSummaryWithoutNotify(
        CollectionSummary(
          collection: collection,
          memberCount: 37,
          availableCount: 37,
        ),
      );
      repository.notifyChange();
      await tester.pump(const Duration(milliseconds: 130));
      expect(
        repository.pageCollectionsRequests,
        requestsBeforeBackgroundRefresh + 1,
      );

      for (var memberCount = 38; memberCount <= 40; memberCount += 1) {
        repository.replaceSummaryWithoutNotify(
          CollectionSummary(
            collection: collection,
            memberCount: memberCount,
            availableCount: memberCount,
          ),
        );
        repository.notifyChange();
        await tester.pump(const Duration(milliseconds: 130));
        expect(
          repository.pageCollectionsRequests,
          requestsBeforeBackgroundRefresh + 1,
        );
      }
      expect(find.text('36 items'), findsOneWidget);

      delayedPage.complete(
        CollectionSummaryPage(
          collections: <CollectionSummary>[
            CollectionSummary(
              collection: collection,
              memberCount: 37,
              availableCount: 37,
            ),
          ],
          nextCursor: null,
          hasMore: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        repository.pageCollectionsRequests,
        requestsBeforeBackgroundRefresh + 2,
      );
      expect(find.text('40 items'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty refreshed later page keeps Previous navigation available',
    (tester) async {
      final summaries = List<CollectionSummary>.generate(101, (index) {
        final id = 'collection-${index.toString().padLeft(3, '0')}';
        return CollectionSummary(
          collection: CollectionEntity(
            id: id,
            profileId: 'profile-1',
            kind: CollectionKind.manual,
            name: 'Collection $index',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
          memberCount: 1,
          availableCount: 1,
        );
      });
      final repository = _Collections(summaries);
      addTearDown(repository.dispose);
      await _pumpCollections(
        tester,
        repository.summaries,
        collectionsRepository: repository,
      );
      await tester.tap(find.byKey(const Key('collections-next-page')));
      await tester.pumpAndSettle();

      expect(find.text('Page 2'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('collection-collection-100')),
        findsOneWidget,
      );

      repository.removeSummaryWithoutNotify('collection-100');
      repository.notifyChange();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('No collections on this page.'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(
        find.byKey(const Key('collections-previous-page')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('collections-previous-page')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('collection-collection-000')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed subject bootstrap offers same-profile retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final collection = CollectionEntity(
      id: 'subject-bootstrap',
      profileId: 'profile-1',
      kind: CollectionKind.subject,
      name: 'Mountains',
      subjectRule: const SubjectCollectionRule(visionLabel: 'mountain'),
      isInitializingSubjectCandidates: true,
      subjectCandidateBootstrapError:
          'Could not finish initializing review. Retry to continue.',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final repository = _Collections(<CollectionSummary>[
      CollectionSummary(
        collection: collection,
        memberCount: 0,
        availableCount: 0,
      ),
    ]);
    addTearDown(repository.dispose);
    await _pumpCollections(
      tester,
      repository.summaries,
      collectionsRepository: repository,
    );

    expect(
      find.textContaining('Could not finish initializing review'),
      findsOneWidget,
    );
    final retry = find.byKey(
      const ValueKey<String>('retry-subject-bootstrap-subject-bootstrap'),
    );
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump(const Duration(milliseconds: 140));
    await tester.pumpAndSettle();

    expect(repository.bootstrapRetryProfiles, <String>['profile-1']);
    expect(find.text('Initializing review'), findsOneWidget);
    expect(retry, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'subject summary distinguishes initialization from zero pending',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CollectionSummaryCard(
              profileId: 'profile-1',
              summary: CollectionSummary(
                collection: CollectionEntity(
                  id: 'subject-1',
                  profileId: 'profile-1',
                  kind: CollectionKind.subject,
                  name: 'Mountains',
                  subjectRule: const SubjectCollectionRule(
                    visionLabel: 'mountain',
                  ),
                  isInitializingSubjectCandidates: true,
                  createdAt: DateTime.utc(2026),
                  updatedAt: DateTime.utc(2026),
                ),
                memberCount: 0,
                availableCount: 0,
              ),
              onTap: () {},
            ),
          ),
        ),
      );

      expect(find.text('Initializing review'), findsOneWidget);
      expect(find.text('0 pending'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('analysis stream failure remains visible with retry action', (
    tester,
  ) async {
    await _pumpCollections(
      tester,
      const <CollectionSummary>[],
      progress: Stream<CollectionAnalysisProgress>.error(
        StateError('analysis storage unavailable'),
      ),
    );

    expect(find.text('Analysis status unavailable'), findsOneWidget);
    expect(find.textContaining('analysis storage unavailable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'many analysis jobs stay bounded while collection controls remain usable',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final coordinator = _AnalysisCoordinator();
      final issues = _AnalysisIssues();
      final jobs = List<CollectionAnalysisJobProgress>.generate(25, (index) {
        final status = switch (index) {
          0 => CollectionAnalysisJobStatus.running,
          1 => CollectionAnalysisJobStatus.paused,
          2 => CollectionAnalysisJobStatus.failed,
          _ when index.isEven => CollectionAnalysisJobStatus.completed,
          _ => CollectionAnalysisJobStatus.queued,
        };
        return CollectionAnalysisJobProgress(
          jobId: 'job-$index',
          profileId: 'profile-1',
          kind: CollectionAnalysisJobKind
              .values[index % CollectionAnalysisJobKind.values.length],
          status: status,
          rootDirectoryIds: const <String>['root-1'],
          currentPath: index == 0
              ? '/Volumes/Library/very-long-directory-name-very-long-directory-name-'
                    'very-long-directory-name-very-long-directory-name-very-long-directory-name-'
                    'a very long filename that must remain clipped safely.jpg'
              : null,
          currentStage: index == 0 ? 'Indexing original media' : null,
          counters: CollectionAnalysisCounters(
            scanned: index == 0 ? 35 : index,
            reused: index == 0 ? 1 : 0,
            failed: status == CollectionAnalysisJobStatus.failed ? 7 : 0,
            lowQuality: index == 0 ? 70 : 0,
          ),
        );
      });
      final progress = CollectionAnalysisProgress(
        profileId: 'profile-1',
        jobs: jobs,
      );

      for (final viewport in <Size>[
        const Size(320, 720),
        const Size(800, 632),
      ]) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1;
        await _pumpCollections(
          tester,
          <CollectionSummary>[
            CollectionSummary(
              collection: _collection(
                'A collection with a long name that should not push the grid away',
              ),
              memberCount: 35,
              availableCount: 35,
              pendingCount: 1,
              unavailableCount: 0,
            ),
          ],
          progress: Stream<CollectionAnalysisProgress>.value(progress),
          analysisCoordinator: coordinator,
          analysisIssues: issues,
        );

        expect(find.text('25 jobs'), findsOneWidget);
        expect(
          find.byKey(const Key('analysis-status-count-running')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('analysis-status-count-paused')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('analysis-current-job-summary')),
          findsOneWidget,
        );
        expect(find.textContaining('35 scanned'), findsOneWidget);
        expect(
          find.textContaining(
            'a very long filename that must remain clipped safely.jpg',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('analysis-current-job-detail')),
              )
              .maxLines,
          1,
        );
        expect(
          find.byKey(const Key('analysis-job-details-scroll')),
          findsNothing,
        );
        expect(find.byKey(const Key('collections-search')), findsOneWidget);
        expect(find.text('Suggestions'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('collection-collection-1')),
          findsOneWidget,
        );
        expect(
          tester
              .getTopLeft(
                find.byKey(const ValueKey<String>('collection-collection-1')),
              )
              .dy,
          lessThan(viewport.height),
        );
        expect(tester.takeException(), isNull);

        await tester.tap(
          find.byKey(const Key('analysis-progress-details-toggle')),
        );
        await tester.pumpAndSettle();
        final viewportFinder = find.byKey(
          const Key('analysis-job-details-viewport'),
        );
        expect(viewportFinder, findsOneWidget);
        expect(tester.getSize(viewportFinder).height, lessThanOrEqualTo(192));
        expect(
          find.byKey(const Key('analysis-current-job-detail')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        final jobsList = find.byKey(const Key('analysis-job-details-scroll'));
        final jobsScroll = find.descendant(
          of: jobsList,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('analysis-job-pause-job-0')),
          220,
          scrollable: jobsScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('analysis-job-pause-job-0')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analysis-job-pause-job-0')));
        await tester.pumpAndSettle();
        expect(coordinator.actions, contains('pause:job-0'));

        await tester.scrollUntilVisible(
          find.byKey(const Key('analysis-job-resume-job-1')),
          220,
          scrollable: jobsScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('analysis-job-resume-job-1')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analysis-job-resume-job-1')));
        await tester.pumpAndSettle();
        expect(coordinator.actions, contains('resume:job-1'));

        await tester.scrollUntilVisible(
          find.byKey(const Key('analysis-job-retry-job-2')),
          220,
          scrollable: jobsScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('analysis-job-retry-job-2')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analysis-job-retry-job-2')));
        await tester.pumpAndSettle();
        expect(coordinator.actions, contains('retry:job-2'));

        await tester.scrollUntilVisible(
          find.byKey(const Key('analysis-job-issues-job-2')),
          220,
          scrollable: jobsScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('analysis-job-issues-job-2')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analysis-job-issues-job-2')));
        await tester.pumpAndSettle();
        expect(find.text('No issues recorded for this stage.'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('analysis-progress-details-toggle')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('cover falls back without rendering an unshared old bookmark', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          collectionsRepositoryProvider.overrideWithValue(_CoverCollections()),
          libraryMediaCatalogProvider.overrideWithValue(_UnavailableCatalog()),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: CollectionCoverPreview(
              profileId: 'profile-1',
              collectionId: 'collection-1',
              assetId: 'asset-1',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MediaThumbnail), findsNothing);
    expect(find.byIcon(Icons.collections_bookmark_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpCollections(
  WidgetTester tester,
  List<CollectionSummary> summaries, {
  CollectionsRepository? collectionsRepository,
  Future<void> Function(BuildContext context)? onEnableSuggestions,
  Stream<CollectionAnalysisProgress>? progress,
  CollectionAnalysisCoordinator? analysisCoordinator,
  CollectionAnalysisIssueRepository? analysisIssues,
  bool peopleAnalysisAvailable = false,
  PeopleGroupingService? peopleGrouping,
  IsarCollectionsRepository? analysisRepository,
  SubjectSuggestionEngine? subjectSuggestionEngine,
  List<DirectoryEntity> trackedDirectories = const <DirectoryEntity>[],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        collectionsRepositoryProvider.overrideWithValue(
          collectionsRepository ?? _Collections(summaries),
        ),
        isarCollectionsRepositoryProvider.overrideWithValue(
          analysisRepository ?? _EmptyAnalysisRepository(),
        ),
        collectionLifecycleStatusProvider.overrideWith(
          (ref) => Stream<CollectionLifecycleState>.value(
            const CollectionLifecycleState(profileId: 'profile-1', ready: true),
          ),
        ),
        collectionAnalysisProgressProvider.overrideWith(
          (ref) =>
              progress ??
              Stream<CollectionAnalysisProgress>.value(
                const CollectionAnalysisProgress(
                  profileId: 'profile-1',
                  jobs: <CollectionAnalysisJobProgress>[],
                ),
              ),
        ),
        if (analysisCoordinator != null)
          collectionAnalysisCoordinatorProvider.overrideWithValue(
            analysisCoordinator,
          ),
        collectionAnalysisSelectionProvider(
          'profile-1',
        ).overrideWith((ref) async => null),
        if (analysisIssues != null)
          collectionAnalysisIssueRepositoryProvider.overrideWithValue(
            analysisIssues,
          ),
        if (peopleGrouping != null)
          peopleGroupingServiceProvider.overrideWithValue(peopleGrouping),
        if (subjectSuggestionEngine != null)
          subjectSuggestionEngineProvider.overrideWithValue(
            subjectSuggestionEngine,
          ),
        if (peopleGrouping != null)
          libraryMediaCatalogProvider.overrideWithValue(_UnavailableCatalog()),
        if (peopleGrouping != null)
          peopleFaceCatalogGenerationProvider.overrideWith(
            (ref) => Stream<int>.value(0),
          ),
        trackedDirectoriesProvider.overrideWith(
          (ref) async => trackedDirectories,
        ),
        if (peopleAnalysisAvailable)
          peopleAnalysisCapabilitiesProvider.overrideWith(
            (ref) async => const PeopleAnalysisCapabilities(
              supported: true,
              modelVersion: 'test-model',
              recipe: 'test-recipe',
            ),
          ),
        peopleSuggestionGenerationProvider(
          'profile-1',
        ).overrideWith((ref) => Stream<int>.value(0)),
        peopleNamedSuggestionGenerationProvider(
          'profile-1',
        ).overrideWith((ref) => Stream<int>.value(0)),
        subjectSuggestionGenerationProvider(
          'profile-1',
        ).overrideWith((ref) => Stream<int>.value(0)),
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

final class _AnalysisCoordinator extends Fake
    implements CollectionAnalysisCoordinator {
  final List<String> actions = <String>[];

  @override
  Future<void> pause({required String profileId, required String jobId}) async {
    actions.add('pause:$jobId');
  }

  @override
  Future<void> resume({
    required String profileId,
    required String jobId,
  }) async {
    actions.add('resume:$jobId');
  }

  @override
  Future<void> retryFailed({
    required String profileId,
    required String jobId,
  }) async {
    actions.add('retry:$jobId');
  }
}

final class _PeopleCoordinator extends Fake
    implements CollectionAnalysisCoordinator {
  @override
  Future<CollectionAnalysisSelection?> getSelection({
    required String profileId,
  }) async => const CollectionAnalysisSelection(
    peopleEnabled: true,
    rootDirectoryIds: <String>[],
  );
}

final class _PeopleGrouping extends Fake implements PeopleGroupingService {
  List<String> requestedDirectoryPaths = <String>[];
  List<PeopleGroupSuggestion> suggestions = const <PeopleGroupSuggestion>[];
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
      items: suggestions,
      nextCursor: null,
      hasMore: false,
    );
  }
}

final class _AnalysisIssues extends Fake
    implements CollectionAnalysisIssueRepository {
  @override
  Future<CollectionAnalysisIssuePage> pageIssues({
    required String profileId,
    CollectionAnalysisJobKind? jobKind,
    String? afterIssueId,
    int limit = 100,
  }) async => const CollectionAnalysisIssuePage(
    issues: <CollectionAnalysisIssue>[],
    nextIssueId: null,
    hasMore: false,
  );
}

CollectionEntity _collection(String name) => CollectionEntity(
  id: 'collection-1',
  profileId: 'profile-1',
  kind: CollectionKind.manual,
  name: name,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

final class _Collections extends Fake implements CollectionsRepository {
  _Collections(this._summaries);

  final List<CollectionSummary> _summaries;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  final List<String> bootstrapRetryProfiles = <String>[];
  List<String> requestedPeopleDirectoryPaths = <String>[];
  Completer<CollectionSummaryPage>? nextCollectionsPage;
  Completer<CollectionSummaryPage>? nextPeopleCollectionsPage;
  List<CollectionSummary> peopleSummaries = <CollectionSummary>[];
  int pageCollectionsRequests = 0;
  int peopleCollectionsRequests = 0;

  List<CollectionSummary> get summaries => _summaries;

  Future<void> dispose() => _changes.close();

  void notifyChange() => _changes.add(null);

  void replaceSummary(CollectionSummary summary) {
    _summaries[0] = summary;
    _changes.add(null);
  }

  void replaceSummaryWithoutNotify(CollectionSummary summary) {
    _summaries[0] = summary;
  }

  void removeSummaryWithoutNotify(String collectionId) {
    _summaries.removeWhere((summary) => summary.collection.id == collectionId);
  }

  @override
  Future<void> resumePendingSubjectCandidateBootstraps({
    required String profileId,
  }) async {
    bootstrapRetryProfiles.add(profileId);
    for (var index = 0; index < _summaries.length; index += 1) {
      final summary = _summaries[index];
      final collection = summary.collection;
      if (collection.profileId != profileId ||
          collection.subjectCandidateBootstrapError == null) {
        continue;
      }
      _summaries[index] = CollectionSummary(
        collection: CollectionEntity(
          id: collection.id,
          profileId: collection.profileId,
          kind: collection.kind,
          name: collection.name,
          coverAssetId: collection.coverAssetId,
          coverFaceAnchorId: collection.coverFaceAnchorId,
          subjectRule: collection.subjectRule,
          isInitializingSubjectCandidates:
              collection.isInitializingSubjectCandidates,
          subjectCandidateBootstrapRevision:
              collection.subjectCandidateBootstrapRevision,
          createdAt: collection.createdAt,
          updatedAt: collection.updatedAt,
        ),
        memberCount: summary.memberCount,
        availableCount: summary.availableCount,
        pendingCount: summary.pendingCount,
        unavailableCount: summary.unavailableCount,
      );
    }
    _changes.add(null);
  }

  @override
  Future<bool> hasSavedSubjectRule({
    required String profileId,
    required String visionLabel,
    List<String> directoryPaths = const <String>[],
  }) async => _summaries.any((summary) {
    final collection = summary.collection;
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
    final deferredPage = nextCollectionsPage;
    if (deferredPage != null) {
      nextCollectionsPage = null;
      return deferredPage.future;
    }
    var result = List<CollectionSummary>.of(
      _summaries,
    )..sort((left, right) => left.collection.id.compareTo(right.collection.id));
    if (kind != null) {
      result = result
          .where((summary) => summary.collection.kind == kind)
          .toList(growable: false);
    }
    if (nameQuery case final query? when query.isNotEmpty) {
      result = result
          .where(
            (summary) => summary.collection.name.toLowerCase().contains(
              query.toLowerCase(),
            ),
          )
          .toList(growable: false);
    }
    if (afterCollectionId != null) {
      result = result
          .where(
            (summary) => summary.collection.id.compareTo(afterCollectionId) > 0,
          )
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
  Future<CollectionSummaryPage> pagePeopleCollections({
    required String profileId,
    String? afterCollectionId,
    String? nameQuery,
    int limit = 100,
    List<String> directoryPaths = const <String>[],
  }) async {
    peopleCollectionsRequests++;
    requestedPeopleDirectoryPaths = List<String>.of(directoryPaths);
    final deferredPage = nextPeopleCollectionsPage;
    if (deferredPage != null) {
      nextPeopleCollectionsPage = null;
      return deferredPage.future;
    }
    var result = List<CollectionSummary>.of(
      peopleSummaries,
    )..sort((left, right) => left.collection.id.compareTo(right.collection.id));
    if (nameQuery case final query? when query.isNotEmpty) {
      result = result
          .where(
            (summary) => summary.collection.name.toLowerCase().contains(
              query.toLowerCase(),
            ),
          )
          .toList(growable: false);
    }
    if (afterCollectionId != null) {
      result = result
          .where(
            (summary) => summary.collection.id.compareTo(afterCollectionId) > 0,
          )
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
  Future<List<CollectionDecision>> getDecisions({
    required String profileId,
    CollectionDecisionKind? kind,
  }) async => const <CollectionDecision>[];
}

final class _EmptyAnalysisRepository extends Fake
    implements IsarCollectionsRepository {
  _EmptyAnalysisRepository({this.projections = const <CollectionProjection>[]});

  final List<CollectionProjection> projections;
  int readCount = 0;

  @override
  Future<List<CollectionProjection>> getProjectionPage({
    required String profileId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 256,
  }) async {
    readCount++;
    return projections
        .where(
          (projection) =>
              projection.profileId == profileId && projection.kind == kind,
        )
        .where(
          (projection) =>
              afterProjectionId == null ||
              projection.id.compareTo(afterProjectionId) > 0,
        )
        .take(limit)
        .toList(growable: false);
  }
}

final class _EmptySubjectSuggestionEngine extends Fake
    implements SubjectSuggestionEngine {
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
}

final class _UnavailableCatalog extends Fake implements LibraryMediaCatalog {
  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async => const <String, LibraryCatalogAsset>{};
}

final class _CoverCollections extends Fake implements CollectionsRepository {
  @override
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  }) async => CollectionMember(
    asset: CollectionAssetRef(
      assetId: 'asset-1',
      profileId: profileId,
      mediaId: 'old-media-id',
      path: '/profile-one/old.jpg',
      name: 'old.jpg',
      revision: '1_2',
      type: MediaType.image,
      size: 20,
      lastModified: DateTime.utc(2026),
      directoryId: 'old-directory',
      availability: CollectionAssetAvailability.available,
      lastObservedAt: DateTime.utc(2026),
      bookmarkData: 'old-profile-bookmark',
    ),
    contributions: const <CollectionMembershipContribution>[],
  );
}
