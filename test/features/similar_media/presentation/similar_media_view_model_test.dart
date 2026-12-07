import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  test(
    'source changes and history opens keep reruns saving exactly once',
    () async {
      final repository = _RunGateRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      final first = SimilarMediaSource(media: _source('/tmp/leak-a.jpg'));
      final second = SimilarMediaSource(media: _source('/tmp/leak-b.jpg'));

      // Complete a run on the first source (finalizes its run id).
      var search = viewModel.start(first, mode: SimilarMediaMode.visual);
      await repository.started(first.path);
      repository.release(first.path);
      await search;
      expect(repository.saveCount, 1);

      // A different source replaces the mode states with fresh run ids;
      // completing it finalizes the replacement run.
      search = viewModel.start(second, mode: SimilarMediaMode.visual);
      await repository.started(second.path);
      repository.release(second.path);
      await search;
      expect(repository.saveCount, 2);

      // Opening a history snapshot replaces the mode states again with a
      // fresh run id over the previously completed one.
      final snapshot = viewModel.state.history.firstWhere(
        (entry) => entry.query.source.path == second.path,
      );
      await viewModel.openHistory(snapshot);

      // Rerunning the first source must still save exactly once: neither
      // replacement path may leave a stale finalized id behind (which would
      // leak one entry per new-source search) nor suppress/duplicate the
      // new run's save.
      search = viewModel.start(first, mode: SimilarMediaMode.visual);
      await repository.started(first.path, occurrence: 1);
      repository.release(first.path, occurrence: 1);
      await search;
      expect(repository.saveCount, 3);
      final reruns = viewModel.state.history
          .where((entry) => entry.query.source.path == first.path)
          .toList();
      expect(reruns, hasLength(2));
      expect(reruns.where((entry) => entry.isComplete), hasLength(2));
    },
  );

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

  test(
    'progress-only ticks reuse matches, issues, stable IDs and history',
    () async {
      final repository = _TickRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      addTearDown(repository.releaseAll);
      final source = SimilarMediaSource(media: _source('/tmp/identity.jpg'));

      final search = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.started.future;
      final match = SimilarMediaMatch(
        media: MediaEntity(
          id: 'identity-1',
          path: '/tmp/identity-1.jpg',
          name: 'identity-1.jpg',
          type: MediaType.image,
          size: 1,
          lastModified: DateTime(2026),
          tagIds: <String>[],
          directoryId: 'library',
        ),
        distance: 0.3,
      );
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 1, total: 3),
          matches: <SimilarMediaMatch>[match],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final before = viewModel.state.modeState(SimilarMediaMode.visual);
      final historyBefore = viewModel.state.history;
      expect(before.matches, hasLength(1));

      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 2, total: 3),
          matches: <SimilarMediaMatch>[match],
          issues: <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final after = viewModel.state.modeState(SimilarMediaMode.visual);

      expect(after.progress.processed, 2);
      expect(identical(after.matches, before.matches), isTrue);
      expect(identical(after.issues, before.issues), isTrue);
      expect(identical(after.stableMatchIds, before.stableMatchIds), isTrue);
      expect(identical(viewModel.state.history, historyBefore), isTrue);

      repository.complete();
      await search;
    },
  );

  test('mode and view state defensively copy external mutable collections', () {
    final mutableMatches = <SimilarMediaMatch>[
      SimilarMediaMatch(
        media: MediaEntity(
          id: 'defensive-1',
          path: '/tmp/defensive-1.jpg',
          name: 'defensive-1.jpg',
          type: MediaType.image,
          size: 1,
          lastModified: DateTime(2026),
          tagIds: <String>[],
          directoryId: 'library',
        ),
        distance: 0.1,
      ),
    ];
    final mutableIssues = <SimilarMediaIssue>[
      const SimilarMediaIssue(
        kind: SimilarMediaIssueKind.noConcept,
        message: 'defensive',
      ),
    ];
    final mutableIds = <String>['defensive-1'];
    final modeState = SimilarMediaModeState(
      matches: mutableMatches,
      issues: mutableIssues,
      stableMatchIds: mutableIds,
    );
    mutableMatches.clear();
    mutableIssues.clear();
    mutableIds.clear();
    expect(modeState.matches, hasLength(1));
    expect(modeState.issues, hasLength(1));
    expect(modeState.stableMatchIds, hasLength(1));

    final extra = <SimilarMediaMatch>[modeState.matches.single];
    final copied = modeState.copyWith(matches: extra);
    extra.clear();
    expect(copied.matches, hasLength(1));

    final snapshot = SimilarMediaHistorySnapshot(
      id: 'defensive-history',
      profileId: 'profile-a',
      createdAt: DateTime(2026),
      query: SimilarMediaQuery(
        source: SimilarMediaSource(media: _source('/tmp/defensive.jpg')),
        mode: SimilarMediaMode.visual,
      ),
      matches: const <SimilarMediaMatch>[],
      issues: const <SimilarMediaIssue>[],
    );
    final mutableHistory = <SimilarMediaHistorySnapshot>[snapshot];
    final viewState = SimilarMediaViewState(history: mutableHistory);
    mutableHistory.clear();
    expect(viewState.history, hasLength(1));

    final replacement = <SimilarMediaHistorySnapshot>[snapshot];
    final copiedView = viewState.copyWith(history: replacement);
    replacement.clear();
    expect(copiedView.history, hasLength(1));
  });

  test(
    'changed matches replace content and preserve first-seen stable order',
    () async {
      final repository = _TickRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      addTearDown(repository.releaseAll);
      final source = SimilarMediaSource(
        media: _source('/tmp/stable-order.jpg'),
      );

      final search = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.started.future;
      MediaEntity mediaFor(String id) => MediaEntity(
        id: id,
        path: '/tmp/$id.jpg',
        name: '$id.jpg',
        type: MediaType.image,
        size: 1,
        lastModified: DateTime(2026),
        tagIds: <String>[],
        directoryId: 'library',
      );
      final matchA = SimilarMediaMatch(
        media: mediaFor('order-a'),
        distance: 0.8,
      );
      final matchB = SimilarMediaMatch(
        media: mediaFor('order-b'),
        distance: 0.2,
      );
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 1, total: 3),
          matches: <SimilarMediaMatch>[matchA],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        viewModel.state.modeState(SimilarMediaMode.visual).stableMatchIds,
        <String>['order-a'],
      );

      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 2, total: 3),
          matches: <SimilarMediaMatch>[matchB, matchA],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final reordered = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(reordered.matches.map((match) => match.media.id), <String>[
        'order-b',
        'order-a',
      ]);
      expect(reordered.stableMatchIds, <String>['order-a', 'order-b']);

      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 3, total: 3),
          matches: <SimilarMediaMatch>[matchB],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        viewModel.state.modeState(SimilarMediaMode.visual).stableMatchIds,
        <String>['order-b'],
      );

      repository.complete();
      await search;
    },
  );

  test('terminal completion publishes refreshed source atomically', () async {
    final repository = _AtomicRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    addTearDown(viewModel.dispose);
    final states = <SimilarMediaViewState>[];
    viewModel.addListener((_) => states.add(viewModel.state));

    await viewModel.start(
      SimilarMediaSource(media: _source('/tmp/atomic.jpg')),
      mode: SimilarMediaMode.visual,
    );

    final terminals = states
        .where(
          (state) =>
              state.modeState(SimilarMediaMode.visual).phase ==
              SimilarMediaModePhase.complete,
        )
        .toList(growable: false);
    expect(terminals, hasLength(1));
    expect(terminals.single.source?.media.size, 42);
    expect(
      terminals.single.modeState(SimilarMediaMode.visual).matches,
      hasLength(1),
    );
  });

  test('repeated identical storage warnings do not emit', () async {
    final repository = _WarningRepository(warning: 'disk low');
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    addTearDown(viewModel.dispose);
    while (viewModel.state.isHistoryLoading) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(
      viewModel.state
          .modeState(SimilarMediaMode.visual)
          .progress
          .storageWarning,
      'disk low',
    );

    var count = 0;
    viewModel.addListener((_) => count++);
    // StateNotifier fires the new listener immediately with current state.
    expect(count, 1);
    await viewModel.selectMode(SimilarMediaMode.subject);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    // One emit for the mode change; the redundant storage-warning check
    // afterwards must be suppressed.
    expect(count, 2);
    expect(
      viewModel.state
          .modeState(SimilarMediaMode.subject)
          .progress
          .storageWarning,
      'disk low',
    );
  });

  test(
    'stale onUpdate from a superseded run cannot replace new state',
    () async {
      final repository = _ManualUpdateRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      addTearDown(repository.releaseAll);
      final first = SimilarMediaSource(media: _source('/tmp/stale-one.jpg'));
      final second = SimilarMediaSource(media: _source('/tmp/stale-two.jpg'));

      final firstSearch = viewModel.start(first, mode: SimilarMediaMode.visual);
      await repository.started(0);
      final secondSearch = viewModel.start(
        second,
        mode: SimilarMediaMode.visual,
      );
      await repository.started(1);

      repository.emit(
        0,
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 3, total: 3),
          matches: <SimilarMediaMatch>[
            SimilarMediaMatch(
              media: MediaEntity(
                id: 'stale-match',
                path: '/tmp/stale.jpg',
                name: 'stale.jpg',
                type: MediaType.image,
                size: 1,
                lastModified: DateTime(2026),
                tagIds: <String>[],
                directoryId: 'library',
              ),
              distance: 0.1,
            ),
          ],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        viewModel.state
            .modeState(SimilarMediaMode.visual)
            .matches
            .where((match) => match.media.id == 'stale-match'),
        isEmpty,
      );

      repository.release(0);
      repository.release(1);
      await Future.wait(<Future<void>>[firstSearch, secondSearch]);
    },
  );

  test(
    'metadata-only refresh with same id and distance updates matches',
    () async {
      final repository = _TickRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      addTearDown(repository.releaseAll);
      final source = SimilarMediaSource(media: _source('/tmp/refresh.jpg'));

      final search = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.started.future;
      final beforeMatch = SimilarMediaMatch(
        media: MediaEntity(
          id: 'refresh-1',
          path: '/tmp/refresh-1.jpg',
          name: 'refresh-1.jpg',
          type: MediaType.image,
          size: 1,
          lastModified: DateTime(2026),
          tagIds: <String>[],
          directoryId: 'library',
        ),
        distance: 0.3,
      );
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 1, total: 3),
          matches: <SimilarMediaMatch>[beforeMatch],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final before = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(before.matches.single.media.name, 'refresh-1.jpg');

      final afterMatch = SimilarMediaMatch(
        media: MediaEntity(
          id: 'refresh-1',
          path: '/tmp/refresh-1.jpg',
          name: 'renamed.jpg',
          type: MediaType.image,
          size: 99,
          lastModified: DateTime(2027),
          tagIds: <String>[],
          directoryId: 'library',
        ),
        distance: 0.3,
      );
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 2, total: 3),
          matches: <SimilarMediaMatch>[afterMatch],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final after = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(after.matches.single.media.name, 'renamed.jpg');
      expect(after.matches.single.media.size, 99);
      expect(identical(after.matches, before.matches), isFalse);

      repository.complete();
      await search;
    },
  );

  test('issue diagnostics refresh with same message updates issues', () async {
    final repository = _TickRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    addTearDown(viewModel.dispose);
    addTearDown(repository.releaseAll);
    final source = SimilarMediaSource(media: _source('/tmp/diag.jpg'));

    final search = viewModel.start(source, mode: SimilarMediaMode.visual);
    await repository.started.future;
    repository.emit(
      const SimilarMediaUpdate(
        progress: SimilarMediaProgress(processed: 1, total: 3),
        matches: <SimilarMediaMatch>[],
        issues: <SimilarMediaIssue>[
          SimilarMediaIssue(
            kind: SimilarMediaIssueKind.nativeFailure,
            message: 'Could not decode the container.',
            mediaId: 'diag-1',
            mediaPath: '/tmp/diag-1.jpg',
            stage: 'describe',
            nativeErrorDomain: 'Vision',
            nativeErrorCode: 1,
            diagnosticDetails: 'first',
          ),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final before = viewModel.state.modeState(SimilarMediaMode.visual);
    expect(before.issues.single.stage, 'describe');

    repository.emit(
      const SimilarMediaUpdate(
        progress: SimilarMediaProgress(processed: 2, total: 3),
        matches: <SimilarMediaMatch>[],
        issues: <SimilarMediaIssue>[
          SimilarMediaIssue(
            kind: SimilarMediaIssueKind.nativeFailure,
            message: 'Could not decode the container.',
            mediaId: 'diag-1',
            mediaPath: '/tmp/diag-1.jpg',
            stage: 'compare',
            nativeErrorDomain: 'AVFoundation',
            nativeErrorCode: 2,
            diagnosticDetails: 'second',
          ),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final after = viewModel.state.modeState(SimilarMediaMode.visual);
    expect(after.issues.single.stage, 'compare');
    expect(after.issues.single.nativeErrorDomain, 'AVFoundation');
    expect(after.issues.single.nativeErrorCode, 2);
    expect(after.issues.single.diagnosticDetails, 'second');
    expect(identical(after.issues, before.issues), isFalse);

    repository.complete();
    await search;
  });

  test('disposed view model ignores a pending onUpdate', () async {
    final repository = _ManualUpdateRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
      historyEnabled: false,
    );
    var disposed = false;
    addTearDown(() {
      if (!disposed) {
        viewModel.dispose();
      }
    });
    var count = 0;
    viewModel.addListener((_) => count++);

    final search = viewModel.start(
      SimilarMediaSource(media: _source('/tmp/dispose-update.jpg')),
      mode: SimilarMediaMode.visual,
    );
    await repository.started(0);
    final countBeforeDispose = count;
    expect(countBeforeDispose, greaterThan(0));
    disposed = true;
    viewModel.dispose();
    repository.emit(
      0,
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 1),
        matches: const <SimilarMediaMatch>[],
        issues: const <SimilarMediaIssue>[],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(count, countBeforeDispose);
    repository.release(0);
    await search;
  });

  test(
    'fatal use-case throw keeps counters and does not claim completion',
    () async {
      final repository = _ThrowingRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(media: _source('/tmp/fatal.jpg'));

      await viewModel.start(source, mode: SimilarMediaMode.visual);

      final modeState = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(modeState.phase, SimilarMediaModePhase.failed);
      expect(modeState.progress.processed, 2);
      expect(modeState.progress.total, 5);
      expect(modeState.progress.isComplete, isFalse);
      expect(modeState.progress.isCancelled, isFalse);
      expect(modeState.matches, hasLength(1));
      // One partial issue plus the fatal nativeFailure from the catch path.
      expect(modeState.issues, hasLength(2));
      expect(modeState.issues.last.kind, SimilarMediaIssueKind.nativeFailure);
    },
  );

  test('dispose persists a busy partial run exactly once', () async {
    final repository = _DisposeCaptureRepository();
    final viewModel = SimilarMediaViewModel(
      profileId: 'profile-a',
      findSimilarMedia: FindSimilarMediaUseCase(repository),
      repository: repository,
    );
    final source = SimilarMediaSource(
      media: _source('/tmp/dispose-partial.jpg'),
    );

    final search = viewModel.start(source, mode: SimilarMediaMode.visual);
    await repository.started(source.path);
    viewModel.dispose();
    repository.release(source.path);
    await search;
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(repository.saveCount, 1);
    expect(repository.savedSnapshots, hasLength(1));
    final snapshot = repository.savedSnapshots.single;
    expect(snapshot.matches, hasLength(1));
    expect(snapshot.matches.single.media.path, '/tmp/candidate.jpg');
    expect(snapshot.issues, hasLength(1));
    expect(snapshot.issues.single.mediaPath, source.path);
    expect(snapshot.isComplete, isFalse);
    expect(snapshot.isCancelled, isTrue);
  });

  test(
    'provider dependency change disposes a busy run into exactly one save without zone error',
    () async {
      final repository = _DisposeCaptureRepository();
      final historyFlag = StateProvider<bool>((ref) => true);
      final trigger = StateProvider<int>((ref) => 0);
      final viewModelProvider =
          StateNotifierProvider<SimilarMediaViewModel, SimilarMediaViewState>((
            ref,
          ) {
            ref.watch(trigger);
            return SimilarMediaViewModel(
              profileId: 'profile-a',
              findSimilarMedia: FindSimilarMediaUseCase(repository),
              repository: repository,
              // Production-equivalent wiring: the flag is read through the
              // provider ref, which asserts in debug once a watched
              // dependency changed — exactly the profile-switch dispose case.
              isHistoryEnabled: () => ref.read(historyFlag),
            );
          });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final zoneErrors = <Object>[];
      await runZonedGuarded(
        () async {
          final search = container
              .read(viewModelProvider.notifier)
              .start(
                SimilarMediaSource(media: _source('/tmp/dispose-switch.jpg')),
                mode: SimilarMediaMode.visual,
              );
          await repository.started('/tmp/dispose-switch.jpg');
          // Profile-switch equivalent: a watched dependency changes, which
          // disposes the busy notifier mid-search.
          container.read(trigger.notifier).state++;
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
          repository.release('/tmp/dispose-switch.jpg');
          await search;
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        },
        (Object error, StackTrace stack) {
          zoneErrors.add(error);
        },
      );

      expect(zoneErrors, isEmpty);
      expect(repository.saveCount, 1);
      expect(repository.savedSnapshots, hasLength(1));
      final snapshot = repository.savedSnapshots.single;
      expect(snapshot.matches.single.media.path, '/tmp/candidate.jpg');
      expect(snapshot.isComplete, isFalse);
      expect(snapshot.isCancelled, isTrue);
    },
  );

  test(
    'fatal use-case throw on a capped backlog retains the fatal and recounts',
    () async {
      final repository = _CappedThrowingRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(
        media: _source('/tmp/fatal-capped.jpg'),
      );

      await viewModel.start(source, mode: SimilarMediaMode.visual);

      final modeState = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(modeState.phase, SimilarMediaModePhase.failed);
      expect(modeState.issues, hasLength(101));
      expect(modeState.issues.first.mediaId, 'issue-0');
      // The terminal fatal is an operation issue (null mediaId) and must
      // survive capping as the newest entry instead of being dropped.
      final fatal = modeState.issues[99];
      expect(fatal.mediaId, isNull);
      expect(fatal.isOperationIssue, isTrue);
      expect(fatal.kind, SimilarMediaIssueKind.nativeFailure);
      expect(fatal.message, contains('Similar-media search failed'));
      expect(modeState.issues.any((issue) => issue.isOperationIssue), isTrue);
      final summary = modeState.issues.last;
      expect(summary.mediaId, 'omitted-issues-summary');
      expect(
        summary.message,
        '2 additional candidate issues omitted '
        '(showing first 100 of 102 total failures).',
      );
    },
  );

  test(
    'repeated source-unavailable issues stay bounded with an accurate summary',
    () async {
      final repository = _FakeRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(
        media: ImageLookupSource(
          path: '/tmp/linked.jpg',
          name: 'linked.jpg',
          size: 1,
          lastModified: DateTime(2026),
          mediaType: MediaType.image,
          cachedAssetId: 'asset-1',
        ),
      );

      for (var index = 0; index < 150; index++) {
        await viewModel.start(source, mode: SimilarMediaMode.visual);
      }

      final modeState = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(modeState.phase, SimilarMediaModePhase.failed);
      expect(modeState.issues, hasLength(101));
      final summary = modeState.issues.last;
      expect(summary.mediaId, 'omitted-issues-summary');
      // Every prior summary's omitted count is carried forward instead of
      // recounting the summary as one failure, so the totals stay exact.
      expect(
        summary.message,
        '50 additional candidate issues omitted '
        '(showing first 100 of 150 total failures).',
      );
    },
  );

  test(
    'incomplete terminal progress without issues fails instead of completing',
    () async {
      final repository = _IncompleteNoIssueRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
      );
      addTearDown(viewModel.dispose);
      final source = SimilarMediaSource(media: _source('/tmp/incomplete.jpg'));

      await viewModel.start(source, mode: SimilarMediaMode.visual);

      final modeState = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(modeState.phase, SimilarMediaModePhase.failed);
      expect(modeState.progress.isComplete, isFalse);
      expect(modeState.progress.isCancelled, isFalse);
      expect(modeState.issues, isEmpty);
      expect(repository.saveCount, 0);
      expect(viewModel.state.history, isEmpty);
    },
  );

  test(
    'progress-only ticks traverse matches once and share canonical collections',
    () async {
      final repository = _TickRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      addTearDown(repository.releaseAll);
      final source = SimilarMediaSource(media: _source('/tmp/single-pass.jpg'));

      final search = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.started.future;
      MediaEntity mediaFor(String id) => MediaEntity(
        id: id,
        path: '/tmp/$id.jpg',
        name: '$id.jpg',
        type: MediaType.image,
        size: 1,
        lastModified: DateTime(2026),
        tagIds: <String>[],
        directoryId: 'library',
      );
      final matchA = SimilarMediaMatch(
        media: mediaFor('single-a'),
        distance: 0.1,
      );
      final matchB = SimilarMediaMatch(
        media: mediaFor('single-b'),
        distance: 0.2,
      );
      final matchC = SimilarMediaMatch(
        media: mediaFor('single-c'),
        distance: 0.3,
      );
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 1, total: 3),
          matches: <SimilarMediaMatch>[matchA, matchB, matchC],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final before = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(before.matches, hasLength(3));
      expect(before.stableMatchIds, <String>[
        'single-a',
        'single-b',
        'single-c',
      ]);

      // Equal content in a fresh list: the view model must reuse the first
      // deep comparison for both the matches and the stable-id decision, so
      // the counting list observes exactly one indexed traversal.
      final counting = _AccessCountingMatchList(<SimilarMediaMatch>[
        matchA,
        matchB,
        matchC,
      ]);
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 2, total: 3),
          matches: counting,
          issues: const <SimilarMediaIssue>[],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final after = viewModel.state.modeState(SimilarMediaMode.visual);

      expect(after.progress.processed, 2);
      expect(
        counting.readCount,
        3,
        reason: 'expected a single deep traversal of the 3 matches',
      );
      expect(identical(after.matches, before.matches), isTrue);
      expect(identical(after.stableMatchIds, before.stableMatchIds), isTrue);
      expect(after.stableMatchIds, <String>[
        'single-a',
        'single-b',
        'single-c',
      ]);

      repository.complete();
      await search;
    },
  );

  test(
    'repeated capped-summary ticks retain issue identity with exact omission; changed diagnostics publish',
    () async {
      final repository = _TickRepository();
      final viewModel = SimilarMediaViewModel(
        profileId: 'profile-a',
        findSimilarMedia: FindSimilarMediaUseCase(repository),
        repository: repository,
        historyEnabled: false,
      );
      addTearDown(viewModel.dispose);
      addTearDown(repository.releaseAll);
      final source = SimilarMediaSource(
        media: _source('/tmp/capped-ticks.jpg'),
      );

      final search = viewModel.start(source, mode: SimilarMediaMode.visual);
      await repository.started.future;
      List<SimilarMediaIssue> genuineBatch() => <SimilarMediaIssue>[
        for (var index = 0; index < 100; index++)
          SimilarMediaIssue(
            kind: SimilarMediaIssueKind.nativeFailure,
            message: 'Candidate $index failed.',
            mediaId: 'issue-$index',
          ),
      ];
      const summaryMessage =
          '50 additional candidate issues omitted '
          '(showing first 100 of 150 total failures).';
      SimilarMediaIssue summary() => const SimilarMediaIssue(
        kind: SimilarMediaIssueKind.nativeFailure,
        message: summaryMessage,
        mediaId: 'omitted-issues-summary',
        retryable: false,
      );
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 1, total: 3),
          matches: const <SimilarMediaMatch>[],
          issues: <SimilarMediaIssue>[...genuineBatch(), summary()],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final before = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(before.issues, hasLength(101));
      expect(before.issues.last.message, summaryMessage);

      // Same capped content in fresh objects plus a progress-only bump: the
      // canonical capped list must be retained by identity with exact counts.
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 2, total: 3),
          matches: const <SimilarMediaMatch>[],
          issues: <SimilarMediaIssue>[...genuineBatch(), summary()],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final repeated = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(repeated.progress.processed, 2);
      expect(identical(repeated.issues, before.issues), isTrue);
      expect(repeated.issues, hasLength(101));
      expect(repeated.issues.last.message, summaryMessage);

      // Changed diagnostics with the same shape must still publish.
      final changedBatch = genuineBatch();
      changedBatch[0] = const SimilarMediaIssue(
        kind: SimilarMediaIssueKind.nativeFailure,
        message: 'Candidate 0 failed with new diagnostics.',
        mediaId: 'issue-0',
        diagnosticDetails: 'second',
      );
      repository.emit(
        SimilarMediaUpdate(
          progress: const SimilarMediaProgress(processed: 3, total: 3),
          matches: const <SimilarMediaMatch>[],
          issues: <SimilarMediaIssue>[...changedBatch, summary()],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final changed = viewModel.state.modeState(SimilarMediaMode.visual);
      expect(identical(changed.issues, before.issues), isFalse);
      expect(
        changed.issues
            .firstWhere((issue) => issue.mediaId == 'issue-0')
            .message,
        'Candidate 0 failed with new diagnostics.',
      );
      expect(changed.issues, hasLength(101));
      expect(changed.issues.last.message, summaryMessage);

      repository.complete();
      await search;
    },
  );

  test(
    'public constructors and copyWith defensively copy mutable inputs after emission',
    () {
      MediaEntity mediaFor(String id) => MediaEntity(
        id: id,
        path: '/tmp/$id.jpg',
        name: '$id.jpg',
        type: MediaType.image,
        size: 1,
        lastModified: DateTime(2026),
        tagIds: <String>[],
        directoryId: 'library',
      );
      SimilarMediaMatch matchFor(String id) =>
          SimilarMediaMatch(media: mediaFor(id), distance: 0.1);

      // Reused mutable incoming lists: identity caching must not hide a
      // post-emission mutation.
      final mutableMatches = <SimilarMediaMatch>[matchFor('mutable-1')];
      final mutableIssues = <SimilarMediaIssue>[
        const SimilarMediaIssue(
          kind: SimilarMediaIssueKind.noConcept,
          message: 'mutable',
        ),
      ];
      final mutableIds = <String>['mutable-1'];
      final modeState = SimilarMediaModeState(
        matches: mutableMatches,
        issues: mutableIssues,
        stableMatchIds: mutableIds,
      );
      mutableMatches.add(matchFor('mutable-2'));
      mutableIssues.clear();
      mutableIds.clear();
      expect(modeState.matches.map((match) => match.media.id), <String>[
        'mutable-1',
      ]);
      expect(modeState.issues, hasLength(1));
      expect(modeState.stableMatchIds, <String>['mutable-1']);

      // copyWith with a fresh mutable list carrying equal content still owns
      // its copy: mutating the input afterwards leaves state unaffected.
      final equalMutable = <SimilarMediaMatch>[modeState.matches.single];
      final copiedMode = modeState.copyWith(matches: equalMutable);
      equalMutable.clear();
      expect(copiedMode.matches, hasLength(1));
      expect(
        () => copiedMode.matches.add(matchFor('nope')),
        throwsUnsupportedError,
      );

      // External modes/history collections are defensively copied too, and
      // the resulting state collections are unmodifiable views.
      final mutableModes = <SimilarMediaMode, SimilarMediaModeState>{
        SimilarMediaMode.visual: modeState,
        SimilarMediaMode.subject: SimilarMediaModeState(),
      };
      final mutableHistory = <SimilarMediaHistorySnapshot>[];
      final viewState = SimilarMediaViewState(
        modes: mutableModes,
        history: mutableHistory,
      );
      mutableModes.remove(SimilarMediaMode.visual);
      mutableHistory.add(
        SimilarMediaHistorySnapshot(
          id: 'late-history',
          profileId: 'profile-a',
          createdAt: DateTime(2026),
          query: SimilarMediaQuery(
            source: SimilarMediaSource(media: _source('/tmp/late.jpg')),
            mode: SimilarMediaMode.visual,
          ),
          matches: const <SimilarMediaMatch>[],
          issues: const <SimilarMediaIssue>[],
        ),
      );
      expect(viewState.modes[SimilarMediaMode.visual]?.matches, hasLength(1));
      expect(viewState.history, isEmpty);
      expect(
        () => viewState.modes[SimilarMediaMode.visual] = modeState,
        throwsUnsupportedError,
      );

      final replacementModes = <SimilarMediaMode, SimilarMediaModeState>{
        ...viewState.modes,
      };
      final copiedView = viewState.copyWith(modes: replacementModes);
      replacementModes.remove(SimilarMediaMode.visual);
      expect(copiedView.modes[SimilarMediaMode.visual]?.matches, hasLength(1));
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

class _TickRepository extends _FakeRepository {
  final Completer<void> started = Completer<void>();
  final Completer<void> _gate = Completer<void>();
  void Function(SimilarMediaUpdate update)? _onUpdate;

  void emit(SimilarMediaUpdate update) {
    _latestMatches = update.matches;
    _onUpdate?.call(update);
  }

  void complete() {
    if (!_gate.isCompleted) {
      _gate.complete();
    }
  }

  void releaseAll() {
    complete();
  }

  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    if (!started.isCompleted) {
      started.complete();
    }
    _onUpdate = onUpdate;
    await _gate.future;
    final current = _latestMatches;
    return SimilarMediaSearchResult(
      query: query,
      matches: current,
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 3,
        total: 3,
        isComplete: true,
      ),
    );
  }

  List<SimilarMediaMatch> _latestMatches = const <SimilarMediaMatch>[];

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {}
}

class _AtomicRepository extends _FakeRepository {
  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final match = _matchFor(query);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 1, total: 3),
        matches: <SimilarMediaMatch>[match],
        issues: const <SimilarMediaIssue>[],
      ),
    );
    final refreshedSource = SimilarMediaSource(
      media: ImageLookupSource(
        path: query.source.path,
        name: query.source.media.name,
        size: 42,
        lastModified: DateTime(2026),
        mediaType: query.source.media.mediaType,
        bookmarkData: 'refreshed-bookmark',
      ),
      timestampMs: query.source.timestampMs,
    );
    return SimilarMediaSearchResult(
      query: query.copyWith(source: refreshedSource),
      matches: <SimilarMediaMatch>[match],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 3,
        total: 3,
        isComplete: true,
      ),
    );
  }
}

class _WarningRepository extends _FakeRepository {
  _WarningRepository({required this.warning});

  final String warning;

  @override
  String? get storageWarning => warning;
}

class _ManualUpdateRepository extends _FakeRepository {
  final Map<int, Completer<void>> _startedRuns = <int, Completer<void>>{};
  final Map<int, Completer<void>> _gates = <int, Completer<void>>{};
  final Map<int, void Function(SimilarMediaUpdate update)?> _updates =
      <int, void Function(SimilarMediaUpdate update)?>{};
  var _count = 0;

  Future<void> started(int occurrence) {
    return (_startedRuns[occurrence] ??= Completer<void>()).future;
  }

  void emit(int occurrence, SimilarMediaUpdate update) {
    _updates[occurrence]?.call(update);
  }

  void release(int occurrence) {
    final gate = _gates[occurrence];
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
  }

  void releaseAll() {
    for (final gate in _gates.values) {
      if (!gate.isCompleted) {
        gate.complete();
      }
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
    final occurrence = _count++;
    (_startedRuns[occurrence] ??= Completer<void>()).complete();
    _updates[occurrence] = onUpdate;
    await (_gates[occurrence] ??= Completer<void>()).future;
    return SimilarMediaSearchResult(
      query: query,
      matches: const <SimilarMediaMatch>[],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(
        processed: 1,
        total: 1,
        isComplete: true,
      ),
    );
  }

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {}
}

class _ThrowingRepository extends _FakeRepository {
  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    final match = _matchFor(query);
    final issue = _issueFor(query);
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 2, total: 5),
        matches: <SimilarMediaMatch>[match],
        issues: <SimilarMediaIssue>[issue],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    throw StateError('boom');
  }
}

class _CappedThrowingRepository extends _FakeRepository {
  @override
  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) async {
    onUpdate?.call(
      SimilarMediaUpdate(
        progress: const SimilarMediaProgress(processed: 2, total: 5),
        matches: const <SimilarMediaMatch>[],
        issues: <SimilarMediaIssue>[
          for (var index = 0; index < 101; index++)
            SimilarMediaIssue(
              kind: SimilarMediaIssueKind.nativeFailure,
              message: 'Candidate $index failed.',
              mediaId: 'issue-$index',
            ),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    throw StateError('boom');
  }
}

class _DisposeCaptureRepository extends _RunGateRepository {
  final List<SimilarMediaHistorySnapshot> savedSnapshots =
      <SimilarMediaHistorySnapshot>[];

  @override
  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  }) async {
    savedSnapshots.add(snapshot);
    await super.saveHistory(snapshot, limit: limit);
  }
}

class _IncompleteNoIssueRepository extends _FakeRepository {
  int saveCount = 0;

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
    return SimilarMediaSearchResult(
      query: query,
      matches: const <SimilarMediaMatch>[],
      issues: const <SimilarMediaIssue>[],
      progress: const SimilarMediaProgress(processed: 2, total: 5),
    );
  }
}

/// Input list that counts indexed reads so tests can prove how many deep
/// traversals the view model performs over an update payload.
class _AccessCountingMatchList with ListMixin<SimilarMediaMatch> {
  _AccessCountingMatchList(this._inner);

  final List<SimilarMediaMatch> _inner;
  int readCount = 0;

  @override
  int get length => _inner.length;

  @override
  set length(int value) => _inner.length = value;

  @override
  SimilarMediaMatch operator [](int index) {
    readCount++;
    return _inner[index];
  }

  @override
  void operator []=(int index, SimilarMediaMatch value) {
    _inner[index] = value;
  }
}
