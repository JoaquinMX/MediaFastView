// Baseline comparative benchmarks for [clusterHashIndexes] and
// [HammingHashIndex] query batches.
//
// This is the BEFORE revision of the P5a comparative pair: every number printed
// here is a baseline median/p95 for the after-revision to beat. Nothing in this
// file asserts on wall-clock time — all gates are determinism/checksum gates
// (repeat stability, oracle agreement, reordered-multiset equality, indexed vs
// flat-scan checksum equality). Timing gates live in the pre-existing
// `hamming_hash_benchmark_test.dart` / `duplicate_repository_benchmark_test.dart`
// files and are untouched by this file.
//
// Fixture populations (all deterministic, fixed seeds below):
// - mixed: 70% of rows share a 256-entry hash pool (photo-library shape),
//   30% spread-out random hashes.
// - sparse: uniform random hashes (tree prunes well at every radius).
// Dense-population note (heavy-cell decision, P5b): every hash sits inside
// one 16-bit Hamming ball, and sparse wide-radius queries prune almost
// nothing, so the 50k sparse/dense radius-8/12 cluster cells are
// quadratic-by-construction — one BK-tree query per distinct hash, each
// visiting most of the population (dense r12 ~166s single-rep; the four
// cells together push this file past 30 min under host contention and past
// the per-test timeout). Those four cells are SKIPPED below (a SKIP line is
// printed per cell so the omission is visible, never silent), with
// determinism/checksum gates kept for every retained cell. Non-trivial
// wide-radius agreement coverage is preserved by the `tight neighborhoods`
// oracle test: 8 well-separated centers x 60 points within <=3 flips
// (480 rows) must match the brute-force oracle exactly at r=4/8/12, and
// resolve to exactly 8 groups of 60 at r=12. No timing gate is relaxed:
// this file asserts no wall-clock thresholds anywhere.
// - repeated: 8 distinct hashes cycling (identical-export libraries).
// - reordered: the mixed multiset under a fixed-seed shuffle — same groups as
//   mixed as sets, different BK-tree insertion order.
//
// Radii are pinned to [DuplicateSensitivityX.threshold] (strict 4 / balanced
// 8 / loose 12) so a threshold retune moves both the product and the harness.
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/duplicate_clusterer.dart';
import 'package:media_fast_view/features/duplicates/data/services/hamming_hash_index.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';

/// Deterministic 64-bit LCG, fixed seeds only (see [_seeds]).
class _Bits {
  _Bits(this._state);

  int _state;

  int next() {
    _state =
        (_state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) & 0x7FFFFFFFFFFFFFFF;
    _state =
        (_state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) & 0x7FFFFFFFFFFFFFFF;
    final hi = _state;
    _state =
        (_state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) & 0x7FFFFFFFFFFFFFFF;
    return ((hi << 31) ^ _state) - (1 << 62);
  }
}

const int _seedMixed = 0x1A2B3C4D5E6F7890;
const int _seedSparse = 0x0F1E2D3C4B5A6978;
const int _seedDense = 0x123456789ABCDEF0;
const int _seedRepeated = 0x00F00D11CE222324;
const int _seedShuffle = 0x5EED5EED5EED5EED;
const int _seedQueries = 0xFEDCBA9876543210;

List<int> _mixed(int size, int seed) {
  final bits = _Bits(seed);
  final pool = List<int>.generate(256, (_) => bits.next());
  return List<int>.generate(
    size,
    (i) => i % 10 < 7 ? pool[i % pool.length] : bits.next(),
  );
}

List<int> _sparse(int size, int seed) {
  final bits = _Bits(seed);
  return List<int>.generate(size, (_) => bits.next());
}

List<int> _dense(int size, int seed) {
  final bits = _Bits(seed);
  final base = bits.next();
  return List<int>.generate(size, (_) => base ^ (bits.next() & 0xFFFF));
}

List<int> _repeated(int size, int seed) {
  final bits = _Bits(seed);
  final pool = List<int>.generate(8, (_) => bits.next());
  return List<int>.generate(size, (i) => pool[i % pool.length]);
}

List<int> _reordered(List<int> hashes, int seed) {
  final bits = _Bits(seed);
  final shuffled = List<int>.from(hashes);
  for (var i = shuffled.length - 1; i > 0; i--) {
    final j = (bits.next() & 0x7FFFFFFFFFFFFFFF) % (i + 1);
    final cell = shuffled[i];
    shuffled[i] = shuffled[j];
    shuffled[j] = cell;
  }
  return shuffled;
}

double _median(List<double> samples) {
  final sorted = List<double>.from(samples)..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2;
}

double _p95(List<double> samples) {
  final sorted = List<double>.from(samples)..sort();
  var index = (0.95 * sorted.length).ceil() - 1;
  if (index < 0) {
    index = 0;
  }
  if (index >= sorted.length) {
    index = sorted.length - 1;
  }
  return sorted[index];
}

List<double> _measureMs<T>(
  T Function() body, {
  required int warmups,
  required int reps,
}) {
  for (var i = 0; i < warmups; i++) {
    body();
  }
  final samples = <double>[];
  for (var i = 0; i < reps; i++) {
    final stopwatch = Stopwatch()..start();
    body();
    stopwatch.stop();
    samples.add(stopwatch.elapsedMicroseconds / 1000.0);
  }
  return samples;
}

/// Canonical checksum over cluster membership as hash multisets (not input
/// positions), so a reordered run of the same multiset must match exactly.
int _groupsChecksum(List<List<int>> groups, List<int> hashes) {
  final canonical =
      <List<int>>[
        for (final group in groups)
          (group.map((index) => hashes[index]).toList()..sort()),
      ]..sort((first, second) {
        if (first.length != second.length) {
          return first.length.compareTo(second.length);
        }
        for (var i = 0; i < first.length; i++) {
          if (first[i] != second[i]) {
            return first[i].compareTo(second[i]);
          }
        }
        return 0;
      });
  var sum = 7;
  for (final group in canonical) {
    for (final hash in group) {
      sum =
          ((sum * 1000003) ^ (hash & 0x7FFFFFFFFFFFFFFF)) & 0x7FFFFFFFFFFFFFFF;
    }
    sum = ((sum * 1000003) ^ group.length) & 0x7FFFFFFFFFFFFFFF;
  }
  return (sum ^ (canonical.length * 7919)) & 0x7FFFFFFFFFFFFFFF;
}

/// Independent Hamming oracle: 64-bit popcount via [BigInt], sharing no code
/// with the production SWAR [hammingDistance].
int _oracleHamming(int a, int b) {
  var x = BigInt.from(a ^ b).toUnsigned(64);
  var count = 0;
  while (x != BigInt.zero) {
    if ((x & BigInt.one) == BigInt.one) {
      count++;
    }
    x = x >> 1;
  }
  return count;
}

/// Brute-force O(n^2) clustering over the oracle distance. Only for small
/// populations; the production BK-tree path must agree exactly.
List<List<int>> _oracleClusters(List<int> hashes, int threshold) {
  final parent = List<int>.generate(hashes.length, (i) => i);
  int find(int x) {
    while (parent[x] != x) {
      parent[x] = parent[parent[x]];
      x = parent[x];
    }
    return x;
  }

  for (var i = 0; i < hashes.length; i++) {
    for (var j = i + 1; j < hashes.length; j++) {
      if (_oracleHamming(hashes[i], hashes[j]) <= threshold) {
        final rootI = find(i);
        final rootJ = find(j);
        if (rootI != rootJ) {
          parent[rootJ] = rootI;
        }
      }
    }
  }
  final byRoot = <int, List<int>>{};
  for (var i = 0; i < hashes.length; i++) {
    byRoot.putIfAbsent(find(i), () => []).add(i);
  }
  return byRoot.values.where((group) => group.length >= 2).toList();
}

void main() {
  group('duplicate clusterer baselines', () {
    test('cluster scales across sizes, densities, radii', () {
      final radii = DuplicateSensitivity.values
          .map((sensitivity) => sensitivity.threshold)
          .toList();
      expect(radii, <int>[4, 8, 12]);
      const sizes = [1000, 10000, 50000];
      // 1k medians per density/radius, for the scaling-ratio column.
      final kiloMedians = <String, double>{};

      for (final size in sizes) {
        final warmups = size <= 1000 ? 2 : 1;
        // 50k is timed with 2 reps; the four construction-quadratic
        // sparse/dense wide-radius cells are skipped (see file doc), the
        // retained 50k cells dominate the remaining runtime.
        final reps = size <= 1000
            ? 5
            : size <= 10000
            ? 3
            : 2;
        final populations = <String, List<int>>{
          'mixed': _mixed(size, _seedMixed),
          'sparse': _sparse(size, _seedSparse),
          'dense': _dense(size, _seedDense),
          'repeated': _repeated(size, _seedRepeated),
        };
        populations['reordered'] = _reordered(
          populations['mixed']!,
          _seedShuffle,
        );
        for (final density in populations.entries) {
          for (final radius in radii) {
            // Heavy-cell exclusion (see file doc): 50k sparse/dense at r=8/12
            // are quadratic-by-construction and would push this file past its
            // timeout. The skip is printed; every retained cell keeps its
            // determinism/checksum gates, and wide-radius agreement is covered
            // by the tight-neighborhood oracle test below.
            if (size == 50000 &&
                (density.key == 'sparse' || density.key == 'dense') &&
                radius >= 8) {
              // ignore: avoid_print
              print(
                'cluster size=$size density=${density.key} radius=$radius '
                'SKIPPED construction-quadratic '
                '(covered by tight-neighborhood oracle)',
              );
              continue;
            }
            final hashes = density.value;
            final checksums = <int>[];
            var groupCount = 0;
            var memberCount = 0;
            final samples = _measureMs(
              () {
                final groups = clusterHashIndexes(hashes, radius);
                checksums.add(_groupsChecksum(groups, hashes));
                groupCount = groups.length;
                memberCount = groups.fold<int>(0, (sum, group) {
                  return sum + group.length;
                });
                // Partition invariant: every grouped index is in range and
                // appears exactly once.
                final seen = <int>{};
                for (final group in groups) {
                  for (final index in group) {
                    expect(index, inInclusiveRange(0, hashes.length - 1));
                    expect(seen.add(index), isTrue);
                  }
                }
              },
              warmups: warmups,
              reps: reps,
            );
            // Determinism gate: every rep computes identical membership.
            expect(
              checksums.toSet(),
              hasLength(1),
              reason:
                  'nondeterministic groups size=$size '
                  '${density.key} r=$radius',
            );
            final median = _median(samples);
            if (size == 1000) {
              kiloMedians['${density.key}/$radius'] = median;
            }
            final kilo = kiloMedians['${density.key}/$radius'] ?? median;
            // ignore: avoid_print
            print(
              'cluster size=$size density=${density.key} radius=$radius '
              'medianMs=${median.toStringAsFixed(2)} '
              'p95Ms=${_p95(samples).toStringAsFixed(2)} '
              'scaleVs1k=${(median / kilo).toStringAsFixed(2)}x '
              'groups=$groupCount members=$memberCount '
              'checksum=${checksums.first}',
            );

            // Membership gates (deterministic, no timing):
            // - repeated populations collapse to one group at every radius
            //   (the 8 pool hashes sit within radius 12 by construction
            //   only when generated so; instead assert all rows grouped).
            // - reordered multiset must match mixed membership exactly.
            if (density.key == 'repeated') {
              expect(
                memberCount,
                size,
                reason: 'repeated rows must all group at r=$radius',
              );
            }
            if (density.key == 'reordered') {
              final mixedChecksum = _groupsChecksum(
                clusterHashIndexes(populations['mixed']!, radius),
                populations['mixed']!,
              );
              expect(
                checksums.first,
                mixedChecksum,
                reason: 'reordered must match mixed membership r=$radius',
              );
            }
          }
        }
      }
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('pairwise oracle agrees on small populations', () {
      const size = 200;
      final populations = <String, List<int>>{
        'mixed': _mixed(size, _seedMixed),
        'sparse': _sparse(size, _seedSparse),
        'dense': _dense(size, _seedDense),
        'repeated': _repeated(size, _seedRepeated),
      };
      for (final density in populations.entries) {
        for (final radius in [4, 8, 12]) {
          final hashes = density.value;
          final actual = clusterHashIndexes(hashes, radius);
          final expected = _oracleClusters(hashes, radius);
          expect(
            _groupsChecksum(actual, hashes),
            _groupsChecksum(expected, hashes),
            reason:
                'oracle mismatch ${density.key} r=$radius '
                '(${actual.length} vs ${expected.length} groups)',
          );
          // ignore: avoid_print
          print(
            'oracle size=$size density=${density.key} radius=$radius '
            'groups=${actual.length} checksum='
            '${_groupsChecksum(actual, hashes)}',
          );
        }
      }
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('tight neighborhoods agree with oracle at every radius', () {
      // Fast stand-in for the skipped construction-quadratic cells: 8
      // centers with pairwise distance >= 24, 60 points each within <=3
      // flips of their center (480 rows). Within-neighborhood spread is <=6,
      // so at r=12 each neighborhood is a clique (exactly 8 groups of 60)
      // while cross-neighborhood pairs stay apart (>= 24 - 6 = 18 > 12).
      // Production must match the brute-force oracle exactly — non-trivial
      // multi-group agreement in milliseconds instead of minutes.
      final bits = _Bits(0x71C3A55E1CB7D9F1);
      final centers = <int>[];
      var guard = 0;
      while (centers.length < 8 && guard++ < 100000) {
        final candidate = bits.next();
        var separated = true;
        for (final center in centers) {
          if (_oracleHamming(candidate, center) < 24) {
            separated = false;
            break;
          }
        }
        if (separated) {
          centers.add(candidate);
        }
      }
      expect(
        centers,
        hasLength(8),
        reason: 'greedy sampler must find 8 centers >= 24 apart',
      );
      var minCenterDist = 64;
      for (var i = 0; i < centers.length; i++) {
        for (var j = i + 1; j < centers.length; j++) {
          final dist = _oracleHamming(centers[i], centers[j]);
          if (dist < minCenterDist) {
            minCenterDist = dist;
          }
        }
      }
      expect(minCenterDist, greaterThanOrEqualTo(24));
      final hashes = <int>[];
      for (final center in centers) {
        for (var k = 0; k < 60; k++) {
          final flips = 1 + (bits.next() & 0x7FFFFFFFFFFFFFFF) % 3;
          var point = center;
          final used = <int>{};
          for (var f = 0; f < flips; f++) {
            var bit = (bits.next() & 0x7FFFFFFFFFFFFFFF) % 64;
            while (!used.add(bit)) {
              bit = (bit + 1) % 64;
            }
            point ^= (1 << bit);
          }
          hashes.add(point);
        }
      }
      expect(hashes, hasLength(480));
      var maxWithinDist = 0;
      for (var c = 0; c < 8; c++) {
        for (var i = c * 60; i < (c + 1) * 60; i++) {
          final dist = _oracleHamming(hashes[i], centers[c]);
          if (dist > maxWithinDist) {
            maxWithinDist = dist;
          }
        }
      }
      expect(maxWithinDist, lessThanOrEqualTo(3));
      for (final radius in [4, 8, 12]) {
        final stopwatch = Stopwatch()..start();
        final actual = clusterHashIndexes(hashes, radius);
        stopwatch.stop();
        final actualChecksum = _groupsChecksum(actual, hashes);
        final expected = _oracleClusters(hashes, radius);
        expect(
          actualChecksum,
          _groupsChecksum(expected, hashes),
          reason:
              'tight-neighborhood oracle mismatch r=$radius '
              '(${actual.length} vs ${expected.length} groups)',
        );
        final members = actual.fold<int>(0, (sum, group) => sum + group.length);
        if (radius == 12) {
          // Each neighborhood is a clique at r=12 (spread <= 6) and
          // neighborhoods stay disjoint (gap >= 18 > 12).
          expect(actual, hasLength(8), reason: 'r=12 must resolve 8 groups');
          expect(members, 480, reason: 'r=12 must group every row');
        } else {
          expect(actual, isNotEmpty, reason: 'r=$radius must group something');
        }
        // ignore: avoid_print
        print(
          'tight-neighborhood radius=$radius groups=${actual.length} '
          'members=$members '
          'prodMs=${(stopwatch.elapsedMicroseconds / 1000.0).toStringAsFixed(1)} '
          'checksum=$actualChecksum',
        );
      }
      // ignore: avoid_print
      print(
        'tight-neighborhood minCenterDist=$minCenterDist '
        'maxWithinDist=$maxWithinDist size=${hashes.length}',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('index build, steady-query split and amortized batch queries', () {
      final radii = DuplicateSensitivity.values
          .map((sensitivity) => sensitivity.threshold)
          .toList();
      const sizes = [1000, 10000, 50000];
      const queryCounts = [1, 16, 64];
      final queryBits = _Bits(_seedQueries);
      final allQueries = List<int>.generate(64, (_) => queryBits.next());

      for (final size in sizes) {
        final populations = <String, List<int>>{
          'mixed': _mixed(size, _seedMixed),
          'sparse': _sparse(size, _seedSparse),
          'dense': _dense(size, _seedDense),
          'repeated': _repeated(size, _seedRepeated),
        };
        for (final density in populations.entries) {
          final hashes = density.value;
          for (final radius in radii) {
            final buildSamples = _measureMs(
              () {
                HammingHashIndex(hashes);
              },
              warmups: 1,
              reps: size <= 10000 ? 3 : 2,
            );
            final index = HammingHashIndex(hashes);
            // Steady-state query cost: 2 warmups already ran on this index,
            // so the lazily-built BK-tree (if this path needs one) is built
            // during warmup and the samples below exclude it. Construction
            // medians likewise exclude the deferred build; the first
            // tree-path query in production carries it (see class doc).
            final steadyQuerySamples = _measureMs(
              () {
                index.within(allQueries.first, radius);
              },
              warmups: 2,
              reps: 5,
            );
            // Planted queries: derived from real population members at
            // fixed small distances (exact, 2-bit, 10-bit flips), so the
            // index-vs-flat gate below cannot pass vacuously — the exact
            // and 2-flip plants match at every radius (4/8/12), the 10-flip
            // plant at r=12. Random 64-bit queries almost never hit, so
            // without these the gate reduces to 0 == 0.
            final planted = <int>[
              hashes[0],
              hashes[7] ^ 0x3,
              hashes[13] ^ 0x3FF,
            ];
            var plantedIndexed = 0;
            var plantedFlat = 0;
            for (final query in planted) {
              plantedIndexed += index.within(query, radius).length;
              for (final hash in hashes) {
                if (hammingDistance(hash, query) <= radius) {
                  plantedFlat++;
                }
              }
            }
            expect(
              plantedIndexed,
              plantedFlat,
              reason:
                  'planted index/scan agreement size=$size '
                  '${density.key} r=$radius',
            );
            expect(
              plantedIndexed,
              greaterThan(0),
              reason:
                  'planted queries must hit size=$size '
                  '${density.key} r=$radius',
            );

            for (final queryCount in queryCounts) {
              final queries = allQueries.sublist(0, queryCount);
              final indexedSamples = _measureMs(
                () {
                  var matches = 0;
                  for (final query in queries) {
                    matches += index.within(query, radius).length;
                  }
                  return matches;
                },
                warmups: 1,
                reps: size <= 10000 ? 5 : 3,
              );
              // Flat-scan checksum: same production primitive, so this
              // proves the index returns exactly what a scan finds.
              var flatMatches = 0;
              for (final query in queries) {
                for (final hash in hashes) {
                  if (hammingDistance(hash, query) <= radius) {
                    flatMatches++;
                  }
                }
              }
              var indexedMatches = 0;
              for (final query in queries) {
                indexedMatches += index.within(query, radius).length;
              }
              expect(
                indexedMatches,
                flatMatches,
                reason:
                    'index/scan checksum size=$size '
                    '${density.key} r=$radius q=$queryCount',
              );
              final batchMedian = _median(indexedSamples);
              // ignore: avoid_print
              print(
                'index size=$size density=${density.key} radius=$radius '
                'queries=$queryCount strategy=${index.queryStrategy(radius)} '
                'buildMedianMs=${_median(buildSamples).toStringAsFixed(2)} '
                'steadyQueryMedianMs='
                '${_median(steadyQuerySamples).toStringAsFixed(3)} '
                'batchMedianMs=${batchMedian.toStringAsFixed(2)} '
                'amortizedPerQueryMs='
                '${(batchMedian / queryCount).toStringAsFixed(3)} '
                'checksum=$indexedMatches',
              );
            }
          }
        }
      }
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('dense wide-radius proxy agreement above oracle scale', () {
      // The 50k sparse/dense r8/r12 cluster cells are skipped as
      // construction-quadratic; the tight-neighborhood oracle covers
      // agreement on 480 rows. This proxy covers dense r12 one order of
      // magnitude higher (5k, ~1s from the measured 10k scaling) with the
      // same flat-scan agreement + determinism gates used elsewhere here.
      final hashes = _dense(5000, _seedDense);
      const radius = 12;
      final index = HammingHashIndex(hashes);
      var indexedTotal = 0;
      var flatTotal = 0;
      for (var i = 0; i < hashes.length; i += 50) {
        final query = hashes[i] ^ 0xF; // 4 flips: hits at r=12.
        indexedTotal += index.within(query, radius).length;
        for (final hash in hashes) {
          if (hammingDistance(hash, query) <= radius) {
            flatTotal++;
          }
        }
      }
      expect(
        indexedTotal,
        flatTotal,
        reason: 'dense-5k proxy index/scan agreement r=12',
      );
      expect(indexedTotal, greaterThan(0));
      final first = clusterHashIndexes(hashes, radius);
      final second = clusterHashIndexes(hashes, radius);
      expect(
        _groupsChecksum(first, hashes),
        _groupsChecksum(second, hashes),
        reason: 'dense-5k proxy determinism r=12',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));
  });
}
