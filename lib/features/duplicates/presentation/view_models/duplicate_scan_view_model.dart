import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/duplicate_providers.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../domain/entities/duplicate_group.dart';
import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/duplicate_sensitivity.dart';
import '../../domain/entities/keeper_strategy.dart';
import '../../domain/use_cases/dismiss_duplicate_group_use_case.dart';
import '../../domain/use_cases/load_duplicate_groups_use_case.dart';
import '../../domain/use_cases/scan_for_duplicates_use_case.dart';

/// The screen's state machine.
sealed class DuplicateScanState {
  const DuplicateScanState();
}

/// Reading already-cached results on entry, before any user action.
class DuplicateLoading extends DuplicateScanState {
  const DuplicateLoading();
}

/// The hashing pass is running.
class DuplicateScanning extends DuplicateScanState {
  const DuplicateScanning(
    this.progress, {
    this.groups = const <DuplicateGroup>[],
    this.selection = const <String, Set<String>>{},
    this.sensitivity = DuplicateSensitivity.balanced,
    this.keeperStrategy = KeeperStrategy.highestResolution,
    this.snapshotWarning,
  });

  final DuplicateScanProgress progress;

  /// Groups built from hashes persisted so far. They may merge as the scan
  /// discovers more media and are therefore read-only until the scan stops.
  final List<DuplicateGroup> groups;
  final Map<String, Set<String>> selection;
  final DuplicateSensitivity sensitivity;
  final KeeperStrategy keeperStrategy;

  /// A non-terminal warning from a provisional regroup attempt.
  final String? snapshotWarning;
}

/// Duplicate groups to review.
class DuplicateResults extends DuplicateScanState {
  const DuplicateResults({
    required this.groups,
    required this.selection,
    required this.sensitivity,
    required this.keeperStrategy,
    this.partialResults = false,
  });

  final List<DuplicateGroup> groups;

  /// group signature -> media ids checked for deletion.
  final Map<String, Set<String>> selection;

  final DuplicateSensitivity sensitivity;
  final KeeperStrategy keeperStrategy;

  /// Whether the last scan was incomplete or omitted failed files.
  final bool partialResults;

  DuplicateResults copyWith({
    List<DuplicateGroup>? groups,
    Map<String, Set<String>>? selection,
    DuplicateSensitivity? sensitivity,
    KeeperStrategy? keeperStrategy,
    bool? partialResults,
  }) {
    return DuplicateResults(
      groups: groups ?? this.groups,
      selection: selection ?? this.selection,
      sensitivity: sensitivity ?? this.sensitivity,
      keeperStrategy: keeperStrategy ?? this.keeperStrategy,
      partialResults: partialResults ?? this.partialResults,
    );
  }
}

/// No groups. [hasScanned] distinguishes "nothing found" from "not scanned yet".
class DuplicateEmpty extends DuplicateScanState {
  const DuplicateEmpty({required this.hasScanned});

  final bool hasScanned;
}

class DuplicateScanError extends DuplicateScanState {
  const DuplicateScanError(this.message);

  final String message;
}

/// Drives the Duplicate Management screen: runs the hashing pass, clusters the
/// results, and holds the per-group keeper/deletion choices.
class DuplicateScanViewModel extends StateNotifier<DuplicateScanState> {
  DuplicateScanViewModel({
    required ScanForDuplicatesUseCase scanUseCase,
    required LoadDuplicateGroupsUseCase loadUseCase,
    required DismissDuplicateGroupUseCase dismissUseCase,
  }) : _scanUseCase = scanUseCase,
       _loadUseCase = loadUseCase,
       _dismissUseCase = dismissUseCase,
       super(const DuplicateLoading()) {
    // Show anything already in the cache without forcing a scan first.
    unawaited(_loadGroups());
  }

  final ScanForDuplicatesUseCase _scanUseCase;
  final LoadDuplicateGroupsUseCase _loadUseCase;
  final DismissDuplicateGroupUseCase _dismissUseCase;

  DuplicateSensitivity _sensitivity = DuplicateSensitivity.balanced;
  KeeperStrategy _keeperStrategy = KeeperStrategy.highestResolution;
  bool _hasScanned = false;
  // Persisted duplicate groups do not record scan coverage. Do not imply that
  // an unknown cached snapshot represents a complete library scan.
  bool _partialResults = true;
  DuplicateScanCancellation? _cancellation;
  Timer? _groupLoadTimer;
  Future<void>? _groupLoadTask;
  bool _groupLoadRequested = false;
  int _operationGeneration = 0;
  bool _scanActive = false;
  String? _snapshotWarning;
  List<DuplicateGroup> _provisionalGroups = const <DuplicateGroup>[];
  Map<String, Set<String>> _provisionalSelection =
      const <String, Set<String>>{};

  DuplicateSensitivity get sensitivity => _sensitivity;
  KeeperStrategy get keeperStrategy => _keeperStrategy;

  /// Runs the hashing pass, then clusters. Cancellable via [cancelScan].
  Future<void> scan() async {
    final generation = ++_operationGeneration;
    _cancellation?.cancel();
    _cancellation = DuplicateScanCancellation();
    _scanActive = true;
    _partialResults = true;
    _snapshotWarning = null;
    final current = state;
    if (current is DuplicateResults) {
      _provisionalGroups = current.groups;
      _provisionalSelection = current.selection;
    } else if (current is DuplicateScanning) {
      _provisionalGroups = current.groups;
      _provisionalSelection = current.selection;
    } else {
      _provisionalGroups = const <DuplicateGroup>[];
      _provisionalSelection = const <String, Set<String>>{};
    }
    _groupLoadTimer?.cancel();
    _groupLoadTimer = null;
    _groupLoadRequested = false;
    // An older regroup cannot be cancelled, but it must not block snapshots
    // for this generation. Its completion is identity-checked below.
    _groupLoadTask = null;
    state = DuplicateScanning(
      DuplicateScanProgress.initial(),
      groups: _provisionalGroups,
      selection: _provisionalSelection,
      sensitivity: _sensitivity,
      keeperStrategy: _keeperStrategy,
      snapshotWarning: _snapshotWarning,
    );
    try {
      await for (final progress in _scanUseCase(
        cancellation: _cancellation,
        incremental: true,
      )) {
        if (!mounted || generation != _operationGeneration) return;
        _partialResults =
            !progress.isComplete || progress.isCancelled || progress.failed > 0;
        state = DuplicateScanning(
          progress,
          groups: _provisionalGroups,
          selection: _provisionalSelection,
          sensitivity: _sensitivity,
          keeperStrategy: _keeperStrategy,
          snapshotWarning: _snapshotWarning,
        );
        _scheduleGroupLoad(generation);
      }
    } catch (error) {
      if (!mounted || generation != _operationGeneration) return;
      _scanActive = false;
      _operationGeneration++;
      _groupLoadTimer?.cancel();
      _groupLoadTimer = null;
      _groupLoadRequested = false;
      state = DuplicateScanError('Failed to scan library: $error');
      return;
    }
    if (!mounted || generation != _operationGeneration) return;
    _groupLoadTimer?.cancel();
    _groupLoadTimer = null;
    _groupLoadRequested = false;
    // Cluster whatever was hashed — a cancelled run still banks partial work.
    if (_cancellation?.isCancelled ?? false) {
      _partialResults = true;
    }
    final runningLoad = _groupLoadTask;
    if (runningLoad != null) {
      await runningLoad;
    }
    if (!mounted || generation != _operationGeneration) return;
    await _loadGroups(markScanned: true, generation: generation);
    if (!mounted || generation != _operationGeneration) return;
    _scanActive = false;
  }

  void cancelScan() => _cancellation?.cancel();

  Future<void> setSensitivity(DuplicateSensitivity value) async {
    if (_scanActive || value == _sensitivity) return;
    _sensitivity = value;
    final generation = ++_operationGeneration;
    await _loadGroups(generation: generation);
  }

  Future<void> setKeeperStrategy(KeeperStrategy value) async {
    if (_scanActive || value == _keeperStrategy) return;
    _keeperStrategy = value;
    final generation = ++_operationGeneration;
    await _loadGroups(generation: generation);
  }

  void _scheduleGroupLoad(int generation) {
    if (!mounted || !_scanActive || generation != _operationGeneration) return;
    _groupLoadRequested = true;
    if (_groupLoadTask != null || _groupLoadTimer != null) return;
    // Coalescing keeps a fast cache-reuse scan from starting a full regroup for
    // every item while still making a first group visible during slow scans.
    _groupLoadTimer = Timer(const Duration(milliseconds: 80), () {
      _groupLoadTimer = null;
      unawaited(_runScheduledGroupLoad(generation));
    });
  }

  Future<void> _runScheduledGroupLoad(int generation) async {
    if (!mounted || !_scanActive || generation != _operationGeneration) return;
    _groupLoadRequested = false;
    final task = _loadGroups(generation: generation);
    _groupLoadTask = task;
    try {
      await task;
    } finally {
      if (identical(_groupLoadTask, task)) {
        _groupLoadTask = null;
      }
    }
    if (_groupLoadRequested && mounted && _scanActive) {
      _scheduleGroupLoad(generation);
    }
  }

  Future<void> _loadGroups({bool markScanned = false, int? generation}) async {
    final requestedGeneration = generation ?? _operationGeneration;
    try {
      final groups = await _loadUseCase(
        sensitivity: _sensitivity,
        keeperStrategy: _keeperStrategy,
      );
      if (!mounted || requestedGeneration != _operationGeneration) return;
      _hasScanned = _hasScanned || markScanned;
      if (_scanActive && !markScanned) {
        _provisionalGroups = groups;
        _provisionalSelection = _defaultSelection(groups);
        _snapshotWarning = null;
        final progress = state is DuplicateScanning
            ? (state as DuplicateScanning).progress
            : const DuplicateScanProgress.initial();
        state = DuplicateScanning(
          progress,
          groups: _provisionalGroups,
          selection: _provisionalSelection,
          sensitivity: _sensitivity,
          keeperStrategy: _keeperStrategy,
          snapshotWarning: _snapshotWarning,
        );
        return;
      }
      if (groups.isEmpty) {
        state = DuplicateEmpty(hasScanned: _hasScanned);
        return;
      }
      state = DuplicateResults(
        groups: groups,
        selection: _defaultSelection(groups),
        sensitivity: _sensitivity,
        keeperStrategy: _keeperStrategy,
        partialResults: _partialResults,
      );
    } catch (error) {
      if (!mounted || requestedGeneration != _operationGeneration) return;
      if (_scanActive && !markScanned) {
        _snapshotWarning =
            'Refreshing groups is temporarily delayed; scan continues.';
        final progress = state is DuplicateScanning
            ? (state as DuplicateScanning).progress
            : const DuplicateScanProgress.initial();
        state = DuplicateScanning(
          progress,
          groups: _provisionalGroups,
          selection: _provisionalSelection,
          sensitivity: _sensitivity,
          keeperStrategy: _keeperStrategy,
          snapshotWarning: _snapshotWarning,
        );
        return;
      }
      state = DuplicateScanError('Failed to load duplicates: $error');
    }
  }

  Map<String, Set<String>> _defaultSelection(List<DuplicateGroup> groups) {
    return {
      for (final group in groups)
        group.signature: group.removable
            .map((candidate) => candidate.id)
            .toSet(),
    };
  }

  /// Re-picks the keeper of one group; the deletion selection for that group
  /// resets to the new set of non-keepers.
  void setKeeper(String signature, String mediaId) {
    final results = state;
    if (results is! DuplicateResults) return;
    final target = results.groups
        .where((group) => group.signature == signature)
        .firstOrNull;
    if (target == null || target.keeperId == mediaId) return;
    final updated = target.withKeeper(mediaId);
    if (identical(updated, target)) return;
    final groups = <DuplicateGroup>[
      for (final group in results.groups)
        group.signature == signature ? updated : group,
    ];
    final selection = Map<String, Set<String>>.from(results.selection);
    selection[signature] = updated.removable
        .map((candidate) => candidate.id)
        .toSet();
    state = results.copyWith(groups: groups, selection: selection);
  }

  /// Checks/unchecks one copy for deletion. The keeper can never be selected.
  void toggleDeletion(String signature, String mediaId, bool selected) {
    final results = state;
    if (results is! DuplicateResults) return;
    final group = results.groups
        .where((group) => group.signature == signature)
        .firstOrNull;
    if (group == null || group.keeperId == mediaId) return;
    final current = results.selection[signature] ?? const <String>{};
    if (selected == current.contains(mediaId)) return;

    final selection = Map<String, Set<String>>.from(results.selection);
    final ids = Set<String>.from(current);
    if (selected) {
      ids.add(mediaId);
    } else {
      ids.remove(mediaId);
    }
    selection[signature] = ids;
    state = results.copyWith(selection: selection);
  }

  Future<void> dismissGroup(DuplicateGroup group) async {
    await _dismissUseCase(group);
    if (!mounted) return;
    applyRemovedSignature(group.signature);
  }

  /// Removes a group by signature (after a dismissal). Dismissing an
  /// already-absent signature is a no-op: nothing is allocated or emitted.
  void applyRemovedSignature(String signature) {
    final results = state;
    if (results is! DuplicateResults) return;
    if (!results.groups.any((group) => group.signature == signature)) return;
    final groups = results.groups
        .where((group) => group.signature != signature)
        .toList(growable: false);
    _emitGroups(results, groups);
  }

  /// Prunes [removedIds] from every group after a delete/move — whether it
  /// happened here or on another screen (via the mutation bus). Groups that fall
  /// below two survivors disappear. Groups without any removed member keep
  /// their object and selection-set identity so selective subscribers stay
  /// quiet; a no-op removal emits nothing at all.
  void applyRemovedIds(Set<String> removedIds) {
    final results = state;
    if (results is! DuplicateResults || removedIds.isEmpty) return;

    var touched = false;
    for (final group in results.groups) {
      if (group.candidates.any(
        (candidate) => removedIds.contains(candidate.id),
      )) {
        touched = true;
        break;
      }
    }
    if (!touched) return;

    final groups = <DuplicateGroup>[];
    final selection = <String, Set<String>>{};
    for (final group in results.groups) {
      if (!group.candidates.any(
        (candidate) => removedIds.contains(candidate.id),
      )) {
        groups.add(group);
        // Carry over the existing entry only: when the selection has no
        // entry for this signature, absence stays absent (never synthesize
        // one from the group's removables here).
        final previous = results.selection[group.signature];
        if (previous != null) {
          selection[group.signature] = previous;
        }
        continue;
      }
      final updated = group.withoutIds(removedIds, results.keeperStrategy);
      if (updated == null) continue;
      groups.add(updated);
      final removableIds = updated.removable
          .map((candidate) => candidate.id)
          .toSet();
      final previous = results.selection[group.signature] ?? const <String>{};
      selection[updated.signature] = previous
          .difference(removedIds)
          .intersection(removableIds);
    }
    _emitGroups(results, groups, selection: selection);
  }

  void _emitGroups(
    DuplicateResults previous,
    List<DuplicateGroup> groups, {
    Map<String, Set<String>>? selection,
  }) {
    if (groups.isEmpty) {
      state = const DuplicateEmpty(hasScanned: true);
      return;
    }
    state = previous.copyWith(
      groups: groups,
      selection: selection ?? previous.selection,
    );
  }

  /// The media items currently checked for deletion, across all groups.
  List<MediaEntity> selectedMedia() {
    final results = state;
    if (results is! DuplicateResults) return const [];
    final media = <MediaEntity>[];
    for (final group in results.groups) {
      final ids = results.selection[group.signature] ?? const <String>{};
      for (final candidate in group.candidates) {
        if (ids.contains(candidate.id)) {
          media.add(candidate.media);
        }
      }
    }
    return media;
  }

  int get selectedCount {
    final results = state;
    if (results is! DuplicateResults) return 0;
    return results.selection.values.fold(0, (sum, ids) => sum + ids.length);
  }

  int get selectedBytes {
    final results = state;
    if (results is! DuplicateResults) return 0;
    var bytes = 0;
    for (final group in results.groups) {
      final ids = results.selection[group.signature] ?? const <String>{};
      for (final candidate in group.candidates) {
        if (ids.contains(candidate.id)) {
          bytes += candidate.sizeBytes;
        }
      }
    }
    return bytes;
  }

  @override
  void dispose() {
    _operationGeneration++;
    _scanActive = false;
    _groupLoadTimer?.cancel();
    _groupLoadTimer = null;
    _cancellation?.cancel();
    super.dispose();
  }
}

final duplicateScanViewModelProvider =
    StateNotifierProvider.autoDispose<
      DuplicateScanViewModel,
      DuplicateScanState
    >((ref) {
      return DuplicateScanViewModel(
        scanUseCase: ref.watch(scanForDuplicatesUseCaseProvider),
        loadUseCase: ref.watch(loadDuplicateGroupsUseCaseProvider),
        dismissUseCase: ref.watch(dismissDuplicateGroupUseCaseProvider),
      );
    });
