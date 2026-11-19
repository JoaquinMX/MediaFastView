import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_candidate.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_group.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';

import '../duplicate_test_helpers.dart';

/// Reference (base) keeper selection: the pre-optimization copy-and-sort.
///
/// Kept here so parity tests prove the single-pass implementation picks the
/// identical winner on every input, including full ties.
String baseSelectKeeperId(
  KeeperStrategy strategy,
  List<DuplicateCandidate> candidates,
) {
  final ranked = [...candidates]..sort((a, b) => baseCompare(strategy, b, a));
  return ranked.first.id;
}

/// Reference comparison with EXACTLY the production direction and tie chain.
int baseCompare(
  KeeperStrategy strategy,
  DuplicateCandidate a,
  DuplicateCandidate b,
) {
  int byResolution() => a.pixelCount.compareTo(b.pixelCount);
  int byBytes() => a.sizeBytes.compareTo(b.sizeBytes);
  int byNewest() => a.media.lastModified.compareTo(b.media.lastModified);

  final primary = switch (strategy) {
    KeeperStrategy.highestResolution => byResolution(),
    KeeperStrategy.largestFile => byBytes(),
    KeeperStrategy.newest => byNewest(),
  };
  if (primary != 0) {
    return primary;
  }
  final resolution = byResolution();
  if (resolution != 0) {
    return resolution;
  }
  final bytes = byBytes();
  if (bytes != 0) {
    return bytes;
  }
  final newest = byNewest();
  if (newest != 0) {
    return newest;
  }
  final byShorterPath = b.media.path.length.compareTo(a.media.path.length);
  if (byShorterPath != 0) {
    return byShorterPath;
  }
  return a.id.compareTo(b.id);
}

/// Reference reclaimable-bytes: the pre-optimization removable-list fold.
int baseReclaimableBytes(DuplicateGroup group) =>
    group.removable.fold(0, (sum, candidate) => sum + candidate.sizeBytes);

/// Deterministic pseudo-random generator (LCG) for parity fuzz inputs.
int _nextRand(int state) => (state * 1103515245 + 12345) & 0x7fffffff;

List<DuplicateCandidate> _fuzzCandidates(int seed, int count) {
  var state = seed;
  final out = <DuplicateCandidate>[];
  for (var i = 0; i < count; i++) {
    state = _nextRand(state);
    final width = 50 + (state % 400);
    state = _nextRand(state);
    final height = 50 + (state % 400);
    state = _nextRand(state);
    final size = 500 + (state % 9000);
    state = _nextRand(state);
    final modified = DateTime(2020).add(Duration(hours: state % 30000));
    state = _nextRand(state);
    final pad = 'x' * (state % 24);
    out.add(
      buildCandidate(
        'f$seed-$i',
        i,
        width: width,
        height: height,
        size: size,
        modified: modified,
        path: '/lib/$pad/$seed-$i.jpg',
      ),
    );
  }
  return out;
}

void main() {
  group('KeeperStrategy.selectKeeperId', () {
    test('highestResolution picks the largest pixel count', () {
      final keeper = KeeperStrategy.highestResolution.selectKeeperId([
        buildCandidate('small', 0, width: 100, height: 100),
        buildCandidate('big', 0, width: 400, height: 300),
        buildCandidate('mid', 0, width: 200, height: 200),
      ]);
      expect(keeper, 'big');
    });

    test('largestFile picks the biggest byte size', () {
      final keeper = KeeperStrategy.largestFile.selectKeeperId([
        buildCandidate('a', 0, size: 1000),
        buildCandidate('b', 0, size: 5000),
        buildCandidate('c', 0, size: 2000),
      ]);
      expect(keeper, 'b');
    });

    test('newest picks the most recently modified', () {
      final keeper = KeeperStrategy.newest.selectKeeperId([
        buildCandidate('old', 0, modified: DateTime(2019)),
        buildCandidate('new', 0, modified: DateTime(2023)),
        buildCandidate('mid', 0, modified: DateTime(2021)),
      ]);
      expect(keeper, 'new');
    });

    test('breaks resolution ties by file size', () {
      final keeper = KeeperStrategy.highestResolution.selectKeeperId([
        buildCandidate('a', 0, width: 200, height: 200, size: 1000),
        buildCandidate('b', 0, width: 200, height: 200, size: 3000),
      ]);
      expect(keeper, 'b');
    });

    test('largestFile falls back to resolution on byte ties', () {
      final keeper = KeeperStrategy.largestFile.selectKeeperId([
        buildCandidate('a', 0, size: 2000, width: 100, height: 100),
        buildCandidate('b', 0, size: 2000, width: 400, height: 400),
      ]);
      expect(keeper, 'b');
      expect(
        keeper,
        baseSelectKeeperId(KeeperStrategy.largestFile, [
          buildCandidate('a', 0, size: 2000, width: 100, height: 100),
          buildCandidate('b', 0, size: 2000, width: 400, height: 400),
        ]),
      );
    });

    test('highestResolution falls back to newest on resolution+byte ties', () {
      final old = buildCandidate(
        'old',
        0,
        width: 200,
        height: 200,
        size: 1500,
        modified: DateTime(2020),
      );
      final young = buildCandidate(
        'young',
        0,
        width: 200,
        height: 200,
        size: 1500,
        modified: DateTime(2022),
      );
      expect(
        KeeperStrategy.highestResolution.selectKeeperId([old, young]),
        'young',
      );
    });

    test('newest falls back through resolution then bytes', () {
      final sameTime = DateTime(2021, 6, 1);
      final keeper = KeeperStrategy.newest.selectKeeperId([
        buildCandidate(
          'a',
          0,
          width: 100,
          height: 100,
          size: 9000,
          modified: sameTime,
        ),
        buildCandidate(
          'b',
          0,
          width: 300,
          height: 300,
          size: 1000,
          modified: sameTime,
        ),
      ]);
      // Resolution outranks bytes in the shared tie chain.
      expect(keeper, 'b');
    });

    test('shorter path wins when quality signals tie', () {
      final keeper = KeeperStrategy.highestResolution.selectKeeperId([
        buildCandidate(
          'long',
          0,
          width: 200,
          height: 200,
          size: 1000,
          path: '/library/very/deeply/nested/export-copy.jpg',
        ),
        buildCandidate(
          'short',
          0,
          width: 200,
          height: 200,
          size: 1000,
          path: '/a.jpg',
        ),
      ]);
      expect(keeper, 'short');
    });

    test('id is the final tiebreak and is deterministic', () {
      final a = buildCandidate(
        'aaa',
        0,
        width: 100,
        height: 100,
        size: 1000,
        modified: DateTime(2020),
        path: '/same.jpg',
      );
      final b = buildCandidate(
        'zzz',
        0,
        width: 100,
        height: 100,
        size: 1000,
        modified: DateTime(2020),
        path: '/same.jpg',
      );
      // Final tiebreak is `a.id.compareTo(b.id)` with higher-is-better, so
      // the lexicographically largest id wins (matches the base sort).
      expect(KeeperStrategy.highestResolution.selectKeeperId([b, a]), 'zzz');
      expect(KeeperStrategy.largestFile.selectKeeperId([b, a]), 'zzz');
      expect(KeeperStrategy.newest.selectKeeperId([b, a]), 'zzz');
      expect(
        KeeperStrategy.highestResolution.selectKeeperId([a, b]),
        baseSelectKeeperId(KeeperStrategy.highestResolution, [a, b]),
      );
    });

    test('full ties fall back to id order deterministically', () {
      // All quality signals tied: the id is the final tiebreak with
      // higher-is-better direction, so the single-pass maximum keeps the
      // lexicographically LARGEST id regardless of input order.
      // (Earliest-wins on a bitwise-full tie is unobservable through the
      // returned id string; input-order determinism is pinned here and by
      // the reversed/permuted test below, and single-pass/base parity by
      // the cross-check here and the fuzz test.)
      DuplicateCandidate tied(String id) => buildCandidate(
        id,
        0,
        width: 100,
        height: 100,
        size: 1000,
        modified: DateTime(2020),
        path: '/same.jpg',
      );
      final low = tied('aaa');
      final high = tied('zzz');
      for (final strategy in KeeperStrategy.values) {
        expect(strategy.selectKeeperId([low, high]), 'zzz');
        expect(strategy.selectKeeperId([high, low]), 'zzz');
        expect(
          baseSelectKeeperId(strategy, [high, low]),
          strategy.selectKeeperId([low, high]),
        );
      }
    });

    test('reversed and permuted inputs pick the same keeper', () {
      final members = _fuzzCandidates(42, 8);
      for (final strategy in KeeperStrategy.values) {
        final forward = strategy.selectKeeperId(members);
        final reversed = strategy.selectKeeperId(members.reversed.toList());
        final rotated = strategy.selectKeeperId([
          ...members.sublist(3),
          ...members.sublist(0, 3),
        ]);
        expect(reversed, forward);
        expect(rotated, forward);
        expect(forward, baseSelectKeeperId(strategy, members));
      }
    });

    test('does not mutate or reorder the input list', () {
      final members = _fuzzCandidates(7, 6);
      final before = List<DuplicateCandidate>.from(members);
      for (final strategy in KeeperStrategy.values) {
        strategy.selectKeeperId(members);
      }
      expect(members, hasLength(before.length));
      for (var i = 0; i < members.length; i++) {
        expect(identical(members[i], before[i]), isTrue);
      }
    });

    test('reflects subsequent list mutation (no stale reads)', () {
      final members = [
        buildCandidate('a', 0, size: 1000),
        buildCandidate('b', 0, size: 2000),
      ];
      expect(KeeperStrategy.largestFile.selectKeeperId(members), 'b');
      members[0] = buildCandidate('a', 0, size: 9000);
      expect(KeeperStrategy.largestFile.selectKeeperId(members), 'a');
      members.add(buildCandidate('c', 0, size: 99999));
      expect(KeeperStrategy.largestFile.selectKeeperId(members), 'c');
    });

    test('single candidate returns it', () {
      final only = [buildCandidate('only', 0)];
      for (final strategy in KeeperStrategy.values) {
        expect(strategy.selectKeeperId(only), 'only');
      }
    });

    test('matches base on many small groups', () {
      for (var g = 0; g < 200; g++) {
        final count = 2 + (g % 5);
        final members = _fuzzCandidates(1000 + g, count);
        for (final strategy in KeeperStrategy.values) {
          expect(
            strategy.selectKeeperId(members),
            baseSelectKeeperId(strategy, members),
            reason: 'group $g strategy $strategy',
          );
          // Permuted order must also agree.
          final permuted = members.reversed.toList();
          expect(
            strategy.selectKeeperId(permuted),
            baseSelectKeeperId(strategy, permuted),
            reason: 'group $g reversed strategy $strategy',
          );
        }
      }
    });

    test('matches base on one large group', () {
      final members = _fuzzCandidates(999, 2000);
      for (final strategy in KeeperStrategy.values) {
        expect(
          strategy.selectKeeperId(members),
          baseSelectKeeperId(strategy, members),
        );
      }
    });

    test('large-group stress picks the true optimum', () {
      final members = _fuzzCandidates(5, 5000);
      // The optimum under highestResolution is max pixelCount with the full
      // tie chain; the fuzz winner must equal the base sort winner.
      final winner = KeeperStrategy.highestResolution.selectKeeperId(members);
      expect(
        winner,
        baseSelectKeeperId(KeeperStrategy.highestResolution, members),
      );
      final group = DuplicateGroup(candidates: members, keeperId: winner);
      expect(group.reclaimableBytes, baseReclaimableBytes(group));
    });

    test('microbench: selection + repeated group totals base vs new', () {
      final members = _fuzzCandidates(1234, 2000);
      final group = DuplicateGroup.fromCandidates(
        members,
        KeeperStrategy.highestResolution,
      );

      // Warm up.
      for (var i = 0; i < 5; i++) {
        KeeperStrategy.highestResolution.selectKeeperId(members);
        baseSelectKeeperId(KeeperStrategy.highestResolution, members);
        group.reclaimableBytes;
        baseReclaimableBytes(group);
      }

      const selectionReps = 20;
      var sink = '';
      var stopwatch = Stopwatch()..start();
      for (var i = 0; i < selectionReps; i++) {
        sink = baseSelectKeeperId(KeeperStrategy.highestResolution, members);
      }
      stopwatch.stop();
      final baseSelectUs = stopwatch.elapsedMicroseconds.toDouble();
      stopwatch = Stopwatch()..start();
      for (var i = 0; i < selectionReps; i++) {
        sink = KeeperStrategy.highestResolution.selectKeeperId(members);
      }
      stopwatch.stop();
      final newSelectUs = stopwatch.elapsedMicroseconds.toDouble();
      expect(sink, isNotEmpty);

      const totalsReps = 200;
      var total = 0;
      stopwatch = Stopwatch()..start();
      for (var i = 0; i < totalsReps; i++) {
        total = baseReclaimableBytes(group);
      }
      stopwatch.stop();
      final baseTotalsUs = stopwatch.elapsedMicroseconds.toDouble();
      stopwatch = Stopwatch()..start();
      for (var i = 0; i < totalsReps; i++) {
        total = group.reclaimableBytes;
      }
      stopwatch.stop();
      final newTotalsUs = stopwatch.elapsedMicroseconds.toDouble();
      expect(total, greaterThan(0));

      // ignore: avoid_print
      print(
        'keeper-select 2000x${selectionReps}x: base=${baseSelectUs.toStringAsFixed(0)}us '
        'new=${newSelectUs.toStringAsFixed(0)}us '
        'speedup=${(baseSelectUs / newSelectUs.clamp(1, double.infinity)).toStringAsFixed(2)}x',
      );
      // ignore: avoid_print
      print(
        'group-totals 2000x${totalsReps}x: base=${baseTotalsUs.toStringAsFixed(0)}us '
        'new=${newTotalsUs.toStringAsFixed(0)}us '
        'speedup=${(baseTotalsUs / newTotalsUs.clamp(1, double.infinity)).toStringAsFixed(2)}x',
      );
    });
  });

  group('DuplicateGroup', () {
    test('reclaimableBytes sums every non-keeper', () {
      final group = DuplicateGroup.fromCandidates([
        buildCandidate('keep', 0, width: 400, height: 400, size: 9000),
        buildCandidate('a', 0, size: 1000),
        buildCandidate('b', 0, size: 2000),
      ], KeeperStrategy.highestResolution);
      expect(group.keeperId, 'keep');
      expect(group.reclaimableBytes, 3000);
      expect(group.removable.map((c) => c.id), ['a', 'b']);
    });

    test('reclaimableBytes equals removable fold without allocating it', () {
      for (var g = 0; g < 50; g++) {
        final members = _fuzzCandidates(500 + g, 2 + (g % 4));
        for (final strategy in KeeperStrategy.values) {
          final group = DuplicateGroup.fromCandidates(members, strategy);
          expect(group.reclaimableBytes, baseReclaimableBytes(group));
        }
      }
      final big = DuplicateGroup.fromCandidates(
        _fuzzCandidates(77, 2000),
        KeeperStrategy.largestFile,
      );
      expect(big.reclaimableBytes, baseReclaimableBytes(big));
    });

    test('signature is stable across order and keeper choice', () {
      final one = DuplicateGroup.fromCandidates([
        buildCandidate('a', 0),
        buildCandidate('b', 0),
      ], KeeperStrategy.newest);
      final two = DuplicateGroup.fromCandidates([
        buildCandidate('b', 0),
        buildCandidate('a', 0),
      ], KeeperStrategy.largestFile);
      expect(one.signature, two.signature);
      expect(one.signature, 'a|b');
    });

    test('withKeeper swaps the keeper and resets removable', () {
      final group = DuplicateGroup.fromCandidates([
        buildCandidate('big', 0, width: 400, height: 400),
        buildCandidate('small', 0, width: 100, height: 100),
      ], KeeperStrategy.highestResolution);
      expect(group.keeperId, 'big');
      final swapped = group.withKeeper('small');
      expect(swapped.keeperId, 'small');
      expect(swapped.removable.map((c) => c.id), ['big']);
    });

    test('withKeeper and withStrategy update totals consistently', () {
      final group = DuplicateGroup.fromCandidates([
        buildCandidate('big', 0, width: 400, height: 400, size: 8000),
        buildCandidate('small', 0, width: 100, height: 100, size: 1000),
        buildCandidate('mid', 0, width: 200, height: 200, size: 2000),
      ], KeeperStrategy.highestResolution);
      expect(group.reclaimableBytes, 3000);
      final swapped = group.withKeeper('small');
      expect(swapped.reclaimableBytes, 10000);
      expect(swapped.reclaimableBytes, baseReclaimableBytes(swapped));
      final restrat = group.withStrategy(KeeperStrategy.largestFile);
      expect(restrat.reclaimableBytes, baseReclaimableBytes(restrat));
    });

    test('withoutIds shrinks the group and re-picks a removed keeper', () {
      final group = DuplicateGroup.fromCandidates([
        buildCandidate('keep', 0, width: 400, height: 400),
        buildCandidate('a', 0, width: 300, height: 300),
        buildCandidate('b', 0, width: 100, height: 100),
      ], KeeperStrategy.highestResolution);
      expect(group.keeperId, 'keep');

      final afterKeeperRemoved = group.withoutIds({
        'keep',
      }, KeeperStrategy.highestResolution);
      expect(afterKeeperRemoved, isNotNull);
      expect(afterKeeperRemoved!.candidates.length, 2);
      // The next-highest resolution becomes the keeper.
      expect(afterKeeperRemoved.keeperId, 'a');
    });

    test('withoutIds keeps keeper and totals when keeper survives', () {
      final group = DuplicateGroup.fromCandidates([
        buildCandidate('keep', 0, width: 400, height: 400, size: 9000),
        buildCandidate('a', 0, width: 300, height: 300, size: 1000),
        buildCandidate('b', 0, width: 100, height: 100, size: 2000),
      ], KeeperStrategy.highestResolution);
      final shrunk = group.withoutIds({'b'}, KeeperStrategy.highestResolution);
      expect(shrunk, isNotNull);
      expect(shrunk!.keeperId, 'keep');
      expect(shrunk.reclaimableBytes, 1000);
      expect(shrunk.reclaimableBytes, baseReclaimableBytes(shrunk));
    });

    test('withoutIds re-pick matches base after keeper removal', () {
      for (var g = 0; g < 50; g++) {
        final members = _fuzzCandidates(900 + g, 4);
        for (final strategy in KeeperStrategy.values) {
          final group = DuplicateGroup.fromCandidates(members, strategy);
          final next = group.withoutIds({group.keeperId}, strategy);
          expect(next, isNotNull);
          final survivors = members
              .where((c) => c.id != group.keeperId)
              .toList();
          expect(next!.keeperId, baseSelectKeeperId(strategy, survivors));
          expect(next.reclaimableBytes, baseReclaimableBytes(next));
        }
      }
    });

    test('withoutIds returns null below two survivors', () {
      final group = DuplicateGroup.fromCandidates([
        buildCandidate('a', 0),
        buildCandidate('b', 0),
      ], KeeperStrategy.newest);
      expect(group.withoutIds({'a'}, KeeperStrategy.newest), isNull);
    });

    test('reflects subsequent candidate-list mutation (no stale reads)', () {
      final members = [
        buildCandidate('keep', 0, width: 400, height: 400, size: 9000),
        buildCandidate('a', 0, size: 1000),
      ];
      final group = DuplicateGroup(candidates: members, keeperId: 'keep');
      expect(group.reclaimableBytes, 1000);
      members.add(buildCandidate('b', 0, size: 2000));
      // No memoization: totals and re-picks observe the live list.
      expect(group.reclaimableBytes, 3000);
      expect(group.reclaimableBytes, baseReclaimableBytes(group));
      expect(
        KeeperStrategy.highestResolution.selectKeeperId(members),
        baseSelectKeeperId(KeeperStrategy.highestResolution, members),
      );
    });
  });
}
