import '../../domain/entities/perceptual_hash.dart' show hammingDistance;

/// Below this many entries a linear scan answers in well under a millisecond
/// and needs no build step, so no tree is built. Measured query tables only
/// start diverging above this size (see `hamming_hash_benchmark_test`).
const int _flatScanCrossover = 4096;

/// Number of leading entries probed to characterise a large population.
const int _probeSampleSize = 256;

/// A large population with this few distinct hashes in the probe is served by
/// an indexed path at every radius: queries collapse onto a few posting lists
/// (the repeated-exports case, where indexed lookup beats a scan ~100x).
/// The exact distinct count is verified on first use (see [_AdaptiveHammingIndex]).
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
/// ten thousand rows sharing one exact hash — so each tree node and each
/// distinct-hash entry keeps its full posting list.
///
/// Flat scan vs. indexed lookup is chosen by measured crossover, not by faith
/// in trees: small populations always scan; large ones probe their own density
/// at build time and scan spread-out data at wide radii. No universal
/// sublinear claim is made — the benchmark table reports where each path wins.
///
/// Construction copies the input and probes a fixed 256-entry sample
/// (~256 Hamming computations). Heavier structures are built lazily: the
/// BK-tree is constructed on the first query whose measured path needs it
/// and never for scan-only populations, and few-distinct populations are
/// answered from distinct-hash posting lists without any tree at all, so a
/// repeated distance computation per row never happens for them.
/// Cost-attribution note: construction medians exclude the deferred tree
/// build — the first tree-path query carries it. Benchmarks that warm up
/// before sampling therefore report steady-state query cost, not first-query
/// cost; see the `steadyQueryMedianMs` column.
abstract final class HammingHashIndex {
  /// Builds an index over a snapshot of [hashes].
  ///
  /// The snapshot is a private, immutable copy: mutating [hashes]
  /// afterwards — or holding no other reference — never changes query
  /// results, and no in-class path can write it in place (which would
  /// corrupt posting-list/tree invariants silently).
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
  /// Both paths return exactly the same rows. `'tree'` covers both indexed
  /// executions — the BK-tree and the distinct-hash posting-list scan used
  /// for few-distinct populations.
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
    final hashes = _hashes;
    final results = <int>[];
    for (var i = 0; i < hashes.length; i++) {
      if (hammingDistance(hashes[i], hash) <= threshold) {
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

/// Large-population index over a private snapshot, with lazily built search
/// structures. Each query takes whichever path the measured crossover
/// prescribes; every path returns every matching row in ascending order.
final class _AdaptiveHammingIndex implements HammingHashIndex {
  _AdaptiveHammingIndex._(this._hashes, this._fewDistinct, this._meanSpread);

  /// Probes the population density from a fixed-size sample: 256 leading
  /// entries, ~256 Hamming computations. No tree and no posting table is
  /// built here; those are constructed lazily by the first query that needs
  /// them (and never for scan-only populations).
  static _AdaptiveHammingIndex build(List<int> hashes) {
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
    return _AdaptiveHammingIndex._(hashes, fewDistinct, meanSpread);
  }

  final List<int> _hashes;
  final bool _fewDistinct;
  final double _meanSpread;

  /// Distinct-hash posting lists, grouped once on the first few-distinct
  /// query. Null until then; [_distinctRejected] records that the full
  /// population turned out too diverse for this path (a misleading leading
  /// sample: the probe saw few distinct hashes but the whole input has more
  /// than [_fewDistinctCutoff]), so later queries go straight to the tree.
  List<int>? _distinctValues;
  List<List<int>>? _distinctPostings;
  bool _distinctRejected = false;

  /// BK-tree over the snapshot in input order, built once on the first query
  /// whose measured path needs it. Scan-only and distinct-scan populations
  /// never pay for it.
  _BkIndexNode? _root;
  bool _treeReady = false;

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
    if (threshold >= 64) {
      // Every 64-bit value is within 64 bits of any query.
      return List<int>.generate(_hashes.length, (i) => i);
    }
    if (_fewDistinct) {
      final distinct = _distinctResults(hash, threshold);
      if (distinct != null) {
        return distinct;
      }
      // Misleading leading sample: fall through to the lazily built tree.
    }
    if (!_useTree(threshold)) {
      return _flatScan(hash, threshold);
    }
    return _treeResults(hash, threshold);
  }

  /// Linear scan over the snapshot. The snapshot is hoisted to a local so
  /// the loop stays as tight as a hand-written scan.
  List<int> _flatScan(int hash, int threshold) {
    final hashes = _hashes;
    final results = <int>[];
    for (var i = 0; i < hashes.length; i++) {
      if (hammingDistance(hashes[i], hash) <= threshold) {
        results.add(i);
      }
    }
    return results;
  }

  /// Scans the distinct hashes once per query and expands the full posting
  /// list of each match, so a population of mostly repeated hashes pays one
  /// distance computation per distinct value instead of one per row.
  /// Returns `null` when the population holds more than [_fewDistinctCutoff]
  /// distinct hashes overall; the caller then uses the tree instead.
  List<int>? _distinctResults(int hash, int threshold) {
    if (_distinctRejected) {
      return null;
    }
    if (_distinctValues == null || _distinctPostings == null) {
      final positionsByHash = <int, List<int>>{};
      final hashes = _hashes;
      for (var i = 0; i < hashes.length; i++) {
        final value = hashes[i];
        var posting = positionsByHash[value];
        if (posting == null) {
          posting = <int>[];
          positionsByHash[value] = posting;
        }
        posting.add(i);
      }
      if (positionsByHash.length > _fewDistinctCutoff) {
        _distinctRejected = true;
        return null;
      }
      _distinctValues = positionsByHash.keys.toList(growable: false);
      _distinctPostings = positionsByHash.values.toList(growable: false);
    }
    final values = _distinctValues!;
    final postings = _distinctPostings!;
    final results = <int>[];
    for (var k = 0; k < values.length; k++) {
      if (hammingDistance(values[k], hash) <= threshold) {
        // Every input row sharing this exact hash matches: unlike the
        // clustering traversal, lookup returns the whole posting list.
        results.addAll(postings[k]);
      }
    }
    results.sort();
    return results;
  }

  /// Builds the BK-tree on first use — the same input-order insertion the
  /// eager builder used to perform up front — then answers the query.
  _BkIndexNode? _ensureTree() {
    if (!_treeReady) {
      final hashes = _hashes;
      _BkIndexNode? root;
      for (var i = 0; i < hashes.length; i++) {
        final value = hashes[i];
        final current = root;
        if (current == null) {
          root = _BkIndexNode(value)..indices.add(i);
          continue;
        }
        var node = current;
        while (true) {
          final distance = hammingDistance(node.hash, value);
          if (distance == 0) {
            node.indices.add(i);
            break;
          }
          final child = node.children[distance];
          if (child == null) {
            node.children[distance] = _BkIndexNode(value)..indices.add(i);
            break;
          }
          node = child;
        }
      }
      _root = root;
      _treeReady = true;
    }
    return _root;
  }

  List<int> _treeResults(int hash, int threshold) {
    final results = <int>[];
    final root = _ensureTree();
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
