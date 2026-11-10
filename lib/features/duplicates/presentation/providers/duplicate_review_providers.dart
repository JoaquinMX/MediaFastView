import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/duplicate_group.dart';
import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/duplicate_sensitivity.dart';
import '../../domain/entities/keeper_strategy.dart';
import '../view_models/duplicate_scan_view_model.dart';

/// Review-screen status derived from [DuplicateScanState] without retaining
/// the full state object. Watching this keeps the scaffold from rebuilding
/// when progress ticks or a single group's selection changes.
enum DuplicateReviewStatus { loading, scanning, results, empty, error }

final duplicateReviewStatusProvider =
    Provider.autoDispose<DuplicateReviewStatus>((ref) {
      return ref.watch(
        duplicateScanViewModelProvider.select(
          (state) => switch (state) {
            DuplicateLoading() => DuplicateReviewStatus.loading,
            DuplicateScanning() => DuplicateReviewStatus.scanning,
            DuplicateResults() => DuplicateReviewStatus.results,
            DuplicateEmpty() => DuplicateReviewStatus.empty,
            DuplicateScanError() => DuplicateReviewStatus.error,
          },
        ),
      );
    });

/// Current hashing progress; null outside a scan. Only the scan header
/// watches this, so progress ticks never rebuild result rows.
final duplicateScanProgressProvider =
    Provider.autoDispose<DuplicateScanProgress?>((ref) {
      return ref.watch(
        duplicateScanViewModelProvider.select(
          (state) => state is DuplicateScanning ? state.progress : null,
        ),
      );
    });

/// Transient regroup warning shown under the progress bar.
final duplicateSnapshotWarningProvider = Provider.autoDispose<String?>((ref) {
  return ref.watch(
    duplicateScanViewModelProvider.select(
      (state) => state is DuplicateScanning ? state.snapshotWarning : null,
    ),
  );
});

/// The live group list reference. The view model preserves this list's
/// identity across progress ticks and pure selection changes, so watching
/// the reference (not a copy) keeps dependents quiet unless membership or a
/// member object actually changes.
final duplicateReviewGroupsProvider =
    Provider.autoDispose<List<DuplicateGroup>>((ref) {
      return ref.watch(
        duplicateScanViewModelProvider.select(
          (state) => switch (state) {
            DuplicateScanning(:final groups) => groups,
            DuplicateResults(:final groups) => groups,
            _ => const <DuplicateGroup>[],
          },
        ),
      );
    });

/// NUL-joined group signatures. Strings compare by value, so watching
/// this rebuilds only when membership/order actually changes — keeper swaps
/// and selection toggles keep every signature identical and stay quiet.
/// NUL (`\u0000`) is the separator because it is illegal in POSIX filenames
/// and therefore cannot appear in a signature built from file paths.
final duplicateGroupOrderKeyProvider = Provider.autoDispose<String>((ref) {
  final groups = ref.watch(duplicateReviewGroupsProvider);
  if (groups.isEmpty) return '';
  return groups.map((group) => group.signature).join('\u0000');
});

/// Ordered group signatures for list builders. Recomputed only when the
/// order key changes, so a keeper/selection change in one group does not
/// rebuild the list scaffold or other rows' scaffolding.
final duplicateGroupOrderProvider = Provider.autoDispose<List<String>>((ref) {
  final key = ref.watch(duplicateGroupOrderKeyProvider);
  if (key.isEmpty) return const <String>[];
  return key.split('\u0000');
});

/// One group by signature, preserving object identity for untouched groups.
/// The view model reuses group instances for signatures it did not touch, so
/// watching one signature rebuilds only when that group itself changes.
final duplicateGroupProvider = Provider.autoDispose
    .family<DuplicateGroup?, String>((ref, signature) {
      final groups = ref.watch(duplicateReviewGroupsProvider);
      for (final group in groups) {
        if (group.signature == signature) return group;
      }
      return null;
    });

/// Checked-for-deletion ids for one group. The view model shallow-copies the
/// selection map, reusing the same [Set] instance for untouched groups, so
/// watching one signature stays quiet unless that group is toggled.
final duplicateGroupSelectionProvider = Provider.autoDispose
    .family<Set<String>, String>((ref, signature) {
      return ref.watch(
        duplicateScanViewModelProvider.select((state) {
          final selection = switch (state) {
            DuplicateScanning(:final selection) => selection,
            DuplicateResults(:final selection) => selection,
            _ => const <String, Set<String>>{},
          };
          return selection[signature] ?? const <String>{};
        }),
      );
    });

/// Aggregate footer totals across all groups. Rebuilds only when the results
/// selection changes (or results appear/disappear), never on progress ticks.
final duplicateFooterTotalsProvider =
    Provider.autoDispose<({int count, int bytes})>((ref) {
      final totals = ref.watch(
        duplicateScanViewModelProvider.select((state) {
          if (state is! DuplicateResults) return (0, 0);
          var count = 0;
          var bytes = 0;
          for (final group in state.groups) {
            final ids = state.selection[group.signature] ?? const <String>{};
            if (ids.isEmpty) continue;
            count += ids.length;
            for (final candidate in group.candidates) {
              if (ids.contains(candidate.id)) {
                bytes += candidate.sizeBytes;
              }
            }
          }
          return (count, bytes);
        }),
      );
      return (count: totals.$1, bytes: totals.$2);
    });

/// Header summary derived from groups only (never selection), so toggling a
/// checkbox does not rebuild the results header.
final duplicateHeaderSummaryProvider =
    Provider.autoDispose<
      ({int groupCount, int extraCopies, int reclaimableBytes})
    >((ref) {
      final groups = ref.watch(duplicateReviewGroupsProvider);
      var extraCopies = 0;
      var reclaimableBytes = 0;
      for (final group in groups) {
        extraCopies += group.copyCount - 1;
        reclaimableBytes += group.reclaimableBytes;
      }
      return (
        groupCount: groups.length,
        extraCopies: extraCopies,
        reclaimableBytes: reclaimableBytes,
      );
    });

/// Total displayed files (keepers + copies) for the save-to-collection menu.
final duplicateDisplayedCountProvider = Provider.autoDispose<int>((ref) {
  final groups = ref.watch(duplicateReviewGroupsProvider);
  var total = 0;
  for (final group in groups) {
    total += group.copyCount;
  }
  return total;
});

/// Marked-for-deletion files, for the save-to-collection menu.
final duplicateMarkedCountProvider = Provider.autoDispose<int>((ref) {
  return ref.watch(
    duplicateFooterTotalsProvider.select((totals) => totals.count),
  );
});

final duplicateSensitivityProvider = Provider.autoDispose<DuplicateSensitivity>(
  (ref) {
    return ref.watch(
      duplicateScanViewModelProvider.select(
        (state) => switch (state) {
          DuplicateScanning(:final sensitivity) => sensitivity,
          DuplicateResults(:final sensitivity) => sensitivity,
          _ => DuplicateSensitivity.balanced,
        },
      ),
    );
  },
);

final duplicateKeeperStrategyProvider = Provider.autoDispose<KeeperStrategy>((
  ref,
) {
  return ref.watch(
    duplicateScanViewModelProvider.select(
      (state) => switch (state) {
        DuplicateScanning(:final keeperStrategy) => keeperStrategy,
        DuplicateResults(:final keeperStrategy) => keeperStrategy,
        _ => KeeperStrategy.highestResolution,
      },
    ),
  );
});

/// True while scanning or when the last results were partial.
final duplicatePartialResultsProvider = Provider.autoDispose<bool>((ref) {
  return ref.watch(
    duplicateScanViewModelProvider.select(
      (state) => switch (state) {
        DuplicateScanning() => true,
        DuplicateResults(:final partialResults) => partialResults,
        _ => false,
      },
    ),
  );
});
