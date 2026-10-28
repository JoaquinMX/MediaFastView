import 'package:path/path.dart' as p;

/// Canonicalizes selected directories for subject suggestion filtering.
///
/// Paths are normalized without changing their case. Nested selections are
/// removed because selecting a parent already includes every descendant.
List<String> canonicalSubjectDirectoryPaths(Iterable<String> directoryPaths) {
  final normalized = <String>{};
  for (final directoryPath in directoryPaths) {
    if (!p.isAbsolute(directoryPath)) {
      throw ArgumentError.value(
        directoryPath,
        'directoryPaths',
        'Subject filter paths must be absolute.',
      );
    }
    normalized.add(p.normalize(directoryPath));
  }

  final shallowestFirst = normalized.toList()
    ..sort((first, second) {
      final lengthComparison = first.length.compareTo(second.length);
      return lengthComparison != 0 ? lengthComparison : first.compareTo(second);
    });
  final reduced = <String>[];
  for (final candidate in shallowestFirst) {
    if (reduced.any((parent) => _sameOrContainsDirectory(parent, candidate))) {
      continue;
    }
    reduced.add(candidate);
  }
  reduced.sort();
  return List<String>.unmodifiable(reduced);
}

/// Whether [path] is selected by [directoryPaths].
///
/// An empty selection means no directory filter. Matching is case-preserving
/// and segment-aware, so `/photos/a` does not include `/photos/album`.
bool isPathInSubjectDirectoryFilter(
  String path,
  Iterable<String> directoryPaths,
) => isPathInCanonicalSubjectDirectoryFilter(
  path,
  canonicalSubjectDirectoryPaths(directoryPaths),
);

/// Checks [path] against an already canonicalized subject directory filter.
bool isPathInCanonicalSubjectDirectoryFilter(
  String path,
  List<String> canonicalDirectoryPaths,
) {
  final directories = canonicalDirectoryPaths;
  if (directories.isEmpty) {
    return true;
  }
  if (!p.isAbsolute(path)) {
    return false;
  }
  final normalizedPath = p.normalize(path);
  return directories.any(
    (directory) => _sameOrContainsDirectory(directory, normalizedPath),
  );
}

bool _sameOrContainsDirectory(String directory, String path) =>
    directory == path || p.isWithin(directory, path);
