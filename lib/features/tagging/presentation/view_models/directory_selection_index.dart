import 'package:path/path.dart' as p;

/// Parent/child adjacency over the library's known directory paths.
///
/// Built once per reload from the full known-path set, so toggling a folder
/// enumerates only its own subtree instead of scanning every known path.
/// Space is O(K) for K known paths: each path is stored once in [allPaths]
/// and appears as a child under at most one parent. Descendant sets are
/// enumerated on demand and never stored per ancestor.
///
/// Each path is linked to its NEAREST KNOWN ANCESTOR: climb with `dirname`
/// from the path's parent until a member of the known set is found (or the
/// filesystem root is reached, i.e. parent == current, in which case the path
/// is a top node with no parent link). This makes no ancestor-closed-input
/// assumption: for ancestor-closed sets the nearest known ancestor is the
/// direct parent (identical to direct-parent linking); for gapped sets a path
/// with a missing intermediate ancestor still hangs under the nearest known
/// one, so `subtreeOf` matches a transitive `isWithin` scan.
class DirectorySelectionIndex {
  DirectorySelectionIndex._(this._childrenByParent, this._allPaths);

  /// Links every known path to its nearest known ancestor, if any.
  factory DirectorySelectionIndex.build(Set<String> knownPaths) {
    final childrenByParent = <String, List<String>>{};
    for (final path in knownPaths) {
      var candidate = p.dirname(path);
      if (candidate == path) {
        continue;
      }
      while (true) {
        if (knownPaths.contains(candidate)) {
          (childrenByParent[candidate] ??= <String>[]).add(path);
          break;
        }
        final next = p.dirname(candidate);
        if (next == candidate) {
          break;
        }
        candidate = next;
      }
    }
    return DirectorySelectionIndex._(
      childrenByParent,
      Set<String>.unmodifiable(knownPaths),
    );
  }

  /// An index over no paths; every lookup misses.
  factory DirectorySelectionIndex.empty() =>
      DirectorySelectionIndex._(const {}, const <String>{});

  final Map<String, List<String>> _childrenByParent;
  final Set<String> _allPaths;

  /// Whether [normalizedPath] is a directory the library knows about.
  bool contains(String normalizedPath) => _allPaths.contains(normalizedPath);

  /// Every known path, including roots and nested descendants.
  Set<String> get allPaths => _allPaths;

  /// The subtree rooted at [normalizedPath], inclusive, for any KNOWN path.
  ///
  /// Costs O(subtree): only descendants are visited. Returns an empty set
  /// for paths the library knows nothing about — even when known descendants
  /// exist below them, where a raw transitive `isWithin` scan would still
  /// match those descendants. That gap is prod-unreachable: callers only pass
  /// paths drawn from the ancestor-closed known set. Callers must pass a
  /// normalized path, matching how the view model normalizes on toggle.
  Set<String> subtreeOf(String normalizedPath) {
    if (!_allPaths.contains(normalizedPath)) {
      return const <String>{};
    }
    final result = <String>{normalizedPath};
    final stack = <String>[normalizedPath];
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      final children = _childrenByParent[current];
      if (children == null) {
        continue;
      }
      for (final child in children) {
        if (result.add(child)) {
          stack.add(child);
        }
      }
    }
    return result;
  }
}
