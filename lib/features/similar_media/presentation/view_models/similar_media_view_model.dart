import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../duplicates/data/services/image_lookup_file_picker.dart';
import '../../../duplicates/domain/entities/duplicate_scan_progress.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../domain/entities/similar_media_history_snapshot.dart';
import '../../domain/entities/similar_media_issue.dart';
import '../../domain/entities/similar_media_match.dart';
import '../../domain/entities/similar_media_mode.dart';
import '../../domain/entities/similar_media_progress.dart';
import '../../domain/entities/similar_media_query.dart';
import '../../domain/entities/similar_media_source.dart';
import '../../domain/repositories/similar_media_repository.dart';
import '../../domain/use_cases/find_similar_media_use_case.dart';

/// Lifecycle of one mode's current query.
enum SimilarMediaModePhase { idle, running, stopped, complete, failed }

/// Route-independent state retained independently for visual and subject mode.
class SimilarMediaModeState {
  SimilarMediaModeState({
    this.phase = SimilarMediaModePhase.idle,
    this.progress = const SimilarMediaProgress.initial(),
    List<SimilarMediaMatch> matches = const <SimilarMediaMatch>[],
    List<SimilarMediaIssue> issues = const <SimilarMediaIssue>[],
    this.query,
    this.isHistorySnapshot = false,
    this.runId = 0,
    List<String> stableMatchIds = const <String>[],
    this.sortClosestFirst = false,
  }) : matches = List<SimilarMediaMatch>.unmodifiable(matches),
       issues = List<SimilarMediaIssue>.unmodifiable(issues),
       stableMatchIds = List<String>.unmodifiable(stableMatchIds);

  /// Private sharing bypasses the public constructor's unmodifiable wrap, so
  /// every list argument must already be a canonical (unmodifiable) list:
  /// either a previously published instance reused by identity (zero-alloc)
  /// or a fresh unmodifiable copy. Callers route candidates through the
  /// view-model canonical-list helper so a caller-owned mutable list can
  /// never reach publicly reachable state, even where the issue-cap fast
  /// paths return their input directly.
  SimilarMediaModeState._sharing({
    required this.phase,
    required this.progress,
    required this.matches,
    required this.issues,
    required this.query,
    required this.isHistorySnapshot,
    required this.runId,
    required this.stableMatchIds,
    required this.sortClosestFirst,
  });

  final SimilarMediaModePhase phase;
  final SimilarMediaProgress progress;
  final List<SimilarMediaMatch> matches;
  final List<SimilarMediaIssue> issues;
  final SimilarMediaQuery? query;
  final bool isHistorySnapshot;
  final int runId;
  final List<String> stableMatchIds;
  final bool sortClosestFirst;

  bool get isBusy => phase == SimilarMediaModePhase.running;

  SimilarMediaModeState copyWith({
    SimilarMediaModePhase? phase,
    SimilarMediaProgress? progress,
    List<SimilarMediaMatch>? matches,
    List<SimilarMediaIssue>? issues,
    SimilarMediaQuery? query,
    bool clearQuery = false,
    bool? isHistorySnapshot,
    int? runId,
    List<String>? stableMatchIds,
    bool? sortClosestFirst,
  }) {
    List<SimilarMediaMatch> nextMatches;
    if (matches == null || identical(matches, this.matches)) {
      nextMatches = this.matches;
    } else {
      nextMatches = List<SimilarMediaMatch>.unmodifiable(matches);
    }
    List<SimilarMediaIssue> nextIssues;
    if (issues == null || identical(issues, this.issues)) {
      nextIssues = this.issues;
    } else {
      nextIssues = List<SimilarMediaIssue>.unmodifiable(issues);
    }
    List<String> nextStableIds;
    if (stableMatchIds == null || identical(stableMatchIds, this.stableMatchIds)) {
      nextStableIds = this.stableMatchIds;
    } else {
      nextStableIds = List<String>.unmodifiable(stableMatchIds);
    }
    return SimilarMediaModeState._sharing(
      phase: phase ?? this.phase,
      progress: progress ?? this.progress,
      matches: nextMatches,
      issues: nextIssues,
      query: clearQuery ? null : query ?? this.query,
      isHistorySnapshot: isHistorySnapshot ?? this.isHistorySnapshot,
      runId: runId ?? this.runId,
      stableMatchIds: nextStableIds,
      sortClosestFirst: sortClosestFirst ?? this.sortClosestFirst,
    );
  }
}

/// State shared by the similar-media screen and its route transitions.
class SimilarMediaViewState {
  SimilarMediaViewState({
    this.source,
    this.selectedMode = SimilarMediaMode.visual,
    this.displayFilter,
    Map<SimilarMediaMode, SimilarMediaModeState>? modes,
    List<SimilarMediaHistorySnapshot> history =
        const <SimilarMediaHistorySnapshot>[],
    this.isHistoryLoading = true,
    this.isShowingHistory = false,
  }) : modes = Map<SimilarMediaMode, SimilarMediaModeState>.unmodifiable(
         modes ??
             <SimilarMediaMode, SimilarMediaModeState>{
               for (final mode in SimilarMediaMode.values)
                 mode: SimilarMediaModeState(),
             },
       ),
       history = List<SimilarMediaHistorySnapshot>.unmodifiable(history);

  SimilarMediaViewState._sharing({
    required this.source,
    required this.selectedMode,
    required this.displayFilter,
    required this.modes,
    required this.history,
    required this.isHistoryLoading,
    required this.isShowingHistory,
  });

  final SimilarMediaSource? source;
  final SimilarMediaMode selectedMode;
  final MediaType? displayFilter;
  final Map<SimilarMediaMode, SimilarMediaModeState> modes;
  final List<SimilarMediaHistorySnapshot> history;
  final bool isHistoryLoading;
  final bool isShowingHistory;

  SimilarMediaModeState modeState(SimilarMediaMode mode) =>
      modes[mode] ?? SimilarMediaModeState();

  SimilarMediaViewState copyWith({
    SimilarMediaSource? source,
    bool clearSource = false,
    SimilarMediaMode? selectedMode,
    MediaType? displayFilter,
    bool clearDisplayFilter = false,
    Map<SimilarMediaMode, SimilarMediaModeState>? modes,
    List<SimilarMediaHistorySnapshot>? history,
    bool? isHistoryLoading,
    bool? isShowingHistory,
  }) {
    Map<SimilarMediaMode, SimilarMediaModeState> nextModes;
    if (modes == null || identical(modes, this.modes)) {
      nextModes = this.modes;
    } else {
      nextModes = Map<SimilarMediaMode, SimilarMediaModeState>.unmodifiable(modes);
    }
    List<SimilarMediaHistorySnapshot> nextHistory;
    if (history == null || identical(history, this.history)) {
      nextHistory = this.history;
    } else {
      nextHistory = List<SimilarMediaHistorySnapshot>.unmodifiable(history);
    }
    return SimilarMediaViewState._sharing(
      source: clearSource ? null : source ?? this.source,
      selectedMode: selectedMode ?? this.selectedMode,
      displayFilter: clearDisplayFilter
          ? null
          : displayFilter ?? this.displayFilter,
      modes: nextModes,
      history: nextHistory,
      isHistoryLoading: isHistoryLoading ?? this.isHistoryLoading,
      isShowingHistory: isShowingHistory ?? this.isShowingHistory,
    );
  }
}

/// Keeps similar-media work alive when its route is temporarily covered.
class SimilarMediaViewModel extends StateNotifier<SimilarMediaViewState> {
  SimilarMediaViewModel({
    required String profileId,
    required FindSimilarMediaUseCase findSimilarMedia,
    required SimilarMediaRepository repository,
    MediaLookupFilePicker? filePicker,
    bool historyEnabled = true,
    bool Function()? isHistoryEnabled,
    Future<SimilarMediaMode?> Function(String profileId)? loadLastMode,
    Future<void> Function(String profileId, SimilarMediaMode mode)?
    saveLastMode,
    int historyLimit = 20,
    Uuid uuid = const Uuid(),
  }) : _profileId = profileId,
       _findSimilarMedia = findSimilarMedia,
       _repository = repository,
       _filePicker = filePicker,
       _historyEnabled = isHistoryEnabled ?? (() => historyEnabled),
       _loadLastMode = loadLastMode ?? repository.loadLastMode,
       _saveLastMode = saveLastMode ?? repository.saveLastMode,
       _historyLimit = historyLimit,
       _uuid = uuid,
       super(SimilarMediaViewState()) {
    // Seed the dispose-time fallback while the injected closure's ref is
    // healthy (provider build). A ref.read issued after a watched dependency
    // changed asserts in debug, which is exactly when dispose persistence
    // runs, so dispose must never depend on a fresh ref read succeeding.
    _lastHistoryEnabled = _historyEnabledOrCached();
    _initialization = _loadHistory();
    unawaited(_initialization);
  }

  final String _profileId;
  final FindSimilarMediaUseCase _findSimilarMedia;
  final SimilarMediaRepository _repository;
  final MediaLookupFilePicker? _filePicker;
  final bool Function() _historyEnabled;

  /// Last successfully observed history-enabled value. Dispose-time
  /// persistence falls back to this when the injected closure cannot run
  /// (a ref-backed closure asserts in debug once a watched dependency
  /// changed — the profile-switch case dispose exists for).
  bool _lastHistoryEnabled = true;
  final Future<SimilarMediaMode?> Function(String profileId) _loadLastMode;
  final Future<void> Function(String profileId, SimilarMediaMode mode)
  _saveLastMode;
  final int _historyLimit;
  final Uuid _uuid;
  late final Future<void> _initialization;
  DuplicateScanCancellation? _cancellation;
  int _operation = 0;
  final List<SimilarMediaViewState> _navigationStack =
      <SimilarMediaViewState>[];
  /// Last finalized run id per mode. Keying the exactly-once guard by mode
  /// (instead of one app-scoped id set) keeps it bounded at one entry per
  /// mode: state-replacing paths (_start fresh states, openHistory) install
  /// new run ids over the previous mode state without pruning, so a flat set
  /// would leak one id per new-source search.
  final Map<SimilarMediaMode, int> _finalizedRunIds = <SimilarMediaMode, int>{};
  bool _selectionWasTouched = false;
  int _startGeneration = 0;
  int _nextRunId = 0;

  String get profileId => _profileId;

  /// Whether returning to the previous query or history list is possible.
  bool get canGoBack => _navigationStack.isNotEmpty || state.isShowingHistory;

  /// Starts a search from a result while retaining the current query for back.
  Future<void> startFromResult(
    SimilarMediaSource source, {
    SimilarMediaMode? mode,
    bool retryFailed = false,
  }) {
    return _start(
      source,
      mode: mode,
      retryFailed: retryFailed,
      preserveNavigation: true,
      pushParent: true,
    );
  }

  /// Starts a query as an independent selection by default.
  ///
  /// Set [preserveNavigation] for an explicit Resume/Search-again action that
  /// should leave an existing result parent available to [back].
  Future<void> start(
    SimilarMediaSource source, {
    SimilarMediaMode? mode,
    bool retryFailed = false,
    bool preserveNavigation = false,
  }) {
    return _start(
      source,
      mode: mode,
      retryFailed: retryFailed,
      preserveNavigation: preserveNavigation,
    );
  }

  Future<void> _start(
    SimilarMediaSource source, {
    SimilarMediaMode? mode,
    required bool retryFailed,
    required bool preserveNavigation,
    bool pushParent = false,
  }) async {
    final startGeneration = ++_startGeneration;
    if (mode == null) {
      await _initialization;
      if (!mounted || startGeneration != _startGeneration) {
        return;
      }
    }
    final selectedMode = mode ?? state.selectedMode;
    if (source.media.cachedAssetId != null) {
      _cancelRunningModes();
      if (!preserveNavigation) {
        _navigationStack.clear();
      }
      _operation++;
      _setModeIssue(
        selectedMode,
        SimilarMediaIssue(
          kind: SimilarMediaIssueKind.sourceUnavailable,
          message:
              'This linked source is not retained for similar-media search. Choose a saved local media file.',
          retryable: false,
        ),
        source: source,
      );
      return;
    }
    _selectionWasTouched = true;
    _rememberMode(selectedMode);
    final sameSource = _sameSource(state.source, source);
    final shouldPushParent = pushParent && state.source != null;
    final shouldKeepParent = preserveNavigation && sameSource;
    if (!shouldPushParent && !shouldKeepParent) {
      _cancelRunningModes();
      _navigationStack.clear();
      _operation++;
      state = sameSource
          ? state.copyWith(
              source: source,
              selectedMode: selectedMode,
              isShowingHistory: false,
            )
          : SimilarMediaViewState(
              source: source,
              selectedMode: selectedMode,
              displayFilter: state.displayFilter,
              isHistoryLoading: state.isHistoryLoading,
              history: state.history,
            );
    } else if (shouldPushParent) {
      _cancelRunningModes();
      _navigationStack.add(_navigationSnapshot());
      state = SimilarMediaViewState(
        source: source,
        selectedMode: selectedMode,
        displayFilter: state.displayFilter,
        isHistoryLoading: state.isHistoryLoading,
        history: state.history,
      );
    } else if (sameSource) {
      _cancelRunningModes();
      state = state.copyWith(
        source: source,
        selectedMode: selectedMode,
        isShowingHistory: false,
      );
    } else {
      _cancelRunningModes();
      _navigationStack.add(_navigationSnapshot());
      state = SimilarMediaViewState(
        source: source,
        selectedMode: selectedMode,
        displayFilter: state.displayFilter,
        isHistoryLoading: state.isHistoryLoading,
        history: state.history,
      );
    }
    await _run(
      SimilarMediaQuery(source: source, mode: selectedMode),
      retryFailed: retryFailed,
    );
  }

  Future<void> selectMode(SimilarMediaMode mode) async {
    if (mode == state.selectedMode) {
      return;
    }
    final selectionGeneration = ++_startGeneration;
    _selectionWasTouched = true;
    await _stopRunningExcept(mode);
    if (!mounted || selectionGeneration != _startGeneration) {
      return;
    }
    final wasViewingHistorySnapshot = state
        .modeState(state.selectedMode)
        .isHistorySnapshot;
    state = state.copyWith(selectedMode: mode);
    _rememberMode(mode);
    if (wasViewingHistorySnapshot) {
      return;
    }
    final source = state.source;
    final selectedState = state.modeState(mode);
    final hasHistorySnapshot = state.modes.values.any(
      (modeState) => modeState.isHistorySnapshot,
    );
    if (source != null && selectedState.query == null && !hasHistorySnapshot) {
      unawaited(
        _run(SimilarMediaQuery(source: source, mode: mode), retryFailed: false),
      );
    }
  }

  Future<void> stop() async {
    _startGeneration++;
    if (!mounted) {
      return;
    }
    _cancelRunningModes();
  }

  /// Explicitly retries the current source and selected mode.
  Future<void> retry({SimilarMediaMode? mode}) async {
    final retryGeneration = ++_startGeneration;
    final source = state.source;
    if (source == null) {
      return;
    }
    final selectedMode = mode ?? state.selectedMode;
    _cancelRunningModes();
    if (!mounted || retryGeneration != _startGeneration) {
      return;
    }
    final previousQuery = state.modeState(selectedMode).query;
    await _run(
      (previousQuery ?? SimilarMediaQuery(source: source, mode: selectedMode))
          .copyWith(source: source, mode: selectedMode),
      retryFailed: true,
    );
  }

  /// Picks one source. Selecting multiple files is reported as an issue so a
  /// source is never silently discarded.
  Future<void> pick([SimilarMediaSource? selected]) async {
    if (selected != null) {
      await start(selected);
      return;
    }
    final picker = _filePicker;
    if (picker == null) {
      throw StateError('Similar-media source picking is not configured.');
    }
    final sources = await picker.pickMedia(
      allowedMediaTypes: const <MediaType>{MediaType.image, MediaType.video},
    );
    if (sources.length != 1) {
      if (sources.length > 1) {
        _setModeIssue(
          state.selectedMode,
          const SimilarMediaIssue(
            kind: SimilarMediaIssueKind.sourceUnavailable,
            message: 'Choose one source file for a similar-media search.',
            retryable: false,
          ),
        );
      }
      return;
    }
    await start(SimilarMediaSource(media: sources.single));
  }

  Future<void> drop() async {
    await stop();
    if (!mounted) {
      return;
    }
    _navigationStack.clear();
    state = state.copyWith(clearSource: true, isShowingHistory: false);
  }

  Future<void> history() async {
    final historyGeneration = ++_startGeneration;
    await _loadHistory();
    if (mounted && historyGeneration == _startGeneration) {
      state = state.copyWith(isShowingHistory: true);
    }
  }

  /// Closes the history dialog without changing the active query or work.
  Future<void> closeHistory() async {
    if (!mounted || !state.isShowingHistory) {
      return;
    }
    state = state.copyWith(isShowingHistory: false);
  }

  /// Changes the displayed media type without rerunning the native search.
  Future<void> setDisplayFilter(MediaType? filter) async {
    if (!mounted || state.displayFilter == filter) {
      return;
    }
    state = state.copyWith(
      displayFilter: filter,
      clearDisplayFilter: filter == null,
    );
  }

  /// Opens a saved result snapshot. A retry remains an explicit user action.
  Future<void> openHistory(SimilarMediaHistorySnapshot snapshot) async {
    final historyGeneration = ++_startGeneration;
    await stop();
    if (!mounted ||
        _startGeneration != historyGeneration + 1 ||
        snapshot.profileId != _profileId) {
      return;
    }
    _selectionWasTouched = true;
    _navigationStack.add(_navigationSnapshot());
    final modes = <SimilarMediaMode, SimilarMediaModeState>{
      for (final mode in SimilarMediaMode.values) mode: SimilarMediaModeState(),
    };
    modes[snapshot.query.mode] = SimilarMediaModeState(
      phase: snapshot.isComplete
          ? SimilarMediaModePhase.complete
          : SimilarMediaModePhase.stopped,
      progress: SimilarMediaProgress(
        processed: snapshot.processed,
        total: snapshot.total,
        isComplete: snapshot.isComplete,
        isCancelled: snapshot.isCancelled,
      ),
      matches: snapshot.matches,
      issues: snapshot.issues,
      query: snapshot.query,
      isHistorySnapshot: true,
      runId: ++_nextRunId,
      stableMatchIds: [for (final match in snapshot.matches) match.media.id],
    );
    state = SimilarMediaViewState(
      source: snapshot.query.source,
      selectedMode: snapshot.query.mode,
      displayFilter: state.displayFilter,
      modes: modes,
      history: state.history,
      isHistoryLoading: false,
    );
  }

  Future<void> back() async {
    _startGeneration++;
    _cancelRunningModes();
    _cancellation?.cancel();
    _cancellation = null;
    if (_navigationStack.isNotEmpty && mounted) {
      final previous = _navigationStack.removeLast();
      state = previous.copyWith(history: _mergedHistory(previous.history));
      return;
    }
    if (state.isShowingHistory && mounted) {
      state = state.copyWith(isShowingHistory: false);
    }
  }

  Future<void> _run(
    SimilarMediaQuery query, {
    required bool retryFailed,
  }) async {
    if (!mounted) {
      return;
    }
    final operation = ++_operation;
    final runId = ++_nextRunId;
    _cancellation?.cancel();
    final cancellation = DuplicateScanCancellation();
    _cancellation = cancellation;
    final previous = state.modeState(query.mode);
    // No pruning needed here: the guard is keyed by mode (at most one
    // retained id per mode), so a superseded id is overwritten on
    // finalization. Safe because every finalization of the previous run
    // (cancel/stop paths) runs synchronously before the new runId is
    // allocated, and a stale async completion for the old operation returns
    // early on the operation guard without touching the map; the old runId
    // can never finalize again once replaced.
    _replaceMode(
      query.mode,
      previous.copyWith(
        phase: SimilarMediaModePhase.running,
        progress: const SimilarMediaProgress.initial(),
        matches: const <SimilarMediaMatch>[],
        issues: const <SimilarMediaIssue>[],
        query: query,
        isHistorySnapshot: false,
        runId: runId,
        stableMatchIds: const <String>[],
        sortClosestFirst: false,
      ),
    );
    try {
      final result = await _findSimilarMedia(
        query,
        retryFailed: retryFailed,
        cancellation: cancellation,
        onUpdate: (update) {
          if (!mounted || operation != _operation || cancellation.isCancelled) {
            return;
          }
          final current = state.modeState(query.mode);
          if (current.runId != runId) {
            return;
          }
          // Single deep traversal: one comparison reuses both the canonical
          // matches and the stable-id decision; issues bypass capping when
          // already canonical.
          final matchReuse = _reuseMatchesAndCompare(
            current.matches,
            update.matches,
          );
          final matches = matchReuse.list;
          final reusedIssues = _reuseIssues(current.issues, update.issues);
          final issues = identical(reusedIssues, current.issues)
              ? reusedIssues
              : _capIssues(reusedIssues);
          final stableIds = matchReuse.same
              ? current.stableMatchIds
              : _mergeStableMatchIds(current.stableMatchIds, matches);
          final progress = _sameProgress(current.progress, update.progress)
              ? current.progress
              : update.progress;
          if (identical(matches, current.matches) &&
              identical(issues, current.issues) &&
              identical(stableIds, current.stableMatchIds) &&
              identical(progress, current.progress)) {
            return;
          }
          _replaceMode(
            query.mode,
            SimilarMediaModeState._sharing(
              phase: SimilarMediaModePhase.running,
              progress: progress,
              matches: _canonicalList(current.matches, matches),
              issues: _canonicalList(current.issues, issues),
              query: query,
              isHistorySnapshot: false,
              runId: runId,
              stableMatchIds: _canonicalList(
                current.stableMatchIds,
                stableIds,
              ),
              sortClosestFirst: current.sortClosestFirst,
            ),
          );
        },
      );
      if (!mounted || operation != _operation) {
        return;
      }
      final phase = result.progress.isCancelled || cancellation.isCancelled
          ? SimilarMediaModePhase.stopped
          // An incomplete terminal progress is a failure even without an
          // explicit issue (e.g. a truncated native run): only a fully
          // complete run without an operation error counts as complete.
          : result.hasOperationError || !result.progress.isComplete
          ? SimilarMediaModePhase.failed
          : SimilarMediaModePhase.complete;
      final current = state.modeState(query.mode);
      final matchReuse = _reuseMatchesAndCompare(
        current.matches,
        result.matches,
      );
      final matches = matchReuse.list;
      final reusedIssues = _reuseIssues(current.issues, result.issues);
      final issues = identical(reusedIssues, current.issues)
          ? reusedIssues
          : _capIssues(reusedIssues);
      final stableIds = matchReuse.same
          ? current.stableMatchIds
          : _mergeStableMatchIds(current.stableMatchIds, matches);
      final nextMode = SimilarMediaModeState._sharing(
        phase: phase,
        progress: result.progress,
        matches: _canonicalList(current.matches, matches),
        issues: _canonicalList(current.issues, issues),
        query: result.query,
        isHistorySnapshot: false,
        runId: runId,
        stableMatchIds: _canonicalList(current.stableMatchIds, stableIds),
        sortClosestFirst: current.sortClosestFirst,
      );
      _replaceModeAndSource(query.mode, nextMode, result.query.source);
      if (phase == SimilarMediaModePhase.complete ||
          phase == SimilarMediaModePhase.stopped) {
        final alreadyFinalized = _finalizedRunIds[query.mode] == runId;
        if (!alreadyFinalized) {
          _finalizedRunIds[query.mode] = runId;
          if (_historyEnabled()) {
            unawaited(
              _saveHistory(
                result.query,
                matches,
                issues,
                progress: result.progress,
              ),
            );
          }
        }
      }
    } catch (error) {
      if (!mounted || operation != _operation || cancellation.isCancelled) {
        return;
      }
      final current = state.modeState(query.mode);
      _replaceMode(
        query.mode,
        SimilarMediaModeState._sharing(
          phase: SimilarMediaModePhase.failed,
          progress: SimilarMediaProgress(
            processed: current.progress.processed,
            total: current.progress.total,
            isComplete: false,
            storageWarning: current.progress.storageWarning,
          ),
          // Capped like every other issue list: a full backlog plus the
          // fatal entry must stay at 100 + one recomputed summary.
          issues: _canonicalList(
            current.issues,
            _capIssues(
              List<SimilarMediaIssue>.unmodifiable(
                <SimilarMediaIssue>[
                  ...current.issues,
                  SimilarMediaIssue(
                    kind: SimilarMediaIssueKind.nativeFailure,
                    message: 'Similar-media search failed: $error',
                  ),
                ],
              ),
            ),
          ),
          query: query,
          isHistorySnapshot: false,
          runId: runId,
          stableMatchIds: _canonicalList(
            current.stableMatchIds,
            current.stableMatchIds,
          ),
          sortClosestFirst: current.sortClosestFirst,
          matches: _canonicalList(current.matches, current.matches),
        ),
      );
    } finally {
      if (operation == _operation) {
        _cancellation = null;
      }
    }
  }

  Future<void> _stopRunningExcept(SimilarMediaMode keep) async {
    final running = state.modes.entries
        .where((entry) => entry.key != keep && entry.value.isBusy)
        .map((entry) => entry.key)
        .toList(growable: false);
    if (running.isEmpty) {
      return;
    }
    _operation++;
    _cancellation?.cancel();
    _cancellation = null;
    for (final mode in running) {
      _finalizeRunningMode(mode);
    }
  }

  /// Cancels native work and publishes partial history for every live mode.
  void _cancelRunningModes() {
    final running = state.modes.entries
        .where((entry) => entry.value.isBusy)
        .map((entry) => entry.key)
        .toList(growable: false);
    if (running.isEmpty) {
      return;
    }
    _operation++;
    _cancellation?.cancel();
    _cancellation = null;
    for (final mode in running) {
      _finalizeRunningMode(mode);
    }
  }

  /// Finalizes one running run once, using its latest published state.
  void _finalizeRunningMode(SimilarMediaMode mode) {
    if (!mounted) {
      return;
    }
    final modeState = state.modeState(mode);
    if (!modeState.isBusy || modeState.query == null) {
      return;
    }
    final runId = modeState.runId;
    if (_finalizedRunIds[mode] == runId) {
      return;
    }
    _finalizedRunIds[mode] = runId;
    final stoppedProgress = modeState.progress.copyWith(
      isComplete: false,
      isCancelled: true,
      clearCurrentMedia: true,
    );
    _replaceMode(
      mode,
      modeState.copyWith(
        phase: SimilarMediaModePhase.stopped,
        progress: stoppedProgress,
      ),
    );
    unawaited(
      _saveHistory(
        modeState.query,
        modeState.matches,
        modeState.issues,
        progress: stoppedProgress,
      ),
    );
  }

  /// Enables the explicit closest-first display order for one mode.
  void sortClosestFirst({SimilarMediaMode? mode}) {
    if (!mounted) {
      return;
    }
    final selectedMode = mode ?? state.selectedMode;
    final modeState = state.modeState(selectedMode);
    if (modeState.sortClosestFirst) {
      return;
    }
    _replaceMode(selectedMode, modeState.copyWith(sortClosestFirst: true));
  }

  Future<void> _loadHistory() async {
    try {
      final history = await _repository.loadHistory(_profileId);
      final lastMode = await _loadLastMode(_profileId);
      if (mounted) {
        final mergedHistory = _mergeHistory(history, state.history);
        final nextMode = _selectionWasTouched
            ? state.selectedMode
            : lastMode ?? state.selectedMode;
        final warning = _repository.storageWarning;
        if (warning == null || _hasStorageWarning(warning)) {
          state = state.copyWith(
            history: mergedHistory,
            selectedMode: nextMode,
            isHistoryLoading: false,
          );
        } else {
          final modes =
              <SimilarMediaMode, SimilarMediaModeState>{...state.modes};
          for (final entry in state.modes.entries) {
            modes[entry.key] = entry.value.copyWith(
              progress: entry.value.progress.copyWith(
                storageWarning: warning,
              ),
            );
          }
          state = SimilarMediaViewState._sharing(
            source: state.source,
            selectedMode: nextMode,
            displayFilter: state.displayFilter,
            modes: Map<SimilarMediaMode, SimilarMediaModeState>.unmodifiable(
              modes,
            ),
            history: identical(mergedHistory, state.history)
                ? state.history
                : List<SimilarMediaHistorySnapshot>.unmodifiable(mergedHistory),
            isHistoryLoading: false,
            isShowingHistory: state.isShowingHistory,
          );
        }
      }
    } catch (_) {
      if (mounted) {
        state = state.copyWith(isHistoryLoading: false);
        _setStorageWarning(_repository.storageWarning);
      }
    }
  }

  Future<void> _saveHistory(
    SimilarMediaQuery? query,
    List<SimilarMediaMatch> matches,
    List<SimilarMediaIssue> issues, {
    required SimilarMediaProgress progress,
    bool? historyEnabledOverride,
  }) async {
    if (query == null) {
      return;
    }
    if (!(historyEnabledOverride ?? _historyEnabledOrCached())) {
      return;
    }
    if (query.source.media.cachedAssetId != null) {
      return;
    }
    final snapshot = SimilarMediaHistorySnapshot(
      id: _uuid.v4(),
      profileId: _profileId,
      createdAt: DateTime.now(),
      query: query,
      matches: matches,
      issues: issues,
      processed: progress.processed,
      total: progress.total,
      isComplete: progress.isComplete,
      isCancelled: progress.isCancelled,
    );
    _publishHistorySnapshot(snapshot);
    try {
      await _repository.saveHistory(snapshot, limit: _historyLimit);
      if (!mounted) {
        return;
      }
      _setStorageWarning(_repository.storageWarning);
    } catch (_) {
      // A history outage does not invalidate the completed search.
      if (mounted) {
        _setStorageWarning(_repository.storageWarning);
      }
    }
  }

  /// Reads the injected history-enabled flag, caching the last successful
  /// observation for dispose-time use. A ref-backed closure asserts in debug
  /// once a watched dependency changed (verified: both before and after
  /// super.dispose()), so dispose resolves through here and falls back to the
  /// cached value instead of losing the partial save to a zone error.
  bool _historyEnabledOrCached() {
    try {
      final enabled = _historyEnabled();
      _lastHistoryEnabled = enabled;
      return enabled;
    } catch (_) {
      return _lastHistoryEnabled;
    }
  }

  void _publishHistorySnapshot(SimilarMediaHistorySnapshot snapshot) {    if (!mounted) {
      return;
    }
    state = state.copyWith(
      history: _mergeHistory(<SimilarMediaHistorySnapshot>[
        snapshot,
      ], state.history),
    );
  }

  void _replaceMode(SimilarMediaMode mode, SimilarMediaModeState value) {
    if (!mounted) {
      return;
    }
    if (identical(state.modes[mode], value)) {
      return;
    }
    final modes = <SimilarMediaMode, SimilarMediaModeState>{...state.modes};
    modes[mode] = value;
    // Private sharing: [modes] is a freshly owned mutable copy, so a single
    // unmodifiable wrap suffices; bypassing copyWith avoids its second copy.
    // Canonical [history] and scalar fields are shared by identity.
    state = SimilarMediaViewState._sharing(
      source: state.source,
      selectedMode: state.selectedMode,
      displayFilter: state.displayFilter,
      modes: Map<SimilarMediaMode, SimilarMediaModeState>.unmodifiable(modes),
      history: state.history,
      isHistoryLoading: state.isHistoryLoading,
      isShowingHistory: state.isShowingHistory,
    );
  }

  void _replaceModeAndSource(
    SimilarMediaMode mode,
    SimilarMediaModeState value,
    SimilarMediaSource source,
  ) {
    if (!mounted) {
      return;
    }
    final modes = <SimilarMediaMode, SimilarMediaModeState>{...state.modes};
    modes[mode] = value;
    Map<SimilarMediaMode, SimilarMediaModeState> nextModes;
    if (_sameModes(modes, state.modes)) {
      nextModes = state.modes;
    } else {
      nextModes = Map<SimilarMediaMode, SimilarMediaModeState>.unmodifiable(
        modes,
      );
    }
    state = SimilarMediaViewState._sharing(
      source: source,
      selectedMode: state.selectedMode,
      displayFilter: state.displayFilter,
      modes: nextModes,
      history: state.history,
      isHistoryLoading: state.isHistoryLoading,
      isShowingHistory: state.isShowingHistory,
    );
  }

  bool _sameModes(
    Map<SimilarMediaMode, SimilarMediaModeState> first,
    Map<SimilarMediaMode, SimilarMediaModeState> second,
  ) {
    if (identical(first, second)) {
      return true;
    }
    if (first.length != second.length) {
      return false;
    }
    for (final entry in first.entries) {
      if (!identical(entry.value, second[entry.key])) {
        return false;
      }
    }
    return true;
  }

  /// Canonical-list boundary for SimilarMediaModeState._sharing: reuses the
  /// previously published instance by identity (zero-alloc on unchanged
  /// ticks) and takes ownership of anything else with exactly one
  /// unmodifiable copy, so publicly reachable matches/issues/stable ids are
  /// always canonical even where the issue-cap fast paths hand back their
  /// input directly.
  List<T> _canonicalList<T>(List<T> current, List<T> next) {
    if (identical(next, current)) {
      return current;
    }
    return List<T>.unmodifiable(next);
  }

  /// Compares once and returns the canonical list with the outcome, so hot
  /// paths reuse the first deep traversal for both state and stable ids.
  ({List<SimilarMediaMatch> list, bool same}) _reuseMatchesAndCompare(
    List<SimilarMediaMatch> previous,
    List<SimilarMediaMatch> next,
  ) {
    if (_sameMatchList(previous, next)) {
      return (list: previous, same: true);
    }
    return (
      list: List<SimilarMediaMatch>.unmodifiable(next),
      same: false
    );
  }

  List<SimilarMediaIssue> _reuseIssues(
    List<SimilarMediaIssue> previous,
    List<SimilarMediaIssue> next,
  ) {
    if (_sameIssueList(previous, next)) {
      return previous;
    }
    return List<SimilarMediaIssue>.unmodifiable(next);
  }

  /// Defensive bound mirroring the repository cap for foreign/legacy result
  /// lists: at most [maxRetainedViewModelIssues] genuine issues plus one
  /// summary carrying the exact omitted count (non-null mediaId so the note
  /// never reads as an operation issue). No-op for already-bounded
  /// repository output.
  ///
  /// Capping prioritizes operation issues (null mediaId — e.g. the terminal
  /// fatal 'Similar-media search failed: ...') and the newest entry: only the
  /// oldest non-operation entries are truncated. A prior summary's omitted
  /// count is parsed back out and carried forward instead of recounting the
  /// summary itself as one failure.
  static const int maxRetainedViewModelIssues = 100;

  /// Marker mediaId identifying a retention note; never an operation issue.
  static const String omittedIssuesSummaryId = 'omitted-issues-summary';

  static final RegExp _omittedCountPattern =
      RegExp(r'^(\d+) additional candidate issues omitted');

  static bool _isOmittedSummary(SimilarMediaIssue issue) =>
      issue.mediaId == omittedIssuesSummaryId;

  static int _parsedOmittedCount(SimilarMediaIssue summary) {
    final match = _omittedCountPattern.firstMatch(summary.message);
    if (match == null) {
      return 0;
    }
    return int.tryParse(match.group(1)!) ?? 0;
  }

  static SimilarMediaIssue _omittedSummary(int omitted, int total) {
    return SimilarMediaIssue(
      kind: SimilarMediaIssueKind.nativeFailure,
      message:
          '$omitted additional candidate issues omitted '
          '(showing first $maxRetainedViewModelIssues of $total total failures).',
      mediaId: omittedIssuesSummaryId,
      retryable: false,
    );
  }

  List<SimilarMediaIssue> _capIssues(List<SimilarMediaIssue> issues) {
    if (issues.length <= maxRetainedViewModelIssues + 1 &&
        !issues.any(_isOmittedSummary)) {
      return issues;
    }
    // Allocation-free validation of the already-capped canonical form: count
    // without building the genuine list. Only a non-canonical or over-cap
    // list falls through to the allocating rebuild below.
    var genuineCount = 0;
    var carriedOmitted = 0;
    var summaryCount = 0;
    for (final issue in issues) {
      if (_isOmittedSummary(issue)) {
        carriedOmitted += _parsedOmittedCount(issue);
        summaryCount++;
      } else {
        genuineCount++;
      }
    }
    final total = genuineCount + carriedOmitted;
    if (genuineCount <= maxRetainedViewModelIssues) {
      if (carriedOmitted == 0) {
        return issues;
      }
      if (summaryCount == 1 &&
          issues.length == genuineCount + 1 &&
          _isOmittedSummary(issues.last) &&
          _parsedOmittedCount(issues.last) == carriedOmitted) {
        return issues;
      }
      final List<SimilarMediaIssue> genuine = <SimilarMediaIssue>[
        for (final issue in issues)
          if (!_isOmittedSummary(issue)) issue,
      ];
      return List<SimilarMediaIssue>.unmodifiable(<SimilarMediaIssue>[
        ...genuine,
        _omittedSummary(carriedOmitted, total),
      ]);
    }
    // Over cap: always retain the newest entry plus operation issues,
    // truncating the oldest non-operation entries instead.
    final List<SimilarMediaIssue> genuine = <SimilarMediaIssue>[
      for (final issue in issues)
        if (!_isOmittedSummary(issue)) issue,
    ];
    final keepIndices = <int>{genuine.length - 1};
    for (var index = 0; index < genuine.length - 1; index++) {
      if (keepIndices.length >= maxRetainedViewModelIssues) {
        break;
      }
      if (genuine[index].isOperationIssue) {
        keepIndices.add(index);
      }
    }
    for (var index = 0; index < genuine.length - 1; index++) {
      if (keepIndices.length >= maxRetainedViewModelIssues) {
        break;
      }
      if (!genuine[index].isOperationIssue) {
        keepIndices.add(index);
      }
    }
    final ordered = keepIndices.toList()..sort();
    final omitted = total - ordered.length;
    return List<SimilarMediaIssue>.unmodifiable(<SimilarMediaIssue>[
      for (final index in ordered) genuine[index],
      _omittedSummary(omitted, total),
    ]);
  }

  // Equality covers the fields the search pipeline can mutate or the
  // results display consumes (identity, ranking, path/name, size/mtime, type,
  // timestamps, shared subjects). media.tagIds, media.directoryId and
  // media.bookmarkData are intentionally excluded: they are constant within a
  // run (the pipeline only refreshes size/lastModified, bookmarkData is
  // derived from the path, tags/directory are unconsumed by the display), so
  // comparing them would only churn state identity. Revisit this exclusion if
  // the pipeline starts mutating those fields or the display consumes them.
  bool _sameMatchList(
    List<SimilarMediaMatch> first,
    List<SimilarMediaMatch> second,
  ) {
    if (identical(first, second)) {
      return true;
    }
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index++) {
      final a = first[index];
      final b = second[index];
      if (identical(a, b)) {
        continue;
      }
      if (a.media.id != b.media.id ||
          a.distance != b.distance ||
          a.score != b.score ||
          a.media.path != b.media.path ||
          a.media.name != b.media.name ||
          a.media.size != b.media.size ||
          a.media.lastModified != b.media.lastModified ||
          a.media.type != b.media.type ||
          a.sourceTimestampMs != b.sourceTimestampMs ||
          a.candidateTimestampMs != b.candidateTimestampMs ||
          a.sourceDurationMs != b.sourceDurationMs ||
          a.candidateDurationMs != b.candidateDurationMs ||
          !_sameStringList(a.sharedSubjects, b.sharedSubjects)) {
        return false;
      }
    }
    return true;
  }

  bool _sameStringList(List<String> first, List<String> second) {
    if (identical(first, second)) {
      return true;
    }
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) {
        return false;
      }
    }
    return true;
  }

  bool _sameIssueList(
    List<SimilarMediaIssue> first,
    List<SimilarMediaIssue> second,
  ) {
    if (identical(first, second)) {
      return true;
    }
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index++) {
      final a = first[index];
      final b = second[index];
      if (identical(a, b)) {
        continue;
      }
      if (a.kind != b.kind ||
          a.message != b.message ||
          a.mediaId != b.mediaId ||
          a.mediaPath != b.mediaPath ||
          a.stage != b.stage ||
          a.nativeErrorDomain != b.nativeErrorDomain ||
          a.nativeErrorCode != b.nativeErrorCode ||
          a.diagnosticDetails != b.diagnosticDetails ||
          a.createdAt != b.createdAt ||
          a.wasPreviouslySuppressed != b.wasPreviouslySuppressed ||
          a.isNew != b.isNew ||
          a.retryable != b.retryable) {
        return false;
      }
    }
    return true;
  }

  bool _sameProgress(SimilarMediaProgress first, SimilarMediaProgress second) {
    return first.processed == second.processed &&
        first.total == second.total &&
        first.currentMediaId == second.currentMediaId &&
        first.currentMediaName == second.currentMediaName &&
        first.currentMediaPath == second.currentMediaPath &&
        first.isComplete == second.isComplete &&
        first.isCancelled == second.isCancelled &&
        first.storageWarning == second.storageWarning;
  }

  List<String> _mergeStableMatchIds(
    List<String> previousIds,
    List<SimilarMediaMatch> matches,
  ) {
    if (matches.isEmpty) {
      return previousIds.isEmpty ? previousIds : const <String>[];
    }
    if (previousIds.length == matches.length) {
      var sameOrder = true;
      for (var index = 0; index < matches.length; index++) {
        if (previousIds[index] != matches[index].media.id) {
          sameOrder = false;
          break;
        }
      }
      if (sameOrder) {
        return previousIds;
      }
    }
    final currentIds = <String>{for (final match in matches) match.media.id};
    if (currentIds.length == previousIds.length &&
        previousIds.every(currentIds.contains)) {
      return previousIds;
    }
    final seen = <String>{};
    final ordered = <String>[];
    for (final id in previousIds) {
      if (currentIds.contains(id) && seen.add(id)) {
        ordered.add(id);
      }
    }
    for (final match in matches) {
      if (seen.add(match.media.id)) {
        ordered.add(match.media.id);
      }
    }
    if (ordered.length == previousIds.length) {
      var equal = true;
      for (var index = 0; index < ordered.length; index++) {
        if (ordered[index] != previousIds[index]) {
          equal = false;
          break;
        }
      }
      if (equal) {
        return previousIds;
      }
    }
    return List<String>.unmodifiable(ordered);
  }

  void _setStorageWarning(String? warning) {
    if (!mounted || warning == null || _hasStorageWarning(warning)) {
      return;
    }
    final modes = <SimilarMediaMode, SimilarMediaModeState>{};
    for (final entry in state.modes.entries) {
      if (entry.value.progress.storageWarning == warning) {
        modes[entry.key] = entry.value;
      } else {
        modes[entry.key] = entry.value.copyWith(
          progress: entry.value.progress.copyWith(storageWarning: warning),
        );
      }
    }
    state = state.copyWith(modes: modes);
  }

  bool _hasStorageWarning(String warning) {
    for (final modeState in state.modes.values) {
      if (modeState.progress.storageWarning != warning) {
        return false;
      }
    }
    return true;
  }

  void _rememberMode(SimilarMediaMode mode) {
    unawaited(_saveLastModeSafely(mode));
  }

  Future<void> _saveLastModeSafely(SimilarMediaMode mode) async {
    try {
      await _saveLastMode(_profileId, mode);
    } catch (_) {
      // A preference persistence outage must not interrupt a search.
    }
    if (mounted) {
      _setStorageWarning(_repository.storageWarning);
    }
  }

  SimilarMediaViewState _navigationSnapshot() {
    final selectedMode = state.selectedMode;
    final selectedState = state.modeState(selectedMode);
    if (!selectedState.isBusy) {
      return state.copyWith(isShowingHistory: false);
    }
    final modes = <SimilarMediaMode, SimilarMediaModeState>{...state.modes};
    modes[selectedMode] = selectedState.copyWith(
      phase: SimilarMediaModePhase.stopped,
      progress: selectedState.progress.copyWith(isCancelled: true),
    );
    return state.copyWith(modes: modes, isShowingHistory: false);
  }

  List<SimilarMediaHistorySnapshot> _mergeHistory(
    List<SimilarMediaHistorySnapshot> first,
    List<SimilarMediaHistorySnapshot> second,
  ) {
    if (first.isEmpty) {
      return second;
    }
    if (second.isEmpty && first.length <= _historyLimit) {
      var sorted = true;
      for (var index = 1; index < first.length; index++) {
        if (first[index - 1].createdAt.isBefore(first[index].createdAt)) {
          sorted = false;
          break;
        }
      }
      if (sorted) {
        return List<SimilarMediaHistorySnapshot>.unmodifiable(first);
      }
    }
    final merged = <String, SimilarMediaHistorySnapshot>{
      for (final snapshot in first) snapshot.id: snapshot,
      for (final snapshot in second) snapshot.id: snapshot,
    }.values.toList(growable: false);
    merged.sort((first, second) => second.createdAt.compareTo(first.createdAt));
    final limited = merged.take(_historyLimit).toList(growable: false);
    if (_sameHistoryIds(limited, second)) {
      return second;
    }
    if (_sameHistoryIds(limited, first)) {
      return List<SimilarMediaHistorySnapshot>.unmodifiable(limited);
    }
    return List<SimilarMediaHistorySnapshot>.unmodifiable(limited);
  }

  bool _sameHistoryIds(
    List<SimilarMediaHistorySnapshot> first,
    List<SimilarMediaHistorySnapshot> second,
  ) {
    if (identical(first, second)) {
      return true;
    }
    if (first.length != second.length) {
      return false;
    }
    for (var index = 0; index < first.length; index++) {
      if (first[index].id != second[index].id) {
        return false;
      }
    }
    return true;
  }

  List<SimilarMediaHistorySnapshot> _mergedHistory(
    List<SimilarMediaHistorySnapshot> previous,
  ) {
    return _mergeHistory(previous, state.history);
  }

  void _setModeIssue(
    SimilarMediaMode mode,
    SimilarMediaIssue issue, {
    SimilarMediaSource? source,
  }) {
    if (!mounted) {
      return;
    }
    final modeState = state.modeState(mode);
    _replaceMode(
      mode,
      SimilarMediaModeState._sharing(
        phase: SimilarMediaModePhase.failed,
        progress: modeState.progress,
        matches: _canonicalList(modeState.matches, modeState.matches),
        // Capped like every other issue list so repeated source-unavailable
        // or pick errors cannot grow the resident state unboundedly.
        issues: _canonicalList(
          modeState.issues,
          _capIssues(
            List<SimilarMediaIssue>.unmodifiable(
              <SimilarMediaIssue>[...modeState.issues, issue],
            ),
          ),
        ),
        query: modeState.query,
        isHistorySnapshot: modeState.isHistorySnapshot,
        runId: modeState.runId,
        stableMatchIds: _canonicalList(
          modeState.stableMatchIds,
          modeState.stableMatchIds,
        ),
        sortClosestFirst: modeState.sortClosestFirst,
      ),
    );
    if (source != null) {
      state = state.copyWith(source: source);
    }
  }

  bool _sameSource(SimilarMediaSource? first, SimilarMediaSource second) {
    return first?.path == second.path &&
        first?.timestampMs == second.timestampMs &&
        first?.media.mediaType == second.media.mediaType &&
        first?.media.size == second.media.size &&
        first?.media.lastModified == second.media.lastModified;
  }

  @override
  void dispose() {
    // A profile switch disposes this VM mid-search; persist each busy run's
    // latest published matches/issues once through the app-scoped history
    // store (which outlives the VM) instead of dropping them. State emission
    // is intentionally skipped: super.dispose() follows immediately, and the
    // post-dispose _saveHistory persists without emitting (its state publish
    // is a no-op once unmounted). The existing _finalizedRunIds guard keeps
    // the save exactly-once against the stale in-flight completion.
    //
    // The history-enabled decision is resolved while still mounted and passed
    // into the pending saves, so no ref-backed callback runs after disposal:
    // on profile switch Riverpod has already marked the dependency changed,
    // so a post-dispose ref.read asserts in debug and the partial run is lost
    // to an unhandled zone error. The cached fallback additionally tolerates
    // the same assert when the read itself runs during a dependency-change
    // dispose (verified), keeping the save exactly-once with no zone error.
    final historyEnabled = _historyEnabledOrCached();
    final pendingSaves = <_PendingDisposeSave>[];
    for (final mode in SimilarMediaMode.values) {
      final modeState = state.modes[mode];
      if (modeState == null || !modeState.isBusy || modeState.query == null) {
        continue;
      }
      if (_finalizedRunIds[mode] == modeState.runId) {
        continue;
      }
      _finalizedRunIds[mode] = modeState.runId;
      pendingSaves.add(
        _PendingDisposeSave(
          query: modeState.query!,
          matches: modeState.matches,
          issues: modeState.issues,
          progress: modeState.progress.copyWith(
            isComplete: false,
            isCancelled: true,
            clearCurrentMedia: true,
          ),
        ),
      );
    }
    _startGeneration++;
    _operation++;
    _cancellation?.cancel();
    _cancellation = null;
    super.dispose();
    for (final save in pendingSaves) {
      unawaited(
        _saveHistory(
          save.query,
          save.matches,
          save.issues,
          progress: save.progress,
          historyEnabledOverride: historyEnabled,
        ),
      );
    }
  }
}

class _PendingDisposeSave {
  const _PendingDisposeSave({
    required this.query,
    required this.matches,
    required this.issues,
    required this.progress,
  });

  final SimilarMediaQuery query;
  final List<SimilarMediaMatch> matches;
  final List<SimilarMediaIssue> issues;
  final SimilarMediaProgress progress;
}
