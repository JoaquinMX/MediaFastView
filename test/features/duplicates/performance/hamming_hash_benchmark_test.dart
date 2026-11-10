import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/duplicate_clusterer.dart';
import 'package:media_fast_view/features/duplicates/data/services/hamming_hash_index.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';

// The pre-optimisation 64-step popcount, kept here as the identical-harness
// baseline. Production code must beat this by >= 20% median.
int _baselineHamming64(int a, int b) {
  var x = a ^ b;
  var count = 0;
  for (var i = 0; i < 64; i++) {
    count += x & 1;
    x >>>= 1;
  }
  return count;
}

/// Deterministic 64-bit LCG spanning negatives and the sign bit.
class _Bits {
  _Bits(this._state);
  int _state;
  int next() {
    _state = (_state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
        0x7FFFFFFFFFFFFFFF;
    _state = (_state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
        0x7FFFFFFFFFFFFFFF;
    final hi = _state;
    _state = (_state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
        0x7FFFFFFFFFFFFFFF;
    return ((hi << 31) ^ _state) - (1 << 62);
  }
}

List<int> _sparse(int n, int seed) {
  final bits = _Bits(seed);
  return List<int>.generate(n, (_) => bits.next());
}

List<int> _dense(int n, int seed) {
  final bits = _Bits(seed);
  final base = bits.next();
  // Everything sits within 16 bits of [base]: a dense Hamming ball where a
  // tree cannot prune and a scan is expected to hold its own.
  return List<int>.generate(n, (_) => base ^ (bits.next() & 0xFFFF));
}

List<int> _repeated(int n, int seed) {
  final bits = _Bits(seed);
  final pool = List<int>.generate(8, (_) => bits.next());
  return List<int>.generate(n, (i) => pool[i % pool.length]);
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

List<double> _measure(int Function() body, {int warmups = 3, int reps = 10}) {
  for (var i = 0; i < warmups; i++) {
    body();
  }
  final samples = <double>[];
  for (var i = 0; i < reps; i++) {
    final stopwatch = Stopwatch()..start();
    body();
    stopwatch.stop();
    samples.add(stopwatch.elapsedMicroseconds.toDouble());
  }
  return samples;
}

void main() {
  group('hamming benchmarks', () {
    test(
      'shared Hamming-count time beats the 64-step baseline by >= 20%',
      () {
        final bits = _Bits(0x123456789ABCDEF);
        const pairCount = 200000;
        final aValues = List<int>.generate(pairCount, (_) => bits.next());
        final bValues = List<int>.generate(pairCount, (_) => bits.next());

        int baselineBody() {
          var sum = 0;
          for (var i = 0; i < pairCount; i++) {
            sum += _baselineHamming64(aValues[i], bValues[i]);
          }
          return sum;
        }

        int branchBody() {
          var sum = 0;
          for (var i = 0; i < pairCount; i++) {
            sum += hammingDistance(aValues[i], bValues[i]);
          }
          return sum;
        }

        // Interleave reps so a drifting machine clock cannot favour either.
        for (var i = 0; i < 3; i++) {
          baselineBody();
          branchBody();
        }
        final baselineSamples = <double>[];
        final branchSamples = <double>[];
        for (var i = 0; i < 10; i++) {
          var stopwatch = Stopwatch()..start();
          final baselineSum = baselineBody();
          stopwatch.stop();
          baselineSamples.add(stopwatch.elapsedMicroseconds.toDouble());

          stopwatch = Stopwatch()..start();
          final branchSum = branchBody();
          stopwatch.stop();
          branchSamples.add(stopwatch.elapsedMicroseconds.toDouble());

          // Identical harnesses must agree on every count, not just timing.
          expect(branchSum, baselineSum, reason: 'rep $i checksum');
        }

        final baselineMedian = _median(baselineSamples);
        final branchMedian = _median(branchSamples);
        // ignore: avoid_print
        print(
          'hamming-count ${pairCount}pairs x10reps: '
          'baseline64 median=${baselineMedian.toStringAsFixed(0)}us '
          'p95=${_p95(baselineSamples).toStringAsFixed(0)}us '
          'branch median=${branchMedian.toStringAsFixed(0)}us '
          'p95=${_p95(branchSamples).toStringAsFixed(0)}us '
          'ratio=${(branchMedian / baselineMedian).toStringAsFixed(3)}',
        );
        expect(
          branchMedian,
          lessThanOrEqualTo(baselineMedian * 0.8),
          reason:
              'branch median ${branchMedian}us must be >=20% below baseline '
              'median ${baselineMedian}us',
        );
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );

    test(
      'index build/query timing with flat-vs-indexed crossover',
      () {
        const sizes = [1000, 10000, 50000];
        const thresholds = [4, 8, 12];
        final densities = <String, List<int> Function(int, int)>{
          'sparse': _sparse,
          'dense': _dense,
          'repeated': _repeated,
        };
        final queryBits = _Bits(0xFEDCBA987654321);
        final allQueries = List<int>.generate(200, (_) => queryBits.next());

        for (final size in sizes) {
          final queryCount = size <= 1000
              ? 200
              : size <= 10000
              ? 100
              : 50;
          final queries = allQueries.sublist(0, queryCount);
          for (final density in densities.entries) {
            final hashes = density.value(size, 0xABCDEF0123456789);
            for (final threshold in thresholds) {
              final buildSamples = _measure(() {
                final index = HammingHashIndex(hashes);
                return index.length;
              });
              final index = HammingHashIndex(hashes);

              int flatBody() {
                var matches = 0;
                for (final query in queries) {
                  for (final hash in hashes) {
                    if (hammingDistance(hash, query) <= threshold) {
                      matches++;
                    }
                  }
                }
                return matches;
              }

              int indexedBody() {
                var matches = 0;
                for (final query in queries) {
                  matches += index.within(query, threshold).length;
                }
                return matches;
              }

              final flatSamples = _measure(flatBody);
              final indexedSamples = _measure(indexedBody);

              // Consistency checks (not independent-oracle verification):
              // both the index and the brute-force scan below count through
              // the same production hammingDistance, so these prove the index
              // finds exactly what the scan finds. Absolute count correctness
              // against the independent BigInt oracle is pinned separately in
              // perceptual_hash_test; the shared primitive is identical here.
              expect(
                indexedBody(),
                flatBody(),
                reason: 'match checksum size=$size ${density.key} t=$threshold',
              );
              final oracle = <int>[];
              for (var i = 0; i < hashes.length; i++) {
                if (hammingDistance(hashes[i], queries.first) <= threshold) {
                  oracle.add(i);
                }
              }
              expect(
                index.within(queries.first, threshold),
                oracle,
                reason: 'exact rows size=$size ${density.key} t=$threshold',
              );

              final flatMedian = _median(flatSamples);
              final indexedMedian = _median(indexedSamples);
              final path = index.queryStrategy(threshold);
              final speedup = index.isFlat
                  ? 'n/a(same scan)'
                  : '${(flatMedian / indexedMedian).toStringAsFixed(2)}x';
              // ignore: avoid_print
              print(
                'hamming-index size=$size density=${density.key} '
                'threshold=$threshold strategy=${index.isFlat ? 'flat' : 'bk'} '
                'path=$path '
                'buildMedianUs=${_median(buildSamples).toStringAsFixed(0)} '
                'buildP95Us=${_p95(buildSamples).toStringAsFixed(0)} '
                'flatQueryMedianUs=${flatMedian.toStringAsFixed(0)} '
                'flatQueryP95Us=${_p95(flatSamples).toStringAsFixed(0)} '
                'indexedQueryMedianUs=${indexedMedian.toStringAsFixed(0)} '
                'indexedQueryP95Us=${_p95(indexedSamples).toStringAsFixed(0)} '
                'querySpeedup=$speedup',
              );

              // Structural gates (deterministic, timing-independent): the
              // measured crossover sends spread-out wide-radius queries to
              // the scan and clustered/repeated queries to the tree.
              if (size >= 10000 && density.key == 'sparse') {
                expect(
                  path,
                  threshold <= 4 ? 'tree' : 'scan',
                  reason: 'sparse path size=$size t=$threshold',
                );
              }
              if (size >= 10000 && density.key != 'sparse') {
                expect(
                  path,
                  'tree',
                  reason: '${density.key} path size=$size t=$threshold',
                );
              }
              // Timing gate only where the tree wins by orders of magnitude:
              // repeated/dense populations at scale. Sparse wide-radius is
              // reported, never gated — no index can prune random data at
              // radius 8+, the scan is the right answer there.
              if (size == 50000 && density.key != 'sparse') {
                expect(
                  indexedMedian,
                  lessThan(flatMedian * 0.5),
                  reason:
                      'indexed must beat flat on ${density.key} 50k '
                      't=$threshold',
                );
              }
            }
          }
        }
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );

    test(
      'repeated-hash clustering scales without quadratic expansion',
      () {
        final hashes = <int>[
          ...List<int>.filled(25000, 0x1234),
          ...List<int>.filled(25000, 0x1235),
        ];
        var stopwatch = Stopwatch()..start();
        final groups = clusterHashIndexes(hashes, 1);
        stopwatch.stop();
        final nearMs = stopwatch.elapsedMicroseconds / 1000;
        expect(groups, hasLength(1));
        expect(groups.single, hasLength(hashes.length));

        stopwatch = Stopwatch()..start();
        final exact = clusterHashIndexes(List<int>.filled(50000, 0x1234), 0);
        stopwatch.stop();
        final exactMs = stopwatch.elapsedMicroseconds / 1000;
        expect(exact, hasLength(1));
        expect(exact.single, hasLength(50000));

        // Reported, not gated: proves the outcome without a flaky time gate.
        // ignore: avoid_print
        print(
          'cluster repeated 50k: nearThresholdMs=${nearMs.toStringAsFixed(0)} '
          'exactThresholdMs=${exactMs.toStringAsFixed(0)}',
        );
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  });
}
