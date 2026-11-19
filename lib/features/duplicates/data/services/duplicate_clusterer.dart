import '../../domain/entities/duplicate_candidate.dart';
import '../../domain/entities/perceptual_hash.dart';

/// Groups perceptually-similar candidates into clusters.
///
/// Near-duplicate grouping is not equality-bucketing: "within N bits" is a
/// range query in Hamming space. A [_BkTree] answers those queries in roughly
/// logarithmic time, and a union-find stitches every match into connected
/// components — so A~B and B~C land A, B and C in one group even when A and C
/// are just outside the threshold.
///
/// The tree traversal here is representative-only on purpose (one index per
/// exact hash) so repeated exports never expand quadratically; exhaustive
/// per-row lookup lives in the separate reusable HammingHashIndex.
class DuplicateClusterer {
  const DuplicateClusterer();

  /// Returns clusters of two or more candidates whose hashes are within
  /// [threshold] Hamming distance of a neighbour. Singletons are dropped.
  List<List<DuplicateCandidate>> cluster(
    List<DuplicateCandidate> candidates,
    int threshold,
  ) {
    final groups = clusterHashIndexes(
      candidates.map((candidate) => candidate.hash).toList(growable: false),
      threshold,
    );
    return [
      for (final group in groups)
        [for (final index in group) candidates[index]],
    ];
  }
}

/// Returns connected duplicate components for raw hashes.
///
/// This intentionally has no media or repository dependencies so callers can
/// run the expensive part in a worker isolate. The result preserves the input
/// order used by [DuplicateClusterer.cluster].
List<List<int>> clusterHashIndexes(List<int> hashes, int threshold) {
  if (hashes.length < 2 || threshold < 0) {
    return const [];
  }
  // Collapse equal hashes before building any search structure. Each distinct
  // hash keeps a posting list so components can be expanded in input order.
  final positionsByHash = <int, List<int>>{};
  for (var i = 0; i < hashes.length; i++) {
    positionsByHash.putIfAbsent(hashes[i], () => <int>[]).add(i);
  }
  final distinctHashes = positionsByHash.keys.toList(growable: false);
  final union = _UnionFind(distinctHashes.length);

  // Radius zero has no fuzzy edges, so exact-hash postings are already the
  // complete answer and no union-find or tree traversal is needed.
  if (threshold > 0 && distinctHashes.length > 1) {
    // A bounded pairwise scan avoids tree allocation for small distinct sets.
    // Bound the quadratic work by distinct hashes rather than input rows.
    if (distinctHashes.length <= 512) {
      for (var i = 0; i < distinctHashes.length; i++) {
        for (var j = i + 1; j < distinctHashes.length; j++) {
          if (hammingDistance(distinctHashes[i], distinctHashes[j]) <=
              threshold) {
            union.unite(i, j);
          }
        }
      }
    } else {
      final tree = _BkTree();
      for (var i = 0; i < distinctHashes.length; i++) {
        tree.insert(distinctHashes[i], i);
      }
      for (var i = 0; i < distinctHashes.length; i++) {
        for (final j in tree.within(distinctHashes[i], threshold)) {
          if (j > i) {
            union.unite(i, j);
          }
        }
      }
    }
  }

  final byRoot = <int, List<int>>{};
  for (var i = 0; i < distinctHashes.length; i++) {
    byRoot.putIfAbsent(union.find(i), () => <int>[]).add(i);
  }
  final groups = <List<int>>[];
  for (final group in byRoot.values) {
    var memberCount = 0;
    for (final distinctIndex in group) {
      memberCount += positionsByHash[distinctHashes[distinctIndex]]!.length;
    }
    if (memberCount < 2) {
      continue;
    }
    final expanded = <int>[];
    for (final distinctIndex in group) {
      expanded.addAll(positionsByHash[distinctHashes[distinctIndex]]!);
    }
    expanded.sort();
    groups.add(expanded);
  }
  groups.sort((a, b) => a.first.compareTo(b.first));
  return groups;
}

/// A BK-tree over 64-bit hashes in Hamming space. Nodes sharing an exact hash
/// collapse onto one node's [_BkNode.indices] list.
class _BkTree {
  _BkNode? _root;

  void insert(int hash, int index) {
    final root = _root;
    if (root == null) {
      _root = _BkNode(hash)..indices.add(index);
      return;
    }
    var node = root;
    while (true) {
      final distance = hammingDistance(node.hash, hash);
      if (distance == 0) {
        node.indices.add(index);
        return;
      }
      final child = node.children[distance];
      if (child == null) {
        node.children[distance] = _BkNode(hash)..indices.add(index);
        return;
      }
      node = child;
    }
  }

  /// Indices of every stored item within [threshold] of [hash].
  List<int> within(int hash, int threshold) {
    final results = <int>[];
    final root = _root;
    if (root == null) {
      return results;
    }
    final stack = <_BkNode>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final distance = hammingDistance(node.hash, hash);
      if (distance <= threshold) {
        // Exact indices have already been joined to one representative by
        // [clusterHashIndexes]. Returning one index per node avoids expanding
        // an otherwise quadratic list of repeated exports for every query.
        results.add(node.indices.first);
      }
      // The triangle inequality bounds which children can hold a match: a child
      // at edge-distance d from this node can only contain items in
      // [distance - threshold, distance + threshold].
      final low = distance - threshold;
      final high = distance + threshold;
      node.children.forEach((edge, child) {
        if (edge >= low && edge <= high) {
          stack.add(child);
        }
      });
    }
    return results;
  }
}

class _BkNode {
  _BkNode(this.hash);

  final int hash;
  final List<int> indices = [];
  final Map<int, _BkNode> children = {};
}

/// Iterative union-find with path compression and union by rank.
class _UnionFind {
  _UnionFind(int size)
    : _parent = List<int>.generate(size, (i) => i),
      _rank = List<int>.filled(size, 0);

  final List<int> _parent;
  final List<int> _rank;

  int find(int x) {
    var root = x;
    while (_parent[root] != root) {
      root = _parent[root];
    }
    // Path compression.
    var node = x;
    while (_parent[node] != root) {
      final next = _parent[node];
      _parent[node] = root;
      node = next;
    }
    return root;
  }

  void unite(int a, int b) {
    final rootA = find(a);
    final rootB = find(b);
    if (rootA == rootB) {
      return;
    }
    if (_rank[rootA] < _rank[rootB]) {
      _parent[rootA] = rootB;
    } else if (_rank[rootA] > _rank[rootB]) {
      _parent[rootB] = rootA;
    } else {
      _parent[rootB] = rootA;
      _rank[rootA]++;
    }
  }
}
