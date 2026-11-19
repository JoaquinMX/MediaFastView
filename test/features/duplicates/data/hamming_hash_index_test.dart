import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/hamming_hash_index.dart';

// Independent oracle: mask the xor to 64 bits with BigInt and count '1'
// characters. Shares nothing with the production SWAR popcount.
int _referenceHamming(int a, int b) {
  final x =
      (BigInt.from(a) ^ BigInt.from(b)) &
      BigInt.parse('FFFFFFFFFFFFFFFF', radix: 16);
  return x.toRadixString(2).split('').where((char) => char == '1').length;
}

List<int> _exhaustiveWithin(List<int> hashes, int hash, int threshold) {
  final results = <int>[];
  for (var i = 0; i < hashes.length; i++) {
    if (_referenceHamming(hashes[i], hash) <= threshold) {
      results.add(i);
    }
  }
  return results;
}

/// Deterministic 64-bit LCG spanning negative values and the sign bit.
class _DeterministicBits {
  _DeterministicBits(this._state);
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

void main() {
  group('HammingHashIndex', () {
    test('radius search returns every repeated-hash candidate', () {
      // A library of identical exports plus near neighbours: lookup must
      // return all 3000 rows sharing the exact hash, not one representative.
      final hashes = <int>[
        ...List<int>.filled(3000, 0x1234),
        ...List<int>.filled(200, 0x1235), // 1 bit away
        0xFFFF, // 11 bits away from 0x1234
        -1,
      ];
      final index = HammingHashIndex(hashes);

      final exact = index.within(0x1234, 0);
      expect(exact, hasLength(3000));
      expect(exact, List<int>.generate(3000, (i) => i));

      final radiusOne = index.within(0x1234, 1);
      expect(radiusOne, hasLength(3200));
      expect(radiusOne, List<int>.generate(3200, (i) => i));

      // The far items stay out at radius 1 but join at radius 12.
      expect(radiusOne, isNot(contains(3200)));
      final radiusTwelve = index.within(0x1234, 12);
      expect(radiusTwelve, contains(3200));
      expect(radiusTwelve, isNot(contains(3201)));
    });

    test('radius search matches exhaustive search', () {
      final random = _DeterministicBits(0x9E3779B97F4A7C15);
      final populations = <String, List<int>>{
        'edge values': <int>[
          0,
          0,
          1,
          -1,
          -1,
          1 << 63,
          0x7FFFFFFFFFFFFFFF,
          0x1234,
          0x1235,
        ],
        'sparse': List<int>.generate(300, (_) => random.next()),
        'dense': List<int>.generate(300, (_) => random.next() & 0xFFFF),
        'repeated': <int>[
          ...List<int>.filled(150, 0x1234),
          ...List<int>.filled(100, -1),
          ...List<int>.generate(50, (_) => random.next()),
        ],
      };
      final queries = <int>[0, -1, 1 << 63, 0x1234, random.next()];

      for (final entry in populations.entries) {
        final index = HammingHashIndex(entry.value);
        for (final threshold in [0, 1, 4, 8, 12]) {
          for (final query in queries) {
            expect(
              index.within(query, threshold),
              _exhaustiveWithin(entry.value, query, threshold),
              reason:
                  'population=${entry.key} threshold=$threshold query=$query',
            );
          }
        }
      }
    });

    test('honours threshold boundaries and degenerate inputs', () {
      final hashes = <int>[0, 0xF, 0xFF, -1, 1 << 63];
      final index = HammingHashIndex(hashes);

      // Exactly-at-threshold matches; one bit further does not. Note the
      // sign-bit hash is 1 bit from zero, so it joins every radius >= 1.
      expect(index.within(0, 4), [0, 1, 4]);
      expect(index.within(0, 8), [0, 1, 2, 4]);
      expect(index.within(0, 1), [0, 4]);
      expect(index.within(1 << 63, 0), [4]);

      // Sign-bit and all-one values behave like any other 64 bits.
      expect(index.within(-1, 64), [0, 1, 2, 3, 4]);
      expect(index.within(0, 63), [0, 1, 2, 4]);
      expect(HammingHashIndex(<int>[]).within(0, 8), isEmpty);
      expect(index.within(0, -1), isEmpty);
    });

    test('large indexes return every repeated-hash candidate', () {
      // Above the flat-scan crossover the BK-tree path must still expand
      // full posting lists for repeated hashes.
      final hashes = <int>[
        ...List<int>.filled(6000, 0x1234),
        ...List<int>.generate(2000, (i) => i),
      ];
      final index = HammingHashIndex(hashes);
      expect(index.isFlat, isFalse);
      expect(index.within(0x1234, 0), List<int>.generate(6000, (i) => i));
      expect(index.within(0x1234, 1), _exhaustiveWithin(hashes, 0x1234, 1));
    });

    test('picks the flat scan below the crossover and the tree above it', () {
      expect(HammingHashIndex(List<int>.filled(100, 7)).isFlat, isTrue);
      expect(HammingHashIndex(List<int>.filled(50000, 7)).isFlat, isFalse);
    });

    test('adapts scan-vs-tree to density and radius by measurement', () {
      final random = _DeterministicBits(0xC0FFEE123456789);
      // Spread-out data: the tree only pays off at tiny radii.
      final sparse = HammingHashIndex(
        List<int>.generate(8000, (_) => random.next()),
      );
      expect(sparse.isFlat, isFalse);
      expect(sparse.queryStrategy(4), 'tree');
      expect(sparse.queryStrategy(8), 'scan');
      expect(sparse.queryStrategy(12), 'scan');

      // Few distinct hashes: posting lists dominate, tree at every radius.
      final repeated = HammingHashIndex(<int>[
        ...List<int>.filled(7000, 0x1234),
        ...List<int>.generate(1000, (_) => random.next()),
      ]);
      expect(repeated.queryStrategy(4), 'tree');
      expect(repeated.queryStrategy(12), 'tree');

      // A clustered ball: the tree prunes at the root at every radius.
      final base = random.next();
      final dense = HammingHashIndex(
        List<int>.generate(8000, (_) => base ^ (random.next() & 0xFFFF)),
      );
      expect(dense.queryStrategy(8), 'tree');
      expect(dense.queryStrategy(12), 'tree');

      // Small populations always scan regardless of radius.
      final small = HammingHashIndex(
        List<int>.generate(300, (_) => random.next()),
      );
      expect(small.isFlat, isTrue);
      expect(small.queryStrategy(12), 'scan');
    });

    test('scan fallback at scale matches exhaustive search', () {
      final random = _DeterministicBits(0x5EED1234ABCD);
      final hashes = List<int>.generate(6000, (_) => random.next());
      final index = HammingHashIndex(hashes);
      expect(index.isFlat, isFalse);
      expect(index.queryStrategy(12), 'scan');
      for (final threshold in [0, 4, 8, 12]) {
        for (final query in [0, -1, random.next()]) {
          expect(
            index.within(query, threshold),
            _exhaustiveWithin(hashes, query, threshold),
            reason: 'threshold=$threshold query=$query',
          );
        }
      }
    });

    test('index snapshot is immune to later source mutation', () {
      // Small population: the flat index must hold its own copy.
      final smallSource = <int>[0, 0xF, 0xFF, -1, 1 << 63, 0x1234];
      final small = HammingHashIndex(smallSource);
      smallSource[0] = 0xDEAD;
      smallSource.add(0xBEEF);
      expect(small.length, 6);
      expect(small.within(0, 4), [0, 1, 4]);
      expect(small.within(-1, 64), [0, 1, 2, 3, 4, 5]);

      // Large repeated population: the adaptive index (distinct-scan path)
      // must not see source edits either.
      final largeSource = <int>[
        ...List<int>.filled(4500, 0x1234),
        ...List<int>.generate(500, (i) => i),
      ];
      final large = HammingHashIndex(largeSource);
      expect(large.isFlat, isFalse);
      largeSource[0] = -1;
      largeSource.addAll(List<int>.filled(1000, 9));
      expect(large.length, 5000);
      expect(large.within(0x1234, 0), List<int>.generate(4500, (i) => i));

      // Large spread population: the scan path also reads the frozen copy.
      final random = _DeterministicBits(0x5EED1234ABCD + 1);
      final spreadSource = List<int>.generate(5000, (_) => random.next());
      final frozen = List<int>.of(spreadSource);
      final spread = HammingHashIndex(spreadSource);
      for (var i = 0; i < spreadSource.length; i += 3) {
        spreadSource[i] = 0;
      }
      for (final threshold in [0, 4, 12]) {
        expect(
          spread.within(0x1234, threshold),
          _exhaustiveWithin(frozen, 0x1234, threshold),
          reason: 'threshold=$threshold',
        );
      }
    });

    test('flat-vs-adaptive crossover at 4096 entries', () {
      expect(HammingHashIndex(List<int>.filled(4095, 7)).isFlat, isTrue);
      expect(HammingHashIndex(List<int>.filled(4096, 7)).isFlat, isTrue);
      expect(HammingHashIndex(List<int>.filled(4097, 7)).isFlat, isFalse);

      // Exactness on both sides of the boundary against the oracle.
      final random = _DeterministicBits(0xB04D425);
      for (final n in [4095, 4096, 4097, 4200]) {
        final hashes = List<int>.generate(n, (_) => random.next());
        final index = HammingHashIndex(hashes);
        expect(index.length, n);
        expect(index.isFlat, n <= 4096);
        for (final threshold in [0, 4, 12]) {
          for (final query in [0, -1, 0x1234]) {
            expect(
              index.within(query, threshold),
              _exhaustiveWithin(hashes, query, threshold),
              reason: 'n=$n threshold=$threshold query=$query',
            );
          }
        }
      }
    });

    test('density edges select the measured path', () {
      final random = _DeterministicBits(0xDE0517ED);
      // Exactly 32 distinct values in the 256-entry probe: still few-distinct,
      // so the indexed path serves every radius even though the spread is wide.
      final edge32 = <int>[
        ...List<int>.generate(256, (i) => (i % 32) * 0x0101010101010101),
        ...List<int>.generate(8000, (_) => random.next()),
      ];
      final index32 = HammingHashIndex(edge32);
      expect(index32.isFlat, isFalse);
      expect(index32.queryStrategy(4), 'tree');
      expect(index32.queryStrategy(12), 'tree');
      for (final query in [0, 0x0101010101010101, -1]) {
        expect(
          index32.within(query, 12),
          _exhaustiveWithin(edge32, query, 12),
          reason: 'query=$query',
        );
      }

      // 33 probe-distinct values with a wide spread: no longer few-distinct
      // and not clustered, so wide radii scan while tiny radii use the tree.
      final spaced33 = List<int>.generate(33, (i) => i * 0x0101010101010101);
      final edge33 = <int>[
        ...spaced33,
        ...List<int>.generate(223, (_) => random.next()),
        ...List<int>.generate(8000, (_) => random.next()),
      ];
      final index33 = HammingHashIndex(edge33);
      expect(index33.isFlat, isFalse);
      expect(index33.queryStrategy(4), 'tree');
      expect(index33.queryStrategy(12), 'scan');
      for (final threshold in [0, 4, 12]) {
        expect(
          index33.within(0, threshold),
          _exhaustiveWithin(edge33, 0, threshold),
          reason: 'threshold=$threshold',
        );
      }
    });

    test('one index answers changing radii exactly', () {
      // Repeated-heavy adaptive index queried across radii on one instance:
      // result sets grow monotonically and always match the oracle.
      final hashes = <int>[
        ...List<int>.filled(5000, 0x1234),
        ...List<int>.generate(2000, (i) => i * 7919),
      ];
      final index = HammingHashIndex(hashes);
      expect(index.isFlat, isFalse);
      List<int>? previous;
      for (final threshold in [0, 1, 2, 4, 8, 12, 16, 63, 64]) {
        final results = index.within(0x1234, threshold);
        expect(
          results,
          _exhaustiveWithin(hashes, 0x1234, threshold),
          reason: 'threshold=$threshold',
        );
        for (var i = 1; i < results.length; i++) {
          expect(results[i], greaterThan(results[i - 1]));
        }
        if (previous != null) {
          expect(results.length, greaterThanOrEqualTo(previous.length));
          for (final row in previous) {
            expect(results, contains(row));
          }
        }
        previous = results;
      }
      expect(previous, hasLength(hashes.length));
      expect(index.within(0x1234, -1), isEmpty);
      // Same index, different query hash and radius after wide queries.
      expect(index.within(0, 0), _exhaustiveWithin(hashes, 0, 0));
    });

    test('misleading leading samples still return exact rows', () {
      final random = _DeterministicBits(0x15EAD);
      // Leading repeats suggest few-distinct, but the tail is diverse: the
      // probe classification misses, and lookup must still be exact (via the
      // tree fallback, never via shared representative-only results).
      final hidesDiversity = <int>[
        ...List<int>.filled(256, 0xABCD),
        ...List<int>.generate(6000, (_) => random.next()),
      ];
      final hiddenIndex = HammingHashIndex(hidesDiversity);
      expect(hiddenIndex.isFlat, isFalse);
      expect(hiddenIndex.queryStrategy(12), 'tree');
      for (final threshold in [0, 4, 12]) {
        for (final query in [0xABCD, 0, -1]) {
          expect(
            hiddenIndex.within(query, threshold),
            _exhaustiveWithin(hidesDiversity, query, threshold),
            reason: 'threshold=$threshold query=$query',
          );
        }
      }

      // Leading cluster suggests a Hamming ball, but the tail is spread out.
      final base = random.next();
      final hidesSpread = <int>[
        ...List<int>.generate(256, (_) => base ^ (random.next() & 0xFF)),
        ...List<int>.generate(6000, (_) => random.next()),
      ];
      final spreadIndex = HammingHashIndex(hidesSpread);
      expect(spreadIndex.queryStrategy(12), 'tree');
      for (final threshold in [0, 4, 12]) {
        for (final query in [base, 0, -1]) {
          expect(
            spreadIndex.within(query, threshold),
            _exhaustiveWithin(hidesSpread, query, threshold),
            reason: 'threshold=$threshold query=$query',
          );
        }
      }
    });

    test('signed values above the crossover match the oracle', () {
      final random = _DeterministicBits(0x519ED1234);
      final hashes = <int>[
        0,
        -1,
        1 << 63,
        0x7FFFFFFFFFFFFFFF,
        -0x1234,
        ...List<int>.filled(3000, -1),
        ...List<int>.generate(3000, (_) => random.next()),
      ];
      final index = HammingHashIndex(hashes);
      expect(index.isFlat, isFalse);
      for (final threshold in [0, 1, 4, 63, 64]) {
        for (final query in [0, -1, 1 << 63, random.next()]) {
          expect(
            index.within(query, threshold),
            _exhaustiveWithin(hashes, query, threshold),
            reason: 'threshold=$threshold query=$query',
          );
        }
      }
      expect(index.within(0, -5), isEmpty);
      expect(index.within(-1, 64), List<int>.generate(hashes.length, (i) => i));
    });
  });
}
