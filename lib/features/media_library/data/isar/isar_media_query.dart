import 'package:path/path.dart' as p;

import '../../domain/entities/media_query.dart';
import '../models/media_model.dart';

/// Executes [MediaQuery] against already profile-scoped [MediaModel] rows.
///
/// Scoping (profile visibility + foreign-tag hiding) happens before this
/// runs, inside the data source. This executor applies the remaining
/// predicates — directory/path scope, tag semantics, search, favorites,
/// untagged and type filters — then a global ordering with a unique-id
/// tie-breaker, and only then slices the requested page.
class IsarMediaQuery {
  const IsarMediaQuery();

  /// Whether [query] can run through native Isar predicates with
  /// order/limit instead of the in-memory path.
  ///
  /// Native-friendly means: scoped to exactly one directory, no text/tag/
  /// favorites/untagged/type/path predicates, and an order the collection
  /// has an index-backed sort for.
  static bool isNativeFriendly(MediaQuery query) {
    return query.directoryIds.length == 1 &&
        query.directoryPaths.isEmpty &&
        (query.search == null || query.search!.isEmpty) &&
        query.tagIds.isEmpty &&
        query.favoriteIds == null &&
        !query.onlyFavorites &&
        !query.onlyUntagged &&
        query.types.isEmpty &&
        query.targetDirectoryPath == null;
  }

  /// Filters and globally orders [models] for [query].
  ///
  /// Returns the full ordered match list; callers slice pages from it and
  /// retain only the compact id ordering per generation (see
  /// [MediaOrderingCache]), never a mirror of these entities.
  List<MediaModel> selectOrdered(
    List<MediaModel> models,
    MediaQuery query,
  ) {
    final search = query.search?.trim().toLowerCase();
    final favorites = query.favoriteIds;
    final filtered = <MediaModel>[];
    for (final model in models) {
      if (query.directoryIds.isNotEmpty &&
          !query.directoryIds.contains(model.directoryId)) {
        continue;
      }
      if (!_isUnderAny(model.path, query.directoryPaths)) {
        continue;
      }
      final target = query.targetDirectoryPath;
      if (target != null &&
          target.isNotEmpty &&
          !_isUnder(model.path, target)) {
        continue;
      }
      if (query.types.isNotEmpty && !query.types.contains(model.type)) {
        continue;
      }
      if (search != null && search.isNotEmpty) {
        final name = model.name.toLowerCase();
        final path = model.path.toLowerCase();
        if (!name.contains(search) && !path.contains(search)) {
          continue;
        }
      }
      if (query.onlyUntagged) {
        if (model.tagIds.isNotEmpty) {
          continue;
        }
      } else if (query.tagIds.isNotEmpty) {
        if (query.tagMatch == MediaTagMatch.all) {
          var matches = true;
          for (final tagId in query.tagIds) {
            if (!model.tagIds.contains(tagId)) {
              matches = false;
              break;
            }
          }
          if (!matches) {
            continue;
          }
        } else {
          var matches = false;
          for (final tagId in query.tagIds) {
            if (model.tagIds.contains(tagId)) {
              matches = true;
              break;
            }
          }
          if (!matches) {
            continue;
          }
        }
      }
      if (favorites != null) {
        if (!favorites.contains(model.id)) {
          continue;
        }
      } else if (query.onlyFavorites) {
        continue;
      }
      filtered.add(model);
    }
    filtered.sort(_comparator(query));
    return filtered;
  }

  /// Slices [ordered] into the page [query] asks for.
  List<MediaModel> slicePage(List<MediaModel> ordered, MediaQuery query) {
    final pageSize = query.pageSize.clamp(1, MediaQuery.maxPageSize);
    final pageIndex = query.pageIndex;
    final start = pageIndex * pageSize;
    if (start >= ordered.length) {
      return const <MediaModel>[];
    }
    final end = (start + pageSize).clamp(0, ordered.length);
    return ordered.sublist(start, end);
  }

  Comparator<MediaModel> _comparator(MediaQuery query) {
    int compare(MediaModel a, MediaModel b) {
      var result = 0;
      switch (query.sortField) {
        case MediaSortField.name:
          result = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
        case MediaSortField.path:
          result = a.path.toLowerCase().compareTo(b.path.toLowerCase());
          break;
        case MediaSortField.lastModified:
          result = a.lastModified.compareTo(b.lastModified);
          break;
        case MediaSortField.size:
          result = a.size.compareTo(b.size);
          break;
      }
      if (result != 0) {
        return query.ascending ? result : -result;
      }
      // Unique-id tie-breaker: equal keys still order deterministically so
      // consecutive pages never overlap or skip rows.
      return a.id.compareTo(b.id);
    }

    return compare;
  }

  bool _isUnderAny(String path, List<String> roots) {
    if (roots.isEmpty) {
      return true;
    }
    for (final root in roots) {
      if (_isUnder(path, root)) {
        return true;
      }
    }
    return false;
  }

  bool _isUnder(String path, String root) {
    return p.equals(path, root) || p.isWithin(root, path);
  }
}

/// Compact per-generation ordering metadata for computed comparators.
///
/// Maps a cache generation to the globally ordered id list that produced
/// it. Only ids are retained — never entities — and only the most recent
/// [maxGenerations] orderings are kept.
class MediaOrderingCache {
  MediaOrderingCache({this.maxGenerations = 4});

  final int maxGenerations;
  final Map<int, List<String>> _orderings = <int, List<String>>{};

  /// Remembers the global id ordering behind [generation].
  void store(int generation, List<String> orderedIds) {
    _orderings[generation] = List<String>.unmodifiable(orderedIds);
    while (_orderings.length > maxGenerations) {
      final oldest = _orderings.keys.reduce(
        (first, second) => first < second ? first : second,
      );
      _orderings.remove(oldest);
    }
  }

  /// The ordered ids stored for [generation], if still retained.
  List<String>? lookup(int generation) => _orderings[generation];

  /// Drops every ordering except [liveGeneration], if retained.
  void retainOnly(int liveGeneration) {
    _orderings.removeWhere((generation, _) => generation != liveGeneration);
  }

  /// Number of generations currently retained.
  int get length => _orderings.length;
}
