import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_history_snapshot.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_issue.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_match.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_mode.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_progress.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_query.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_search_result.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_update.dart';
import 'package:media_fast_view/features/similar_media/domain/repositories/similar_media_repository.dart';
import 'package:media_fast_view/features/similar_media/domain/use_cases/find_similar_media_use_case.dart';
import 'package:media_fast_view/features/similar_media/presentation/screens/similar_media_screen.dart';
import 'package:media_fast_view/features/similar_media/presentation/similar_media_navigation.dart';
import 'package:media_fast_view/features/similar_media/presentation/view_models/similar_media_view_model.dart';
import 'package:media_fast_view/shared/providers/similar_media_providers.dart';

void main() {
  testWidgets(
    'independent launches reset search back navigation and save interrupted history',
    (tester) async {
      final repository = _RetainingHistoryRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile',
        repository: repository,
        findSimilarMedia: FindSimilarMediaUseCase(repository),
      );
      addTearDown(repository.releaseAll);

      final mediaA = _libraryMedia('source-a.jpg');
      final mediaB = _libraryMedia('source-b.jpg');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            similarMediaViewModelProvider.overrideWith((ref) => viewModel),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => unawaited(
                        openSimilarMediaSearch(context, media: mediaA),
                      ),
                      child: const Text('Open A'),
                    ),
                    TextButton(
                      onPressed: () => unawaited(
                        openSimilarMediaSearch(context, media: mediaB),
                      ),
                      child: const Text('Open B'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open A'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('Run in background'), findsOneWidget);

      await tester.tap(find.text('Run in background'));
      await tester.pumpAndSettle();
      expect(find.text('Open A'), findsOneWidget);

      await tester.tap(find.text('Open B'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('Run in background'), findsOneWidget);
      expect(find.byTooltip('Back to previous search'), findsNothing);

      for (
        var index = 0;
        index < 10 && repository.savedHistory.isEmpty;
        index++
      ) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(repository.savedHistory, hasLength(1));
      final interrupted = repository.savedHistory.single;
      expect(interrupted.query.source.path, mediaA.path);
      expect(interrupted.isComplete, isFalse);
      expect(interrupted.isCancelled, isTrue);
      expect(interrupted.matches, hasLength(1));

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Open B'), findsOneWidget);
    },
  );

  testWidgets('video navigation carries the bookmark and captured frame, '
      'and work survives leaving the route', (tester) async {
    final repository = _PendingRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile',
      repository: repository,
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      historyEnabled: false,
    );
    final media = MediaEntity(
      id: 'source',
      path: '/library/source.mov',
      name: 'source.mov',
      type: MediaType.video,
      size: 123,
      lastModified: DateTime(2026),
      tagIds: const [],
      directoryId: 'library',
      bookmarkData: 'directory-bookmark',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          similarMediaViewModelProvider.overrideWith((ref) => viewModel),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => unawaited(
                  openSimilarMediaSearch(
                    context,
                    media: media,
                    sourceTimestamp: const Duration(milliseconds: 4321),
                  ),
                ),
                child: const Text('Use current frame'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Use current frame'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SimilarMediaScreen), findsOneWidget);
    expect(repository.query?.source.path, media.path);
    expect(repository.query?.source.media.bookmarkData, 'directory-bookmark');
    expect(repository.query?.source.timestampMs, 4321);
    expect(repository.query?.mode, SimilarMediaMode.subject);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Use current frame'), findsOneWidget);
    expect(repository.cancellation?.isCancelled, isFalse);
    expect(viewModel.state.modeState(SimilarMediaMode.subject).isBusy, isTrue);

    repository.completion.complete(
      SimilarMediaSearchResult(
        query: repository.query!,
        matches: const [],
        issues: const [],
        progress: const SimilarMediaProgress(
          processed: 0,
          total: 0,
          isComplete: true,
        ),
      ),
    );
    await tester.pump();
    expect(
      viewModel.state.modeState(SimilarMediaMode.subject).phase,
      SimilarMediaModePhase.complete,
    );
    expect(tester.takeException(), isNull);
  });
}

class _PendingRepository extends Fake implements SimilarMediaRepository {
  final completion = Completer<SimilarMediaSearchResult>();
  SimilarMediaQuery? query;
  DuplicateScanCancellation? cancellation;

  @override
  String? get storageWarning => null;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) {
    this.query = query;
    this.cancellation = cancellation;
    return completion.future;
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => const [];

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async =>
      SimilarMediaMode.subject;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

class _RetainingHistoryRepository extends Fake
    implements SimilarMediaRepository {
  final List<SimilarMediaHistorySnapshot> savedHistory =
      <SimilarMediaHistorySnapshot>[];
  final List<Completer<void>> _searchGates = <Completer<void>>[];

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
    final match = SimilarMediaMatch(
      media: _libraryMedia('candidate-${query.source.media.name}'),
      distance: 0.2,
    );
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 2),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
        match: match,
      ),
    );
    final gate = Completer<void>();
    _searchGates.add(gate);
    final removeCancellationListener = cancellation?.addListener(() {
      if (!gate.isCompleted) {
        gate.complete();
      }
    });
    await gate.future;
    removeCancellationListener?.call();
    final isCancelled = cancellation?.isCancelled ?? false;
    return SimilarMediaSearchResult(
      query: query,
      matches: <SimilarMediaMatch>[match],
      issues: const <SimilarMediaIssue>[],
      progress: SimilarMediaProgress(
        processed: isCancelled ? 1 : 2,
        total: 2,
        isComplete: !isCancelled,
        isCancelled: isCancelled,
      ),
    );
  }

  void releaseAll() {
    for (final gate in _searchGates) {
      if (!gate.isCompleted) {
        gate.complete();
      }
    }
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(
    String profileId,
  ) async => savedHistory;

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {
    savedHistory.removeWhere((existing) => existing.id == snapshot.id);
    savedHistory.insert(0, snapshot);
    if (savedHistory.length > limit) {
      savedHistory.removeRange(limit, savedHistory.length);
    }
  }

  @override
  Future<SimilarMediaMode?> loadLastMode(String profileId) async => null;

  @override
  Future<void> saveLastMode(String profileId, SimilarMediaMode mode) async {}
}

MediaEntity _libraryMedia(String name) {
  return MediaEntity(
    id: name,
    path: '/library/$name',
    name: name,
    type: MediaType.image,
    size: 123,
    lastModified: DateTime(2026),
    tagIds: const <String>[],
    directoryId: 'library',
  );
}
