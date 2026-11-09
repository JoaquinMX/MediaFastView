import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_group.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';
import 'package:media_fast_view/features/duplicates/domain/repositories/duplicate_repository.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/dismiss_duplicate_group_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/load_duplicate_groups_use_case.dart';
import 'package:media_fast_view/features/duplicates/domain/use_cases/scan_for_duplicates_use_case.dart';
import 'package:media_fast_view/features/duplicates/presentation/providers/duplicate_review_providers.dart';
import 'package:media_fast_view/features/duplicates/presentation/view_models/duplicate_scan_view_model.dart';
import 'package:media_fast_view/features/duplicates/presentation/widgets/duplicate_group_card.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import '../duplicate_test_helpers.dart';

class _ControlledRepository
    implements DuplicateRepository, IncrementalDuplicateRepository {
  _ControlledRepository(this.controller, this.groups);

  final StreamController<DuplicateScanProgress> controller;
  final List<DuplicateGroup> groups;

  @override
  Stream<DuplicateScanProgress> hashLibraryIncremental({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
  }) {
    return controller.stream;
  }

  @override
  Future<List<DuplicateGroup>> loadGroups({
    required DuplicateSensitivity sensitivity,
    required KeeperStrategy keeperStrategy,
  }) async {
    return groups;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

DuplicateScanViewModel _viewModel(_ControlledRepository repository) {
  return DuplicateScanViewModel(
    scanUseCase: ScanForDuplicatesUseCase(repository),
    loadUseCase: LoadDuplicateGroupsUseCase(repository),
    dismissUseCase: DismissDuplicateGroupUseCase(repository),
  );
}

DuplicateGroup _group(int index) {
  final keeper = buildCandidate('bench-$index-keeper', index);
  final copy = buildCandidate('bench-$index-copy', index + 1);
  return DuplicateGroup(candidates: [keeper, copy], keeperId: keeper.id);
}

/// Pre-optimisation card ordering: copies the whole member list per build.
List<DuplicateCandidate> _baselineOrdered(DuplicateGroup group) {
  final keeper = group.keeper;
  return [keeper, ...group.candidates.where((c) => c.id != keeper.id)];
}

/// Branch card ordering: keeper + visible prefix only (mirrors prod).
List<DuplicateCandidate> _branchVisible(DuplicateGroup group, int count) {
  final keeper = group.keeper;
  if (count <= 1) return [keeper];
  final shown = <DuplicateCandidate>[keeper];
  for (final c in group.candidates) {
    if (shown.length >= count) break;
    if (c.id == keeper.id) continue;
    shown.add(c);
  }
  return shown;
}

double _median(List<double> s) {
  final sorted = List<double>.from(s)..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2;
}

double _p95(List<double> s) {
  final sorted = List<double>.from(s)..sort();
  var i = (0.95 * sorted.length).ceil() - 1;
  if (i < 0) i = 0;
  if (i >= sorted.length) i = sorted.length - 1;
  return sorted[i];
}

void main() {
  test('100-group review: progress isolation and bounded card work', () async {
    final controller = StreamController<DuplicateScanProgress>();
    final groups = [for (var i = 0; i < 100; i++) _group(i)];
    final repository = _ControlledRepository(controller, groups);
    final viewModel = _viewModel(repository);
    addTearDown(() async {
      if (!controller.isClosed) {
        // NOTE: awaiting close() here deadlocks testWidgets' FakeAsync
        // (close-completion microtask never flushes after the last pump).
        unawaited(controller.close());
      }
    });
    await Future<void>.delayed(Duration.zero);
    expect(viewModel.state, isA<DuplicateResults>());

    final container = ProviderContainer(
      overrides: [
        duplicateScanViewModelProvider.overrideWith((ref) => viewModel),
      ],
    );
    addTearDown(container.dispose);

    // Baseline: watching the whole state (old behaviour).
    var baselineBuilds = 0;
    final baseSub = container.listen<DuplicateScanState>(
      duplicateScanViewModelProvider,
      (_, _) {
        baselineBuilds++;
      },
      fireImmediately: false,
    );
    // Branch: one selective subscription per group + order key.
    final branchCounts = <String, int>{};
    final branchSubs = <ProviderSubscription>[];
    for (final g in groups) {
      branchCounts[g.signature] = 0;
      branchSubs.add(
        container.listen<DuplicateGroup?>(duplicateGroupProvider(g.signature), (
          _,
          _,
        ) {
          branchCounts[g.signature] = (branchCounts[g.signature] ?? 0) + 1;
        }, fireImmediately: false),
      );
    }
    var orderNotes = 0;
    branchSubs.add(
      container.listen<String>(duplicateGroupOrderKeyProvider, (_, _) {
        orderNotes++;
      }, fireImmediately: false),
    );

    // 100 progress-only updates with groups held stable.
    final scan = viewModel.scan();
    for (var i = 1; i <= 100; i++) {
      controller.add(DuplicateScanProgress(processed: i, total: 100));
      await Future<void>.delayed(Duration.zero);
    }
    // ignore: avoid_print
    print(
      'review-rebuild 100x progress: baseline whole-state notes=$baselineBuilds '
      'branch unchanged-card notes=${branchCounts.values.fold<int>(0, (a, b) => a + b)} '
      'order notes=$orderNotes',
    );
    expect(baselineBuilds, greaterThanOrEqualTo(100));
    expect(
      branchCounts.values.fold<int>(0, (a, b) => a + b),
      0,
      reason: 'progress ticks must not rebuild unchanged cards',
    );
    expect(orderNotes, 0);

    // Finish the scan first so selection edits apply to results, then let
    // the 80ms snapshot-coalescing timer drain: any stray provisional
    // reload (which rebuilds every selection set) must land BEFORE the
    // per-group listeners below attach otherwise it would look like the
    // toggle itself rebuilt other cards.
    controller.add(
      const DuplicateScanProgress(
        processed: 100,
        total: 100,
        isCancelled: true,
      ),
    );
    await controller.close();
    await scan;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(viewModel.state, isA<DuplicateResults>());
    // No coalescing work may be outstanding at this point.
    final selectionCounts = <String, int>{};
    for (final g in groups) {
      selectionCounts[g.signature] = 0;
    }
    final selectionSubs = <ProviderSubscription>[];
    for (final g in groups) {
      selectionSubs.add(
        container.listen<Set<String>>(
          duplicateGroupSelectionProvider(g.signature),
          (_, _) {
            selectionCounts[g.signature] =
                (selectionCounts[g.signature] ?? 0) + 1;
          },
          fireImmediately: false,
        ),
      );
    }
    for (final k in branchCounts.keys) {
      branchCounts[k] = 0;
    }

    final results = viewModel.state as DuplicateResults;
    final target = results.groups.first;
    viewModel.toggleDeletion(
      target.signature,
      target.removable.first.id,
      false,
    );
    await Future<void>.delayed(Duration.zero);
    final othersNotified = selectionCounts.entries
        .where((e) => e.key != target.signature)
        .fold<int>(0, (a, e) => a + e.value);
    // ignore: avoid_print
    print(
      'review-rebuild selection: target=${selectionCounts[target.signature]} '
      'others=$othersNotified footer=${container.read(duplicateFooterTotalsProvider)}',
    );
    expect(selectionCounts[target.signature], 1);
    expect(othersNotified, 0);
    // Selection edits never replace group objects.
    expect(branchCounts.values.fold<int>(0, (a, b) => a + b), 0);

    // Bounded work: 10k-member group builds a 5-thumb prefix.
    final bigCandidates = <DuplicateCandidate>[
      for (var i = 0; i < 10000; i++) buildCandidate('scale-$i', i),
    ];
    final big = DuplicateGroup(
      candidates: bigCandidates,
      keeperId: bigCandidates.first.id,
    );
    final shown = _branchVisible(big, DuplicateGroupCard.maxVisibleThumbnails);
    expect(shown, hasLength(DuplicateGroupCard.maxVisibleThumbnails));
    expect(shown.first.id, big.keeperId);
    expect(big.copyCount - shown.length, 9995);

    // 10 repeated scroll/selection runs: baseline full-copy vs prefix.
    final baselineSamples = <double>[];
    final branchSamples = <double>[];
    for (var i = 0; i < 3; i++) {
      _baselineOrdered(big);
      _branchVisible(big, 5);
    }
    for (var i = 0; i < 10; i++) {
      var sw = Stopwatch()..start();
      final base = _baselineOrdered(big);
      sw.stop();
      baselineSamples.add(sw.elapsedMicroseconds.toDouble());
      expect(base, hasLength(10000));

      sw = Stopwatch()..start();
      final branch = _branchVisible(big, 5);
      sw.stop();
      branchSamples.add(sw.elapsedMicroseconds.toDouble());
      expect(branch, hasLength(5));
      expect(branch.first.id, base.first.id);
    }
    final baseMed = _median(baselineSamples);
    final branchMed = _median(branchSamples);
    final baseP95 = _p95(baselineSamples);
    final branchP95 = _p95(branchSamples);
    // ignore: avoid_print
    print(
      'review-card-build 10k x10: baseline median=${baseMed.toStringAsFixed(0)}us '
      'p95=${baseP95.toStringAsFixed(0)}us branch median=${branchMed.toStringAsFixed(0)}us '
      'p95=${branchP95.toStringAsFixed(0)}us ratio=${(branchMed / baseMed).toStringAsFixed(3)} '
      'rss=${ProcessInfo.currentRss}B',
    );
    expect(
      branchMed,
      lessThanOrEqualTo(baseMed * 0.8),
      reason: 'bounded prefix must be >=20% faster at median',
    );
    expect(
      branchP95,
      lessThanOrEqualTo(baseP95 * 1.1),
      reason: 'bounded prefix p95 must not regress >10%',
    );

    baseSub.close();
    for (final s in branchSubs) {
      s.close();
    }
    for (final s in selectionSubs) {
      s.close();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
