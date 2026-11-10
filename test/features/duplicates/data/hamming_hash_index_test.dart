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
      expect(
        index.within(0x1234, 1),
        _exhaustiveWithin(hashes, 0x1234, 1),
      );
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
  });
}
