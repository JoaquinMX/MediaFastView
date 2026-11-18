import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/data/services/duplicate_clusterer.dart';

import '../duplicate_test_helpers.dart';

void main() {
  const clusterer = DuplicateClusterer();

  Set<String> idsOf(List candidates) =>
      candidates.map((c) => c.id as String).toSet();

  group('DuplicateClusterer', () {
    test('groups hashes within the threshold', () {
      final groups = clusterer.cluster([
        buildCandidate('a', 0),
        buildCandidate('b', 3), // 2 bits from a
      ], 8);
      expect(groups, hasLength(1));
      expect(idsOf(groups.single), {'a', 'b'});
    });

    test('drops singletons and keeps distant items out', () {
      final groups = clusterer.cluster([
        buildCandidate('a', 0),
        buildCandidate('b', 0),
        buildCandidate('c', 0xFFFF), // 16 bits away
      ], 8);
      expect(groups, hasLength(1));
      expect(idsOf(groups.single), {'a', 'b'});
    });

    test('links transitively through a shared neighbour', () {
      // a~b (2), b~c (2), but a~c (4). At threshold 3 the chain still unites all.
      final groups = clusterer.cluster([
        buildCandidate('a', 0), // 000000
        buildCandidate('b', 3), // 000011
        buildCandidate('c', 27), // 011011
      ], 3);
      expect(groups, hasLength(1));
      expect(idsOf(groups.single), {'a', 'b', 'c'});
    });

    test('threshold 0 groups only identical hashes', () {
      final groups = clusterer.cluster([
        buildCandidate('a', 0),
        buildCandidate('b', 0),
        buildCandidate('c', 1),
      ], 0);
      expect(groups, hasLength(1));
      expect(idsOf(groups.single), {'a', 'b'});
    });

    test('handles signed 64-bit hashes and threshold boundaries', () {
      final hashes = <int>[-1, -2, 0x7FFFFFFFFFFFFFFF, 0];
      expect(clusterHashIndexes(hashes, 0), isEmpty);
      expect(clusterHashIndexes(hashes, 1), [
        <int>[0, 1, 2],
      ]);
    });

    test('threshold 64 and above groups every pair', () {
      final hashes = <int>[-1, -2, 0x7FFFFFFFFFFFFFFF, 0];
      // The maximum Hamming distance over 64-bit pairs is 64, so the >=64
      // match-everything path yields a single group in input order.
      expect(clusterHashIndexes(hashes, 64), [
        <int>[0, 1, 2, 3],
      ]);
      expect(clusterHashIndexes(hashes, 100), [
        <int>[0, 1, 2, 3],
      ]);
    });

    test('reordered multisets preserve deterministic component membership', () {
      final first = <int>[0, 1, 3, 0xFFFF, 0xFFFE, 27];
      final reordered = <int>[0xFFFE, 3, 0xFFFF, 27, 1, 0];

      List<List<int>> members(List<List<int>> groups, List<int> hashes) {
        final result = <List<int>>[
          for (final group in groups)
            (group.map((index) => hashes[index]).toList()..sort()),
        ];
        result.sort((a, b) => a.first.compareTo(b.first));
        return result;
      }

      for (final threshold in [0, 1, 2, 3, 4, 8, 12]) {
        final actual = members(clusterHashIndexes(first, threshold), first);
        // Repeat stability over a defensive copy: a second call over equal
        // input must agree, AND the call must never mutate its input. The
        // posting-list dedup builds its own map; an in-place sort here
        // would corrupt the caller's row order and fail the snapshot gate.
        final probe = List<int>.of(first);
        final repeated = members(
          clusterHashIndexes(probe, threshold),
          probe,
        );
        expect(
          probe,
          first,
          reason: 'clusterHashIndexes must not mutate its input',
        );
        expect(repeated, actual);
        final shuffled = members(
          clusterHashIndexes(reordered, threshold),
          reordered,
        );
        expect(repeated, actual);
        expect(shuffled, actual);
      }
    });

    test('returns nothing for fewer than two candidates', () {
      expect(clusterer.cluster([buildCandidate('a', 0)], 8), isEmpty);
      expect(clusterer.cluster([], 8), isEmpty);
    });

    test('separates two independent clusters', () {
      final groups = clusterer.cluster([
        buildCandidate('a', 0),
        buildCandidate('b', 1),
        buildCandidate('x', 0xFFFF),
        buildCandidate('y', 0xFFFE), // 1 bit from x
      ], 4);
      expect(groups, hasLength(2));
      // Sets compare by identity, so normalise to sorted lists before matching.
      final grouped = groups.map((g) => idsOf(g).toList()..sort()).toList();
      expect(
        grouped,
        containsAll([
          ['a', 'b'],
          ['x', 'y'],
        ]),
      );
    });

    test('handles a large exact-hash set without quadratic expansion', () {
      final hashes = List<int>.filled(10000, 0x1234);

      final groups = clusterHashIndexes(hashes, 0);

      expect(groups, hasLength(1));
      expect(groups.single, hasLength(hashes.length));
    });

    test('handles large repeated near-hash sets without pair expansion', () {
      final hashes = <int>[
        ...List<int>.filled(5000, 0x1234),
        ...List<int>.filled(5000, 0x1235),
      ];

      final groups = clusterHashIndexes(hashes, 1);

      expect(groups, hasLength(1));
      expect(groups.single, hasLength(hashes.length));
    });

    test('clustering matches exhaustive connected components', () {
      // Independent oracle: exhaustive pairwise union-find driven by a
      // BigInt string bit-count, not by hammingDistance or the BK-tree.
      List<List<int>> exhaustiveComponents(List<int> hashes, int threshold) {
        int referenceHamming(int a, int b) {
          final x =
              (BigInt.from(a) ^ BigInt.from(b)) &
              BigInt.parse('FFFFFFFFFFFFFFFF', radix: 16);
          return x
              .toRadixString(2)
              .split('')
              .where((char) => char == '1')
              .length;
        }

        final parent = List<int>.generate(hashes.length, (i) => i);
        int find(int x) {
          while (parent[x] != x) {
            parent[x] = parent[parent[x]];
            x = parent[x];
          }
          return x;
        }

        void unite(int a, int b) {
          parent[find(a)] = find(b);
        }

        for (var i = 0; i < hashes.length; i++) {
          for (var j = i + 1; j < hashes.length; j++) {
            if (referenceHamming(hashes[i], hashes[j]) <= threshold) {
              unite(i, j);
            }
          }
        }
        final byRoot = <int, List<int>>{};
        for (var i = 0; i < hashes.length; i++) {
          byRoot.putIfAbsent(find(i), () => []).add(i);
        }
        return byRoot.values.where((group) => group.length >= 2).toList();
      }

      List<List<int>> normalize(List<List<int>> groups) {
        final sorted = groups
            .map((group) => List<int>.from(group)..sort())
            .toList();
        sorted.sort((a, b) => a.first.compareTo(b.first));
        return sorted;
      }

      var state = 0x2545F4914F6CDD1D;
      int nextHash() {
        state =
            (state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
            0x7FFFFFFFFFFFFFFF;
        state =
            (state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
            0x7FFFFFFFFFFFFFFF;
        return state - (1 << 62);
      }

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
        'transitive chain': <int>[0, 3, 27, 27 ^ 48, 27 ^ 48 ^ 384],
        // a~b (2), b~c (2)... each link 2 bits, ends far apart.
        'repeated with neighbours': <int>[
          ...List<int>.filled(50, 0x1234),
          ...List<int>.filled(50, 0x1235),
          0xFFFF,
          -1,
        ],
        'sparse random': List<int>.generate(120, (_) => nextHash()),
        'dense ball': List<int>.generate(120, (_) => nextHash() & 0xFF),
      };

      for (final entry in populations.entries) {
        for (final threshold in [0, 1, 3, 4, 8, 12]) {
          expect(
            normalize(clusterHashIndexes(entry.value, threshold)),
            normalize(exhaustiveComponents(entry.value, threshold)),
            reason: 'population=${entry.key} threshold=$threshold',
          );
        }
      }
    });
  });
}
