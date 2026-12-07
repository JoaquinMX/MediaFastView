import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/services/directory_access_grant.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../shared/providers/grid_columns_provider.dart';
import '../../../../shared/providers/media_mutation_bus.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../domain/entities/directory_media_counts.dart';
import '../../domain/entities/media_query.dart';
import '../../domain/repositories/paged_media_repository.dart';
import '../../domain/use_cases/get_media_use_case.dart';
import '../../domain/use_cases/update_directory_access_use_case.dart';
import '../../domain/entities/media_entity.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../data/isar/isar_media_data_source.dart';
import '../../../../core/services/logging_service.dart';
import '../../../favorites/presentation/view_models/favorites_view_model.dart';
import '../models/directory_navigation_target.dart';

/// Defines the available sort options for media items.
enum MediaSortOption {
  nameAscending,
  nameDescending,
  lastModifiedDescending,
  lastModifiedAscending,
  sizeDescending,
  taggedPercentageAscending,
  taggedPercentageDescending,
}

extension MediaSortOptionX on MediaSortOption {
  String get label => switch (this) {
    MediaSortOption.nameAscending => 'Name (A-Z)',
    MediaSortOption.nameDescending => 'Name (Z-A)',
    MediaSortOption.lastModifiedDescending => 'Last Modified (Newest)',
    MediaSortOption.lastModifiedAscending => 'Last Modified (Oldest)',
    MediaSortOption.sizeDescending => 'Size',
    MediaSortOption.taggedPercentageAscending => 'Tagged % (Low-High)',
    MediaSortOption.taggedPercentageDescending => 'Tagged % (High-Low)',
  };
}

/// Sealed class representing the state of the media grid.
sealed class MediaState {
  const MediaState();
}

/// Loading state when media are being fetched.
class MediaLoading extends MediaState {
  const MediaLoading();
}

/// Loaded state with media data.
///
/// [media] holds the currently resident window in global query order. For
/// small results the window is the whole result; for large results it is a
/// bounded slice near the viewport. [totalCount] is the whole-result size.
/// [generation] marks the cache generation the resident pages were selected
/// from. [hasMore] reports whether unloaded pages remain. [isLoadingMore]
/// marks a background page fetch that must not show a full spinner.
class MediaLoaded extends MediaState {
  const MediaLoaded({
    required this.media,
    required this.searchQuery,
    required this.selectedTagIds,
    required this.columns,
    required this.currentDirectoryPath,
    required this.currentDirectoryName,
    required this.sortOption,
    required this.selectedMediaIds,
    required this.isSelectionMode,
    required this.showFavoritesOnly,
    required this.showUntaggedOnly,
    required this.visibleMediaTypes,
    this.totalCount = 0,
    this.generation = 0,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.isTruncated = false,
  });

  final List<MediaEntity> media;
  final String searchQuery;
  final List<String> selectedTagIds;
  final int columns;
  final String currentDirectoryPath;
  final String currentDirectoryName;
  final MediaSortOption sortOption;
  final Set<String> selectedMediaIds;
  final bool isSelectionMode;
  final bool showFavoritesOnly;
  final bool showUntaggedOnly;
  final Set<MediaType> visibleMediaTypes;
  final int totalCount;
  final int generation;
  final bool hasMore;
  final bool isLoadingMore;

  /// Whether the resident window was selected from a truncated evaluation
  /// window ([MediaPage.isTruncated]). When true the grid shows a partial
  /// result: [totalCount] is a lower bound and paging past the capped window
  /// is not possible. Surfaced (rather than only logged) so screens can show
  /// a banner instead of presenting a capped window as the whole library.
  final bool isTruncated;

  /// Whole-result size. Falls back to the resident length when unknown.
  int get effectiveTotalCount => totalCount <= 0 ? media.length : totalCount;

  MediaLoaded copyWith({
    List<MediaEntity>? media,
    String? searchQuery,
    List<String>? selectedTagIds,
    int? columns,
    String? currentDirectoryPath,
    String? currentDirectoryName,
    MediaSortOption? sortOption,
    Set<String>? selectedMediaIds,
    bool? isSelectionMode,
    bool? showFavoritesOnly,
    bool? showUntaggedOnly,
    Set<MediaType>? visibleMediaTypes,
    int? totalCount,
    int? generation,
    bool? hasMore,
    bool? isLoadingMore,
    bool? isTruncated,
  }) {
    return MediaLoaded(
      media: media ?? this.media,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedTagIds: selectedTagIds ?? this.selectedTagIds,
      columns: columns ?? this.columns,
      currentDirectoryPath: currentDirectoryPath ?? this.currentDirectoryPath,
      currentDirectoryName: currentDirectoryName ?? this.currentDirectoryName,
      sortOption: sortOption ?? this.sortOption,
      selectedMediaIds: selectedMediaIds ?? this.selectedMediaIds,
      isSelectionMode: isSelectionMode ?? this.isSelectionMode,
      showFavoritesOnly: showFavoritesOnly ?? this.showFavoritesOnly,
      showUntaggedOnly: showUntaggedOnly ?? this.showUntaggedOnly,
      visibleMediaTypes: visibleMediaTypes ?? this.visibleMediaTypes,
      totalCount: totalCount ?? this.totalCount,
      generation: generation ?? this.generation,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isTruncated: isTruncated ?? this.isTruncated,
    );
  }
}

/// Whole-result viewer payload with an explicit truncation signal.
///
/// Page walks are work-bounded ([MediaViewModel.viewerWorkPageCap] pages of at
/// most [MediaViewModel.viewerMaxItems] entities). When the walk stops early,
/// [truncated] is true so callers can observe the partial list instead of
/// silently showing/selecting a subset of a large library.
class WholeViewerResult {
  const WholeViewerResult({
    required this.items,
    required this.truncated,
    required this.totalCount,
  });

  /// Entities collected so far, in global query order.
  final List<MediaEntity> items;

  /// Whether the walk stopped before covering the whole result.
  final bool truncated;

  /// Whole-result size known at walk time.
  final int totalCount;
}

/// Error state when an operation fails.
class MediaError extends MediaState {
  const MediaError(this.message);

  final String message;
}

/// Empty state when no media are available.
class MediaEmpty extends MediaState {
  const MediaEmpty();
}

/// Permission revoked state when the directory is inaccessible.
class MediaPermissionRevoked extends MediaState {
  const MediaPermissionRevoked({
    required this.directoryPath,
    required this.directoryName,
  });

  final String directoryPath;
  final String directoryName;
}

/// ViewModel for managing media grid state and operations.
///
/// Bounded entity pages: the grid retains a bounded set of entity pages with
/// a compact query description separate from the entities themselves. Distant
/// pages are evicted (LRU, bounded) and obsolete generations are released.
/// Selection is independent of resident pages: eviction never clears selected
/// ids. Sorting/filtering are global (repository-ordered) rather than
/// per-page.
///
/// Paging-contract exception: the tagged-percentage sorts need per-directory
/// counts for the whole result, so they run through [_legacyMode] full
/// retention instead of the resident-window paging every other sort uses
/// (see [_isTaggedSort]).
class MediaViewModel extends StateNotifier<MediaState> {
  MediaViewModel(
    this._ref,
    this._params, {
    required GetMediaUseCase getMediaUseCase,
    // Accepted for constructor compatibility but intentionally not retained:
    // persistence is repository-owned (the single pass inside the repository
    // refresh), so the VM performs no direct cache reads/writes.
    required IsarMediaDataSource mediaDataSource,
    required UpdateDirectoryAccessUseCase updateDirectoryAccessUseCase,
  }) : super(const MediaLoading()) {
    _directoryPath = _params.directoryPath;
    _directoryName = _params.directoryName;
    _bookmarkData = _params.bookmarkData;
    _getMediaUseCase = getMediaUseCase;
    // See the constructor parameter: persistence is repository-owned, so the
    // data source is deliberately not stored here.
    _updateDirectoryAccessUseCase = updateDirectoryAccessUseCase;
    _gridColumnsSubscription = _ref.listen<int>(
      gridColumnsProvider,
      (_, next) => _applyColumnUpdate(next),
    );
    _favoritesSubscription = _ref.listen<FavoritesState>(
      favoritesViewModelProvider,
      (previous, next) {
        final favorites = switch (next) {
          FavoritesLoaded(:final favorites) => favorites,
          FavoritesEmpty() => const <String>[],
          _ => _favoriteMediaIds,
        };
        if (!listEquals(favorites, _favoriteMediaIds)) {
          _favoriteMediaIds = favorites;
          if (_showFavoritesOnly) {
            unawaited(_reloadPagedPreservingState());
          }
        }
      },
      fireImmediately: true,
    );
    _mutationSubscription = _ref.listen<MediaMutation?>(
      mediaMutationBusProvider,
      (previous, next) {
        if (next == null || next.sequence <= _lastAppliedMutation) {
          return;
        }
        _lastAppliedMutation = next.sequence;

        // A scan in flight is about to refresh the cache, so hold
        // the delta and apply it to the result rather than to a list that is
        // about to be thrown away.
        if (state is MediaLoading) {
          _deferredMutations.add(next);
          return;
        }
        unawaited(applyMutation(next));
      },
      // Never replay: the bus keeps its last mutation, and a view model created
      // after it has already scanned the truth. Replaying an addition here would
      // duplicate a tile that the scan just found.
      fireImmediately: false,
    );
    unawaited(loadMedia());
  }

  /// Rows per entity page. Keeps any single fetch bounded.
  static const int gridPageSize = 100;

  /// Work bound for whole-result walks ([selectAll], viewer resolution,
  /// [indexOfMedia]): at most this many pages are visited before the walk
  /// stops and reports truncation. Callers observe the stop via
  /// [WholeViewerResult.truncated] / [lastSelectAllTruncated].
  static const int viewerWorkPageCap = 400;

  /// Work bound for viewer-list materialization per walk.
  static const int viewerMaxItems = 2000;

  /// Maximum resident entity pages. Bounds resident entities to
  /// `gridPageSize * maxResidentPages` regardless of whole-result size.
  static const int maxResidentPages = 3;

  final Ref _ref;
  late final GetMediaUseCase _getMediaUseCase;
  final MediaViewModelParams _params;
  late String _directoryPath;
  late String _directoryName;
  late String? _bookmarkData;
  late final ProviderSubscription<int> _gridColumnsSubscription;
  MediaSortOption _currentSortOption = MediaSortOption.nameAscending;
  Set<String> _selectedMediaIds = <String>{};
  bool _isSelectionMode = false;
  late final UpdateDirectoryAccessUseCase _updateDirectoryAccessUseCase;
  List<String> _favoriteMediaIds = const <String>[];
  bool _showFavoritesOnly = false;
  bool _showUntaggedOnly = false;
  late final ProviderSubscription<FavoritesState> _favoritesSubscription;
  late final ProviderSubscription<MediaMutation?> _mutationSubscription;
  Set<MediaType> _visibleMediaTypes = <MediaType>{...MediaType.values};
  Map<String, DirectoryMediaCounts> _directoryMediaCounts =
      const <String, DirectoryMediaCounts>{};
  // Whether [_directoryMediaCounts] may be stale for the current contents.
  // Tag/file writes under a non-counts sort skip the eager refresh (the map
  // is only consumed by the tagged-percentage comparisons), so switching to
  // a counts-dependent sort afterwards must refresh before sorting instead
  // of emitting a stale-counts order. Cleared by every successful refresh.
  bool _directoryCountsDirty = true;
  int _lastAppliedMutation = 0;
  final List<MediaMutation> _deferredMutations = <MediaMutation>[];

  // Bounded paging state.
  String _searchQuery = '';
  List<String> _filterTagIds = const <String>[];
  // Whole-result size for the active query. Maintained incrementally by
  // [_applyDeltaToResident] (resident-only, so an estimate when deletes land
  // on evicted pages) and converged by [_recountTotalAfterMutation]; every
  // full load re-anchors it from page 0, so at minimum it is correct by the
  // next load.
  int _totalCount = 0;
  // Cache generation the resident pages were selected from. Per-VM-instance:
  // the provider is auto-dispose, so a rebuild creates a new view model
  // starting at 0 and re-anchors from its first page — generations must never
  // be compared across view-model instances. Stale cross-instance pages are
  // dropped by the request/epoch guards, not by generation comparison.
  int _generation = 0;
  int _requestGen = 0;
  int _queryEpoch = 0;
  bool _legacyMode = false;
  bool _isLoadingMore = false;
  // Whether the resident window was selected from a truncated evaluation
  // window. Mirrors the latest [MediaPage.isTruncated] observed by
  // [loadMedia]/[_reloadPagedPreservingState]/[loadMore] so the loaded state
  // (and its banner) stays consistent with [WholeViewerResult.truncated] and
  // [lastSelectAllTruncated]. Reset on every fresh load.
  bool _isTruncated = false;
  // Whether the most recent [selectAll] stopped at the work bound instead of
  // covering the whole result. Reset on every select-all attempt.
  bool _lastSelectAllTruncated = false;
  List<MediaEntity> _legacyCache = const [];
  final Map<int, List<MediaEntity>> _residentPages = <int, List<MediaEntity>>{};
  final Map<String, MediaEntity> _residentById = <String, MediaEntity>{};
  final List<int> _lru = <int>[];
  // Coalesces overlapping missing-page fetches (identical ensurePage calls
  // and overlapping ensureVisibleRange walks). Instance-local and bounded:
  // keyed by query/request epoch, generation and page so different filters
  // or generations never share stale work. Cleaned up on all exits; at
  // capacity coalescing is bypassed (direct fetch) rather than dropping
  // requests or queueing without bound.
  final Map<String, Future<MediaPage>> _inflightPageFetches =
      <String, Future<MediaPage>>{};

  /// Maximum coalesced page fetches tracked at once. Past this the VM
  /// bypasses the registry with a direct fetch.
  static const int maxInflightPageFetches = 8;

  MediaSortOption get currentSortOption => _currentSortOption;
  Set<String> get selectedMediaIds =>
      Set<String>.unmodifiable(_selectedMediaIds);
  bool get isSelectionMode => _isSelectionMode;
  int get selectedMediaCount => _selectedMediaIds.length;
  bool get showFavoritesOnly => _showFavoritesOnly;
  bool get showUntaggedOnly => _showUntaggedOnly;
  Set<MediaType> get visibleMediaTypes =>
      Set<MediaType>.unmodifiable(_visibleMediaTypes);

  /// Whether the most recent [selectAll] covered the whole result (false)
  /// or stopped at the work bound, leaving a partial selection (true).
  bool get lastSelectAllTruncated => _lastSelectAllTruncated;

  /// Whole-result size for the active query.
  int get totalCount => _totalCount;

  /// Currently resident entity count (bounded).
  int get residentCount =>
      _legacyMode ? _legacyCache.length : _residentById.length;

  /// Cache generation the resident pages were selected from.
  int get currentGeneration => _generation;

  /// Page size used for bounded fetches.
  int get pageSize => gridPageSize;

  /// Whether more pages remain beyond the resident window.
  bool get hasMore {
    if (_legacyMode) {
      return false;
    }
    final loaded = _highestLoadedPage();
    if (loaded < 0) {
      return _totalCount > 0;
    }
    return (loaded + 1) * gridPageSize < _totalCount;
  }

  /// Returns tags shared by every selected media item.
  ///
  /// Best-effort over resident entities; use [commonTagIdsForSelectionAsync]
  /// for whole-result semantics when selections span evicted pages.
  List<String> commonTagIdsForSelection() {
    if (_selectedMediaIds.isEmpty) {
      return const <String>[];
    }

    LinkedHashSet<String>? common;
    for (final id in _selectedMediaIds) {
      final media = _entityForId(id);
      if (media == null) {
        continue;
      }
      final tagSet = LinkedHashSet<String>.from(media.tagIds);
      common = common == null
          ? tagSet
          : LinkedHashSet<String>.from(common.where(tagSet.contains));
    }

    return common == null
        ? const <String>[]
        : List<String>.unmodifiable(common);
  }

  /// Whole-result shared tags via bounded id resolution.
  Future<List<String>> commonTagIdsForSelectionAsync() async {
    if (_selectedMediaIds.isEmpty) {
      return const <String>[];
    }
    final entities = await resolveSelectionEntities();
    if (entities.isEmpty) {
      return const <String>[];
    }
    LinkedHashSet<String>? common;
    for (final media in entities) {
      final tagSet = LinkedHashSet<String>.from(media.tagIds);
      common = common == null
          ? tagSet
          : LinkedHashSet<String>.from(common.where(tagSet.contains));
    }
    return common == null
        ? const <String>[]
        : List<String>.unmodifiable(common);
  }

  /// Returns the union of tag IDs present across the current selection.
  ///
  /// Best-effort over resident entities; use [tagIdsInSelectionAsync] for
  /// whole-result semantics.
  List<String> tagIdsInSelection() {
    if (_selectedMediaIds.isEmpty) {
      return const <String>[];
    }

    final tagUnion = <String>{};
    for (final id in _selectedMediaIds) {
      final media = _entityForId(id);
      if (media != null) {
        tagUnion.addAll(media.tagIds);
      }
    }

    return List<String>.unmodifiable(tagUnion);
  }

  /// Whole-result tag union via bounded id resolution.
  Future<List<String>> tagIdsInSelectionAsync() async {
    if (_selectedMediaIds.isEmpty) {
      return const <String>[];
    }
    final entities = await resolveSelectionEntities();
    final tagUnion = <String>{};
    for (final media in entities) {
      tagUnion.addAll(media.tagIds);
    }
    return List<String>.unmodifiable(tagUnion);
  }

  /// Resolves selected entities through bounded primary-key lookups.
  ///
  /// Evicted selections resolve from the cache in chunks of at most
  /// [PagedMediaRepository.maxResolvedIds]; unknown ids are skipped. Falls
  /// back to resident entities when the repository lacks paged support.
  Future<List<MediaEntity>> resolveSelectionEntities() async {
    if (_selectedMediaIds.isEmpty) {
      return const <MediaEntity>[];
    }
    final ids = _selectedMediaIds.toList(growable: false);
    final residentHits = <MediaEntity>[];
    final missing = <String>[];
    for (final id in ids) {
      final hit = _residentById[id] ?? _legacyLookup(id);
      if (hit != null) {
        residentHits.add(hit);
      } else {
        missing.add(id);
      }
    }
    if (missing.isEmpty) {
      return List<MediaEntity>.unmodifiable(residentHits);
    }
    final resolved = <MediaEntity>[];
    for (
      var i = 0;
      i < missing.length;
      i += PagedMediaRepository.maxResolvedIds
    ) {
      final end = (i + PagedMediaRepository.maxResolvedIds).clamp(
        0,
        missing.length,
      );
      final chunk = missing.sublist(i, end);
      try {
        resolved.addAll(await _getMediaUseCase.resolveIds(chunk));
      } on UnsupportedError {
        break;
      } catch (e) {
        // Keep the resident hits rather than surfacing an async error.
        LoggingService.instance.error('resolveSelectionEntities failed: $e');
        break;
      }
    }
    return List<MediaEntity>.unmodifiable([...residentHits, ...resolved]);
  }

  /// Gets the directory ID generated from the directory path.
  String get directoryId {
    return generateDirectoryId(_directoryPath);
  }

  @override
  void dispose() {
    _requestGen++;
    _queryEpoch++;
    // A disposed grid never drains: drop pending deltas so a late bus event
    // cannot apply to a dead window. In-flight coalesced fetches are
    // dropped from the registry; their completions observe the mounted and
    // request guards and publish nothing.
    _deferredMutations.clear();
    _inflightPageFetches.clear();
    _gridColumnsSubscription.close();
    _favoritesSubscription.close();
    _mutationSubscription.close();
    super.dispose();
  }

  /// Toggles the selection state for a single media item.
  void toggleMediaSelection(String mediaId) {
    final updated = Set<String>.from(_selectedMediaIds);
    if (!updated.remove(mediaId)) {
      updated.add(mediaId);
    }
    _applySelectionUpdate(updated);
  }

  /// Selects a set of media IDs, optionally appending to the current
  /// selection when [append] is true.
  void selectMediaRange(Iterable<String> mediaIds, {bool append = false}) {
    Set<String> updated = Set<String>.from(_selectedMediaIds);
    if (append) {
      updated.addAll(mediaIds);
    } else {
      updated = Set<String>.from(mediaIds);
    }
    _applySelectionUpdate(updated);
  }

  /// Selects the whole result without loading every entity into residence.
  ///
  /// Collects matching ids page by page (each fetch bounded) without storing
  /// the walked pages: the resident window and its LRU order are untouched,
  /// so the walk neither evicts nor re-anchors what the grid shows and the
  /// selection holds the full id set. The walk is work-bounded to
  /// [viewerWorkPageCap] pages: when the result is larger, the walk stops
  /// early, [lastSelectAllTruncated] is set, and a warning names the partial
  /// selection instead of silently under-selecting.
  Future<void> selectAll() async {
    _lastSelectAllTruncated = false;
    if (_legacyMode) {
      final ids = _applySearchFilters(
        _legacyCache,
        _searchQuery,
      ).map((media) => media.id);
      _applySelectionUpdate(Set<String>.from(ids));
      return;
    }
    final myRequest = _requestGen;
    final epoch = _queryEpoch;
    // Immutable filter snapshot (sans pageIndex): every page fetch threads
    // this same query, so a mid-walk filter change cannot mix Q1 page 0 with
    // Q2 pages 1..N. The epoch/re-request check after each await aborts the
    // walk instead, like the paged reloads do.
    final baseQuery = _buildQuery(pageIndex: 0);
    final ids = <String>{};
    var pageIndex = 0;
    var truncated = false;
    // Generation observed by this walk. Pages are only combinable within one
    // cache generation: page 0 at gen 5 plus page 1 at gen 6 (a concurrent
    // write reordered rows between the two fetches) would concatenate two
    // different orders into one mixed list with truncated=false.
    int? walkGeneration;
    while (true) {
      if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
        return;
      }
      late final MediaPage page;
      try {
        page = await _getMediaUseCase.page(
          baseQuery.copyWith(pageIndex: pageIndex),
        );
      } on UnsupportedError {
        return;
      } catch (e) {
        LoggingService.instance.error('selectAll failed: $e');
        return;
      }
      if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
        return;
      }
      walkGeneration ??= page.generation;
      if (page.generation != walkGeneration || page.generation != _generation) {
        // Cache moved mid-walk (or since the grid loaded): the ids collected
        // so far belong to a different ordering and must not be mixed with
        // this page. Apply the partial selection and report it instead.
        // The resident window was never touched, so there is nothing to
        // restore.
        truncated = true;
        _lastSelectAllTruncated = true;
        LoggingService.instance.warning(
          'selectAll aborted: cache generation moved mid-walk '
          '(walk $walkGeneration vs page ${page.generation} vs grid '
          '$_generation); selection holds ${ids.length} ids (partial)',
        );
        _applySelectionUpdate(ids);
        return;
      }
      if (page.isTruncated) {
        // Consistent with wholeResultForViewerResult: a truncated evaluation
        // window is a partial selection, never a silent whole-result claim.
        truncated = true;
      }
      for (final item in page.items) {
        ids.add(item.id);
      }
      if (!page.hasNext || page.items.isEmpty) {
        break;
      }
      pageIndex++;
      // Work bound: stop instead of paging a huge library forever. The stop
      // is observable via [lastSelectAllTruncated], never silent.
      if (pageIndex > viewerWorkPageCap) {
        truncated = true;
        break;
      }
    }
    if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
      return;
    }
    _lastSelectAllTruncated = truncated;
    if (truncated) {
      LoggingService.instance.warning(
        'selectAll stopped after ${viewerWorkPageCap + 1} pages with more '
        'pages remaining: selection holds ${ids.length} of $_totalCount '
        'matching ids (partial select-all)',
      );
    }
    _applySelectionUpdate(ids);
  }

  /// Enables selection mode without altering the current selection.
  void enableSelectionMode() {
    if (_isSelectionMode) {
      return;
    }
    _isSelectionMode = true;
    _emitSelectionOnly();
  }

  /// Clears the current media selection and exits selection mode.
  void clearMediaSelection() {
    if (_selectedMediaIds.isEmpty && !_isSelectionMode) {
      return;
    }
    _selectedMediaIds = <String>{};
    _isSelectionMode = false;
    _emitSelectionOnly();
  }

  /// Applies [tagIds] to every selected media item, replacing existing tags.
  Future<void> applyTagsToSelection(List<String> tagIds) async {
    if (_selectedMediaIds.isEmpty) {
      return;
    }

    final sanitizedTags = List<String>.unmodifiable(
      LinkedHashSet<String>.from(tagIds),
    );

    final assignTagUseCase = _ref.read(assignTagUseCaseProvider);
    final result = await assignTagUseCase.setTagsForMedia(
      _selectedMediaIds.toList(),
      sanitizedTags,
    );
    if (!mounted) {
      return;
    }

    if (result.successfulIds.isNotEmpty) {
      final updatedIds = result.successfulIds.toSet();
      _applyTagUpdateToResident(sanitizedTags, updatedIds);
      // Badge tiles read through [directoryMediaCountsProvider]; invalidate
      // it so they refresh. The VM's own eager aggregation is avoided: the
      // counts map is only consumed by the tagged-percentage comparisons,
      // so refresh it only when that sort is active.
      _ref.invalidate(directoryMediaCountsProvider);
      if (_sortDependsOnDirectoryCounts) {
        await _refreshDirectoryMediaCounts();
        if (!mounted) {
          return;
        }
      } else {
        // The write landed but the counts were not refreshed: a later
        // switch to a counts-dependent sort must refresh first.
        _directoryCountsDirty = true;
      }
      if (!mounted) {
        return;
      }
      _reSortResident();
      // The tag write bumped the cache generation; the resident window
      // already reflects it, so adopt the live generation instead of leaving
      // the window stale (the next scroll would otherwise see a mismatch and
      // needlessly refetch the window).
      await _syncGenerationAfterLocalWrite();
      if (!mounted) {
        return;
      }
    }

    if (result.hasFailures) {
      LoggingService.instance.warning(
        'Failed to update tags for media items: ${result.failureReasons}',
      );
    }

    _emitTagsOnly();
  }

  /// Toggles [tag] across the current selection. If any selected media already
  /// has the tag, it will be removed from all selected items; otherwise the tag
  /// will be added to every selected item.
  Future<void> toggleTagForSelection(TagEntity tag) async {
    if (_selectedMediaIds.isEmpty) {
      return;
    }

    final selectedMedia = await resolveSelectionEntities();
    if (selectedMedia.isEmpty || !mounted) {
      return;
    }

    final shouldAddTag = !selectedMedia.any(
      (media) => media.tagIds.contains(tag.id),
    );
    final assignTagUseCase = _ref.read(assignTagUseCaseProvider);

    for (final media in selectedMedia) {
      if (!mounted) {
        return;
      }
      final hasTag = media.tagIds.contains(tag.id);
      if (shouldAddTag && !hasTag) {
        await assignTagUseCase.assignTagToMedia(media.id, tag);
      } else if (!shouldAddTag && hasTag) {
        await assignTagUseCase.removeTagFromMedia(media.id, tag);
      }
      if (!mounted) {
        return;
      }
      _updateResidentTag(media.id, tag.id, add: shouldAddTag);
    }

    _ref.invalidate(directoryMediaCountsProvider);
    if (_sortDependsOnDirectoryCounts) {
      await _refreshDirectoryMediaCounts();
      if (!mounted) {
        return;
      }
    } else {
      _directoryCountsDirty = true;
    }
    if (!mounted) {
      return;
    }
    _reSortResident();
    // Same generation adoption as [applyTagsToSelection]: the per-item tag
    // writes bumped the cache, and the resident window already reflects them.
    await _syncGenerationAfterLocalWrite();
    if (!mounted) {
      return;
    }
    _emitTagsOnly();
  }

  void _applySelectionUpdate(Set<String> selection) {
    final sanitized = selection..removeWhere((id) => id.isEmpty);
    _selectedMediaIds = sanitized;
    if (_selectedMediaIds.isNotEmpty) {
      _isSelectionMode = true;
    }
    _emitSelectionOnly();
  }

  void _clearSelectionInternal() {
    _selectedMediaIds = <String>{};
    _isSelectionMode = false;
  }

  List<MediaEntity> _updateMediaTagsForSelection(
    List<String> tagIds,
    Set<String> targetMediaIds,
  ) {
    if (targetMediaIds.isEmpty || _legacyCache.isEmpty) {
      return List<MediaEntity>.from(_legacyCache);
    }
    return _legacyCache
        .map(
          (media) => targetMediaIds.contains(media.id)
              ? media.copyWith(tagIds: tagIds)
              : media,
        )
        .toList();
  }

  /// Loads media for the current directory.
  ///
  /// Refresh ownership: the single persistence pass lives inside the
  /// repository refresh (`getMediaForDirectoryPath`); the VM performs no
  /// direct cache reads/deletes/upserts.
  Future<void> loadMedia({String? revealMediaId}) async {
    final myRequest = ++_requestGen;
    final epoch = ++_queryEpoch;
    final loadStartTime = DateTime.now();
    LoggingService.instance.info(
      'Loading media for directory: $_directoryPath, bookmarkData present: ${_bookmarkData != null}',
    );
    state = const MediaLoading();
    try {
      LoggingService.instance.debug(
        'Calling _getMediaUseCase.forDirectoryPath',
      );
      final scanStartTime = DateTime.now();
      late final List<MediaEntity> refreshed;
      try {
        refreshed = await _getMediaUseCase.forDirectoryPath(
          _directoryPath,
          bookmarkData: _bookmarkData,
        );
      } catch (e) {
        if (!mounted || myRequest != _requestGen) {
          return;
        }
        _handleLoadError(e);
        return;
      }
      final scanTime = DateTime.now().difference(scanStartTime);
      LoggingService.instance.info(
        'Retrieved ${refreshed.length} media items in ${scanTime.inMilliseconds}ms',
      );
      if (!mounted || myRequest != _requestGen) {
        return;
      }

      // Repository refresh owns the one persistence pass. Badge tiles read
      // through [directoryMediaCountsProvider], so invalidate it for them.
      // The VM's own counts map is only consumed by the tagged-percentage
      // comparisons: fetch it before tagged loads and before the nonpaged
      // fallback completes, while ordinary paged loads avoid the eager
      // aggregation.
      _ref.invalidate(directoryMediaCountsProvider);
      if (_isTaggedSort) {
        await _refreshDirectoryMediaCounts();
        if (!mounted || myRequest != _requestGen) {
          return;
        }
      }

      final totalTime = DateTime.now().difference(loadStartTime);
      LoggingService.instance.info(
        'Media loading completed in ${totalTime.inMilliseconds}ms '
        '(scan: ${scanTime.inMilliseconds}ms)',
      );

      // Fresh load resets the text/tag window; favorites/type/untagged/sort
      // flags persist as query predicates.
      _searchQuery = '';
      _filterTagIds = const <String>[];

      if (_isTaggedSort) {
        _legacyMode = true;
        _legacyCache = _sortMedia(refreshed, _currentSortOption);
        _totalCount = _legacyCache.length;
        _generation++;
        _residentPages.clear();
        _residentById.clear();
        _lru.clear();
        if (!mounted || myRequest != _requestGen) {
          return;
        }
        if (_legacyCache.isEmpty) {
          LoggingService.instance.info('No media found, setting empty state');
          _clearSelectionInternal();
          state = const MediaEmpty();
        } else {
          _clearSelectionInternal();
          _emitLoadedFromLegacy();
        }
      } else {
        try {
          final first = await _getMediaUseCase.page(_buildQuery(pageIndex: 0));
          if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
            return;
          }
          _legacyMode = false;
          _generation = first.generation;
          _totalCount = first.totalCount;
          _isTruncated = first.isTruncated;
          if (first.isTruncated) {
            LoggingService.instance.warning(
              'loadMedia first page truncated: showing ${first.items.length} '
              'of at least ${first.totalCount} matching entities',
            );
          }
          _residentPages.clear();
          _residentById.clear();
          _lru.clear();
          _storePage(0, first.items, first.generation);
          if (!mounted || myRequest != _requestGen) {
            return;
          }
          if (first.totalCount == 0) {
            _clearSelectionInternal();
            state = const MediaEmpty();
          } else {
            _clearSelectionInternal();
            _emitLoadedFromResident();
          }
        } on UnsupportedError {
          // Legacy compatibility: repository without paged support. Counts
          // back the tagged comparisons, so fetch them before the fallback
          // completes (already fresh when this load is itself a tagged load).
          if (!_isTaggedSort) {
            await _refreshDirectoryMediaCounts();
            if (!mounted || myRequest != _requestGen) {
              return;
            }
          }
          _legacyMode = true;
          _legacyCache = _sortMedia(refreshed, _currentSortOption);
          _totalCount = _legacyCache.length;
          _generation++;
          if (!mounted || myRequest != _requestGen) {
            return;
          }
          if (refreshed.isEmpty) {
            _clearSelectionInternal();
            state = const MediaEmpty();
          } else {
            _clearSelectionInternal();
            _emitLoadedFromLegacy();
          }
        }
      }

      await _drainDeferredMutations();
      if (!mounted || myRequest != _requestGen) {
        return;
      }
      if (revealMediaId != null && revealMediaId.isNotEmpty) {
        await ensureMediaVisible(revealMediaId);
      }
    } catch (e) {
      if (!mounted || myRequest != _requestGen) {
        return;
      }
      _handleLoadError(e);
    }
  }

  void _handleLoadError(Object e) {
    LoggingService.instance.error('Error loading media: $e');
    final errorMessage = e.toString();
    _legacyCache = const [];
    _residentPages.clear();
    _residentById.clear();
    _lru.clear();
    _totalCount = 0;
    _isTruncated = false;
    // A failed or superseded load must not retain deltas meant for the
    // result it never produced: clear them here (the success path drains).
    _deferredMutations.clear();
    _directoryMediaCounts = const <String, DirectoryMediaCounts>{};
    if (_isPermissionError(errorMessage)) {
      _clearSelectionInternal();
      state = MediaPermissionRevoked(
        directoryPath: _directoryPath,
        directoryName: _directoryName,
      );
    } else {
      _clearSelectionInternal();
      state = MediaError(errorMessage);
    }
  }

  /// Searches media by query.
  void searchMedia(String query) {
    if (_searchQuery == query) {
      return;
    }
    _searchQuery = query;
    if (_legacyMode) {
      // Synchronous in-memory projection for legacy repositories.
      if (state is MediaLoaded || state is MediaEmpty) {
        if (_applySearchFilters(_legacyCache, _searchQuery).isEmpty &&
            _legacyCache.isNotEmpty) {
          // Keep the loaded window with zero matches rather than flipping
          // to empty and losing the query.
        }
        _emitLoadedFromLegacy();
      }
      return;
    }
    unawaited(_reloadPagedPreservingState());
  }

  /// Filters media by tag IDs.
  void filterByTags(List<String> tagIds) {
    final normalized = List<String>.unmodifiable(tagIds);
    if (_listEquals(normalized, _filterTagIds)) {
      return;
    }
    if (normalized.isNotEmpty && _showUntaggedOnly) {
      _showUntaggedOnly = false;
    }
    _filterTagIds = normalized;
    unawaited(_reloadPagedPreservingState());
  }

  /// Reloads the active paged query after a filter/sort/search change.
  ///
  /// Guarded by request generation and disposal; preserves selection and
  /// permission states. Emits immutable projections for the new window.
  Future<void> _reloadPagedPreservingState() async {
    final myRequest = ++_requestGen;
    final epoch = ++_queryEpoch;
    final previous = state;
    final wasEmpty = previous is MediaEmpty;
    // Keep the current window on screen while the new first page loads
    // instead of flashing a full spinner.
    try {
      if (_isTaggedSort || _legacyMode) {
        // Tagged sorts and legacy repositories re-derive from a fresh
        // refresh; still a single repository-owned pass, no VM persistence.
        List<MediaEntity> refreshed;
        try {
          if (_filterTagIds.isNotEmpty) {
            refreshed = await _getMediaUseCase.filterByTagsForDirectory(
              _filterTagIds,
              _directoryPath,
              bookmarkData: _bookmarkData,
            );
          } else {
            refreshed = await _getMediaUseCase.forDirectoryPath(
              _directoryPath,
              bookmarkData: _bookmarkData,
            );
          }
        } catch (e) {
          if (!mounted || myRequest != _requestGen) {
            return;
          }
          _handleLoadError(e);
          return;
        }
        if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
          return;
        }
        // The paged-to-tagged transition runs inside this already-asynchronous
        // reload: fetch fresh counts before sorting and consistently enter
        // the existing full-retention tagged mode (matching loadMedia's
        // tagged setup) instead of populating legacy data while leaving the
        // paged residency in place. Badge tiles are invalidated alongside.
        _ref.invalidate(directoryMediaCountsProvider);
        await _refreshDirectoryMediaCounts();
        if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
          return;
        }
        _legacyMode = true;
        _residentPages.clear();
        _residentById.clear();
        _lru.clear();
        _isTruncated = false;
        _legacyCache = _sortMedia(refreshed, _currentSortOption);
        _totalCount = _applySearchFilters(_legacyCache, _searchQuery).length;
        _generation++;
        if (_legacyCache.isEmpty ||
            _applySearchFilters(_legacyCache, _searchQuery).isEmpty &&
                _totalCount == 0) {
          _clearSelectionInternal();
          if (!wasEmpty) {
            state = const MediaEmpty();
          }
          return;
        }
        _emitLoadedFromLegacy();
        return;
      }

      final first = await _getMediaUseCase.page(_buildQuery(pageIndex: 0));
      if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
        return;
      }
      _generation = first.generation;
      _totalCount = first.totalCount;
      _isTruncated = first.isTruncated;
      if (first.isTruncated) {
        LoggingService.instance.warning(
          'reload first page truncated: showing ${first.items.length} of at '
          'least ${first.totalCount} matching entities',
        );
      }
      _residentPages.clear();
      _residentById.clear();
      _lru.clear();
      _storePage(0, first.items, first.generation);
      if (!mounted || myRequest != _requestGen) {
        return;
      }
      if (first.totalCount == 0) {
        _clearSelectionInternal();
        state = const MediaEmpty();
        return;
      }
      if (previous is MediaLoaded) {
        _emitLoadedFromResident();
      } else if (previous is MediaEmpty) {
        _emitLoadedFromResident();
      } else {
        _emitLoadedFromResident();
      }
    } on UnsupportedError {
      // Legacy fallback already handled above; nothing to do.
    } catch (e) {
      if (!mounted || myRequest != _requestGen) {
        return;
      }
      _handleLoadError(e);
    }
  }

  /// Loads the next sequential page, if any.
  ///
  /// A generation change mid-scroll never clears-then-stores-one (which used
  /// to leave the grid showing a single page with no way back). Instead the
  /// full resident window is re-fetched at the live generation and swapped
  /// atomically; the scroll position is preserved because the window still
  /// covers the same pages, just re-selected at the new generation.
  Future<void> loadMore() async {
    if (_legacyMode || _isLoadingMore) {
      return;
    }
    if (state is! MediaLoaded) {
      return;
    }
    final next = _highestLoadedPage() + 1;
    if (next < 0 || next * gridPageSize >= _totalCount) {
      return;
    }
    final epoch = _queryEpoch;
    final request = _requestGen;
    _isLoadingMore = true;
    _emitLoadedFromResident(isLoadingMore: true);
    try {
      final page = await _getMediaUseCase.page(_buildQuery(pageIndex: next));
      if (!mounted || epoch != _queryEpoch || request != _requestGen) {
        return;
      }
      if (page.isTruncated && !_isTruncated) {
        _isTruncated = true;
        LoggingService.instance.warning(
          'loadMore page $next truncated: resident window covers a capped '
          'evaluation window of at least ${page.totalCount} matches',
        );
      }
      if (page.generation != _generation) {
        // Non-destructive: re-fetch the whole resident window (plus the
        // requested page) at the live generation and swap atomically.
        await _reconcileToLiveGeneration(
          page.generation,
          requestedPage: next,
          epoch: epoch,
          request: request,
        );
        return;
      }
      _totalCount = page.totalCount;
      _storePage(next, page.items, page.generation);
      if (!mounted || epoch != _queryEpoch) {
        return;
      }
      _emitLoadedFromResident();
    } on UnsupportedError {
      return;
    } catch (e) {
      // Persistence/io failures must not escape through the unawaited grid
      // scroll call sites: log and keep the current window.
      LoggingService.instance.error('loadMore failed: $e');
      if (mounted && epoch == _queryEpoch) {
        _emitLoadedFromResident();
      }
    } finally {
      _isLoadingMore = false;
      if (mounted &&
          state is MediaLoaded &&
          (state as MediaLoaded).isLoadingMore) {
        _emitLoadedFromResident();
      }
    }
  }

  /// Ensures [pageIndex] is resident, fetching it when missing.
  ///
  /// Same non-destructive generation policy as [loadMore]: a live-generation
  /// mismatch re-fetches the resident window atomically instead of dropping
  /// it down to the single requested page.
  ///
  /// Overlapping fetches for the same page coalesce through a bounded
  /// instance-local registry keyed by query/request epoch, generation and
  /// page: identical concurrent calls share one fetch. Failures clear the
  /// entry so retries fetch again; different epochs/generations never share
  /// stale work; at capacity the registry is bypassed with a direct fetch
  /// rather than dropping the request.
  Future<void> ensurePage(int pageIndex) async {
    if (_legacyMode || pageIndex < 0) {
      return;
    }
    if (_residentPages.containsKey(pageIndex)) {
      _touchPage(pageIndex);
      return;
    }
    if (pageIndex * gridPageSize >= _totalCount && _totalCount > 0) {
      return;
    }
    final epoch = _queryEpoch;
    final request = _requestGen;
    final generationAtStart = _generation;
    final query = _buildQuery(pageIndex: pageIndex);
    final key =
        '$epoch|$request|$generationAtStart|$pageIndex|${query.hashCode}';
    Future<MediaPage>? shared;
    var isOwner = false;
    var bypassed = false;
    if (_inflightPageFetches.containsKey(key)) {
      shared = _inflightPageFetches[key];
    } else if (_inflightPageFetches.length >= maxInflightPageFetches) {
      // At capacity: bypass coalescing with a direct fetch. The request
      // still completes; it simply does not join or populate the registry.
      bypassed = true;
    } else {
      // Created inside the try: [GetMediaUseCase.page] throws
      // synchronously for non-paged repositories, and that must map to a
      // silent return like the async UnsupportedError below — not to a
      // failed future escaping through the unawaited scroll call sites.
      late final Future<MediaPage> fetched;
      try {
        fetched = _getMediaUseCase.page(query);
      } on UnsupportedError {
        return;
      }
      _inflightPageFetches[key] = fetched;
      shared = fetched;
      isOwner = true;
    }
    try {
      final MediaPage page;
      if (bypassed) {
        try {
          page = await _getMediaUseCase.page(query);
        } on UnsupportedError {
          return;
        } catch (e) {
          LoggingService.instance.error('ensurePage($pageIndex) failed: $e');
          return;
        }
      } else {
        try {
          page = await shared!;
        } on UnsupportedError {
          // Failures permit retries: drop the entry so the next call
          // fetches again instead of replaying the error.
          rethrow;
        } catch (e) {
          LoggingService.instance.error('ensurePage($pageIndex) failed: $e');
          return;
        }
      }
      if (!mounted || epoch != _queryEpoch || request != _requestGen) {
        return;
      }
      if (page.generation != _generation) {
        await _reconcileToLiveGeneration(
          page.generation,
          requestedPage: pageIndex,
          epoch: epoch,
          request: request,
        );
        return;
      }
      _totalCount = page.totalCount;
      _storePage(pageIndex, page.items, page.generation);
      if (!mounted || epoch != _queryEpoch) {
        return;
      }
      _emitLoadedFromResident();
    } on UnsupportedError {
      return;
    } finally {
      if (isOwner) {
        _inflightPageFetches.remove(key);
      }
    }
  }

  /// Re-fetches the resident window (plus [requestedPage]) at
  /// [liveGeneration] and swaps it atomically.
  ///
  /// Used when a scroll fetch observes a newer cache generation: the old
  /// clear-then-store-one policy destroyed the window (a tag batch, delete,
  /// transfer or rescan followed by one scroll left a single page with no
  /// way back). This keeps every resident page index, re-selects each at
  /// the live generation, and only then replaces the window, so the scroll
  /// position survives the generation change. When the generation moves
  /// again mid-reconcile (or the filter/request moves), falls back to
  /// [_reloadPagedPreservingState]. Returns true when the window was swapped.
  Future<bool> _reconcileToLiveGeneration(
    int liveGeneration, {
    required int requestedPage,
    required int epoch,
    required int request,
  }) async {
    if (liveGeneration <= _generation) {
      return false;
    }
    final keys = <int>{..._residentPages.keys, requestedPage}.toList()..sort();
    final fresh = <int, List<MediaEntity>>{};
    int? total;
    var truncated = false;
    for (final key in keys) {
      late final MediaPage fetched;
      try {
        fetched = await _getMediaUseCase.page(_buildQuery(pageIndex: key));
      } on UnsupportedError {
        return false;
      } catch (e) {
        LoggingService.instance.error(
          '_reconcileToLiveGeneration page $key failed: $e',
        );
        return false;
      }
      if (!mounted || epoch != _queryEpoch || request != _requestGen) {
        return false;
      }
      if (fetched.generation != liveGeneration) {
        // Moved again mid-reconcile: fall back to a full reload at whatever
        // is now live rather than swapping a mixed window.
        LoggingService.instance.warning(
          '_reconcileToLiveGeneration aborted: generation moved again '
          '($liveGeneration vs ${fetched.generation}); reloading',
        );
        unawaited(_reloadPagedPreservingState());
        return false;
      }
      fresh[key] = fetched.items;
      total ??= fetched.totalCount;
      if (fetched.isTruncated) {
        truncated = true;
      }
    }
    if (!mounted || epoch != _queryEpoch || request != _requestGen) {
      return false;
    }
    _releaseObsoleteGeneration(liveGeneration);
    _residentPages.addAll(fresh);
    _lru
      ..clear()
      ..addAll(keys);
    if (total != null) {
      _totalCount = total;
    }
    _isTruncated = truncated;
    _rebuildResidentById();
    _emitLoadedFromResident();
    return true;
  }

  /// Loads pages covering the global index range [startIndex]..[endIndex].
  Future<void> ensureVisibleRange(int startIndex, int endIndex) async {
    if (_legacyMode) {
      return;
    }
    final start = startIndex.clamp(0, _totalCount > 0 ? _totalCount - 1 : 0);
    final end = endIndex.clamp(0, _totalCount > 0 ? _totalCount - 1 : 0);
    if (end < start) {
      return;
    }
    final firstPage = start ~/ gridPageSize;
    final lastPage = end ~/ gridPageSize;
    for (var page = firstPage; page <= lastPage; page++) {
      if (!_residentPages.containsKey(page)) {
        await ensurePage(page);
        if (!mounted) {
          return;
        }
      } else {
        _touchPage(page);
      }
    }
  }

  /// Returns the global index of [mediaId] in the active query, if present.
  ///
  /// Checks resident pages first, then scans pages sequentially with bounded
  /// fetches. Resident entities stay bounded via eviction during the scan.
  Future<int?> indexOfMedia(String mediaId) async {
    if (_legacyMode) {
      final ordered = _applySearchFilters(_legacyCache, _searchQuery);
      final index = ordered.indexWhere((item) => item.id == mediaId);
      return index < 0 ? null : index;
    }
    // Resident first.
    for (final entry in _residentPages.entries) {
      final local = entry.value.indexWhere((item) => item.id == mediaId);
      if (local >= 0) {
        return entry.key * gridPageSize + local;
      }
    }
    // Bounded id resolution to confirm existence without paging everything.
    try {
      final resolved = await _getMediaUseCase.resolveIds(<String>[mediaId]);
      if (resolved.isEmpty) {
        return null;
      }
    } on UnsupportedError {
      return null;
    } catch (e) {
      LoggingService.instance.error('indexOfMedia id check failed: $e');
      return null;
    }
    if (!mounted) {
      return null;
    }
    // Sequential bounded scan; eviction keeps residence bounded. The filter
    // is snapshotted once (same epoch guard as the viewer walk) so a
    // mid-walk filter change aborts instead of mixing query generations. The
    // cache generation is threaded the same way: a write mid-walk aborts
    // (returning null) instead of mixing two orderings into one index.
    final epoch = _queryEpoch;
    final request = _requestGen;
    final baseQuery = _buildQuery(pageIndex: 0);
    final totalPages = (_totalCount + gridPageSize - 1) ~/ gridPageSize;
    int? walkGeneration;
    for (var page = 0; page < totalPages; page++) {
      if (_residentPages.containsKey(page)) {
        continue;
      }
      late final MediaPage fetched;
      try {
        fetched = await _getMediaUseCase.page(
          baseQuery.copyWith(pageIndex: page),
        );
      } on UnsupportedError {
        return null;
      } catch (e) {
        LoggingService.instance.error('indexOfMedia page fetch failed: $e');
        return null;
      }
      if (!mounted || request != _requestGen || epoch != _queryEpoch) {
        return null;
      }
      walkGeneration ??= fetched.generation;
      if (fetched.generation != walkGeneration ||
          fetched.generation != _generation) {
        // Cache moved mid-walk (or since the grid loaded): the index being
        // computed would mix two orderings. Abort instead of returning a
        // mixed-generation position.
        if (!_isTruncated) {
          _isTruncated = true;
        }
        LoggingService.instance.warning(
          'indexOfMedia aborted: cache generation moved mid-walk '
          '(walk $walkGeneration vs page ${fetched.generation} vs grid '
          '$_generation)',
        );
        _emitLoadedFromResident();
        return null;
      }
      if (fetched.isTruncated && !_isTruncated) {
        _isTruncated = true;
        LoggingService.instance.warning(
          'indexOfMedia observed a truncated evaluation window '
          '(at least ${fetched.totalCount} matches)',
        );
      }
      _storePage(page, fetched.items, fetched.generation);
      final local = fetched.items.indexWhere((item) => item.id == mediaId);
      if (local >= 0) {
        _emitLoadedFromResident();
        return page * gridPageSize + local;
      }
      if (page > viewerWorkPageCap) {
        LoggingService.instance.warning(
          'indexOfMedia stopped after ${viewerWorkPageCap + 1} pages with '
          'more pages remaining: $mediaId reported as not found (partial)',
        );
        break;
      }
    }
    return null;
  }

  /// Ensures the page holding [mediaId] is resident for reveal.
  ///
  /// Returns the index within the resident window (for scrolling) or null
  /// when the id is not in the result. Never retains every entity: the scan
  /// evicts distant pages as it goes.
  Future<int?> ensureMediaVisible(String mediaId) async {
    if (_legacyMode) {
      final ordered = _applySearchFilters(_legacyCache, _searchQuery);
      final global = ordered.indexWhere((item) => item.id == mediaId);
      if (global < 0) {
        return null;
      }
      if (state is! MediaLoaded) {
        _emitLoadedFromLegacy();
      }
      return global;
    }
    final global = await indexOfMedia(mediaId);
    if (global == null || !mounted) {
      return null;
    }
    final window = _residentInOrder();
    final local = window.indexWhere((item) => item.id == mediaId);
    if (local >= 0) {
      if (state is! MediaLoaded) {
        _emitLoadedFromResident();
      } else {
        _emitLoadedFromResident();
      }
      return local;
    }
    return null;
  }

  /// Whole-result entities for viewer navigation, fetched page by page.
  ///
  /// Each fetch is bounded; the calls are bounded per page. Used where the
  /// external contract (viewer list) requires the full list. Prefer
  /// [wholeResultForViewerResult]: this wrapper keeps the historical return
  /// type and logs when the walk was truncated.
  Future<List<MediaEntity>> wholeResultForViewer({int maxItems = 2000}) async {
    final result = await wholeResultForViewerResult(maxItems: maxItems);
    if (result.truncated) {
      LoggingService.instance.warning(
        'wholeResultForViewer truncated at ${result.items.length} of '
        '${result.totalCount} matching entities (partial viewer list)',
      );
    }
    return result.items;
  }

  /// Whole-result viewer walk with an explicit truncation signal.
  ///
  /// The walk stops at [maxItems] entities or [viewerWorkPageCap] pages,
  /// whichever comes first. [WholeViewerResult.truncated] reports the early
  /// stop so viewer and select-all callers stay consistent with each other
  /// instead of silently operating on a subset. The filter is snapshotted once
  /// at walk start and every page threads that same immutable query: a filter
  /// change mid-walk aborts (reported as truncated) rather than mixing Q1
  /// page 0 with Q2 pages 1..N. The cache generation is threaded the same
  /// way: a write that lands mid-walk (page 0 at gen 5, page 1 at gen 6 with
  /// a different order) aborts with truncated=true instead of concatenating
  /// two generations into one mixed list.
  Future<WholeViewerResult> wholeResultForViewerResult({
    int maxItems = 2000,
  }) async {
    if (_legacyMode) {
      final items = List<MediaEntity>.unmodifiable(
        _applySearchFilters(_legacyCache, _searchQuery),
      );
      return WholeViewerResult(
        items: items,
        truncated: false,
        totalCount: items.length,
      );
    }
    final epoch = _queryEpoch;
    final request = _requestGen;
    final baseQuery = _buildQuery(pageIndex: 0);
    final out = <MediaEntity>[];
    var pageIndex = 0;
    var truncated = false;
    var failed = false;
    int? walkGeneration;
    while (out.length < maxItems) {
      late final MediaPage page;
      try {
        page = await _getMediaUseCase.page(
          baseQuery.copyWith(pageIndex: pageIndex),
        );
      } on UnsupportedError {
        break;
      } catch (e) {
        LoggingService.instance.error('wholeResultForViewer failed: $e');
        failed = true;
        break;
      }
      if (!mounted || request != _requestGen || epoch != _queryEpoch) {
        // Filter or request moved mid-walk: the pages collected so far mix
        // two queries, so report the walk as truncated rather than returning
        // a mixed-query list as whole.
        truncated = true;
        break;
      }
      walkGeneration ??= page.generation;
      if (page.generation != walkGeneration) {
        // Cache moved mid-walk: pages collected so far belong to a different
        // ordering and must not be concatenated with this page.
        truncated = true;
        LoggingService.instance.warning(
          'wholeResultForViewer aborted: cache generation moved mid-walk '
          '(walk $walkGeneration vs page ${page.generation})',
        );
        break;
      }
      if (page.isTruncated) {
        truncated = true;
      }
      out.addAll(page.items);
      if (!page.hasNext || page.items.isEmpty) {
        break;
      }
      pageIndex++;
      if (out.length >= maxItems || pageIndex > viewerWorkPageCap) {
        truncated = true;
        break;
      }
    }
    return WholeViewerResult(
      items: List<MediaEntity>.unmodifiable(out),
      // A mid-walk failure also leaves a partial list: observable, not silent.
      truncated: truncated || failed,
      totalCount: _totalCount,
    );
  }

  /// Filters media to only show favorites when [value] is true.
  void setShowFavoritesOnly(bool value) {
    if (_showFavoritesOnly == value) {
      return;
    }
    _showFavoritesOnly = value;
    if (_legacyMode) {
      if (state is MediaLoaded || state is MediaEmpty) {
        _emitLoadedFromLegacy();
        if (_applySearchFilters(_legacyCache, _searchQuery).isEmpty &&
            _legacyCache.isNotEmpty &&
            _showFavoritesOnly &&
            _favoriteMediaIds.isEmpty) {
          state = const MediaEmpty();
        }
      }
      return;
    }
    unawaited(_reloadPagedPreservingState());
  }

  /// Filters media to show only items without tags when [value] is true.
  Future<void> setShowUntaggedOnly(bool value) async {
    if (_showUntaggedOnly == value) {
      return;
    }
    _showUntaggedOnly = value;

    if (_legacyMode) {
      if (value && _filterTagIds.isNotEmpty) {
        _filterTagIds = const <String>[];
      }
      if (state is MediaLoaded || state is MediaEmpty) {
        final filtered = _applySearchFilters(_legacyCache, _searchQuery);
        if (filtered.isEmpty && _legacyCache.isNotEmpty) {
          // Keep window semantics: emit empty-filtered loaded state.
        }
        _emitLoadedFromLegacy();
        if (filtered.isEmpty && _legacyCache.isEmpty) {
          state = const MediaEmpty();
        }
      }
      return;
    }

    if (value) {
      if (_filterTagIds.isNotEmpty) {
        _filterTagIds = const <String>[];
        await _reloadPagedPreservingState();
        return;
      }
    }

    await _reloadPagedPreservingState();
  }

  /// Updates the active media types and reapplies filters.
  void setVisibleMediaTypes(Set<MediaType> mediaTypes) {
    if (mediaTypes.isEmpty) {
      return;
    }

    if (setEquals(mediaTypes, _visibleMediaTypes)) {
      return;
    }

    _visibleMediaTypes = Set<MediaType>.from(mediaTypes);
    if (_legacyMode) {
      if (state is MediaLoaded || state is MediaEmpty) {
        _emitLoadedFromLegacy();
      }
      return;
    }
    unawaited(_reloadPagedPreservingState());
  }

  /// Sets the number of columns for the grid.
  void setColumns(int columns) {
    final clampedColumns = columns.clamp(2, 12);
    _ref.read(gridColumnsProvider.notifier).setColumns(clampedColumns);
  }

  /// Navigates to a subdirectory.
  Future<void> navigateToDirectory(
    String directoryPath,
    String directoryName, {
    String? bookmarkData,
    List<DirectoryNavigationTarget>? siblingDirectories,
    int? currentIndex,
    bool replaceCurrentRoute = false,
  }) async {
    _params.navigateToDirectory?.call(
      directoryPath,
      directoryName,
      bookmarkData,
      siblingDirectories,
      currentIndex,
      replaceCurrentRoute: replaceCurrentRoute,
    );
  }

  /// Attempts to recover permissions by prompting user to re-select the directory.
  Future<void> recoverPermissions() async {
    final myRequest = ++_requestGen;
    LoggingService.instance.info(
      'Attempting to recover permissions for directory: $_directoryPath',
    );
    if (_params.onPermissionRecoveryNeeded == null) {
      LoggingService.instance.warning(
        'No permission recovery callback provided',
      );
      throw Exception(
        'Permission recovery not available - no callback provided',
      );
    }

    state = const MediaLoading(); // Show loading state during recovery

    try {
      final selectedDirectory = await _params.onPermissionRecoveryNeeded!();
      if (!mounted || myRequest != _requestGen) {
        return;
      }
      if (selectedDirectory != null && selectedDirectory.path.isNotEmpty) {
        final selectedPath = selectedDirectory.path;
        LoggingService.instance.info(
          'User selected new path: $selectedPath, updating directory path and reloading',
        );

        // Validate the new path before proceeding
        final permissionService = PermissionService();
        final accessStatus = await permissionService.checkDirectoryAccess(
          selectedPath,
          bookmarkData: selectedDirectory.bookmarkData,
        );

        if (!mounted || myRequest != _requestGen) {
          return;
        }

        if (accessStatus != PermissionStatus.granted) {
          throw Exception(
            'Selected directory is not accessible: ${accessStatus.name}',
          );
        }

        final originalDirectoryId = directoryId;

        // Update the directory path and reload
        _directoryPath = selectedPath;
        _directoryName = selectedPath
            .split('/')
            .lastWhere(
              (element) => element.isNotEmpty,
              orElse: () => selectedPath,
            );
        _bookmarkData = selectedDirectory.bookmarkData;

        await _updateDirectoryAccessUseCase(
          directoryId: originalDirectoryId,
          newPath: _directoryPath,
          newName: _directoryName,
          bookmarkData: _bookmarkData,
        );

        if (!mounted || myRequest != _requestGen) {
          return;
        }
        await loadMedia();
        LoggingService.instance.info(
          'Permission recovery completed successfully',
        );
      } else {
        LoggingService.instance.info('User cancelled permission recovery');
        // Revert to permission revoked state
        if (!mounted || myRequest != _requestGen) {
          return;
        }
        state = MediaPermissionRevoked(
          directoryPath: _directoryPath,
          directoryName: _directoryName,
        );
        throw Exception('User cancelled permission recovery');
      }
    } catch (e) {
      if (!mounted || myRequest != _requestGen) {
        return;
      }
      LoggingService.instance.error('Error during permission recovery: $e');
      // Revert to permission revoked state with error details
      state = MediaPermissionRevoked(
        directoryPath: _directoryPath,
        directoryName: _directoryName,
      );
      // Only rethrow when the failure was not a stale superseded recovery.
      throw Exception('Failed to recover permissions: $e');
    }
  }

  /// Validates current permissions without triggering recovery
  Future<bool> validateCurrentPermissions() async {
    try {
      final permissionService = PermissionService();
      final accessStatus = await permissionService.checkDirectoryAccess(
        _directoryPath,
        bookmarkData: _bookmarkData,
      );
      final hasAccess = accessStatus == PermissionStatus.granted;

      LoggingService.instance.debug(
        'Permission validation result: $accessStatus for $_directoryPath',
      );

      // Also validate bookmark if present
      final bookmarkData = _bookmarkData;
      if (bookmarkData != null && hasAccess) {
        final bookmarkResult = await permissionService.validateBookmark(
          bookmarkData,
        );
        if (!bookmarkResult.isValid) {
          LoggingService.instance.warning(
            'Bookmark validation failed: ${bookmarkResult.reason}',
          );
          return false;
        }
      }

      return hasAccess;
    } catch (e) {
      LoggingService.instance.error('Error validating permissions: $e');
      return false;
    }
  }

  /// Helper method to search media.
  List<MediaEntity> _searchMedia(List<MediaEntity> media, String query) {
    if (query.isEmpty) return media;
    return media
        .where((item) => item.name.toLowerCase().contains(query.toLowerCase()))
        .toList();
  }

  List<MediaEntity> _applySearch(List<MediaEntity> media, String query) {
    if (query.isEmpty) {
      return List<MediaEntity>.from(media);
    }
    return _searchMedia(media, query);
  }

  List<MediaEntity> _applyFavoritesFilter(List<MediaEntity> media) {
    if (!_showFavoritesOnly) {
      return List<MediaEntity>.from(media);
    }
    if (_favoriteMediaIds.isEmpty) {
      return const <MediaEntity>[];
    }
    final favoritesSet = _favoriteMediaIds.toSet();
    return media
        .where((item) => favoritesSet.contains(item.id))
        .toList(growable: false);
  }

  List<MediaEntity> _applyUntaggedFilter(List<MediaEntity> media) {
    if (!_showUntaggedOnly) {
      return List<MediaEntity>.from(media);
    }
    return media.where((item) => item.tagIds.isEmpty).toList(growable: false);
  }

  List<MediaEntity> _applyMediaTypeFilter(List<MediaEntity> media) {
    if (_visibleMediaTypes.length == MediaType.values.length) {
      return List<MediaEntity>.from(media);
    }

    return media
        .where((item) => _visibleMediaTypes.contains(item.type))
        .toList(growable: false);
  }

  List<MediaEntity> _applySearchFilters(List<MediaEntity> media, String query) {
    final typeFiltered = _applyMediaTypeFilter(media);
    final favoritesFiltered = _applyFavoritesFilter(typeFiltered);
    final untaggedFiltered = _applyUntaggedFilter(favoritesFiltered);
    return _applySearch(untaggedFiltered, query);
  }

  /// Applies a completed file operation to this grid in place.
  ///
  /// This is what replaces the rescan: the operation already knows exactly what
  /// changed, so the grid updates without a spinner and without losing the
  /// user's search or tag filter.
  Future<void> applyMutation(MediaMutation mutation) async {
    // Nothing to reconcile against — these states carry no cache.
    if (state is MediaError || state is MediaPermissionRevoked) {
      _directoryCountsDirty = true;
      return;
    }

    // Done even when this grid's own items are untouched: the operation may have
    // landed inside a subfolder shown here, and that folder tile's count badge
    // reads from this provider. It folds over the persisted rows, which the
    // operation already rewrote — it does not touch the disk.
    _ref.invalidate(directoryMediaCountsProvider);

    // Resolved before the cache is touched, so two overlapping mutations can't
    // interleave a read and a write. Only the tagged-share
    // sorts depend on the counts, and deleting a folder reorders its siblings
    // under them.
    if (_sortDependsOnDirectoryCounts) {
      await _refreshDirectoryMediaCounts();
      if (!mounted) {
        return;
      }
    } else {
      _directoryCountsDirty = true;
    }

    if (_legacyMode) {
      final updated = _applyDeltaLegacy(mutation);
      if (updated == null) {
        // The mutation happened somewhere this grid doesn't show. The common case
        // for a copy.
        return;
      }

      _legacyCache = _sortMedia(updated, _currentSortOption);
      _totalCount = _applySearchFilters(_legacyCache, _searchQuery).length;
      await _pruneSelectionForMutation(mutation);
      _emitStateFromLegacyCache();
      return;
    }

    final changed = _applyDeltaToResident(mutation);
    if (!changed) {
      // Even when the window is untouched, an evicted-page delete still
      // leaves totalCount high and a dead id selected: prune and recount.
      if (mutation.removed.isNotEmpty && _selectedMediaIds.isNotEmpty) {
        await _pruneSelectionForMutation(mutation);
      }
      if (mutation.removed.isNotEmpty) {
        await _recountTotalAfterMutation();
        if (mounted) {
          _emitLoadedFromResident();
        }
      }
      return;
    }
    await _pruneSelectionForMutation(mutation);
    if (mutation.removed.isNotEmpty) {
      // Resident-only accounting above cannot see evicted pages: a delete
      // that landed off-window would otherwise leave totalCount permanently
      // high. Re-count the affected scope so the badge converges; until the
      // recount lands totalCount is an estimate (documented on [_totalCount]).
      await _recountTotalAfterMutation();
      if (!mounted) {
        return;
      }
    }
    // The file-operation writes bumped the cache generation; the delta above
    // already applied them locally, so adopt the live generation instead of
    // invalidating the window the next scroll would then refetch.
    await _syncGenerationAfterLocalWrite();
    if (!mounted) {
      return;
    }
    _emitLoadedFromResident();
  }

  /// Applies mutations that landed while a scan was in flight.
  ///
  /// Without this, deleting from a viewer opened over a still-loading grid would
  /// be lost: the scan would finish and re-list the item it had already read
  /// from disk before the delete happened.
  ///
  /// Deferred policy: the success path drains here; [_handleLoadError] clears
  /// (a failed load has no window to apply to); stale request/epoch bail-outs
  /// deliberately preserve the list so the superseding live load — the one the
  /// guards let through — still drains it. [dispose] clears for the same
  /// reason a failed load does.
  Future<void> _drainDeferredMutations() async {
    if (_deferredMutations.isEmpty) {
      return;
    }

    final pending = List<MediaMutation>.from(_deferredMutations);
    _deferredMutations.clear();
    for (final mutation in pending) {
      await applyMutation(mutation);
      if (!mounted) {
        return;
      }
    }
  }

  /// Returns the cache with [mutation] applied, or null when this grid is
  /// unaffected (legacy full-list path).
  List<MediaEntity>? _applyDeltaLegacy(MediaMutation mutation) {
    final removedIds = {for (final item in mutation.removed) item.id};

    final kept = _legacyCache.where((item) {
      if (removedIds.contains(item.id)) {
        return false;
      }
      return !mutation.removed.any((removed) {
        // Matched on path as well as id because the two are not always in step:
        // a directory tile scanned into the grid and the same directory
        // described by the screen it belongs to derive their ids from the path
        // slightly differently. Also drops anything that lived under a removed
        // folder.
        if (p.equals(removed.path, item.path)) {
          return true;
        }
        return removed.type == MediaType.directory &&
            p.isWithin(removed.path, item.path);
      });
    }).toList();

    final additions = mutation.added
        .where(_belongsInThisDirectory)
        .where(
          (candidate) => !kept.any(
            (item) =>
                item.id == candidate.id || p.equals(item.path, candidate.path),
          ),
        )
        .toList();

    if (kept.length == _legacyCache.length && additions.isEmpty) {
      return null;
    }

    return [...kept, ...additions];
  }

  /// Applies [mutation] to resident pages. Returns false when unaffected.
  ///
  /// [totalCount] accounting here is resident-only and therefore an estimate
  /// when deletes land on evicted pages: callers re-count the affected scope
  /// afterwards (see [_recountTotalAfterMutation]) so the badge converges on
  /// the next load at the latest.
  bool _applyDeltaToResident(MediaMutation mutation) {
    var changed = false;
    var removedCount = 0;
    var addedCount = 0;

    for (final pageIndex in _residentPages.keys.toList()) {
      final page = _residentPages[pageIndex]!;
      final filtered = page
          .where((item) {
            if (mutation.removed.any(
              (removed) =>
                  removed.id == item.id || p.equals(removed.path, item.path),
            )) {
              return false;
            }
            return !mutation.removed.any(
              (removed) =>
                  removed.type == MediaType.directory &&
                  p.isWithin(removed.path, item.path),
            );
          })
          .toList(growable: false);
      if (filtered.length != page.length) {
        removedCount += page.length - filtered.length;
        _residentPages[pageIndex] = List<MediaEntity>.unmodifiable(filtered);
        changed = true;
      }
    }

    final additions = mutation.added
        .where(_belongsInThisDirectory)
        .where(_matchesActiveQuery)
        .where(
          (candidate) =>
              !_residentById.containsKey(candidate.id) &&
              !_residentPages.values.any(
                (page) => page.any(
                  (item) =>
                      item.id == candidate.id ||
                      p.equals(item.path, candidate.path),
                ),
              ),
        )
        .toList(growable: false);
    if (additions.isNotEmpty) {
      // Insert into the earliest resident page with room; single-page test
      // grids re-sort exactly, multi-page grids converge on next reload.
      final target = _residentPages.keys.isEmpty
          ? 0
          : (_residentPages.keys.toList()..sort()).first;
      final merged = <MediaEntity>[...?_residentPages[target], ...additions];
      final sorted = _sortMedia(merged, _currentSortOption);
      // Keep the page bounded; overflow waits for the next page load.
      final bounded = sorted.length <= gridPageSize
          ? sorted
          : sorted.sublist(0, gridPageSize);
      _residentPages[target] = List<MediaEntity>.unmodifiable(bounded);
      addedCount += additions.length;
      changed = true;
    }

    _rebuildResidentById();
    if (removedCount > 0 || addedCount > 0) {
      _totalCount = (_totalCount - removedCount + addedCount).clamp(0, 1 << 31);
    }
    return changed;
  }

  /// Drops selections that [mutation] deleted, including evicted ones.
  ///
  /// Resident matches use id or path containment (a deleted folder drops
  /// every descendant, and id-divergent directory tiles match by path).
  /// Evicted selections carry no path locally, so ids still selected but not
  /// resident are resolved through bounded primary-key lookups: ids that no
  /// longer resolve — or that resolve under a removed directory — are
  /// dropped, so later bulk operations never act on dead ids.
  Future<void> _pruneSelectionForMutation(MediaMutation mutation) async {
    if (_selectedMediaIds.isEmpty) {
      return;
    }
    final removedIds = <String>{};
    for (final removed in mutation.removed) {
      removedIds.add(removed.id);
      // Path match for id-divergent directory tiles.
      for (final id in _selectedMediaIds) {
        final entity = _entityForId(id);
        if (entity != null && p.equals(entity.path, removed.path)) {
          removedIds.add(id);
        }
      }
      if (removed.type == MediaType.directory) {
        for (final id in _selectedMediaIds) {
          final entity = _entityForId(id);
          if (entity != null && p.isWithin(removed.path, entity.path)) {
            removedIds.add(id);
          }
        }
      }
    }
    // Direct id hits cover evicted rows whose paths are unavailable locally.
    final directHits = _selectedMediaIds.intersection({
      for (final item in mutation.removed) item.id,
    });
    removedIds.addAll(directHits);
    // Resolve the remaining evicted selections: anything that no longer
    // resolves (deleted) or that resolves under a removed directory subtree
    // is dead and must not survive for later bulk operations.
    final evicted = <String>[
      for (final id in _selectedMediaIds)
        if (!removedIds.contains(id) && _entityForId(id) == null) id,
    ];
    if (evicted.isNotEmpty) {
      final removedDirs = <String>[
        for (final removed in mutation.removed)
          if (removed.type == MediaType.directory) removed.path,
      ];
      for (
        var i = 0;
        i < evicted.length;
        i += PagedMediaRepository.maxResolvedIds
      ) {
        final end = (i + PagedMediaRepository.maxResolvedIds).clamp(
          0,
          evicted.length,
        );
        final chunk = evicted.sublist(i, end);
        List<MediaEntity> resolved;
        try {
          resolved = await _getMediaUseCase.resolveIds(chunk);
        } on UnsupportedError {
          break;
        } catch (e) {
          LoggingService.instance.error(
            '_pruneSelectionForMutation resolve failed: $e',
          );
          break;
        }
        if (!mounted) {
          return;
        }
        final found = <String>{for (final entity in resolved) entity.id};
        for (final id in chunk) {
          if (!found.contains(id)) {
            removedIds.add(id);
          }
        }
        if (removedDirs.isNotEmpty) {
          for (final entity in resolved) {
            for (final dir in removedDirs) {
              if (p.equals(dir, entity.path) || p.isWithin(dir, entity.path)) {
                removedIds.add(entity.id);
              }
            }
          }
        }
      }
    }
    if (removedIds.isEmpty) {
      return;
    }
    _selectedMediaIds = _selectedMediaIds.difference(removedIds);
    _isSelectionMode = _selectedMediaIds.isNotEmpty;
  }

  /// Re-counts the active scope after a removal-heavy mutation.
  ///
  /// Resident-only accounting in [_applyDeltaToResident] cannot see evicted
  /// pages, so without this a delete that landed off-window leaves
  /// [totalCount] permanently high. The recount converges the badge; the
  /// next full load re-counts anyway, so at minimum the value is correct by
  /// then.
  Future<void> _recountTotalAfterMutation() async {
    if (_legacyMode) {
      return;
    }
    try {
      final count = await _getMediaUseCase.count(_buildQuery(pageIndex: 0));
      if (!mounted) {
        return;
      }
      _totalCount = count;
    } on UnsupportedError {
      return;
    } catch (e) {
      LoggingService.instance.error('_recountTotalAfterMutation failed: $e');
    }
  }

  /// Adopts the live cache generation after a locally-applied write.
  ///
  /// Tag batches, toggles and file-operation deltas already updated the
  /// resident window in place, so the window is consistent with the new
  /// generation. Probing page 0 learns the live generation (and total) and
  /// adopts it without clearing, so the next scroll does not observe a
  /// spurious mismatch and needlessly refetch the window. Failures keep the
  /// old generation: the next scroll then reconciles via
  /// [_reconcileToLiveGeneration].
  Future<void> _syncGenerationAfterLocalWrite() async {
    if (_legacyMode) {
      return;
    }
    try {
      final probe = await _getMediaUseCase.page(_buildQuery(pageIndex: 0));
      if (!mounted) {
        return;
      }
      if (probe.generation > _generation) {
        _generation = probe.generation;
        // Tags do not change membership, but file-operation deltas estimated
        // it; the probe total is authoritative for the live generation.
        // Keep the locally-merged resident pages (they already reflect the
        // write) and only adopt the generation + total here; a truncated
        // probe additionally marks the window so the banner stays honest.
        _totalCount = probe.totalCount;
        if (probe.isTruncated) {
          _isTruncated = true;
        }
      }
    } on UnsupportedError {
      return;
    } catch (e) {
      LoggingService.instance.error(
        '_syncGenerationAfterLocalWrite failed: $e',
      );
    }
  }

  bool _belongsInThisDirectory(MediaEntity item) {
    // Compared by path rather than by directory id: the destination path comes
    // from the picker and may be spelled differently to `_directoryPath`, and
    // `p.equals` normalizes both sides.
    if (!p.equals(p.dirname(item.path), _directoryPath)) {
      return false;
    }

    // While a tag filter is on, the result holds a filtered set. Appending
    // an item that doesn't match would break that.
    if (_filterTagIds.isNotEmpty) {
      return item.tagIds.any(_filterTagIds.contains);
    }
    return true;
  }

  bool _matchesActiveQuery(MediaEntity item) {
    if (!_belongsInThisDirectory(item)) {
      return false;
    }
    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      if (!item.name.toLowerCase().contains(query) &&
          !item.path.toLowerCase().contains(query)) {
        return false;
      }
    }
    if (_filterTagIds.isNotEmpty && !item.tagIds.any(_filterTagIds.contains)) {
      return false;
    }
    if (_showFavoritesOnly && !_favoriteMediaIds.contains(item.id)) {
      return false;
    }
    if (_showUntaggedOnly && item.tagIds.isNotEmpty) {
      return false;
    }
    if (_visibleMediaTypes.length != MediaType.values.length &&
        !_visibleMediaTypes.contains(item.type)) {
      return false;
    }
    return true;
  }

  bool get _sortDependsOnDirectoryCounts =>
      _currentSortOption == MediaSortOption.taggedPercentageAscending ||
      _currentSortOption == MediaSortOption.taggedPercentageDescending;

  /// Paging-contract exception: the tagged-percentage sorts cannot be served
  /// by the bounded paged path (they need per-directory counts for the whole
  /// result), so they run through [_legacyMode] full retention instead of the
  /// resident-window paging used by every other sort. Documented here rather
  /// than paged: switching them to pages would need a count-aware executor.
  bool get _isTaggedSort => _sortDependsOnDirectoryCounts;

  MediaQuery _buildQuery({required int pageIndex, int? pageSize}) {
    final types = _visibleMediaTypes.length == MediaType.values.length
        ? const <MediaType>{}
        : _visibleMediaTypes;
    Set<String>? favoriteIds;
    if (_showFavoritesOnly) {
      favoriteIds = Set<String>.from(_favoriteMediaIds);
    }
    return MediaQuery(
      directoryIds: <String>[directoryId],
      search: _searchQuery.isEmpty ? null : _searchQuery,
      tagIds: List<String>.from(_filterTagIds),
      favoriteIds: favoriteIds,
      onlyFavorites: _showFavoritesOnly,
      onlyUntagged: _showUntaggedOnly,
      types: types,
      sortField: _sortFieldForOption(_currentSortOption),
      ascending: _ascendingForOption(_currentSortOption),
      pageIndex: pageIndex,
      pageSize: pageSize ?? gridPageSize,
      targetDirectoryPath: _directoryPath,
    );
  }

  MediaSortField _sortFieldForOption(MediaSortOption option) {
    return switch (option) {
      MediaSortOption.nameAscending ||
      MediaSortOption.nameDescending ||
      MediaSortOption.taggedPercentageAscending ||
      MediaSortOption.taggedPercentageDescending => MediaSortField.name,
      MediaSortOption.lastModifiedDescending ||
      MediaSortOption.lastModifiedAscending => MediaSortField.lastModified,
      MediaSortOption.sizeDescending => MediaSortField.size,
    };
  }

  bool _ascendingForOption(MediaSortOption option) {
    return switch (option) {
      MediaSortOption.nameAscending ||
      MediaSortOption.lastModifiedAscending ||
      MediaSortOption.taggedPercentageAscending => true,
      MediaSortOption.nameDescending ||
      MediaSortOption.lastModifiedDescending ||
      MediaSortOption.sizeDescending ||
      MediaSortOption.taggedPercentageDescending => false,
    };
  }

  void _storePage(int pageIndex, List<MediaEntity> items, int generation) {
    // Monotonic adoption without destruction: an out-of-order page from a
    // different generation must never overwrite — or clear — the resident
    // window. Stale pages are dropped; a newer generation is only adopted via
    // [_reconcileToLiveGeneration] (which re-fetches the whole window) or a
    // full reload, never by storing a single page into an emptied window.
    if (generation != _generation) {
      return;
    }
    _residentPages[pageIndex] = List<MediaEntity>.unmodifiable(items);
    for (final item in items) {
      _residentById[item.id] = item;
    }
    _touchPage(pageIndex);
    while (_lru.length > maxResidentPages) {
      final evict = _lru.removeAt(0);
      _residentPages.remove(evict);
      _rebuildResidentById();
    }
    // Selection is independent of residence: eviction never clears it.
  }

  void _touchPage(int pageIndex) {
    _lru.remove(pageIndex);
    _lru.add(pageIndex);
  }

  void _rebuildResidentById() {
    final stillNeeded = <String>{};
    for (final page in _residentPages.values) {
      for (final item in page) {
        stillNeeded.add(item.id);
      }
    }
    _residentById.removeWhere((id, _) => !stillNeeded.contains(id));
    for (final page in _residentPages.values) {
      for (final item in page) {
        _residentById[item.id] = item;
      }
    }
  }

  void _releaseObsoleteGeneration(int liveGeneration) {
    if (liveGeneration <= _generation) {
      return;
    }
    _generation = liveGeneration;
    _residentPages.clear();
    _residentById.clear();
    _lru.clear();
  }

  int _highestLoadedPage() {
    if (_residentPages.isEmpty) {
      return -1;
    }
    var max = -1;
    for (final key in _residentPages.keys) {
      if (key > max) {
        max = key;
      }
    }
    return max;
  }

  List<MediaEntity> _residentInOrder() {
    final indexes = _residentPages.keys.toList()..sort();
    final out = <MediaEntity>[];
    for (final index in indexes) {
      out.addAll(_residentPages[index]!);
    }
    return List<MediaEntity>.unmodifiable(out);
  }

  MediaEntity? _entityForId(String id) {
    return _residentById[id] ?? _legacyLookup(id);
  }

  MediaEntity? _legacyLookup(String id) {
    if (!_legacyMode) {
      return null;
    }
    for (final item in _legacyCache) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  void _applyTagUpdateToResident(List<String> tagIds, Set<String> targetIds) {
    if (_legacyMode) {
      _legacyCache = _updateMediaTagsForSelection(tagIds, targetIds);
      _legacyCache = _sortMedia(_legacyCache, _currentSortOption);
      return;
    }
    for (final entry in _residentPages.entries) {
      var changed = false;
      final updated = entry.value
          .map((media) {
            if (targetIds.contains(media.id)) {
              changed = true;
              return media.copyWith(tagIds: tagIds);
            }
            return media;
          })
          .toList(growable: false);
      if (changed) {
        _residentPages[entry.key] = List<MediaEntity>.unmodifiable(updated);
        for (final media in updated) {
          _residentById[media.id] = media;
        }
      }
    }
  }

  void _updateResidentTag(String mediaId, String tagId, {required bool add}) {
    MediaEntity? apply(MediaEntity media) {
      if (media.id != mediaId) {
        return null;
      }
      final hasTag = media.tagIds.contains(tagId);
      if (add && hasTag) {
        return null;
      }
      if (!add && !hasTag) {
        return null;
      }
      final updated = add
          ? <String>[...media.tagIds, tagId]
          : media.tagIds.where((id) => id != tagId).toList(growable: false);
      return media.copyWith(tagIds: List<String>.unmodifiable(updated));
    }

    if (_legacyMode) {
      var changed = false;
      _legacyCache = _legacyCache
          .map((media) {
            final next = apply(media);
            if (next == null) {
              return media;
            }
            changed = true;
            return next;
          })
          .toList(growable: false);
      if (changed) {
        _legacyCache = _sortMedia(_legacyCache, _currentSortOption);
      }
      return;
    }
    for (final entry in _residentPages.entries) {
      var changed = false;
      final updated = entry.value
          .map((media) {
            final next = apply(media);
            if (next == null) {
              return media;
            }
            changed = true;
            return next;
          })
          .toList(growable: false);
      if (changed) {
        _residentPages[entry.key] = List<MediaEntity>.unmodifiable(updated);
        for (final media in updated) {
          _residentById[media.id] = media;
        }
      }
    }
  }

  void _reSortResident() {
    if (_legacyMode) {
      _legacyCache = _sortMedia(_legacyCache, _currentSortOption);
      return;
    }
    // Resident pages arrive globally ordered; re-sorting each page keeps the
    // single-page test path exact without pretending to re-page globally.
    for (final entry in _residentPages.entries) {
      _residentPages[entry.key] = List<MediaEntity>.unmodifiable(
        _sortMedia(entry.value, _currentSortOption),
      );
    }
    _rebuildResidentById();
  }

  /// Re-emits from the cache, crossing between the loaded and empty states.
  void _emitStateFromLegacyCache() {
    final filtered = _applySearchFilters(_legacyCache, _searchQuery);
    if (filtered.isEmpty && _legacyCache.isEmpty) {
      _clearSelectionInternal();
      if (state is! MediaEmpty) {
        state = const MediaEmpty();
      }
      return;
    }

    if (state is MediaLoaded) {
      _emitLoadedFromLegacy();
      return;
    }

    // Coming back from empty: there is no previous loaded state to carry a
    // search or tag filter over from, so start clean.
    state = MediaLoaded(
      media: List<MediaEntity>.unmodifiable(filtered),
      searchQuery: _searchQuery,
      selectedTagIds: List<String>.unmodifiable(_filterTagIds),
      columns: _ref.read(gridColumnsProvider),
      currentDirectoryPath: _directoryPath,
      currentDirectoryName: _directoryName,
      sortOption: _currentSortOption,
      selectedMediaIds: Set<String>.unmodifiable(_selectedMediaIds),
      isSelectionMode: _isSelectionMode,
      showFavoritesOnly: _showFavoritesOnly,
      showUntaggedOnly: _showUntaggedOnly,
      visibleMediaTypes: Set<MediaType>.unmodifiable(_visibleMediaTypes),
      totalCount: _totalCount <= 0 ? filtered.length : _totalCount,
      generation: _generation,
      hasMore: false,
    );
  }

  void _emitLoadedFromLegacy() {
    final filtered = _applySearchFilters(_legacyCache, _searchQuery);
    if (state case MediaLoaded(
      :final columns,
      :final currentDirectoryPath,
      :final currentDirectoryName,
    )) {
      final selectionSnapshot = Set<String>.unmodifiable(_selectedMediaIds);
      final selectionMode = _isSelectionMode;
      state = MediaLoaded(
        media: List<MediaEntity>.unmodifiable(filtered),
        searchQuery: _searchQuery,
        selectedTagIds: List<String>.unmodifiable(_filterTagIds),
        columns: columns,
        currentDirectoryPath: currentDirectoryPath,
        currentDirectoryName: currentDirectoryName,
        sortOption: _currentSortOption,
        selectedMediaIds: selectionSnapshot,
        isSelectionMode: selectionMode,
        showFavoritesOnly: _showFavoritesOnly,
        showUntaggedOnly: _showUntaggedOnly,
        visibleMediaTypes: Set<MediaType>.unmodifiable(_visibleMediaTypes),
        totalCount: _totalCount <= 0 ? filtered.length : _totalCount,
        generation: _generation,
        hasMore: false,
      );
    } else {
      state = MediaLoaded(
        media: List<MediaEntity>.unmodifiable(filtered),
        searchQuery: _searchQuery,
        selectedTagIds: List<String>.unmodifiable(_filterTagIds),
        columns: _ref.read(gridColumnsProvider),
        currentDirectoryPath: _directoryPath,
        currentDirectoryName: _directoryName,
        sortOption: _currentSortOption,
        selectedMediaIds: Set<String>.unmodifiable(_selectedMediaIds),
        isSelectionMode: _isSelectionMode,
        showFavoritesOnly: _showFavoritesOnly,
        showUntaggedOnly: _showUntaggedOnly,
        visibleMediaTypes: Set<MediaType>.unmodifiable(_visibleMediaTypes),
        totalCount: _totalCount <= 0 ? filtered.length : _totalCount,
        generation: _generation,
        hasMore: false,
      );
    }
  }

  void _emitLoadedFromResident({bool? isLoadingMore}) {
    final media = _residentInOrder();
    final loadingMore = isLoadingMore ?? _isLoadingMore;
    if (state case MediaLoaded(
      :final columns,
      :final currentDirectoryPath,
      :final currentDirectoryName,
    )) {
      final selectionSnapshot = Set<String>.unmodifiable(_selectedMediaIds);
      final selectionMode = _isSelectionMode;
      state = MediaLoaded(
        media: media,
        searchQuery: _searchQuery,
        selectedTagIds: List<String>.unmodifiable(_filterTagIds),
        columns: columns,
        currentDirectoryPath: currentDirectoryPath,
        currentDirectoryName: currentDirectoryName,
        sortOption: _currentSortOption,
        selectedMediaIds: selectionSnapshot,
        isSelectionMode: selectionMode,
        showFavoritesOnly: _showFavoritesOnly,
        showUntaggedOnly: _showUntaggedOnly,
        visibleMediaTypes: Set<MediaType>.unmodifiable(_visibleMediaTypes),
        totalCount: _totalCount,
        generation: _generation,
        hasMore: hasMore,
        isLoadingMore: loadingMore,
        isTruncated: _isTruncated,
      );
    } else {
      state = MediaLoaded(
        media: media,
        searchQuery: _searchQuery,
        selectedTagIds: List<String>.unmodifiable(_filterTagIds),
        columns: _ref.read(gridColumnsProvider),
        currentDirectoryPath: _directoryPath,
        currentDirectoryName: _directoryName,
        sortOption: _currentSortOption,
        selectedMediaIds: Set<String>.unmodifiable(_selectedMediaIds),
        isSelectionMode: _isSelectionMode,
        showFavoritesOnly: _showFavoritesOnly,
        showUntaggedOnly: _showUntaggedOnly,
        visibleMediaTypes: Set<MediaType>.unmodifiable(_visibleMediaTypes),
        totalCount: _totalCount,
        generation: _generation,
        hasMore: hasMore,
        isLoadingMore: loadingMore,
        isTruncated: _isTruncated,
      );
    }
  }

  /// Immutable projection for selection-only changes: reuses the resident
  /// list instance so unrelated tiles do not rebuild.
  void _emitSelectionOnly() {
    if (state case MediaLoaded(
      :final media,
      :final searchQuery,
      :final selectedTagIds,
      :final columns,
      :final currentDirectoryPath,
      :final currentDirectoryName,
      :final sortOption,
      :final showFavoritesOnly,
      :final showUntaggedOnly,
      :final visibleMediaTypes,
      :final totalCount,
      :final generation,
      :final hasMore,
      :final isLoadingMore,
    )) {
      state = MediaLoaded(
        media: media,
        searchQuery: searchQuery,
        selectedTagIds: selectedTagIds,
        columns: columns,
        currentDirectoryPath: currentDirectoryPath,
        currentDirectoryName: currentDirectoryName,
        sortOption: sortOption,
        selectedMediaIds: Set<String>.unmodifiable(_selectedMediaIds),
        isSelectionMode: _isSelectionMode,
        showFavoritesOnly: showFavoritesOnly,
        showUntaggedOnly: showUntaggedOnly,
        visibleMediaTypes: visibleMediaTypes,
        totalCount: totalCount,
        generation: generation,
        hasMore: hasMore,
        isLoadingMore: isLoadingMore,
        isTruncated: _isTruncated,
      );
    } else if (state is MediaEmpty && _selectedMediaIds.isNotEmpty) {
      _clearSelectionInternal();
    }
  }

  /// Immutable projection for tag-only changes: reuses the resident list
  /// instance when only tag contents changed in place.
  void _emitTagsOnly() {
    if (_legacyMode) {
      _emitLoadedFromLegacy();
      return;
    }
    _emitLoadedFromResident();
  }

  /// Helper method to check if an error is permission-related.
  bool _isPermissionError(String errorMessage) {
    return errorMessage.contains('Operation not permitted') ||
        errorMessage.contains('errno = 1') ||
        errorMessage.contains('Permission denied') ||
        errorMessage.contains('FileSystemError');
  }

  void _applyColumnUpdate(int columns) {
    if (state case MediaLoaded(
      :final media,
      :final searchQuery,
      :final selectedTagIds,
      :final currentDirectoryPath,
      :final currentDirectoryName,
      :final sortOption,
      :final showFavoritesOnly,
      :final showUntaggedOnly,
      :final visibleMediaTypes,
      :final totalCount,
      :final generation,
      :final hasMore,
      :final isLoadingMore,
      :final isTruncated,
    )) {
      final selectionSnapshot = Set<String>.unmodifiable(_selectedMediaIds);
      final selectionMode = _isSelectionMode;
      state = MediaLoaded(
        media: media,
        searchQuery: searchQuery,
        selectedTagIds: selectedTagIds,
        columns: columns,
        currentDirectoryPath: currentDirectoryPath,
        currentDirectoryName: currentDirectoryName,
        sortOption: sortOption,
        selectedMediaIds: selectionSnapshot,
        isSelectionMode: selectionMode,
        showFavoritesOnly: showFavoritesOnly,
        showUntaggedOnly: showUntaggedOnly,
        visibleMediaTypes: visibleMediaTypes,
        totalCount: totalCount,
        generation: generation,
        hasMore: hasMore,
        isLoadingMore: isLoadingMore,
        isTruncated: isTruncated,
      );
    }
  }

  /// Updates the active sort option and reapplies sorting and filtering.
  ///
  /// Stays synchronous so existing [PopupMenuButton.onSelected] call sites
  /// and immediate legacy assertions keep working. When the new option is
  /// counts-dependent, legacy retention holds a stale counts map (a tag/file
  /// write landed under a non-counts sort without refreshing it), the
  /// sort+emit waits for a refresh in [_refreshCountsThenResortLegacy]
  /// instead of emitting a stale-counts order.
  void changeSortOption(MediaSortOption option) {
    if (_currentSortOption == option) {
      return;
    }

    _currentSortOption = option;
    if (_legacyMode || _isTaggedSort) {
      if (_legacyMode &&
          _sortDependsOnDirectoryCounts &&
          _directoryCountsDirty) {
        unawaited(_refreshCountsThenResortLegacy());
        return;
      }
      _legacyCache = _sortMedia(_legacyCache, _currentSortOption);
      if (state is MediaLoaded || state is MediaEmpty) {
        if (_legacyMode) {
          _emitLoadedFromLegacy();
        } else {
          unawaited(_reloadPagedPreservingState());
        }
      }
      return;
    }

    unawaited(_reloadPagedPreservingState());
  }

  /// Refreshes directory counts before sorting the legacy cache for a
  /// counts-dependent sort.
  ///
  /// The async fallback for [changeSortOption] when the counts map is dirty:
  /// sorting synchronously would emit a stale-counts order, so the sort and
  /// the emission wait for fresh counts. Never emits the stale order; a
  /// mode change mid-refresh falls back to the regular reload path.
  Future<void> _refreshCountsThenResortLegacy() async {
    final myRequest = _requestGen;
    final epoch = _queryEpoch;
    _ref.invalidate(directoryMediaCountsProvider);
    await _refreshDirectoryMediaCounts();
    if (!mounted || myRequest != _requestGen || epoch != _queryEpoch) {
      return;
    }
    if (!_legacyMode) {
      unawaited(_reloadPagedPreservingState());
      return;
    }
    _legacyCache = _sortMedia(_legacyCache, _currentSortOption);
    if (state is MediaLoaded || state is MediaEmpty) {
      _emitLoadedFromLegacy();
    }
  }

  List<MediaEntity> _sortMedia(
    List<MediaEntity> media,
    MediaSortOption option,
  ) {
    final sorted = List<MediaEntity>.from(media);
    switch (option) {
      case MediaSortOption.nameAscending:
        sorted.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        break;
      case MediaSortOption.nameDescending:
        sorted.sort(
          (a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()),
        );
        break;
      case MediaSortOption.lastModifiedDescending:
        sorted.sort((a, b) => b.lastModified.compareTo(a.lastModified));
        break;
      case MediaSortOption.lastModifiedAscending:
        sorted.sort((a, b) => a.lastModified.compareTo(b.lastModified));
        break;
      case MediaSortOption.sizeDescending:
        sorted.sort((a, b) => b.size.compareTo(a.size));
        break;
      case MediaSortOption.taggedPercentageAscending:
        sorted.sort(
          (a, b) => _compareByTaggedPercentage(a, b, descending: false),
        );
        break;
      case MediaSortOption.taggedPercentageDescending:
        sorted.sort(
          (a, b) => _compareByTaggedPercentage(a, b, descending: true),
        );
        break;
    }
    return sorted;
  }

  Future<void> _refreshDirectoryMediaCounts() async {
    _directoryMediaCounts = await _ref
        .read(mediaRepositoryProvider)
        .getDirectoryMediaCounts();
    _directoryCountsDirty = false;
  }

  int _compareByTaggedPercentage(
    MediaEntity a,
    MediaEntity b, {
    required bool descending,
  }) {
    final aIsDirectory = a.type == MediaType.directory;
    final bIsDirectory = b.type == MediaType.directory;

    if (aIsDirectory != bIsDirectory) {
      return aIsDirectory ? -1 : 1;
    }

    if (!aIsDirectory && !bIsDirectory) {
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }

    final percentageComparison = _orderedComparison(
      _taggedPercentage(a),
      _taggedPercentage(b),
      descending: descending,
    );
    if (percentageComparison != 0) {
      return percentageComparison;
    }

    final taggedCountComparison = _orderedComparison(
      _directoryCountsForMedia(a).taggedMediaCount,
      _directoryCountsForMedia(b).taggedMediaCount,
      descending: descending,
    );
    if (taggedCountComparison != 0) {
      return taggedCountComparison;
    }

    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  DirectoryMediaCounts _directoryCountsForMedia(MediaEntity media) {
    if (media.type != MediaType.directory) {
      return const DirectoryMediaCounts();
    }

    return _directoryMediaCounts[generateDirectoryId(media.path)] ??
        const DirectoryMediaCounts();
  }

  double _taggedPercentage(MediaEntity media) {
    final counts = _directoryCountsForMedia(media);
    if (counts.totalMediaCount == 0) {
      return 0;
    }

    return counts.taggedMediaCount / counts.totalMediaCount;
  }

  int _orderedComparison(num left, num right, {required bool descending}) {
    return descending ? right.compareTo(left) : left.compareTo(right);
  }

  bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) {
      return true;
    }
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}

/// Provider for MediaViewModel with auto-dispose.
final mediaViewModelProvider = StateNotifierProvider.autoDispose
    .family<MediaViewModel, MediaState, MediaViewModelParams>(
      (ref, params) => MediaViewModel(
        ref,
        params,
        getMediaUseCase: ref.watch(getMediaUseCaseProvider),
        mediaDataSource: ref.watch(isarMediaDataSourceProvider),
        updateDirectoryAccessUseCase: ref.watch(
          updateDirectoryAccessUseCaseProvider,
        ),
      ),
    );

Set<String> _extractMediaSelection(MediaState state) => switch (state) {
  MediaLoaded(selectedMediaIds: final ids) => ids,
  _ => const <String>{},
};

bool _extractMediaSelectionMode(MediaState state) => switch (state) {
  MediaLoaded(isSelectionMode: final mode) => mode,
  _ => false,
};

/// Provider exposing the current set of selected media IDs.
///
/// Narrowed with `select` so selection widgets do not rebuild on page loads.
final selectedMediaIdsProvider = Provider.autoDispose
    .family<Set<String>, MediaViewModelParams>((ref, params) {
      return ref.watch(
        mediaViewModelProvider(params).select(_extractMediaSelection),
      );
    });

/// Provider exposing whether selection mode is active for the current media grid.
final mediaSelectionModeProvider = Provider.autoDispose
    .family<bool, MediaViewModelParams>((ref, params) {
      return ref.watch(
        mediaViewModelProvider(params).select(_extractMediaSelectionMode),
      );
    });

/// Provider exposing the number of selected media items for the given grid.
final selectedMediaCountProvider = Provider.autoDispose
    .family<int, MediaViewModelParams>((ref, params) {
      return ref.watch(
        mediaViewModelProvider(
          params,
        ).select((state) => _extractMediaSelection(state).length),
      );
    });

/// Narrow grid slice: resident window only.
final mediaGridItemsProvider = Provider.autoDispose
    .family<List<MediaEntity>, MediaViewModelParams>((ref, params) {
      return ref.watch(
        mediaViewModelProvider(params).select(
          (state) => switch (state) {
            MediaLoaded(media: final media) => media,
            _ => const <MediaEntity>[],
          },
        ),
      );
    });

/// Narrow toolbar slice: sort option only.
final mediaGridSortProvider = Provider.autoDispose
    .family<MediaSortOption, MediaViewModelParams>((ref, params) {
      return ref.watch(
        mediaViewModelProvider(params).select(
          (state) => switch (state) {
            MediaLoaded(sortOption: final sort) => sort,
            _ => MediaSortOption.nameAscending,
          },
        ),
      );
    });

/// Narrow toolbar slice: active columns only.
final mediaGridColumnsProvider = Provider.autoDispose
    .family<int, MediaViewModelParams>((ref, params) {
      return ref.watch(
        mediaViewModelProvider(params).select(
          (state) => switch (state) {
            MediaLoaded(columns: final columns) => columns,
            _ => 3,
          },
        ),
      );
    });

/// Parameters for the media view model provider.
class MediaViewModelParams {
  const MediaViewModelParams({
    required this.directoryPath,
    required this.directoryName,
    this.bookmarkData,
    this.navigateToDirectory,
    this.onPermissionRecoveryNeeded,
  });

  final String directoryPath;
  final String directoryName;
  final String? bookmarkData;
  final void Function(
    String path,
    String name,
    String? bookmarkData,
    List<DirectoryNavigationTarget>? siblingDirectories,
    int? currentIndex, {
    bool replaceCurrentRoute,
  })?
  navigateToDirectory;
  final Future<DirectoryAccessGrant?> Function()? onPermissionRecoveryNeeded;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaViewModelParams &&
          runtimeType == other.runtimeType &&
          directoryPath == other.directoryPath &&
          directoryName == other.directoryName &&
          bookmarkData == other.bookmarkData;

  @override
  int get hashCode =>
      directoryPath.hashCode ^ directoryName.hashCode ^ bookmarkData.hashCode;
}
