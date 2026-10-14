import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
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
import 'package:media_fast_view/features/similar_media/data/services/similar_media_history_store.dart';
import 'package:media_fast_view/features/similar_media/presentation/view_models/similar_media_view_model.dart';

void main() {
  test('restores the last selected mode independently of history', () async {
    final savedModes = <SimilarMediaMode>[];
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(_FakeRepository()),
      repository: _FakeRepository(),
      historyEnabled: false,
      loadLastMode: (_) async => SimilarMediaMode.subject,
      saveLastMode: (_, mode) async => savedModes.add(mode),
    );
    addTearDown(viewModel.dispose);

    await Future<void>.delayed(Duration.zero);
    expect(viewModel.state.selectedMode, SimilarMediaMode.subject);

    await viewModel.selectMode(SimilarMediaMode.visual);
    await Future<void>.delayed(Duration.zero);
    expect(savedModes, contains(SimilarMediaMode.visual));
  });

  test(
    'contextual start waits for the remembered mode before searching',
    () async {
      final modeReady = Completer<SimilarMediaMode?>();
      final repository = _FakeRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
        loadLastMode: (_) => modeReady.future,
      );
      addTearDown(viewModel.dispose);

      final start = viewModel.start(
        SimilarMediaSource(media: _source('/tmp/contextual.jpg')),
      );
      await Future<void>.delayed(Duration.zero);
      expect(repository.searchCount, 0);

      modeReady.complete(SimilarMediaMode.subject);
      await start;

      expect(repository.lastQuery?.mode, SimilarMediaMode.subject);
    },
  );

  test(
    'defaults to visual when history has no saved mode preference',
    () async {
      final source = SimilarMediaSource(media: _source('/tmp/default.jpg'));
      final history = SimilarMediaHistorySnapshot(
        id: 'subject-history',
        profileId: 'profile-a',
        createdAt: DateTime(2026),
        query: SimilarMediaQuery(
          source: source,
          mode: SimilarMediaMode.subject,
        ),
        matches: const <SimilarMediaMatch>[],
        issues: const <SimilarMediaIssue>[],
      );
      final repository = _FakeRepository(
        history: <SimilarMediaHistorySnapshot>[history],
      );
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);

      await viewModel.start(source);

      expect(repository.lastQuery?.mode, SimilarMediaMode.visual);
    },
  );

  test(
    'a delayed superseded completion keeps both legitimate history entries',
    () async {
      final repository = _BlockingHistoryRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      final first = SimilarMediaSource(
        media: _source('/tmp/history-first.jpg'),
      );
      final second = SimilarMediaSource(
        media: _source('/tmp/history-second.jpg'),
      );

      final firstSearch = viewModel.start(first, mode: SimilarMediaMode.visual);
      await repository.firstSaveStarted.future;
      final secondSearch = viewModel.start(
        second,
        mode: SimilarMediaMode.visual,
      );
      repository.releaseFirstSave();
      await Future.wait(<Future<void>>[firstSearch, secondSearch]);

      expect(viewModel.state.source?.path, second.path);
      expect(viewModel.state.history, hasLength(2));
      expect(
        viewModel.state.history.map((snapshot) => snapshot.query.source.path),
        containsAll(<String>[first.path, second.path]),
      );
    },
  );

  test(
    'Back from a child saves its partial run and ignores its stale completion',
    () async {
      final repository = _RunGateRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      final parent = SimilarMediaSource(media: _source('/tmp/parent.jpg'));
      final child = SimilarMediaSource(media: _source('/tmp/child.jpg'));

      final parentSearch = viewModel.start(
        parent,
        mode: SimilarMediaMode.visual,
      );
      await repository.started(parent.path);
      repository.release(parent.path);
      await parentSearch;

      final childSearch = viewModel.startFromResult(
        child,
        mode: SimilarMediaMode.visual,
      );
      await repository.started(child.path);
      await viewModel.back();

      expect(viewModel.state.source?.path, parent.path);
      final childSnapshots = viewModel.state.history
          .where((snapshot) => snapshot.query.source.path == child.path)
          .toList();
      expect(childSnapshots, hasLength(1));
      expect(childSnapshots.single.matches, isNotEmpty);
      expect(childSnapshots.single.issues, isNotEmpty);
      expect(childSnapshots.single.isComplete, isFalse);
      expect(childSnapshots.single.isCancelled, isTrue);

      repository.release(child.path);
      await childSearch;
      final afterStaleCompletion = viewModel.state.history
          .where((snapshot) => snapshot.query.source.path == child.path)
          .toList();
      expect(afterStaleCompletion, hasLength(1));
      expect(afterStaleCompletion.single.isComplete, isFalse);
    },
  );

  test(
    'Stop followed by Back does not duplicate or complete a cancelled run',
    () async {
      final repository = _RunGateRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(media: _source('/tmp/stopped.jpg'));

      final search = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.started(source.path);
      await viewModel.stop();
      await viewModel.back();
      repository.release(source.path);
      await search;

      final snapshots = viewModel.state.history
          .where((snapshot) => snapshot.query.source.path == source.path)
          .toList();
      expect(snapshots, hasLength(1));
      expect(snapshots.single.isComplete, isFalse);
      expect(snapshots.single.isCancelled, isTrue);
    },
  );

  test('same-source replacement saves its outgoing run exactly once', () async {
    final repository = _RunGateRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
    );
    addTearDown(viewModel.dispose);
    final source = SimilarMediaSource(media: _source('/tmp/replacement.jpg'));

    final firstSearch = viewModel.start(source, mode: SimilarMediaMode.visual);
    await repository.started(source.path);
    final secondSearch = viewModel.start(source, mode: SimilarMediaMode.visual);
    await repository.started(source.path, occurrence: 1);
    expect(repository.saveCount, 1);

    repository.release(source.path, occurrence: 0);
    await firstSearch;
    expect(repository.saveCount, 1);
    repository.release(source.path, occurrence: 1);
    await secondSearch;

    final snapshots = viewModel.state.history
        .where((snapshot) => snapshot.query.source.path == source.path)
        .toList();
    expect(snapshots, hasLength(2));
    expect(snapshots.where((snapshot) => snapshot.isCancelled), hasLength(1));
    expect(snapshots.where((snapshot) => snapshot.isComplete), hasLength(1));
  });

  test('retry saves the interrupted run once before its replacement', () async {
    final repository = _RunGateRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
    );
    addTearDown(viewModel.dispose);
    final source = SimilarMediaSource(media: _source('/tmp/retry.jpg'));

    final firstSearch = viewModel.start(source, mode: SimilarMediaMode.visual);
    await repository.started(source.path);
    final retrySearch = viewModel.retry();
    await repository.started(source.path, occurrence: 1);
    expect(repository.saveCount, 1);

    repository.release(source.path, occurrence: 0);
    await firstSearch;
    expect(repository.saveCount, 1);
    repository.release(source.path, occurrence: 1);
    await retrySearch;

    final snapshots = viewModel.state.history
        .where((snapshot) => snapshot.query.source.path == source.path)
        .toList();
    expect(snapshots, hasLength(2));
    expect(snapshots.where((snapshot) => snapshot.isCancelled), hasLength(1));
    expect(snapshots.where((snapshot) => snapshot.isComplete), hasLength(1));
  });

  test('delayed history reload keeps a newly published snapshot', () async {
    final repository = _DelayedHistoryLoadRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
    );
    addTearDown(viewModel.dispose);
    final source = SimilarMediaSource(media: _source('/tmp/reload.jpg'));

    await viewModel.start(source, mode: SimilarMediaMode.visual);
    expect(
      viewModel.state.history.map((snapshot) => snapshot.query.source.path),
      contains(source.path),
    );

    repository.releaseHistory(const <SimilarMediaHistorySnapshot>[]);
    await Future<void>.delayed(Duration.zero);
    expect(
      viewModel.state.history.map((snapshot) => snapshot.query.source.path),
      contains(source.path),
    );
  });

  test('history disabled does not write interrupted runs', () async {
    final repository = _RunGateRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    addTearDown(viewModel.dispose);
    final first = SimilarMediaSource(media: _source('/tmp/disabled-a.jpg'));
    final second = SimilarMediaSource(media: _source('/tmp/disabled-b.jpg'));

    final firstSearch = viewModel.start(first, mode: SimilarMediaMode.visual);
    await repository.started(first.path);
    final secondSearch = viewModel.start(second, mode: SimilarMediaMode.visual);
    await repository.started(second.path);
    expect(repository.saveCount, 0);
    repository.release(first.path);
    repository.release(second.path);
    await Future.wait(<Future<void>>[firstSearch, secondSearch]);
    expect(repository.saveCount, 0);
  });

  test(
    'same-source rerun clears old results and publishes a new query object',
    () async {
      final repository = _RerunRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(media: _source('/tmp/rerun.jpg'));

      await viewModel.start(source, mode: SimilarMediaMode.visual);
      final previousQuery = viewModel.state
          .modeState(SimilarMediaMode.visual)
          .query;
      final rerun = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.secondSearchStarted.future;

      final stateWhileRunning = viewModel.state.modeState(
        SimilarMediaMode.visual,
      );
      expect(stateWhileRunning.isBusy, isTrue);
      expect(stateWhileRunning.matches, isEmpty);
      expect(stateWhileRunning.issues, isEmpty);
      expect(identical(stateWhileRunning.query, previousQuery), isFalse);

      repository.releaseSecondSearch();
      await rerun;
    },
  );

  test(
    'closing history leaves the active search and query stack untouched',
    () async {
      final repository = _DelayedRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(
        media: _source('/tmp/history-open.jpg'),
      );

      final search = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.started(source.path);
      await viewModel.history();
      await viewModel.closeHistory();

      expect(viewModel.state.isShowingHistory, isFalse);
      expect(viewModel.state.modeState(SimilarMediaMode.visual).isBusy, isTrue);
      expect(viewModel.canGoBack, isFalse);

      repository.release(source.path);
      await search;
    },
  );

  test(
    'back restores newer history entries saved by the active query',
    () async {
      final repository = _FakeRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      final first = SimilarMediaSource(media: _source('/tmp/history-one.jpg'));
      final second = SimilarMediaSource(media: _source('/tmp/history-two.jpg'));

      await viewModel.start(first, mode: SimilarMediaMode.visual);
      await viewModel.startFromResult(second, mode: SimilarMediaMode.visual);
      expect(viewModel.state.history, hasLength(2));

      await viewModel.back();

      expect(viewModel.state.source?.path, first.path);
      expect(
        viewModel.state.history.map((snapshot) => snapshot.query.source.path),
        contains(second.path),
      );
    },
  );

  test('back restores the source and both independent mode states', () async {
    final repository = _FakeRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    addTearDown(viewModel.dispose);
    final source = SimilarMediaSource(media: _source('/tmp/source.jpg'));

    await viewModel.start(source, mode: SimilarMediaMode.visual);
    await viewModel.start(source, mode: SimilarMediaMode.subject);
    final beforeHistory = viewModel.state;
    final snapshot = SimilarMediaHistorySnapshot(
      id: 'history-1',
      profileId: 'profile-a',
      createdAt: DateTime(2026),
      query: SimilarMediaQuery(source: source, mode: SimilarMediaMode.visual),
      matches: beforeHistory.modeState(SimilarMediaMode.visual).matches,
      issues: const <SimilarMediaIssue>[],
    );

    await viewModel.openHistory(snapshot);
    expect(viewModel.state.modeState(SimilarMediaMode.subject).query, isNull);
    await viewModel.back();

    expect(viewModel.state.source?.path, source.path);
    expect(viewModel.state.modeState(SimilarMediaMode.visual).query, isNotNull);
    expect(
      viewModel.state.modeState(SimilarMediaMode.subject).query,
      isNotNull,
    );
    expect(viewModel.state.selectedMode, SimilarMediaMode.subject);
  });

  test(
    'startFromResult stacks a source and back restores the prior query',
    () async {
      final repository = _FakeRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final first = SimilarMediaSource(
        media: _source('/tmp/library-first.jpg'),
      );
      final second = SimilarMediaSource(
        media: _source('/tmp/library-second.jpg'),
      );

      await viewModel.start(first, mode: SimilarMediaMode.visual);
      final firstMatches = viewModel.state
          .modeState(SimilarMediaMode.visual)
          .matches;
      await viewModel.startFromResult(second, mode: SimilarMediaMode.visual);
      expect(viewModel.canGoBack, isTrue);

      await viewModel.back();
      expect(viewModel.state.source?.path, first.path);
      expect(
        viewModel.state.modeState(SimilarMediaMode.visual).matches,
        firstMatches,
      );
      expect(viewModel.canGoBack, isFalse);
    },
  );

  test(
    'stale result from a superseded source cannot replace the new source',
    () async {
      final repository = _DelayedRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final first = SimilarMediaSource(media: _source('/tmp/first.jpg'));
      final second = SimilarMediaSource(media: _source('/tmp/second.jpg'));

      final firstSearch = viewModel.start(first, mode: SimilarMediaMode.visual);
      await repository.started('/tmp/first.jpg');
      final secondSearch = viewModel.start(
        second,
        mode: SimilarMediaMode.visual,
      );
      await repository.started('/tmp/second.jpg');

      repository.release('/tmp/first.jpg');
      await firstSearch;
      expect(viewModel.state.source?.path, second.path);
      expect(viewModel.state.modeState(SimilarMediaMode.visual).isBusy, isTrue);

      repository.release('/tmp/second.jpg');
      await secondSearch;
      expect(viewModel.state.source?.path, second.path);
      expect(
        viewModel.state.modeState(SimilarMediaMode.visual).phase,
        SimilarMediaModePhase.complete,
      );
    },
  );

  test('disposed view model ignores a delayed completion', () async {
    final repository = _DelayedRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    var disposed = false;
    var emittedAfterDispose = false;
    viewModel.addListener((_) {
      if (disposed) {
        emittedAfterDispose = true;
      }
    });
    final search = viewModel.start(
      SimilarMediaSource(media: _source('/tmp/disposed.jpg')),
      mode: SimilarMediaMode.visual,
    );
    await repository.started('/tmp/disposed.jpg');
    disposed = true;
    viewModel.dispose();
    repository.release('/tmp/disposed.jpg');
    await search;
    expect(emittedAfterDispose, isFalse);
  });

  test(
    'switching modes in a history snapshot does not start a search',
    () async {
      final repository = _FakeRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(media: _source('/tmp/history.jpg'));
      await viewModel.openHistory(
        SimilarMediaHistorySnapshot(
          id: 'history',
          profileId: 'profile-a',
          createdAt: DateTime(2026),
          query: SimilarMediaQuery(
            source: source,
            mode: SimilarMediaMode.visual,
          ),
          matches: const <SimilarMediaMatch>[],
          issues: const <SimilarMediaIssue>[],
        ),
      );

      await viewModel.selectMode(SimilarMediaMode.subject);
      await Future<void>.delayed(Duration.zero);

      expect(repository.searchCount, 0);
      expect(viewModel.state.modeState(SimilarMediaMode.subject).query, isNull);
    },
  );

  test(
    'display filter survives background work and restores with query navigation',
    () async {
      final repository = _DelayedRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final first = SimilarMediaSource(media: _source('/tmp/filter-first.jpg'));
      final second = SimilarMediaSource(
        media: _source('/tmp/filter-second.jpg'),
      );

      final firstSearch = viewModel.start(first, mode: SimilarMediaMode.visual);
      await repository.started(first.path);
      await viewModel.setDisplayFilter(MediaType.video);
      expect(viewModel.state.displayFilter, MediaType.video);

      final secondSearch = viewModel.startFromResult(
        second,
        mode: SimilarMediaMode.visual,
      );
      await repository.started(second.path);
      expect(viewModel.state.displayFilter, MediaType.video);
      await viewModel.setDisplayFilter(MediaType.image);
      await viewModel.back();
      expect(viewModel.state.displayFilter, MediaType.video);

      repository.release(first.path);
      repository.release(second.path);
      await Future.wait(<Future<void>>[firstSearch, secondSearch]);
    },
  );

  test(
    'selecting all media clears the display filter without rerunning',
    () async {
      final repository = _FakeRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      await viewModel.start(
        SimilarMediaSource(media: _source('/tmp/filter-clear.jpg')),
        mode: SimilarMediaMode.visual,
      );
      final searchCount = repository.searchCount;

      await viewModel.setDisplayFilter(MediaType.video);
      await viewModel.setDisplayFilter(null);

      expect(viewModel.state.displayFilter, isNull);
      expect(repository.searchCount, searchCount);
    },
  );

  test(
    'automatically saved interrupted results reload with coverage',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'similar-media-vm-history-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: directory);
      final repository = _ProgressiveHistoryRepository(store);
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      final first = SimilarMediaSource(media: _source('/tmp/partial-a.jpg'));
      final second = SimilarMediaSource(media: _source('/tmp/partial-b.jpg'));

      final firstSearch = viewModel.start(first, mode: SimilarMediaMode.visual);
      await repository.started(first.path);
      final secondSearch = viewModel.start(
        second,
        mode: SimilarMediaMode.visual,
      );
      await repository.started(second.path);
      repository.release(first.path);
      repository.release(second.path);
      await Future.wait(<Future<void>>[firstSearch, secondSearch]);
      await repository.historySavesComplete.future;

      final reloaded = await SimilarMediaHistoryStore(
        rootDirectory: directory,
      ).load('profile-a');
      final snapshot = reloaded.firstWhere(
        (value) => value.query.source.path == first.path,
      );
      expect(snapshot.query.mode, SimilarMediaMode.visual);
      expect(snapshot.processed, 2);
      expect(snapshot.total, 5);
      expect(snapshot.matches, hasLength(1));
      expect(snapshot.matches.single.media.path, '/tmp/candidate.jpg');
      expect(snapshot.issues, hasLength(1));
      expect(snapshot.issues.single.mediaPath, first.path);
      expect(snapshot.isComplete, isFalse);
      expect(snapshot.isCancelled, isTrue);
    },
  );
}

ImageLookupSource _source(String path) => ImageLookupSource(
  path: path,
  name: path.split('/').last,
  size: 10,
  lastModified: DateTime(2026),
  mediaType: MediaType.image,
);

SimilarMediaMatch _matchFor(SimilarMediaQuery query) => SimilarMediaMatch(
  media: MediaEntity(
    id: 'candidate-${query.source.path}',
    path: '/tmp/candidate.jpg',
    name: 'candidate.jpg',
    type: MediaType.image,
    size: 1,
    lastModified: DateTime(2026),
    tagIds: <String>[],
    directoryId: 'library',
  ),
  distance: 0.25,
);

SimilarMediaIssue _issueFor(SimilarMediaQuery query) => SimilarMediaIssue(
  kind: SimilarMediaIssueKind.noConcept,
  message: 'Partial candidate issue',
  mediaId: 'candidate-${query.source.path}',
  mediaPath: query.source.path,
);

class _FakeRepository implements SimilarMediaRepository {
  _FakeRepository({this.history = const <SimilarMediaHistorySnapshot>[]});

  final List<SimilarMediaHistorySnapshot> history;
  int searchCount = 0;
  SimilarMediaQuery? lastQuery;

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
    lastQuery = query;
    final match = SimilarMediaMatch(
      media: MediaEntity(
        id: 'candidate',
        path: '/tmp/candidate.jpg',
        name: 'candidate.jpg',
        type: MediaType.image,
        size: 1,
        lastModified: DateTime(2026),
        tagIds: <String>[],
        directoryId: 'library',
      ),
      distance: 0.25,
    );
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 1),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
        match: match,
      ),
    );
    return SimilarMediaSearchResult(
      query: query,
      matches: <SimilarMediaMatch>[match],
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
  ) async {
    return history;
  }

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

class _BlockingHistoryRepository extends _FakeRepository {
  final Completer<void> firstSaveStarted = Completer<void>();
  final Completer<void> _firstSaveRelease = Completer<void>();
  var _saveCount = 0;

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {
    _saveCount++;
    if (_saveCount == 1) {
      firstSaveStarted.complete();
      await _firstSaveRelease.future;
    }
  }

  void releaseFirstSave() {
    _firstSaveRelease.complete();
  }
}

class _RerunRepository extends _FakeRepository {
  final Completer<void> secondSearchStarted = Completer<void>();
  final Completer<void> _secondSearchRelease = Completer<void>();
  var _searchNumber = 0;

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    _searchNumber++;
    if (_searchNumber == 2) {
      secondSearchStarted.complete();
      await _secondSearchRelease.future;
    }
    return super.search(
      query,
      candidates: candidates,
      retryFailed: retryFailed,
      cancellation: cancellation,
      onUpdate: onUpdate,
    );
  }

  void releaseSecondSearch() {
    _secondSearchRelease.complete();
  }
}

class _DelayedRepository extends _FakeRepository {
  final Map<String, Completer<void>> _gates = <String, Completer<void>>{};
  final Map<String, Completer<void>> _started = <String, Completer<void>>{};

  Future<void> started(String path) async {
    await (_started[path] ??= Completer<void>()).future;
  }

  void release(String path) {
    final gate = _gates[path];
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
  }

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final path = query.source.path;
    (_started[path] ??= Completer<void>()).complete();
    await (_gates[path] ??= Completer<void>()).future;
    return super.search(
      query,
      candidates: candidates,
      retryFailed: retryFailed,
      cancellation: cancellation,
      onUpdate: onUpdate,
    );
  }
}

class _RunGateRepository extends _FakeRepository {
  final Map<String, int> _runCounts = <String, int>{};
  final Map<String, List<Completer<void>>> _startedRuns =
      <String, List<Completer<void>>>{};
  final Map<String, List<Completer<void>>> _releaseRuns =
      <String, List<Completer<void>>>{};
  int saveCount = 0;

  Future<void> started(String path, {int occurrence = 0}) {
    final values = _startedRuns.putIfAbsent(path, () => <Completer<void>>[]);
    while (values.length <= occurrence) {
      values.add(Completer<void>());
    }
    return values[occurrence].future;
  }

  void release(String path, {int occurrence = 0}) {
    final values = _releaseRuns.putIfAbsent(path, () => <Completer<void>>[]);
    while (values.length <= occurrence) {
      values.add(Completer<void>());
    }
    if (!values[occurrence].isCompleted) {
      values[occurrence].complete();
    }
  }

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {
    saveCount++;
  }

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final path = query.source.path;
    final occurrence = _runCounts.update(
      path,
      (count) => count + 1,
      ifAbsent: () => 0,
    );
    final starts = _startedRuns.putIfAbsent(path, () => <Completer<void>>[]);
    while (starts.length <= occurrence) {
      starts.add(Completer<void>());
    }
    starts[occurrence].complete();
    final releases = _releaseRuns.putIfAbsent(path, () => <Completer<void>>[]);
    while (releases.length <= occurrence) {
      releases.add(Completer<void>());
    }
    final match = _matchFor(query);
    final issue = _issueFor(query);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 2, total: 5),
        matches: <SimilarMediaMatch>[match],
        issues: <SimilarMediaIssue>[issue],
      ),
    );
    await releases[occurrence].future;
    return SimilarMediaSearchResult(
      query: query,
      matches: <SimilarMediaMatch>[match],
      issues: <SimilarMediaIssue>[issue],
      progress: const SimilarMediaProgress(
        processed: 5,
        total: 5,
        isComplete: true,
      ),
    );
  }
}

class _DelayedHistoryLoadRepository extends _FakeRepository {
  final Completer<List<SimilarMediaHistorySnapshot>> _history =
      Completer<List<SimilarMediaHistorySnapshot>>();

  void releaseHistory(List<SimilarMediaHistorySnapshot> history) {
    _history.complete(history);
  }

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(String profileId) {
    return _history.future;
  }
}

class _ProgressiveHistoryRepository extends _DelayedRepository {
  _ProgressiveHistoryRepository(this._store);

  final SimilarMediaHistoryStore _store;
  final Completer<void> historySavesComplete = Completer<void>();
  var _historySaveCount = 0;

  @override
  Future<List<SimilarMediaHistorySnapshot>> loadHistory(String profileId) =>
      _store.load(profileId);

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {
    await _store.save(snapshot, limit: limit);
    _historySaveCount++;
    if (_historySaveCount == 2 && !historySavesComplete.isCompleted) {
      historySavesComplete.complete();
    }
  }

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final path = query.source.path;
    (_started[path] ??= Completer<void>()).complete();
    final match = _matchFor(query);
    final issue = _issueFor(query);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: SimilarMediaProgress(processed: 2, total: 5),
        matches: <SimilarMediaMatch>[match],
        issues: <SimilarMediaIssue>[issue],
      ),
    );
    await (_gates[path] ??= Completer<void>()).future;
    return _FakeRepository().search(
      query,
      candidates: candidates,
      retryFailed: retryFailed,
      cancellation: cancellation,
      onUpdate: onUpdate,
    );
  }
}
