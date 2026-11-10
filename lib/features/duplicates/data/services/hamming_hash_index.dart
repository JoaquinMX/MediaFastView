import '../../domain/entities/perceptual_hash.dart' show hammingDistance;

/// Below this many entries a linear scan answers in well under a millisecond
/// and needs no build step, so no tree is built. Measured query tables only
/// start diverging above this size (see `hamming_hash_benchmark_test`).
const int _flatScanCrossover = 4096;

/// Number of leading entries probed to characterise a large population.
const int _probeSampleSize = 256;

/// A large population with this few distinct hashes in the probe is served by
/// the tree at every radius: queries collapse onto a few posting lists (the
/// repeated-exports case, where the tree beats a scan ~100x).
const int _fewDistinctCutoff = 32;

/// A large population whose mean distance from the first hash is at most this
/// is a Hamming ball the tree prunes at the root: the tree wins at every
/// radius (measured ~100-180x on 16-bit balls).
const int _clusteredSpreadCutoff = 20;

/// On spread-out (random-like) data the tree only pays off for tiny radii —
/// measured: at 50k entries the tree beats a scan 1.36x at radius 4 but loses
/// 3-6x at radius 8+. Above this radius a spread-out population is scanned.
const int _smallRadiusCutoff = 4;

/// An immutable exact-radius index over 64-bit perceptual hashes.
///
/// Build once from [hashes], then answer `within` queries: every input index
/// whose stored hash is at most [threshold] bits away from the query hash, in
/// ascending input order.
///
/// This is deliberately separate from the representative-only traversal used
/// inside clustering (`clusterHashIndexes` joins one representative per exact
/// hash so libraries of identical exports never expand quadratically). A
/// lookup index must instead return *every* matching input index — e.g. all
/// ten thousand rows sharing one exact hash — so each tree node keeps its
/// full posting list.
///
/// Flat scan vs. tree is chosen by measured crossover, not by faith in trees:
/// small populations always scan; large ones probe their own density at build
/// time and scan spread-out data at wide radii. No universal sublinear claim
/// is made — the benchmark table reports where each path wins.
abstract final class HammingHashIndex {
  /// Builds an index over a snapshot of [hashes].
  factory HammingHashIndex(List<int> hashes) {
    final snapshot = List<int>.unmodifiable(hashes);
    if (snapshot.length <= _flatScanCrossover) {
      return _FlatHammingIndex(snapshot);
    }
    return _AdaptiveHammingIndex.build(snapshot);
  }

  /// Every input index within [threshold] Hamming bits of [hash], ascending.
  ///
  /// A negative [threshold] matches nothing; a [threshold] of 64 or more
  /// matches every entry.
  List<int> within(int hash, int threshold);

  /// The number of indexed hashes.
  int get length;

  /// Whether this index holds no tree and always scans (`true` for small
  /// populations). Intended for benchmark reporting and tests.
  bool get isFlat;

  /// Which path [within] will take for [threshold]: `'scan'` or `'tree'`.
  /// Both paths return exactly the same rows.
  String queryStrategy(int threshold);
}

/// Linear-scan index. Used for small populations and, inside
/// [_AdaptiveHammingIndex], for spread-out data at wide radii where a tree
/// cannot prune.
final class _FlatHammingIndex implements HammingHashIndex {
  _FlatHammingIndex(this._hashes);

  final List<int> _hashes;

  @override
  List<int> within(int hash, int threshold) {
    final results = <int>[];
    for (var i = 0; i < _hashes.length; i++) {
      if (hammingDistance(_hashes[i], hash) <= threshold) {
        results.add(i);
      }
    }
    return results;
  }

  @override
  int get length => _hashes.length;

  @override
  bool get isFlat => true;

  @override
  String queryStrategy(int threshold) => 'scan';
}

/// Large-population index holding both a BK-tree (full posting lists, so
/// every matching row is returned) and the raw snapshot for scans. Each
/// query takes whichever path the measured crossover prescribes.
final class _AdaptiveHammingIndex implements HammingHashIndex {
  _AdaptiveHammingIndex._(
    this._hashes,
    this._root,
    this._fewDistinct,
    this._meanSpread,
  );

  /// Builds the tree and probes the population density from a fixed-size
  /// sample: 256 leading entries, ~256 Hamming computations, negligible
  /// next to tree construction.
  static _AdaptiveHammingIndex build(List<int> hashes) {
    _BkIndexNode? root;
    for (var i = 0; i < hashes.length; i++) {
      final hash = hashes[i];
      final current = root;
      if (current == null) {
        root = _BkIndexNode(hash)..indices.add(i);
        continue;
      }
      var node = current;
      while (true) {
        final distance = hammingDistance(node.hash, hash);
        if (distance == 0) {
          node.indices.add(i);
          break;
        }
        final child = node.children[distance];
        if (child == null) {
          node.children[distance] = _BkIndexNode(hash)..indices.add(i);
          break;
        }
        node = child;
      }
    }

    final sampleSize = hashes.length < _probeSampleSize
        ? hashes.length
        : _probeSampleSize;
    final sample = hashes.sublist(0, sampleSize);
    final fewDistinct = sample.toSet().length <= _fewDistinctCutoff;
    var spreadSum = 0;
    for (var i = 1; i < sample.length; i++) {
      spreadSum += hammingDistance(sample[0], sample[i]);
    }
    final meanSpread = sample.length < 2
        ? 0.0
        : spreadSum / (sample.length - 1);
    return _AdaptiveHammingIndex._(hashes, root, fewDistinct, meanSpread);
  }

  final List<int> _hashes;
  final _BkIndexNode? _root;
  final bool _fewDistinct;
  final double _meanSpread;

  bool _useTree(int threshold) {
    if (_fewDistinct || _meanSpread <= _clusteredSpreadCutoff) {
      return true;
    }
    // Spread-out data: the tree prunes only at tiny radii, so wide radii
    // fall back to the scan the benchmark measured as faster.
    return threshold <= _smallRadiusCutoff;
  }

  @override
  String queryStrategy(int threshold) => _useTree(threshold) ? 'tree' : 'scan';

  @override
  List<int> within(int hash, int threshold) {
    if (threshold < 0) {
      return <int>[];
    }
    if (!_useTree(threshold)) {
      final results = <int>[];
      for (var i = 0; i < _hashes.length; i++) {
        if (hammingDistance(_hashes[i], hash) <= threshold) {
          results.add(i);
        }
      }
      return results;
    }
    final results = <int>[];
    final root = _root;
    if (root == null) {
      return results;
    }
    final stack = <_BkIndexNode>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final distance = hammingDistance(node.hash, hash);
      if (distance <= threshold) {
        // Every input row sharing this exact hash matches: unlike the
        // clustering traversal, lookup returns the whole posting list.
        results.addAll(node.indices);
      }
      // The triangle inequality bounds which children can hold a match: a
      // child at edge-distance d from this node can only contain items in
      // [distance - threshold, distance + threshold].
      final low = distance - threshold;
      final high = distance + threshold;
      node.children.forEach((edge, child) {
        if (edge >= low && edge <= high) {
          stack.add(child);
        }
      });
    }
    results.sort();
    return results;
  }

  @override
  int get length => _hashes.length;

  @override
  bool get isFlat => false;
}

class _BkIndexNode {
  _BkIndexNode(this.hash);

  final int hash;
  final List<int> indices = [];
  final Map<int, _BkIndexNode> children = {};
}
