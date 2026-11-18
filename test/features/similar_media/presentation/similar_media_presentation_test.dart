import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_history_snapshot.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_issue.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_match.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_mode.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_progress.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_query.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_search_result.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_source.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_update.dart';
import 'package:media_fast_view/features/similar_media/domain/repositories/similar_media_repository.dart';
import 'package:media_fast_view/features/similar_media/domain/use_cases/find_similar_media_use_case.dart';
import 'package:media_fast_view/features/similar_media/presentation/screens/similar_media_screen.dart';
import 'package:media_fast_view/features/similar_media/presentation/view_models/similar_media_view_model.dart';
import 'package:media_fast_view/features/similar_media/presentation/widgets/similar_media_compare_dialog.dart';
import 'package:media_fast_view/features/similar_media/presentation/widgets/similar_media_filter_bar.dart';
import 'package:media_fast_view/features/similar_media/presentation/widgets/similar_media_issue_report.dart';
import 'package:media_fast_view/features/similar_media/presentation/widgets/similar_media_mode_bar.dart';
import 'package:media_fast_view/features/similar_media/presentation/widgets/similar_media_result_card.dart';
import 'package:media_fast_view/features/similar_media/presentation/widgets/similar_media_source_header.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/shared/providers/similar_media_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:uuid/uuid.dart';
// The platform interface is needed to inject a deterministic player in tests.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  testWidgets('mode control exposes both recipes and reports selection', (
    tester,
  ) async {
    SimilarMediaMode? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SimilarMediaModeBar(
            mode: SimilarMediaMode.visual,
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    );

    expect(find.text('Visual similarity'), findsOneWidget);
    expect(find.text('Subject & scene'), findsOneWidget);
    await tester.tap(find.text('Subject & scene'));
    expect(selected, SimilarMediaMode.subject);
  });

  testWidgets('media filter is a display-only selection', (tester) async {
    MediaType? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SimilarMediaFilterBar(
            filter: null,
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    );

    await tester.tap(
      find.descendant(
        of: find.byType(SimilarMediaFilterBar),
        matching: find.text('Videos'),
      ),
    );
    expect(selected, MediaType.video);
  });

  testWidgets('issue report opens diagnostics and exposes retry', (
    tester,
  ) async {
    var retryCount = 0;
    SimilarMediaIssue? inspected;
    const issue = SimilarMediaIssue(
      kind: SimilarMediaIssueKind.nativeFailure,
      message: 'Could not decode the container.',
      mediaId: 'media-1',
      mediaPath: '/tmp/broken.mov',
      retryable: true,
      stage: 'decoding',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SimilarMediaIssueReport(
            issues: const <SimilarMediaIssue>[issue],
            onRetry: () => retryCount++,
            onInspect: (value) => inspected = value,
          ),
        ),
      ),
    );

    await tester.tap(find.text('1 preparation issue'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.tap(find.byIcon(Icons.info_outline));
    expect(retryCount, 1);
    expect(inspected, issue);
  });

  testWidgets('source header remains usable at narrow width', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 640)),
          child: Scaffold(
            body: SimilarMediaSourceHeader(
              source: null,
              mode: SimilarMediaMode.visual,
              onChoose: () {},
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Choose'), findsOneWidget);
  });

  testWidgets('mode and filter controls wrap at narrow width', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: Size(320, 640)),
          child: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SimilarMediaModeBar(
                    mode: SimilarMediaMode.visual,
                    onChanged: _ignoreMode,
                  ),
                  SizedBox(height: 12),
                  SimilarMediaFilterBar(filter: null, onChanged: _ignoreFilter),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Subject & scene'), findsOneWidget);
    expect(find.text('All media'), findsOneWidget);
  });

  testWidgets('compare dialog fits a narrow window', (tester) async {
    final platform = _FakeVideoPlayerPlatform();
    final previousPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = platform;
    addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);

    final source = _source(
      '/tmp/source.mov',
      type: MediaType.video,
      bookmarkData: null,
    );
    final match = SimilarMediaMatch(
      media: _media('match-video', type: MediaType.video),
      distance: 0.2,
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MediaQuery(
          data: const MediaQueryData(size: Size(320, 640)),
          child: MaterialApp(
            home: SimilarMediaCompareDialog(source: source, match: match),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Compare matching moments'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    expect(platform.disposedIds, hasLength(2));
  });

  testWidgets('disposing delayed video evidence disposes its pending player', (
    tester,
  ) async {
    final platform = _FakeVideoPlayerPlatform(delayInitialization: true);
    final previousPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = platform;
    addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: SimilarMediaCompareDialog(
            source: _source(
              '/tmp/source.mov',
              type: MediaType.video,
              bookmarkData: null,
            ),
            match: SimilarMediaMatch(
              media: _media('pending-video', type: MediaType.video),
              distance: 0.2,
              candidateTimestampMs: 1000,
              candidateDurationMs: 5000,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(platform.createdIds, hasLength(2));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );

    expect(platform.disposedIds, hasLength(2));
  });

  testWidgets(
    'bookmark activation completing after disposal is released once',
    (tester) async {
      if (!Platform.isMacOS) {
        return;
      }
      final platform = _FakeVideoPlayerPlatform(delayInitialization: true);
      final previousPlatform = VideoPlayerPlatform.instance;
      VideoPlayerPlatform.instance = platform;
      addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);
      final startGate = Completer<String>();
      var stopCount = 0;
      const channel = MethodChannel('com.joaquinmx.media_fast_view/bookmarks');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'startAccessingBookmark') {
              return startGate.future;
            }
            if (call.method == 'stopAccessingBookmark') {
              stopCount++;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: SimilarMediaCompareDialog(
              source: _source(
                '/tmp/source.mov',
                type: MediaType.video,
                bookmarkData: null,
              ),
              match: SimilarMediaMatch(
                media: _media(
                  'bookmark-video',
                  type: MediaType.video,
                  bookmarkData: 'bookmark-data',
                ),
                distance: 0.2,
                candidateTimestampMs: 1000,
                candidateDurationMs: 5000,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));

      startGate.complete('/tmp/bookmark-video');
      await tester.pump();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );

      expect(stopCount, 1);
      expect(platform.disposedIds, hasLength(1));
    },
  );

  testWidgets('video evidence disposes its player when seeking fails', (
    tester,
  ) async {
    final platform = _FakeVideoPlayerPlatform(failSeek: true);
    final previousPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = platform;
    addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: SimilarMediaCompareDialog(
            source: _source(
              '/tmp/source.mov',
              type: MediaType.video,
              bookmarkData: null,
            ),
            match: SimilarMediaMatch(
              media: _media('failed-video', type: MediaType.video),
              distance: 0.2,
              candidateTimestampMs: 1000,
              candidateDurationMs: 5000,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );

    expect(find.textContaining('Could not open video'), findsOneWidget);
    expect(platform.disposedIds, hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    expect(platform.disposedIds, hasLength(2));
  });

  testWidgets('history snapshot opens without starting a new search', (
    tester,
  ) async {
    final source = _source('/tmp/history-source.jpg');
    final snapshot = SimilarMediaHistorySnapshot(
      id: 'history-1',
      profileId: 'profile-1',
      createdAt: DateTime(2025),
      query: SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      matches: <SimilarMediaMatch>[
        SimilarMediaMatch(media: _media('saved-match'), distance: 0.2),
      ],
      issues: const <SimilarMediaIssue>[],
      processed: 1,
      total: 2,
      isComplete: false,
    );
    final repository = _FakeSimilarMediaRepository(history: [snapshot]);
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
      uuid: const Uuid(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: const MaterialApp(home: SimilarMediaScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Similarity history'));
    await tester.pumpAndSettle();
    expect(find.text('history-source.jpg'), findsOneWidget);
    expect(find.textContaining('Partial'), findsOneWidget);
    expect(find.textContaining('1/2 checked'), findsOneWidget);
    await tester.tap(find.text('history-source.jpg'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Searching with'), findsOneWidget);
    expect(find.text('History snapshot · Partial results'), findsOneWidget);
    expect(find.text('saved-match.jpg'), findsOneWidget);
    expect(find.text('Search again'), findsOneWidget);
    expect(repository.searchCount, 0);

    await tester.tap(find.text('Search again'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(repository.searchCount, 1);
  });

  testWidgets('saving partial results does not stop or rerun the search', (
    tester,
  ) async {
    final repository = _FakeSimilarMediaRepository(blockSearch: true);
    final collections = _SavedCollections();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
    );
    addTearDown(repository.releaseSearch);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('profile-1'),
          ),
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          collectionsRepositoryProvider.overrideWithValue(collections),
          libraryMediaCatalogProvider.overrideWithValue(_SavedCatalog()),
        ],
        child: MaterialApp(
          home: SimilarMediaScreen(
            initialSource: SimilarMediaSource(
              media: _source('/tmp/running-query.jpg'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(repository.searchCount, 1);
    await tester.tap(find.byTooltip('Save displayed results (1)'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saved from partial results'), findsOneWidget);
    expect(find.text('Current search result limit: 100'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Running snapshot');
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(collections.savedAssets.single.mediaId, 'match-1');
    expect(collections.provenance, contains('Saved from partial results'));
    expect(repository.searchCount, 1);
    expect(repository.searchCancellation!.isCancelled, isFalse);
    expect(find.text('Run in background'), findsOneWidget);
    repository.releaseSearch();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Run in background'), findsNothing);
    expect(repository.searchCount, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('history dialog updates when a running search completes', (
    tester,
  ) async {
    final repository = _FakeSimilarMediaRepository(blockSearch: true);
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
    );
    addTearDown(repository.releaseSearch);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: MaterialApp(
          home: SimilarMediaScreen(
            initialSource: SimilarMediaSource(
              media: _source('/tmp/history-live.jpg'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Run in background'), findsOneWidget);

    await tester.tap(find.byTooltip('Similarity history'));
    await tester.pump();
    for (
      var index = 0;
      index < 10 &&
          find
              .text('No completed or interrupted searches yet.')
              .evaluate()
              .isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(
      find.text('No completed or interrupted searches yet.'),
      findsOneWidget,
    );
    expect(find.byType(ListTile), findsNothing);

    repository.releaseSearch();
    for (
      var index = 0;
      index < 20 && find.byType(ListTile).evaluate().isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.byType(ListTile), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('history-live.jpg'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Close'));
    await tester.pump();
  });

  testWidgets('narrow screen lays out a real result card without overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _FakeSimilarMediaRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: MaterialApp(
          home: SimilarMediaScreen(
            initialSource: SimilarMediaSource(
              media: ImageLookupSource(
                path: '/tmp/source.jpg',
                name: 'source.jpg',
                size: 10,
                lastModified: DateTime(2025),
                mediaType: MediaType.image,
                bookmarkData: null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (
      var index = 0;
      index < 10 && find.byType(SimilarMediaResultCard).evaluate().isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (
      var index = 0;
      index < 10 && find.byType(SimilarMediaResultCard).evaluate().isEmpty;
      index++
    ) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    final card = find.byType(SimilarMediaResultCard);
    expect(card, findsOneWidget);
    expect(tester.getSize(card).height, closeTo(441, 1));
    expect(find.text('Search similar to this'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(600, 800));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SimilarMediaResultCard), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(2000, 1000));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SimilarMediaResultCard), findsOneWidget);
  });

  testWidgets(
    'keeps progressive result order when terminal source metadata refreshes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _StagedSimilarMediaRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      for (
        var index = 0;
        index < 10 && find.text('match-a.jpg').evaluate().isEmpty;
        index++
      ) {
        await tester.pump(const Duration(milliseconds: 1));
      }

      _expectDisplayedOrder(tester, 'match-a.jpg');
      repository.releaseFirstStage();
      await tester.pump();
      _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');

      repository.releaseCompletion();
      for (
        var index = 0;
        index < 10 && find.text('Search complete').evaluate().isEmpty;
        index++
      ) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');

      await tester.tap(find.text('Sort closest first'));
      await tester.pump();
      _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');
    },
  );

  testWidgets(
    'resets display order for a same-source rerun before loading renders',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final matchA = SimilarMediaMatch(media: _media('match-a'), distance: 0.8);
      final matchB = SimilarMediaMatch(media: _media('match-b'), distance: 0.2);
      final repository = _ImmediateSimilarMediaRepository(
        resultSets: <List<SimilarMediaMatch>>[
          <SimilarMediaMatch>[matchA, matchB],
          <SimilarMediaMatch>[matchA, matchB],
        ],
      );
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      for (
        var index = 0;
        index < 10 && find.text('Search complete').evaluate().isEmpty;
        index++
      ) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');

      await tester.tap(find.text('Sort closest first'));
      await tester.pump();
      _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');

      await viewModel.start(
        SimilarMediaSource(media: _source('/tmp/source.jpg')),
      );
      expect(
        viewModel.state.modeState(SimilarMediaMode.visual).phase,
        SimilarMediaModePhase.complete,
      );
      await tester.pump();
      _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');
    },
  );

  testWidgets(
    'equal-distance matches keep discovery order under closest-first sort',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Past the VM sort's insertion-sort threshold so an unstable distance-
      // only sort would observably shuffle these ties (verified against the
      // pre-fix implementation).
      const count = 40;
      final matches = <SimilarMediaMatch>[
        for (var index = 0; index < count; index++)
          SimilarMediaMatch(media: _media('tie-$index'), distance: 0.5),
      ];
      final repository = _ImmediateSimilarMediaRepository(
        resultSets: <List<SimilarMediaMatch>>[matches],
      );
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      await _pumpUntilText(tester, 'tie-39.jpg');
      await tester.pump();
      expect(
        viewModel.state.modeState(SimilarMediaMode.visual).phase,
        SimilarMediaModePhase.complete,
      );

      await tester.tap(find.text('Sort closest first'));
      await tester.pump();

      final positions = <String, Offset>{};
      for (var index = 0; index < count; index++) {
        final name = 'tie-$index.jpg';
        expect(find.text(name), findsOneWidget);
        positions[name] = tester.getTopLeft(find.text(name));
      }
      final rowMajor = positions.keys.toList()..sort((first, second) {
        final byRow = positions[first]!.dy.compareTo(positions[second]!.dy);
        if (byRow != 0) {
          return byRow;
        }
        return positions[first]!.dx.compareTo(positions[second]!.dx);
      });
      expect(
        rowMajor,
        <String>[for (var index = 0; index < count; index++) 'tie-$index.jpg'],
      );
    },
  );

  testWidgets('mode round trip retains display order and sort choice', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _StagedSimilarMediaRepository();
    addTearDown(repository.releaseFirstStage);
    addTearDown(repository.releaseCompletion);
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: MaterialApp(
          home: SimilarMediaScreen(
            initialSource: SimilarMediaSource(
              media: _source('/tmp/source.jpg'),
            ),
          ),
        ),
      ),
    );
    await _pumpUntilText(tester, 'match-a.jpg');
    repository.releaseFirstStage();
    await _pumpUntilText(tester, 'match-b.jpg');
    repository.releaseCompletion();
    await _pumpUntilText(tester, 'Search complete');

    _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');
    await tester.tap(find.text('Subject & scene'));
    await tester.pump();
    await tester.tap(find.text('Visual similarity'));
    await tester.pump();
    expect(
      viewModel.state.modeState(SimilarMediaMode.visual).sortClosestFirst,
      isFalse,
    );
    _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');

    await tester.tap(find.text('Sort closest first'));
    await tester.pump();
    _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');

    await tester.tap(find.text('Subject & scene'));
    await tester.pump();
    await tester.tap(find.text('Visual similarity'));
    await tester.pump();

    expect(
      viewModel.state.modeState(SimilarMediaMode.visual).sortClosestFirst,
      isTrue,
    );
    _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');
  });

  testWidgets('child search and Back restore parent display order', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _StagedSimilarMediaRepository();
    addTearDown(repository.releaseFirstStage);
    addTearDown(repository.releaseCompletion);
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: MaterialApp(
          home: SimilarMediaScreen(
            initialSource: SimilarMediaSource(
              media: _source('/tmp/source.jpg'),
            ),
          ),
        ),
      ),
    );
    await _pumpUntilText(tester, 'match-a.jpg');
    repository.releaseFirstStage();
    await _pumpUntilText(tester, 'match-b.jpg');
    repository.releaseCompletion();
    await _pumpUntilText(tester, 'Search complete');

    _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');
    await tester.tap(find.text('Search similar to this').first);
    await tester.pump();
    await tester.pump();
    expect(viewModel.state.source?.path, '/tmp/match-a');
    await tester.tap(find.byTooltip('Back to previous search'));
    await tester.pump();
    expect(viewModel.state.source?.path, '/tmp/source.jpg');
    expect(
      viewModel.state.modeState(SimilarMediaMode.visual).sortClosestFirst,
      isFalse,
    );
    _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');

    await tester.tap(find.text('Sort closest first'));
    await tester.pump();
    _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');

    await tester.tap(find.text('Search similar to this').first);
    await tester.pump();
    await tester.pump();
    expect(viewModel.state.source?.path, '/tmp/match-b');
    await tester.tap(find.byTooltip('Back to previous search'));
    await tester.pump();

    expect(viewModel.state.source?.path, '/tmp/source.jpg');
    expect(
      viewModel.state.modeState(SimilarMediaMode.visual).sortClosestFirst,
      isTrue,
    );
    _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');
  });

  testWidgets('background pop and reopen retain progressive display order', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _StagedSimilarMediaRepository();
    addTearDown(repository.releaseFirstStage);
    addTearDown(repository.releaseCompletion);
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: const MaterialApp(home: SizedBox.shrink()),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final searchRoute = navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => SimilarMediaScreen(
          initialSource: SimilarMediaSource(media: _source('/tmp/source.jpg')),
        ),
      ),
    );
    await tester.pump();
    await _pumpUntilText(tester, 'match-a.jpg');
    expect(viewModel.state.modeState(SimilarMediaMode.visual).isBusy, isTrue);

    await tester.tap(find.text('Run in background'));
    await tester.pump();
    await searchRoute;
    await tester.pumpAndSettle();
    expect(navigator.canPop(), isFalse);

    repository.releaseFirstStage();
    await tester.pump();

    final reopenedRoute = navigator.push(
      MaterialPageRoute<void>(builder: (_) => const SimilarMediaScreen()),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');

    repository.releaseCompletion();
    await _pumpUntilText(tester, 'Search complete');
    _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');
    navigator.pop();
    await reopenedRoute;
  });

  testWidgets(
    'display filter survives route pop and reopen while search runs',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _FakeSimilarMediaRepository(blockSearch: true);
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(() {
        repository.releaseSearch();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: const MaterialApp(home: SizedBox.shrink()),
        ),
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final similarRoute = navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => SimilarMediaScreen(
            initialSource: SimilarMediaSource(
              media: _source('/tmp/source.jpg'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(viewModel.state.modeState(SimilarMediaMode.visual).isBusy, isTrue);

      await tester.tap(
        find.descendant(
          of: find.byType(SimilarMediaFilterBar),
          matching: find.text('Videos'),
        ),
      );
      await tester.pump();
      expect(viewModel.state.displayFilter, MediaType.video);

      await tester.tap(find.text('Run in background'));
      await tester.pump(const Duration(milliseconds: 400));
      await similarRoute;
      expect(navigator.canPop(), isFalse);

      final searchCount = repository.searchCount;
      final reopenedRoute = navigator.push(
        MaterialPageRoute<void>(builder: (_) => const SimilarMediaScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(repository.searchCount, searchCount);
      expect(viewModel.state.displayFilter, MediaType.video);
      expect(
        tester
            .widget<SimilarMediaFilterBar>(find.byType(SimilarMediaFilterBar))
            .filter,
        MediaType.video,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(SimilarMediaFilterBar),
          matching: find.text('All media'),
        ),
      );
      await tester.pump();
      expect(viewModel.state.displayFilter, isNull);
      expect(
        tester
            .widget<SimilarMediaFilterBar>(find.byType(SimilarMediaFilterBar))
            .filter,
        isNull,
      );
      navigator.pop();
      await reopenedRoute;
    },
  );

  testWidgets('parent display filter returns after Search similar and Back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _FakeSimilarMediaRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: MaterialApp(
          home: SimilarMediaScreen(
            initialSource: SimilarMediaSource(
              media: _source('/tmp/source.jpg'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (
      var index = 0;
      index < 10 && find.text('Search similar to this').evaluate().isEmpty;
      index++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Search similar to this').evaluate().isEmpty) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      }
    }
    await tester.tap(
      find.descendant(
        of: find.byType(SimilarMediaFilterBar),
        matching: find.text('Images'),
      ),
    );
    await tester.pump();
    expect(viewModel.state.displayFilter, MediaType.image);

    await tester.tap(find.text('Search similar to this'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(viewModel.state.source?.path, '/tmp/match-1');

    await tester.tap(
      find.descendant(
        of: find.byType(SimilarMediaFilterBar),
        matching: find.text('Videos'),
      ),
    );
    await tester.pump();
    expect(viewModel.state.displayFilter, MediaType.video);
    await tester.tap(find.byTooltip('Back to previous search'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(viewModel.state.source?.path, '/tmp/source.jpg');
    expect(viewModel.state.displayFilter, MediaType.image);
  });

  testWidgets(
    'progress-only ticks advance status without rebuilding unchanged header or cards',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _ProgressTickRepository();
      addTearDown(repository.releaseCompletion);
      addTearDown(repository.releaseProgressTick);
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      await _pumpUntilText(tester, 'match-a.jpg');
      expect(find.textContaining('1 of 3 media checked'), findsOneWidget);

      final rebuilds = <String, int>{};
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (!builtOnce) {
          return;
        }
        final name = element.widget.runtimeType.toString();
        if (name == 'SimilarMediaSourceHeader' ||
            name == 'SimilarMediaResultCard') {
          rebuilds[name] = (rebuilds[name] ?? 0) + 1;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      repository.releaseProgressTick();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.textContaining('2 of 3 media checked'), findsOneWidget);
      expect(rebuilds['SimilarMediaSourceHeader'] ?? 0, 0);
      expect(rebuilds['SimilarMediaResultCard'] ?? 0, 0);

      repository.releaseCompletion();
      await _pumpUntilText(tester, 'Search complete');
      expect(find.text('match-a.jpg'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'closest-first reorder keeps result-card elements with selection attached',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _StagedSimilarMediaRepository();
      addTearDown(repository.releaseFirstStage);
      addTearDown(repository.releaseCompletion);
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      await _pumpUntilText(tester, 'match-a.jpg');
      Element cardFor(String name) => tester.element(
        find.ancestor(
          of: find.text(name),
          matching: find.byType(SimilarMediaResultCard),
        ),
      );
      final beforeA = cardFor('match-a.jpg');

      // Progressive insertion of match-b retains the match-a element.
      repository.releaseFirstStage();
      await _pumpUntilText(tester, 'match-b.jpg');
      _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');
      expect(identical(cardFor('match-a.jpg'), beforeA), isTrue);
      final beforeB = cardFor('match-b.jpg');

      // Attach selection to match-a before the reorder.
      Finder checkFor(String name) => find.byWidgetPredicate(
        (widget) =>
            widget is Checkbox &&
            widget.semanticLabel == 'Select $name for collection',
      );
      await tester.tap(checkFor('match-a.jpg'));
      await tester.pump();
      expect(
        tester.widget<Checkbox>(checkFor('match-a.jpg')).value,
        isTrue,
      );
      expect(
        find.byTooltip('Save to collection (1 selected)'),
        findsOneWidget,
      );

      // Closest-first reorder swaps display order but keeps elements.
      repository.releaseCompletion();
      await _pumpUntilText(tester, 'Search complete');
      _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');
      expect(identical(cardFor('match-a.jpg'), beforeA), isTrue);
      expect(identical(cardFor('match-b.jpg'), beforeB), isTrue);
      await tester.tap(find.text('Sort closest first'));
      await tester.pump();
      _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');
      expect(identical(cardFor('match-a.jpg'), beforeA), isTrue);
      expect(identical(cardFor('match-b.jpg'), beforeB), isTrue);
      // Selection stays attached to match-a, not to the index.
      expect(
        tester.widget<Checkbox>(checkFor('match-a.jpg')).value,
        isTrue,
      );
      expect(
        tester.widget<Checkbox>(checkFor('match-b.jpg')).value,
        isFalse,
      );
      expect(
        find.byTooltip('Save to collection (1 selected)'),
        findsOneWidget,
      );

      _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');
      expect(identical(cardFor('match-a.jpg'), beforeA), isTrue);
      expect(identical(cardFor('match-b.jpg'), beforeB), isTrue);
      expect(
        tester.widget<Checkbox>(checkFor('match-a.jpg')).value,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'top-K replacement keeps surviving card element and selection identity',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _TopKReplacementRepository();
      addTearDown(repository.releaseSecondStage);
      addTearDown(repository.releaseCompletion);
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      await _pumpUntilText(tester, 'match-a.jpg');
      await _pumpUntilText(tester, 'match-b.jpg');
      Element cardFor(String name) => tester.element(
        find.ancestor(
          of: find.text(name),
          matching: find.byType(SimilarMediaResultCard),
        ),
      );
      final beforeA = cardFor('match-a.jpg');
      Finder checkFor(String name) => find.byWidgetPredicate(
        (widget) =>
            widget is Checkbox &&
            widget.semanticLabel == 'Select $name for collection',
      );
      await tester.tap(checkFor('match-a.jpg'));
      await tester.pump();
      expect(
        tester.widget<Checkbox>(checkFor('match-a.jpg')).value,
        isTrue,
      );

      // Evict match-b, insert match-c: surviving match-a keeps its element.
      repository.releaseSecondStage();
      await _pumpUntilText(tester, 'match-c.jpg');
      expect(find.text('match-b.jpg'), findsNothing);
      expect(identical(cardFor('match-a.jpg'), beforeA), isTrue);
      expect(
        tester.widget<Checkbox>(checkFor('match-a.jpg')).value,
        isTrue,
      );
      expect(
        tester.widget<Checkbox>(checkFor('match-c.jpg')).value,
        isFalse,
      );
      expect(
        find.byTooltip('Save to collection (1 selected)'),
        findsOneWidget,
      );

      repository.releaseCompletion();
      await _pumpUntilText(tester, 'Search complete');
      expect(identical(cardFor('match-a.jpg'), beforeA), isTrue);
      expect(find.text('match-c.jpg'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'multiple progress-only current-media ticks keep header and cards stable',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _MultiCurrentMediaRepository();
      addTearDown(repository.releaseFirstTick);
      addTearDown(repository.releaseSecondTick);
      addTearDown(repository.releaseCompletion);
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      await _pumpUntilText(tester, 'match-a.jpg');
      expect(find.textContaining('1 of 4 media checked'), findsOneWidget);
      expect(find.text('Checking: current-a.jpg'), findsOneWidget);

      final rebuilds = <String, int>{};
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (!builtOnce) {
          return;
        }
        final name = element.widget.runtimeType.toString();
        if (name == 'SimilarMediaSourceHeader' ||
            name == 'SimilarMediaResultCard') {
          rebuilds[name] = (rebuilds[name] ?? 0) + 1;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      repository.releaseFirstTick();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.textContaining('2 of 4 media checked'), findsOneWidget);
      expect(find.text('Checking: current-b.jpg'), findsOneWidget);
      expect(find.text('Checking: current-a.jpg'), findsNothing);
      expect(rebuilds['SimilarMediaSourceHeader'] ?? 0, 0);
      expect(rebuilds['SimilarMediaResultCard'] ?? 0, 0);

      repository.releaseSecondTick();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.textContaining('3 of 4 media checked'), findsOneWidget);
      expect(find.text('Checking: current-c.jpg'), findsOneWidget);
      expect(find.text('Checking: current-b.jpg'), findsNothing);
      expect(rebuilds['SimilarMediaSourceHeader'] ?? 0, 0);
      expect(rebuilds['SimilarMediaResultCard'] ?? 0, 0);

      repository.releaseCompletion();
      await _pumpUntilText(tester, 'Search complete');
      expect(find.text('match-a.jpg'), findsOneWidget);
      expect(rebuilds['SimilarMediaSourceHeader'] ?? 0, 0);
      expect(rebuilds['SimilarMediaResultCard'] ?? 0, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'changed matches, filtering, sorting, selection and navigation update visible behavior',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _StagedSimilarMediaRepository();
      addTearDown(repository.releaseFirstStage);
      addTearDown(repository.releaseCompletion);
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: SimilarMediaScreen(
              initialSource: SimilarMediaSource(
                media: _source('/tmp/source.jpg'),
              ),
            ),
          ),
        ),
      );
      await _pumpUntilText(tester, 'match-a.jpg');
      repository.releaseFirstStage();
      await _pumpUntilText(tester, 'match-b.jpg');
      repository.releaseCompletion();
      await _pumpUntilText(tester, 'Search complete');
      _expectDisplayedOrder(tester, 'match-a.jpg', 'match-b.jpg');

      await tester.tap(
        find.descendant(
          of: find.byType(SimilarMediaFilterBar),
          matching: find.text('Videos'),
        ),
      );
      await tester.pump();
      expect(find.text('match-a.jpg'), findsNothing);
      expect(find.textContaining('No similar media was found'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(SimilarMediaFilterBar),
          matching: find.text('All media'),
        ),
      );
      await tester.pump();
      expect(find.text('match-a.jpg'), findsOneWidget);

      await tester.tap(find.text('Sort closest first'));
      await tester.pump();
      _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');

      expect(find.byTooltip('Save displayed results (2)'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(
        find.byTooltip('Save to collection (1 selected)'),
        findsOneWidget,
      );

      await tester.tap(find.text('Search similar to this').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(viewModel.state.source?.path, '/tmp/match-b');
      await _pumpUntilText(tester, 'match-a.jpg');
      expect(find.byTooltip('Back to previous search'), findsOneWidget);

      await tester.tap(find.byTooltip('Back to previous search'));
      await tester.pump();
      expect(viewModel.state.source?.path, '/tmp/source.jpg');
      _expectDisplayedOrder(tester, 'match-b.jpg', 'match-a.jpg');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'typed selection identity clears on mode/run change, survives separators',
    (tester) async {
      // Red pre-verify note: the old interpolated '$path|$mode|$runId' key
      // yields these same outcomes (mode names and run ids contain no '|'),
      // so a red run against the old code would still pass here, and running
      // old code is impractical on this frozen branch. The typed
      // (path, mode, runId) record pins the semantics structurally instead
      // of by separator convention: any-component change clears, and a
      // source path containing '|' never corrupts the identity.
      await tester.binding.setSurfaceSize(const Size(1000, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _FakeSimilarMediaRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-1',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      final source = SimilarMediaSource(media: _source('/tmp/a|b.jpg'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(home: SimilarMediaScreen(initialSource: source)),
        ),
      );
      await _pumpUntilText(tester, 'match-1.jpg');

      Finder filterText(String label) => find.descendant(
        of: find.byType(SimilarMediaFilterBar),
        matching: find.text(label),
      );

      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(
        find.byTooltip('Save to collection (1 selected)'),
        findsOneWidget,
      );

      // Same-key rebuild (display filter only): selection survives even
      // though the source path contains the old interpolation separator.
      // Under the video filter the selected image is hidden, so the button
      // reports zero *visible* selected items while retaining the set.
      await tester.tap(filterText('Videos'));
      await tester.pump();
      expect(
        find.byTooltip('Save to collection (0 selected)'),
        findsOneWidget,
      );
      await tester.tap(filterText('All media'));
      await tester.pump();
      expect(
        find.byTooltip('Save to collection (1 selected)'),
        findsOneWidget,
      );

      // Mode-only change clears the selection through the real view model.
      await tester.tap(find.text('Subject & scene'));
      await tester.pump();
      await _pumpUntilText(tester, 'match-1.jpg');
      expect(find.byTooltip('Save displayed results (1)'), findsOneWidget);

      // Reseed, then rerun the same '|' path: the run id bumps while path
      // and mode stay fixed, so the selection clears again.
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(
        find.byTooltip('Save to collection (1 selected)'),
        findsOneWidget,
      );
      await viewModel.start(
        SimilarMediaSource(media: _source('/tmp/a|b.jpg')),
      );
      await tester.pump();
      await _pumpUntilText(tester, 'match-1.jpg');
      expect(find.byTooltip('Save displayed results (1)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('stop keeps progressive results and marks the mode stopped', () async {
    final repository = _FakeSimilarMediaRepository(blockSearch: true);
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-1',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    final source = _source('/tmp/source.jpg');
    unawaited(viewModel.start(SimilarMediaSource(media: source)));
    await Future<void>.delayed(Duration.zero);
    expect(viewModel.state.modeState(SimilarMediaMode.visual).isBusy, isTrue);
    await viewModel.stop();

    final modeState = viewModel.state.modeState(SimilarMediaMode.visual);
    expect(modeState.phase, SimilarMediaModePhase.stopped);
    expect(modeState.matches, hasLength(1));
    expect(modeState.progress.isCancelled, isTrue);
    expect(modeState.progress.isComplete, isFalse);
    expect(modeState.progress.currentMediaId, isNull);
    expect(modeState.progress.currentMediaName, isNull);
    expect(modeState.progress.currentMediaPath, isNull);
    repository.releaseSearch();
    viewModel.dispose();
  });
}

void _ignoreMode(SimilarMediaMode _) {}

void _ignoreFilter(MediaType? _) {}

void _expectDisplayedOrder(
  WidgetTester tester,
  String first, [
  String? second,
]) {
  final firstFinder = find.text(first);
  expect(firstFinder, findsOneWidget);
  if (second == null) {
    return;
  }
  final secondFinder = find.text(second);
  expect(secondFinder, findsOneWidget);
  expect(
    tester.getTopLeft(firstFinder).dx,
    lessThan(tester.getTopLeft(secondFinder).dx),
  );
}

Future<void> _pumpUntilText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  for (var index = 0; index < 20 && finder.evaluate().isEmpty; index++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
  expect(finder, findsWidgets);
}

ImageLookupSource _source(
  String path, {
  MediaType type = MediaType.image,
  String? bookmarkData = 'bookmark-data',
}) {
  return ImageLookupSource(
    path: path,
    name: path.split('/').last,
    size: 10,
    lastModified: DateTime(2025),
    mediaType: type,
    bookmarkData: bookmarkData,
  );
}

MediaEntity _media(
  String id, {
  MediaType type = MediaType.image,
  String? bookmarkData,
}) {
  return MediaEntity(
    id: id,
    path: '/tmp/$id',
    name: '$id.jpg',
    type: type,
    size: 10,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'directory-1',
    bookmarkData: bookmarkData,
  );
}

final class _SavedCatalog extends Fake implements LibraryMediaCatalog {
  @override
  int get generation => 0;

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    final media = _media('match-1');
    return <String, LibraryCatalogAsset>{
      for (final path in paths)
        if (path == media.path)
          path: LibraryCatalogAsset(
            mediaId: media.id,
            path: path,
            name: media.name,
            revision: 'current-revision',
            type: media.type,
            size: media.size,
            lastModified: media.lastModified,
          ),
    };
  }
}

final class _SavedCollections extends Fake implements CollectionsRepository {
  List<CollectionAsset> savedAssets = const <CollectionAsset>[];
  String? provenance;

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
  Future<CollectionEntity> saveManualCollection({
    required String profileId,
    String? collectionId,
    String? name,
    required List<CollectionAsset> assets,
    required String provenance,
    Map<String, int> videoTimestampMillisecondsByPath = const <String, int>{},
  }) async {
    savedAssets = assets;
    this.provenance = provenance;
    return CollectionEntity(
      id: 'saved',
      profileId: profileId,
      kind: CollectionKind.manual,
      name: name!,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
  }

  @override
  Future<CollectionEntity> saveManualCollectionPages({
    required String profileId,
    String? collectionId,
    String? name,
    required Stream<ManualCollectionSavePage> pages,
    required int expectedAssetCount,
    required String provenance,
    required bool Function() isSnapshotCurrent,
  }) async {
    final assets = <CollectionAsset>[];
    final timestamps = <String, int>{};
    await for (final page in pages) {
      assets.addAll(page.assets);
      timestamps.addAll(page.videoTimestampMillisecondsByPath);
    }
    if (assets.length != expectedAssetCount || !isSnapshotCurrent()) {
      throw StateError('The captured test selection changed.');
    }
    return saveManualCollection(
      profileId: profileId,
      collectionId: collectionId,
      name: name,
      assets: assets,
      provenance: provenance,
      videoTimestampMillisecondsByPath: timestamps,
    );
  }
}

class _FakeSimilarMediaRepository implements SimilarMediaRepository {
  _FakeSimilarMediaRepository({
    List<SimilarMediaHistorySnapshot> history = const [],
    this.blockSearch = false,
  }) : history = List<SimilarMediaHistorySnapshot>.of(history);

  final List<SimilarMediaHistorySnapshot> history;
  final bool blockSearch;
  int searchCount = 0;
  Completer<void>? _searchGate;
  DuplicateScanCancellation? searchCancellation;

  @override
  String? get storageWarning => null;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    searchCount++;
    searchCancellation = cancellation;
    final match = SimilarMediaMatch(media: _media('match-1'), distance: 0.2);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(
          processed: 1,
          total: 2,
          currentMediaId: 'pending-1',
          currentMediaName: 'pending.jpg',
          currentMediaPath: '/tmp/pending.jpg',
        ),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
        match: match,
      ),
    );
    if (blockSearch) {
      _searchGate = Completer<void>();
      await _searchGate!.future;
    }
    return SimilarMediaSearchResult(
      query: query,
      matches: <SimilarMediaMatch>[match],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 2,
        total: 2,
        isComplete: true,
      ),
    );
  }

  void releaseSearch() {
    final searchGate = _searchGate;
    if (searchGate != null && !searchGate.isCompleted) {
      searchGate.complete();
    }
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => history;

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {
    history.removeWhere((existing) => existing.id == snapshot.id);
    history.insert(0, snapshot);
    if (history.length > limit) {
      history.removeRange(limit, history.length);
    }
  }

  @override
  Future<void> clearHistory(String profileId) async => history.clear();

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async => null;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

class _ProgressTickRepository implements SimilarMediaRepository {
  final Completer<void> _tickGate = Completer<void>();
  final Completer<void> _completionGate = Completer<void>();

  @override
  String? get storageWarning => null;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final match = SimilarMediaMatch(media: _media('match-a'), distance: 0.2);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 3),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
      ),
    );
    await _tickGate.future;
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 2, total: 3),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
      ),
    );
    await _completionGate.future;
    return SimilarMediaSearchResult(
      query: query,
      matches: <SimilarMediaMatch>[match],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 3,
        total: 3,
        isComplete: true,
      ),
    );
  }

  void releaseProgressTick() {
    if (!_tickGate.isCompleted) {
      _tickGate.complete();
    }
  }

  void releaseCompletion() {
    if (!_completionGate.isCompleted) {
      _completionGate.complete();
    }
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => const <SimilarMediaHistorySnapshot>[];

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {}

  @override
  Future<void> clearHistory(String profileId) async {}

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async => null;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

class _StagedSimilarMediaRepository implements SimilarMediaRepository {
  final Completer<void> _firstStageGate = Completer<void>();
  final Completer<void> _completionGate = Completer<void>();

  @override
  String? get storageWarning => null;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final matchA = SimilarMediaMatch(media: _media('match-a'), distance: 0.8);
    final matchB = SimilarMediaMatch(media: _media('match-b'), distance: 0.2);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 3),
        matches: <SimilarMediaMatch>[matchA],
        issues: const <SimilarMediaIssue>[],
        match: matchA,
      ),
    );
    await _firstStageGate.future;
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 2, total: 3),
        matches: <SimilarMediaMatch>[matchB, matchA],
        issues: const <SimilarMediaIssue>[],
        match: matchB,
      ),
    );
    await _completionGate.future;
    final refreshedSource = SimilarMediaSource(
      media: query.source.media.copyWith(
        size: 42,
        lastModified: DateTime(2026),
        bookmarkData: 'refreshed-bookmark',
      ),
      timestampMs: query.source.timestampMs,
    );
    return SimilarMediaSearchResult(
      query: query.copyWith(source: refreshedSource),
      matches: <SimilarMediaMatch>[matchB, matchA],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 3,
        total: 3,
        isComplete: true,
      ),
    );
  }

  void releaseFirstStage() {
    if (!_firstStageGate.isCompleted) {
      _firstStageGate.complete();
    }
  }

  void releaseCompletion() {
    if (!_completionGate.isCompleted) {
      _completionGate.complete();
    }
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => const <SimilarMediaHistorySnapshot>[];

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {}

  @override
  Future<void> clearHistory(String profileId) async {}

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async => null;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

class _TopKReplacementRepository implements SimilarMediaRepository {
  final Completer<void> _secondStageGate = Completer<void>();
  final Completer<void> _completionGate = Completer<void>();

  @override
  String? get storageWarning => null;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final matchA = SimilarMediaMatch(media: _media('match-a'), distance: 0.8);
    final matchB = SimilarMediaMatch(media: _media('match-b'), distance: 0.5);
    final matchC = SimilarMediaMatch(media: _media('match-c'), distance: 0.2);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 3),
        matches: <SimilarMediaMatch>[matchA, matchB],
        issues: const <SimilarMediaIssue>[],
        match: matchB,
      ),
    );
    await _secondStageGate.future;
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 2, total: 3),
        matches: <SimilarMediaMatch>[matchA, matchC],
        issues: const <SimilarMediaIssue>[],
        match: matchC,
      ),
    );
    await _completionGate.future;
    return SimilarMediaSearchResult(
      query: query,
      matches: <SimilarMediaMatch>[matchA, matchC],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 3,
        total: 3,
        isComplete: true,
      ),
    );
  }

  void releaseSecondStage() {
    if (!_secondStageGate.isCompleted) {
      _secondStageGate.complete();
    }
  }

  void releaseCompletion() {
    if (!_completionGate.isCompleted) {
      _completionGate.complete();
    }
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => const <SimilarMediaHistorySnapshot>[];

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {}

  @override
  Future<void> clearHistory(String profileId) async {}

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async => null;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

class _MultiCurrentMediaRepository implements SimilarMediaRepository {
  final Completer<void> _firstTickGate = Completer<void>();
  final Completer<void> _secondTickGate = Completer<void>();
  final Completer<void> _completionGate = Completer<void>();

  @override
  String? get storageWarning => null;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final match = SimilarMediaMatch(media: _media('match-a'), distance: 0.2);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(
          processed: 1,
          total: 4,
          currentMediaId: 'current-a',
          currentMediaName: 'current-a.jpg',
          currentMediaPath: '/tmp/current-a.jpg',
        ),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
      ),
    );
    await _firstTickGate.future;
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(
          processed: 2,
          total: 4,
          currentMediaId: 'current-b',
          currentMediaName: 'current-b.jpg',
          currentMediaPath: '/tmp/current-b.jpg',
        ),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
      ),
    );
    await _secondTickGate.future;
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(
          processed: 3,
          total: 4,
          currentMediaId: 'current-c',
          currentMediaName: 'current-c.jpg',
          currentMediaPath: '/tmp/current-c.jpg',
        ),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
      ),
    );
    await _completionGate.future;
    return SimilarMediaSearchResult(
      query: query,
      matches: <SimilarMediaMatch>[match],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 4,
        total: 4,
        isComplete: true,
      ),
    );
  }

  void releaseFirstTick() {
    if (!_firstTickGate.isCompleted) {
      _firstTickGate.complete();
    }
  }

  void releaseSecondTick() {
    if (!_secondTickGate.isCompleted) {
      _secondTickGate.complete();
    }
  }

  void releaseCompletion() {
    if (!_completionGate.isCompleted) {
      _completionGate.complete();
    }
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => const <SimilarMediaHistorySnapshot>[];

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {}

  @override
  Future<void> clearHistory(String profileId) async {}

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async => null;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

class _ImmediateSimilarMediaRepository implements SimilarMediaRepository {
  _ImmediateSimilarMediaRepository({required this.resultSets});

  final List<List<SimilarMediaMatch>> resultSets;
  int _searchIndex = 0;

  @override
  String? get storageWarning => null;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final matches = resultSets[_searchIndex++];
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 1),
        matches: matches,
        issues: const <SimilarMediaIssue>[],
      ),
    );
    return SimilarMediaSearchResult(
      query: query,
      matches: matches,
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 1,
        total: 1,
        isComplete: true,
      ),
    );
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => const <SimilarMediaHistorySnapshot>[];

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {}

  @override
  Future<void> clearHistory(String profileId) async {}

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async => null;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

class _FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  _FakeVideoPlayerPlatform({
    this.delayInitialization = false,
    this.failSeek = false,
  });

  final bool delayInitialization;
  final bool failSeek;
  final Map<int, StreamController<VideoEvent>> _events = {};
  final List<int> createdIds = <int>[];
  final List<int> disposedIds = <int>[];
  int _nextId = 1;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _nextId++;
    createdIds.add(id);
    final events = StreamController<VideoEvent>();
    _events[id] = events;
    if (!delayInitialization) {
      Future<void>.microtask(() {
        if (!events.isClosed) {
          events.add(
            VideoEvent(
              eventType: VideoEventType.initialized,
              duration: const Duration(seconds: 5),
              size: const Size(640, 360),
            ),
          );
        }
      });
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    disposedIds.add(playerId);
    await _events.remove(playerId)?.close();
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    if (failSeek) {
      throw StateError('fake seek failure');
    }
  }

  @override
  Widget buildView(int playerId) => const SizedBox.shrink();
}
