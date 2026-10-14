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
    return SimilarMediaModeState(
      phase: phase ?? this.phase,
      progress: progress ?? this.progress,
      matches: matches ?? this.matches,
      issues: issues ?? this.issues,
      query: clearQuery ? null : query ?? this.query,
      isHistorySnapshot: isHistorySnapshot ?? this.isHistorySnapshot,
      runId: runId ?? this.runId,
      stableMatchIds: stableMatchIds ?? this.stableMatchIds,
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
    return SimilarMediaViewState(
      source: clearSource ? null : source ?? this.source,
      selectedMode: selectedMode ?? this.selectedMode,
      displayFilter: clearDisplayFilter
          ? null
          : displayFilter ?? this.displayFilter,
      modes: modes ?? this.modes,
      history: history ?? this.history,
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
    _initialization = _loadHistory();
    unawaited(_initialization);
  }

  final String _profileId;
  final FindSimilarMediaUseCase _findSimilarMedia;
  final SimilarMediaRepository _repository;
  final MediaLookupFilePicker? _filePicker;
  final bool Function() _historyEnabled;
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
  final Set<int> _finalizedRunIds = <int>{};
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
          final previous = state.modeState(query.mode);
          _replaceMode(
            query.mode,
            SimilarMediaModeState(
              phase: SimilarMediaModePhase.running,
              progress: update.progress,
              matches: update.matches,
              issues: update.issues,
              query: query,
              isHistorySnapshot: false,
              runId: runId,
              stableMatchIds: _mergeStableMatchIds(
                previous.stableMatchIds,
                update.matches,
              ),
              sortClosestFirst: previous.sortClosestFirst,
            ),
          );
        },
      );
      if (!mounted || operation != _operation) {
        return;
      }
      final phase = result.progress.isCancelled || cancellation.isCancelled
          ? SimilarMediaModePhase.stopped
          : result.hasOperationError
          ? SimilarMediaModePhase.failed
          : SimilarMediaModePhase.complete;
      final previous = state.modeState(query.mode);
      _replaceMode(
        query.mode,
        SimilarMediaModeState(
          phase: phase,
          progress: result.progress,
          matches: result.matches,
          issues: result.issues,
          query: result.query,
          isHistorySnapshot: false,
          runId: runId,
          stableMatchIds: _mergeStableMatchIds(
            previous.stableMatchIds,
            result.matches,
          ),
          sortClosestFirst: previous.sortClosestFirst,
        ),
      );
      state = state.copyWith(source: result.query.source);
      if (phase == SimilarMediaModePhase.complete ||
          phase == SimilarMediaModePhase.stopped) {
        _finalizedRunIds.add(runId);
        if (_historyEnabled()) {
          unawaited(
            _saveHistory(
              result.query,
              result.matches,
              result.issues,
              progress: result.progress,
            ),
          );
        }
      }
    } catch (error) {
      if (!mounted || operation != _operation || cancellation.isCancelled) {
        return;
      }
      final previous = state.modeState(query.mode);
      _replaceMode(
        query.mode,
        SimilarMediaModeState(
          phase: SimilarMediaModePhase.failed,
          progress: const SimilarMediaProgress(
            processed: 0,
            total: 0,
            isComplete: true,
          ),
          issues: <SimilarMediaIssue>[
            SimilarMediaIssue(
              kind: SimilarMediaIssueKind.nativeFailure,
              message: 'Similar-media search failed: $error',
            ),
          ],
          query: query,
          runId: runId,
          stableMatchIds: previous.stableMatchIds,
          sortClosestFirst: previous.sortClosestFirst,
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
    if (!_finalizedRunIds.add(runId)) {
      return;
    }
    final stoppedProgress = modeState.progress.copyWith(
      isComplete: false,
      isCancelled: true,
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
        state = state.copyWith(
          history: _mergeHistory(history, state.history),
          selectedMode: _selectionWasTouched
              ? state.selectedMode
              : lastMode ?? state.selectedMode,
          isHistoryLoading: false,
        );
        _setStorageWarning(_repository.storageWarning);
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
  }) async {
    if (query == null) {
      return;
    }
    if (!_historyEnabled()) {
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

  void _publishHistorySnapshot(SimilarMediaHistorySnapshot snapshot) {
    if (!mounted) {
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
    final modes = <SimilarMediaMode, SimilarMediaModeState>{...state.modes};
    modes[mode] = value;
    state = state.copyWith(modes: modes);
  }

  List<String> _mergeStableMatchIds(
    List<String> previousIds,
    List<SimilarMediaMatch> matches,
  ) {
    final currentIds = <String>{for (final match in matches) match.media.id};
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
    return List<String>.unmodifiable(ordered);
  }

  void _setStorageWarning(String? warning) {
    if (!mounted || warning == null) {
      return;
    }
    final modes = <SimilarMediaMode, SimilarMediaModeState>{
      for (final entry in state.modes.entries)
        entry.key: entry.value.copyWith(
          progress: entry.value.progress.copyWith(storageWarning: warning),
        ),
    };
    state = state.copyWith(modes: modes);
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
    final merged = <String, SimilarMediaHistorySnapshot>{
      for (final snapshot in first) snapshot.id: snapshot,
      for (final snapshot in second) snapshot.id: snapshot,
    }.values.toList(growable: false);
    merged.sort((first, second) => second.createdAt.compareTo(first.createdAt));
    return merged.take(_historyLimit).toList(growable: false);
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
      SimilarMediaModeState(
        phase: SimilarMediaModePhase.failed,
        progress: modeState.progress,
        matches: modeState.matches,
        issues: <SimilarMediaIssue>[...modeState.issues, issue],
        query: modeState.query,
        stableMatchIds: modeState.stableMatchIds,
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
    _startGeneration++;
    _operation++;
    _cancellation?.cancel();
    _cancellation = null;
    super.dispose();
  }
}
