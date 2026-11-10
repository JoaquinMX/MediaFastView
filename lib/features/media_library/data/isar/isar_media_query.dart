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
  /// Returns the full ordered match list; callers slice pages from it. The
  /// input must already be bounded (see
  /// [PagedMediaRepository.maxGeneralCandidates]) — this method never caps,
  /// it orders exactly what it is given.
  List<MediaModel> selectOrdered(List<MediaModel> models, MediaQuery query) {
    final filtered = filter(models, query);
    sortOrdered(filtered, query);
    return filtered;
  }

  /// Sorts [models] in place with the canonical user-visible ordering.
  ///
  /// This is the ONE ordering definition for paged media: case-insensitive
  /// name/path comparison (binary database order would rank `Zebra` before
  /// `apple`), chronological/size comparison otherwise, and the unique media
  /// id as the ascending tie-breaker so equal keys still page
  /// deterministically. Both the in-memory path and the native
  /// single-directory path sort through here, so the same query returns the
  /// same global order whichever path executes it.
  void sortOrdered(List<MediaModel> models, MediaQuery query) {
    models.sort(_comparator(query));
  }

  /// Applies every predicate of [query] to already profile-scoped models.
  ///
  /// Public so the data source can filter bounded candidate chunks while
  /// streaming; [selectOrdered] is the filter-then-sort convenience over a
  /// fully materialized (and already bounded) list.
  List<MediaModel> filter(List<MediaModel> models, MediaQuery query) {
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
