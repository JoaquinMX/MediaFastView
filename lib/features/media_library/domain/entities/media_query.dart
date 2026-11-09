import 'media_entity.dart';

/// Field a cached media query can order by.
///
/// The ordering is always stabilized with the media id as a unique
/// tie-breaker, so equal keys (same name, same timestamp, ...) still page
/// deterministically across generations.
enum MediaSortField { name, lastModified, size, path }

/// How [MediaQuery.tagIds] matches a media row's scoped tag list.
enum MediaTagMatch {
  /// A row matches when it carries at least one of the requested tags.
  any,

  /// A row matches only when it carries every requested tag.
  all,
}

/// Immutable description of one cached-library media query.
///
/// Additive contract: every field has a default, so existing callers that
/// construct queries positionally keep compiling. A query never touches the
/// filesystem; it filters the Isar scan cache for the active profile.
class MediaQuery {
  const MediaQuery({
    this.directoryIds = const <String>[],
    this.directoryPaths = const <String>[],
    this.search,
    this.tagIds = const <String>[],
    this.tagMatch = MediaTagMatch.any,
    this.favoriteIds,
    this.onlyFavorites = false,
    this.onlyUntagged = false,
    this.types = const <MediaType>{},
    this.sortField = MediaSortField.name,
    this.ascending = true,
    this.pageIndex = 0,
    this.pageSize = 100,
    this.targetDirectoryPath,
  });

  /// Restricts matches to these directory ids. Empty means every directory
  /// visible to the profile.
  final List<String> directoryIds;

  /// Restricts matches to rows living under these paths. Empty means no
  /// path restriction beyond profile visibility.
  final List<String> directoryPaths;

  /// Case-insensitive substring matched against name and path. Null/empty
  /// means no text filtering.
  final String? search;

  /// Tag ids to filter on, interpreted with [tagMatch] against the row's
  /// *scoped* tags (this profile's tags; foreign profiles' ids are hidden
  /// before matching).
  final List<String> tagIds;

  /// Whether [tagIds] uses OR ([MediaTagMatch.any]) or AND
  /// ([MediaTagMatch.all]) semantics.
  final MediaTagMatch tagMatch;

  /// Known favorite media ids for the active profile. Null means favorites
  /// play no role in this query.
  final Set<String>? favoriteIds;

  /// When true, only rows in [favoriteIds] match. Requires [favoriteIds];
  /// with a null set the query matches nothing.
  final bool onlyFavorites;

  /// When true, only rows with no scoped tags match.
  final bool onlyUntagged;

  /// Media types to include. Empty means every type.
  final Set<MediaType> types;

  /// Ordering field. The media id is always the final tie-breaker.
  final MediaSortField sortField;

  /// Sort direction for [sortField]. The id tie-breaker stays ascending so
  /// paging is stable in both directions.
  final bool ascending;

  /// Zero-based page to select after filtering and sorting.
  final int pageIndex;

  /// Rows per page. Executors clamp this to a bounded range.
  final int pageSize;

  /// Optional target location: matches are additionally restricted to rows
  /// living under this path. Used when a caller already resolved where on
  /// disk the query applies (for example via `resolveScanTarget`) and wants
  /// the cache read to honor the same location.
  final String? targetDirectoryPath;

  /// Maximum rows a single page may hold. Keeps any single fetch bounded.
  static const int maxPageSize = 500;

  MediaQuery copyWith({
    List<String>? directoryIds,
    List<String>? directoryPaths,
    String? Function()? search,
    List<String>? tagIds,
    MediaTagMatch? tagMatch,
    Set<String>? Function()? favoriteIds,
    bool? onlyFavorites,
    bool? onlyUntagged,
    Set<MediaType>? types,
    MediaSortField? sortField,
    bool? ascending,
    int? pageIndex,
    int? pageSize,
    String? Function()? targetDirectoryPath,
  }) {
    return MediaQuery(
      directoryIds: directoryIds ?? this.directoryIds,
      directoryPaths: directoryPaths ?? this.directoryPaths,
      search: search != null ? search() : this.search,
      tagIds: tagIds ?? this.tagIds,
      tagMatch: tagMatch ?? this.tagMatch,
      favoriteIds: favoriteIds != null ? favoriteIds() : this.favoriteIds,
      onlyFavorites: onlyFavorites ?? this.onlyFavorites,
      onlyUntagged: onlyUntagged ?? this.onlyUntagged,
      types: types ?? this.types,
      sortField: sortField ?? this.sortField,
      ascending: ascending ?? this.ascending,
      pageIndex: pageIndex ?? this.pageIndex,
      targetDirectoryPath: targetDirectoryPath != null
          ? targetDirectoryPath()
          : this.targetDirectoryPath,
      pageSize: pageSize ?? this.pageSize,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaQuery &&
          runtimeType == other.runtimeType &&
          _listEquals(directoryIds, other.directoryIds) &&
          _listEquals(directoryPaths, other.directoryPaths) &&
          search == other.search &&
          _listEquals(tagIds, other.tagIds) &&
          tagMatch == other.tagMatch &&
          _setEquals(favoriteIds, other.favoriteIds) &&
          onlyFavorites == other.onlyFavorites &&
          onlyUntagged == other.onlyUntagged &&
          _setEquals(types, other.types) &&
          sortField == other.sortField &&
          ascending == other.ascending &&
          pageIndex == other.pageIndex &&
          pageSize == other.pageSize &&
          targetDirectoryPath == other.targetDirectoryPath;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(directoryIds),
    Object.hashAll(directoryPaths),
    search,
    Object.hashAll(tagIds),
    tagMatch,
    favoriteIds == null ? null : Object.hashAll(favoriteIds!),
    onlyFavorites,
    onlyUntagged,
    Object.hashAll(types),
    sortField,
    ascending,
    pageIndex,
    pageSize,
    targetDirectoryPath,
  );

  @override
  String toString() =>
      'MediaQuery(directories: $directoryIds, search: $search, tags: $tagIds, '
      'page: $pageIndex x $pageSize)';
}

bool _listEquals<T>(List<T> first, List<T> second) {
  if (identical(first, second)) {
    return true;
  }
  if (first.length != second.length) {
    return false;
  }
  for (var index = 0; index < first.length; index += 1) {
    if (first[index] != second[index]) {
      return false;
    }
  }
  return true;
}

bool _setEquals<T>(Set<T>? first, Set<T>? second) {
  if (identical(first, second)) {
    return true;
  }
  if (first == null || second == null) {
    return false;
  }
  if (first.length != second.length) {
    return false;
  }
  return first.containsAll(second);
}

/// One selected page of a [MediaQuery].
///
/// When [isTruncated] is true the executor evaluated only the first
/// [PagedMediaRepository.maxGeneralCandidates] candidates: [totalCount] is a
/// lower bound ("at least this many match") and paging past the capped window
/// is not possible. Filtered and whole-library queries hit the bound; very
/// large single-directory scopes (> [PagedMediaRepository.maxGeneralCandidates]
/// rows) also fall back to the general path and report truncation instead of
/// truncating silently.
///
/// Paging-contract exception (view-model side): the tagged-percentage sorts
/// are not served by this paging at all — they need whole-result directory
/// counts, so the grid uses full retention instead of resident pages.
class MediaPage {
  const MediaPage({
    required this.items,
    required this.totalCount,
    required this.pageIndex,
    required this.pageSize,
    required this.generation,
    this.isTruncated = false,
  });

  /// The rows on this page, in query order.
  final List<MediaEntity> items;

  /// Rows matching the query across all pages — or, when [isTruncated], the
  /// number of matches found inside the evaluated candidate window.
  final int totalCount;

  /// Zero-based index of this page.
  final int pageIndex;

  /// Rows per page requested.
  final int pageSize;

  /// Cache generation this page was selected from. Pages from the same
  /// generation share one ordering; a write bumps the generation.
  ///
  /// The generation is captured when the query starts, so a write that lands
  /// mid-query moves the *live* generation while the returned page still
  /// carries the snapshot it was selected from.
  final int generation;

  /// Whether candidate evaluation stopped at the documented bound, leaving
  /// later matches unevaluated. Callers must treat a truncated page as
  /// partial, never as the whole library.
  final bool isTruncated;

  /// Whether another page follows this one inside the evaluated window.
  ///
  /// When [isTruncated] this says nothing about matches beyond the cap.
  bool get hasNext => (pageIndex + 1) * pageSize < totalCount;
}

/// Monotonic marker for the state of the media cache.
///
/// Bumped by every write; pages carry the generation they were selected from
/// so readers can tell whether the cache moved under them. Pages are computed
/// on demand per query — no ordering state is retained between calls.
class MediaGeneration {
  const MediaGeneration({required this.id, required this.createdAt});

  final int id;
  final DateTime createdAt;
}
