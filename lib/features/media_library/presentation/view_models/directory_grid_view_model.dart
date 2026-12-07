import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_error.dart';
import '../../../../core/error/error_handler.dart';
import '../../../../core/services/directory_access_grant.dart';
import '../../../../core/services/logging_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../shared/providers/grid_columns_provider.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../data/data_sources/local_directory_data_source.dart';
import '../../domain/entities/directory_entity.dart';
import '../../domain/entities/directory_media_counts.dart';
import '../../domain/use_cases/add_directory_use_case.dart';
import '../../domain/use_cases/clear_directories_use_case.dart';
import '../../domain/use_cases/get_directories_use_case.dart';
import '../../domain/use_cases/remove_directory_use_case.dart';
import '../../domain/use_cases/search_directories_use_case.dart';
import '../../../favorites/presentation/view_models/favorites_view_model.dart';

/// Defines the available sort options for directory listings.
enum DirectorySortOption {
  nameAscending,
  nameDescending,
  lastModifiedDescending,
  lastModifiedAscending,
  taggedPercentageAscending,
  taggedPercentageDescending,
}

extension DirectorySortOptionX on DirectorySortOption {
  String get label => switch (this) {
    DirectorySortOption.nameAscending => 'Name (A-Z)',
    DirectorySortOption.nameDescending => 'Name (Z-A)',
    DirectorySortOption.lastModifiedDescending => 'Last Modified (Newest)',
    DirectorySortOption.lastModifiedAscending => 'Last Modified (Oldest)',
    DirectorySortOption.taggedPercentageAscending => 'Tagged % (Low-High)',
    DirectorySortOption.taggedPercentageDescending => 'Tagged % (High-Low)',
  };
}

/// Describes the paths processed by a batch directory-add operation.
typedef DirectoryAddBatchResult = ({
  List<String> successfulPaths,
  Map<String, String> failureReasonsByPath,
});

/// Sealed class representing the state of the directory grid.
sealed class DirectoryState {
  const DirectoryState();
}

/// Loading state when directories are being fetched.
class DirectoryLoading extends DirectoryState {
  const DirectoryLoading();
}

/// Loaded state with directories data.
class DirectoryLoaded extends DirectoryState {
  const DirectoryLoaded({
    required this.directories,
    required this.searchQuery,
    required this.selectedTagIds,
    required this.columns,
    required this.sortOption,
    required this.selectedDirectoryIds,
    required this.isSelectionMode,
    required this.showFavoritesOnly,
  });

  final List<DirectoryEntity> directories;
  final String searchQuery;
  final List<String> selectedTagIds;
  final int columns;
  final DirectorySortOption sortOption;
  final Set<String> selectedDirectoryIds;
  final bool isSelectionMode;
  final bool showFavoritesOnly;

  DirectoryLoaded copyWith({
    List<DirectoryEntity>? directories,
    String? searchQuery,
    List<String>? selectedTagIds,
    int? columns,
    DirectorySortOption? sortOption,
    Set<String>? selectedDirectoryIds,
    bool? isSelectionMode,
    bool? showFavoritesOnly,
  }) {
    return DirectoryLoaded(
      directories: directories ?? this.directories,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedTagIds: selectedTagIds ?? this.selectedTagIds,
      columns: columns ?? this.columns,
      sortOption: sortOption ?? this.sortOption,
      selectedDirectoryIds: selectedDirectoryIds ?? this.selectedDirectoryIds,
      isSelectionMode: isSelectionMode ?? this.isSelectionMode,
      showFavoritesOnly: showFavoritesOnly ?? this.showFavoritesOnly,
    );
  }
}

/// Error state when an operation fails.
class DirectoryError extends DirectoryState {
  const DirectoryError(this.message);

  final String message;
}

/// Empty state when no directories are available.
class DirectoryEmpty extends DirectoryState {
  const DirectoryEmpty();
}

/// Permission revoked state when directories are inaccessible.
class DirectoryPermissionRevoked extends DirectoryState {
  const DirectoryPermissionRevoked({
    required this.inaccessibleDirectories,
    required this.accessibleDirectories,
    required this.searchQuery,
    required this.selectedTagIds,
    required this.columns,
    required this.sortOption,
    required this.selectedDirectoryIds,
    required this.isSelectionMode,
    required this.showFavoritesOnly,
  });

  final List<DirectoryEntity> inaccessibleDirectories;
  final List<DirectoryEntity> accessibleDirectories;
  final String searchQuery;
  final List<String> selectedTagIds;
  final int columns;
  final DirectorySortOption sortOption;
  final Set<String> selectedDirectoryIds;
  final bool isSelectionMode;
  final bool showFavoritesOnly;

  DirectoryPermissionRevoked copyWith({
    List<DirectoryEntity>? inaccessibleDirectories,
    List<DirectoryEntity>? accessibleDirectories,
    String? searchQuery,
    List<String>? selectedTagIds,
    int? columns,
    DirectorySortOption? sortOption,
    Set<String>? selectedDirectoryIds,
    bool? isSelectionMode,
    bool? showFavoritesOnly,
  }) {
    return DirectoryPermissionRevoked(
      inaccessibleDirectories:
          inaccessibleDirectories ?? this.inaccessibleDirectories,
      accessibleDirectories:
          accessibleDirectories ?? this.accessibleDirectories,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedTagIds: selectedTagIds ?? this.selectedTagIds,
      columns: columns ?? this.columns,
      sortOption: sortOption ?? this.sortOption,
      selectedDirectoryIds: selectedDirectoryIds ?? this.selectedDirectoryIds,
      isSelectionMode: isSelectionMode ?? this.isSelectionMode,
      showFavoritesOnly: showFavoritesOnly ?? this.showFavoritesOnly,
    );
  }
}

/// Bookmark invalid state when directories have invalid bookmarks requiring re-selection.
class DirectoryBookmarkInvalid extends DirectoryState {
  const DirectoryBookmarkInvalid({
    required this.invalidDirectories,
    required this.accessibleDirectories,
    required this.searchQuery,
    required this.selectedTagIds,
    required this.columns,
    required this.sortOption,
    required this.selectedDirectoryIds,
    required this.isSelectionMode,
    required this.showFavoritesOnly,
  });

  final List<DirectoryEntity> invalidDirectories;
  final List<DirectoryEntity> accessibleDirectories;
  final String searchQuery;
  final List<String> selectedTagIds;
  final int columns;
  final DirectorySortOption sortOption;
  final Set<String> selectedDirectoryIds;
  final bool isSelectionMode;
  final bool showFavoritesOnly;

  DirectoryBookmarkInvalid copyWith({
    List<DirectoryEntity>? invalidDirectories,
    List<DirectoryEntity>? accessibleDirectories,
    String? searchQuery,
    List<String>? selectedTagIds,
    int? columns,
    DirectorySortOption? sortOption,
    Set<String>? selectedDirectoryIds,
    bool? isSelectionMode,
    bool? showFavoritesOnly,
  }) {
    return DirectoryBookmarkInvalid(
      invalidDirectories: invalidDirectories ?? this.invalidDirectories,
      accessibleDirectories:
          accessibleDirectories ?? this.accessibleDirectories,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedTagIds: selectedTagIds ?? this.selectedTagIds,
      columns: columns ?? this.columns,
      sortOption: sortOption ?? this.sortOption,
      selectedDirectoryIds: selectedDirectoryIds ?? this.selectedDirectoryIds,
      isSelectionMode: isSelectionMode ?? this.isSelectionMode,
      showFavoritesOnly: showFavoritesOnly ?? this.showFavoritesOnly,
    );
  }
}

/// ViewModel for managing directory grid state and operations.
class DirectoryViewModel extends StateNotifier<DirectoryState> {
  DirectoryViewModel(
    this._ref,
    this._getDirectoriesUseCase,
    this._searchDirectoriesUseCase,
    this._addDirectoryUseCase,
    this._removeDirectoryUseCase,
    this._clearDirectoriesUseCase,
    this._localDirectoryDataSource,
    this._permissionService,
  ) : super(const DirectoryLoading()) {
    _currentColumns = _ref.read(gridColumnsProvider);
    _gridColumnsSubscription = _ref.listen<int>(gridColumnsProvider, (_, next) {
      _currentColumns = next;
      if (state
          case DirectoryLoaded() ||
              DirectoryPermissionRevoked() ||
              DirectoryBookmarkInvalid()) {
        _emitFilteredState();
      }
    });
    _favoritesSubscription = _ref.listen<FavoritesState>(
      favoritesViewModelProvider,
      (previous, next) {
        final favorites = switch (next) {
          FavoritesLoaded(:final directoryFavorites) => directoryFavorites,
          FavoritesEmpty() => const <String>[],
          _ => _favoriteDirectoryIds,
        };
        if (!listEquals(favorites, _favoriteDirectoryIds)) {
          _favoriteDirectoryIds = favorites;
          if (_showFavoritesOnly && _favoriteDirectoryIds.isEmpty) {
            _showFavoritesOnly = false;
            _emitFilteredState();
            return;
          }
          if (_showFavoritesOnly) {
            _emitFilteredState();
          }
        }
      },
      fireImmediately: true,
    );
    loadDirectories();
  }

  final Ref _ref;
  final GetDirectoriesUseCase _getDirectoriesUseCase;
  final SearchDirectoriesUseCase _searchDirectoriesUseCase;
  final AddDirectoryUseCase _addDirectoryUseCase;
  final RemoveDirectoryUseCase _removeDirectoryUseCase;
  final ClearDirectoriesUseCase _clearDirectoriesUseCase;
  final LocalDirectoryDataSource _localDirectoryDataSource;
  final PermissionService _permissionService;
  late final ProviderSubscription<int> _gridColumnsSubscription;
  late final ProviderSubscription<FavoritesState> _favoritesSubscription;

  List<DirectoryEntity> _cachedAccessibleDirectories = const [];
  List<DirectoryEntity> _cachedInaccessibleDirectories = const [];
  List<DirectoryEntity> _cachedInvalidDirectories = const [];

  /// Canonical status partition index: every known directory id maps to
  /// exactly one partition. The three cached lists above are materialized
  /// views of this index, never independent mirrors.
  final Map<String, DirectoryEntity> _entitiesById =
      <String, DirectoryEntity>{};
  final Map<String, _DirectoryPartition> _partitionById =
      <String, _DirectoryPartition>{};
  final Map<String, String> _fingerprintById = <String, String>{};

  /// Monotonic revision bumped whenever partitioned data changes. Projection
  /// caches key off it so selection/column-only updates retain list identity.
  int _dataRevision = 0;

  /// Guards against stale async loads overwriting newer state.
  int _loadRequestId = 0;

  /// Projection cache: immutable filtered+sorted views keyed by
  /// (dataRevision, filterSignature, sortOption).
  int _projectedDataRevision = -1;
  String _projectedFilterSignature = '';
  DirectorySortOption _projectedSortOption = DirectorySortOption.nameAscending;
  bool _hasProjectedCache = false;
  List<DirectoryEntity> _projectedAccessible = const [];
  List<DirectoryEntity> _projectedInaccessible = const [];
  List<DirectoryEntity> _projectedInvalid = const [];
  Set<String> _lastEmittedSelection = const <String>{};

  /// Counts accessibility validations for diagnostics/tests.
  int _validationCallCount = 0;
  String _currentSearchQuery = '';
  List<String> _currentSelectedTagIds = const <String>[];
  late int _currentColumns;
  DirectorySortOption _currentSortOption = DirectorySortOption.nameAscending;
  Set<String> _selectedDirectoryIds = <String>{};
  bool _isSelectionMode = false;
  List<String> _favoriteDirectoryIds = const <String>[];
  bool _showFavoritesOnly = false;

  DirectorySortOption get currentSortOption => _currentSortOption;
  Set<String> get selectedDirectoryIds =>
      Set<String>.unmodifiable(_selectedDirectoryIds);
  bool get isSelectionMode => _isSelectionMode;
  int get selectedDirectoryCount => _selectedDirectoryIds.length;
  bool get showFavoritesOnly => _showFavoritesOnly;

  /// Monotonic revision of the partitioned directory data. Screens use it to
  /// invalidate cached marquee geometry only when data actually changes.
  int get dataRevision => _dataRevision;

  /// Number of accessibility validations performed since construction.
  /// Tests use it to bound catalog/validation work for incremental updates.
  int get validationCallCount => _validationCallCount;

  /// Returns the collection of tag IDs that are common to every selected
  /// directory. When no directories are selected the list will be empty.
  List<String> commonTagIdsForSelection() {
    if (_selectedDirectoryIds.isEmpty) {
      return const <String>[];
    }

    LinkedHashSet<String>? common;

    void intersectWith(List<DirectoryEntity> directories) {
      for (final directory in directories) {
        if (!_selectedDirectoryIds.contains(directory.id)) {
          continue;
        }
        final tagSet = LinkedHashSet<String>.from(directory.tagIds);
        common = common == null
            ? tagSet
            : LinkedHashSet<String>.from(common!.where(tagSet.contains));
      }
    }

    intersectWith(_cachedAccessibleDirectories);
    intersectWith(_cachedInaccessibleDirectories);
    intersectWith(_cachedInvalidDirectories);

    return common == null
        ? const <String>[]
        : List<String>.unmodifiable(common!);
  }

  @override
  void dispose() {
    _gridColumnsSubscription.close();
    _favoritesSubscription.close();
    super.dispose();
  }

  /// Toggles the selection state for a single directory.
  void toggleDirectorySelection(String directoryId) {
    final updated = Set<String>.from(_selectedDirectoryIds);
    if (!updated.remove(directoryId)) {
      updated.add(directoryId);
    }
    _applySelectionUpdate(updated);
  }

  /// Selects a specific set of directory IDs. When [append] is true the IDs
  /// are merged with the existing selection, otherwise the selection is
  /// replaced entirely.
  void selectDirectoryRange(
    Iterable<String> directoryIds, {
    bool append = false,
  }) {
    Set<String> updated = Set<String>.from(_selectedDirectoryIds);
    if (append) {
      updated.addAll(directoryIds);
    } else {
      updated = Set<String>.from(directoryIds);
    }
    _applySelectionUpdate(updated);
  }

  /// Clears all selected directories and exits selection mode.
  void clearDirectorySelection() {
    if (_selectedDirectoryIds.isEmpty && !_isSelectionMode) {
      return;
    }
    _selectedDirectoryIds = <String>{};
    _isSelectionMode = false;
    _emitFilteredState();
  }

  /// Applies the provided [tagIds] to every selected directory. Existing tags
  /// are replaced with the provided collection.
  Future<void> applyTagsToSelection(List<String> tagIds) async {
    if (_selectedDirectoryIds.isEmpty) {
      return;
    }

    final assignTagUseCase = _ref.read(assignTagUseCaseProvider);
    final sanitizedTags = List<String>.unmodifiable(
      LinkedHashSet<String>.from(tagIds),
    );

    final result = await assignTagUseCase.setTagsForDirectories(
      _selectedDirectoryIds.toList(),
      sanitizedTags,
    );

    if (result.successfulIds.isNotEmpty) {
      final updatedIds = result.successfulIds.toSet();
      _cachedAccessibleDirectories = List<DirectoryEntity>.unmodifiable(
        _updateTagsForSelection(
          _cachedAccessibleDirectories,
          updatedIds,
          sanitizedTags,
        ),
      );
      _cachedInaccessibleDirectories = List<DirectoryEntity>.unmodifiable(
        _updateTagsForSelection(
          _cachedInaccessibleDirectories,
          updatedIds,
          sanitizedTags,
        ),
      );
      _cachedInvalidDirectories = List<DirectoryEntity>.unmodifiable(
        _updateTagsForSelection(
          _cachedInvalidDirectories,
          updatedIds,
          sanitizedTags,
        ),
      );
      for (final id in updatedIds) {
        final current = _entitiesById[id];
        if (current != null) {
          _entitiesById[id] = current.copyWith(tagIds: sanitizedTags);
        }
      }
      _dataRevision++;
    }

    if (result.hasFailures) {
      LoggingService.instance.warning(
        'Failed to update tags for directories: ${result.failureReasons}',
      );
    }

    if (!mounted) {
      return;
    }
    _emitFilteredState();
  }

  void _applySelectionUpdate(Set<String> updatedSelection) {
    final sanitized = updatedSelection..removeWhere((id) => id.isEmpty);
    _selectedDirectoryIds = sanitized;
    _isSelectionMode = _selectedDirectoryIds.isNotEmpty;
    _emitFilteredState();
  }

  void _clearSelectionInternal() {
    _selectedDirectoryIds = <String>{};
    _isSelectionMode = false;
  }

  List<DirectoryEntity> _updateTagsForSelection(
    List<DirectoryEntity> directories,
    Set<String> targetDirectoryIds,
    List<String> tagIds,
  ) {
    if (directories.isEmpty || targetDirectoryIds.isEmpty) {
      return List<DirectoryEntity>.from(directories);
    }
    return directories
        .map(
          (directory) => targetDirectoryIds.contains(directory.id)
              ? directory.copyWith(tagIds: tagIds)
              : directory,
        )
        .toList();
  }

  void _synchronizeSelectionWithCaches() {
    if (_selectedDirectoryIds.isEmpty) {
      _isSelectionMode = false;
      return;
    }

    final availableIds = <String>{
      for (final directory in _cachedAccessibleDirectories) directory.id,
      for (final directory in _cachedInaccessibleDirectories) directory.id,
      for (final directory in _cachedInvalidDirectories) directory.id,
    };

    final sanitized = _selectedDirectoryIds
        .where(availableIds.contains)
        .toSet();

    if (sanitized.length != _selectedDirectoryIds.length) {
      _selectedDirectoryIds = sanitized;
    }
    _isSelectionMode = _selectedDirectoryIds.isNotEmpty;
  }

  /// Loads all directories with full revalidation.
  ///
  /// This is the explicit full-refresh entry point used by settings and
  /// tag-cache refreshers. Incremental add/remove paths reuse validation and
  /// count information and never call this.
  Future<void> loadDirectories() async {
    final requestId = ++_loadRequestId;
    if (!mounted) {
      return;
    }
    LoggingService.instance.debug('Starting loadDirectories operation');
    state = const DirectoryLoading();
    try {
      LoggingService.instance.debug('Fetching directories from use case');
      final fetch = await Future.wait([
        _getDirectoriesUseCase(),
        _ref.read(mediaRepositoryProvider).getDirectoryMediaCounts(),
      ]);
      if (requestId != _loadRequestId || !mounted) {
        return;
      }
      final directories = fetch[0] as List<DirectoryEntity>;
      final mediaCountsByDirectory =
          fetch[1] as Map<String, DirectoryMediaCounts>;
      final directoriesWithMediaCounts = directories
          .map(
            (directory) => _applyMediaCounts(
              directory,
              mediaCountsByDirectory[directory.id],
            ),
          )
          .toList(growable: false);
      LoggingService.instance.debug(
        'Retrieved ${directoriesWithMediaCounts.length} directories from use case',
      );

      final partitioned = await _classifyAll(directoriesWithMediaCounts);
      if (requestId != _loadRequestId || !mounted) {
        return;
      }
      final accessibleDirectories = partitioned.accessible;
      final inaccessibleDirectories = partitioned.inaccessible;

      LoggingService.instance.debug(
        'Accessibility check complete: ${accessibleDirectories.length} accessible, ${inaccessibleDirectories.length} inaccessible',
      );

      if (accessibleDirectories.isEmpty && inaccessibleDirectories.isEmpty) {
        LoggingService.instance.info('Setting state to DirectoryEmpty');
        _setPartitions(
          accessible: const [],
          inaccessible: const [],
          invalid: const [],
        );
        _clearSelectionInternal();
        _resetFilters();
        if (requestId != _loadRequestId || !mounted) {
          return;
        }
        state = const DirectoryEmpty();
      } else {
        if (accessibleDirectories.isNotEmpty &&
            inaccessibleDirectories.isEmpty) {
          LoggingService.instance.info(
            'Setting state to DirectoryLoaded with ${accessibleDirectories.length} directories',
          );
          _setPartitions(
            accessible: accessibleDirectories,
            inaccessible: const [],
            invalid: const [],
          );
        } else {
          LoggingService.instance.info(
            'Setting state to DirectoryPermissionRevoked: ${accessibleDirectories.length} accessible, ${inaccessibleDirectories.length} inaccessible',
          );
          _setPartitions(
            accessible: accessibleDirectories,
            inaccessible: inaccessibleDirectories,
            invalid: const [],
          );
        }
        _clearSelectionInternal();
        _resetFilters();
        if (requestId != _loadRequestId || !mounted) {
          return;
        }
        _emitFilteredState();
      }
    } catch (e) {
      if (requestId != _loadRequestId || !mounted) {
        return;
      }
      LoggingService.instance.error('Error in loadDirectories: $e');
      if (e is BookmarkInvalidError) {
        LoggingService.instance.info(
          'Handling BookmarkInvalidError for directory ${e.directoryPath}',
        );
        // Set to bookmark invalid state
        final invalidDirectory = DirectoryEntity(
          id: e.directoryId,
          path: e.directoryPath,
          name: e.directoryPath.split('/').last,
          thumbnailPath: null,
          tagIds: const [],
          lastModified: DateTime.now(),
          bookmarkData: null,
        );
        _setPartitions(
          accessible: const [],
          inaccessible: const [],
          invalid: [invalidDirectory],
        );
        _clearSelectionInternal();
        _resetFilters();
        _emitFilteredState();
      } else {
        LoggingService.instance.error(
          'Setting state to DirectoryError: ${ErrorHandler.getErrorMessage(ErrorHandler.toAppError(e))}',
        );
        _setPartitions(
          accessible: const [],
          inaccessible: const [],
          invalid: const [],
        );
        _clearSelectionInternal();
        state = DirectoryError(
          ErrorHandler.getErrorMessage(ErrorHandler.toAppError(e)),
        );
      }
    }
  }

  /// Explicit full-refresh alias kept for settings/tag-cache refreshers.
  Future<void> revalidateAll() => loadDirectories();

  /// Searches directories by query.
  void searchDirectories(String query) {
    final previousColumns = switch (state) {
      DirectoryLoaded(columns: final columns) => columns,
      DirectoryPermissionRevoked(columns: final columns) => columns,
      DirectoryBookmarkInvalid(columns: final columns) => columns,
      _ => _currentColumns,
    };
    _currentColumns = previousColumns;
    _currentSearchQuery = query;
    if (state
        case DirectoryLoaded() ||
            DirectoryPermissionRevoked() ||
            DirectoryBookmarkInvalid()) {
      _emitFilteredState();
    }
  }

  /// Filters directories by tag IDs.
  void filterByTags(List<String> tagIds) {
    LoggingService.instance.info('filterByTags called with tagIds: $tagIds');
    LoggingService.instance.debug('Current state type: ${state.runtimeType}');

    final previousColumns = switch (state) {
      DirectoryLoaded(columns: final columns) => columns,
      DirectoryPermissionRevoked(columns: final columns) => columns,
      DirectoryBookmarkInvalid(columns: final columns) => columns,
      _ => _currentColumns,
    };
    _currentColumns = previousColumns;
    _currentSelectedTagIds = List<String>.unmodifiable(tagIds);
    LoggingService.instance.info(
      'filterByTags completed. New selectedTagIds: $tagIds',
    );
    _emitFilteredState();
  }

  /// Filters directories to show only favorites when [value] is true.
  void setShowFavoritesOnly(bool value) {
    if (_showFavoritesOnly == value) {
      return;
    }
    if (value && _favoriteDirectoryIds.isEmpty) {
      return;
    }
    _showFavoritesOnly = value;
    _emitFilteredState();
  }

  /// Replaces the status partitions atomically and bumps the data revision.
  /// The three cached lists are materialized from the canonical index so they
  /// stay disjoint and jointly exhaustive by construction.
  void _setPartitions({
    List<DirectoryEntity>? accessible,
    List<DirectoryEntity>? inaccessible,
    List<DirectoryEntity>? invalid,
  }) {
    if (accessible != null) {
      _cachedAccessibleDirectories = List<DirectoryEntity>.unmodifiable(
        accessible,
      );
    }
    if (inaccessible != null) {
      _cachedInaccessibleDirectories = List<DirectoryEntity>.unmodifiable(
        inaccessible,
      );
    }
    if (invalid != null) {
      _cachedInvalidDirectories = List<DirectoryEntity>.unmodifiable(invalid);
    }
    _entitiesById.clear();
    _partitionById.clear();
    _fingerprintById.clear();
    for (final directory in _cachedAccessibleDirectories) {
      _entitiesById[directory.id] = directory;
      _partitionById[directory.id] = _DirectoryPartition.accessible;
      _fingerprintById[directory.id] = _fingerprintOf(directory);
    }
    for (final directory in _cachedInaccessibleDirectories) {
      if (!_entitiesById.containsKey(directory.id)) {
        _entitiesById[directory.id] = directory;
        _partitionById[directory.id] = _DirectoryPartition.inaccessible;
        _fingerprintById[directory.id] = _fingerprintOf(directory);
      }
    }
    for (final directory in _cachedInvalidDirectories) {
      if (!_entitiesById.containsKey(directory.id)) {
        _entitiesById[directory.id] = directory;
        _partitionById[directory.id] = _DirectoryPartition.invalid;
        _fingerprintById[directory.id] = _fingerprintOf(directory);
      }
    }
    _dataRevision++;
  }

  void _resetFilters() {
    _currentSearchQuery = '';
    _currentSelectedTagIds = const <String>[];
    _currentColumns = _ref.read(gridColumnsProvider);
    _showFavoritesOnly = false;
  }

  String _computeFilterSignature() {
    final buffer = StringBuffer(_currentSearchQuery);
    buffer.write('|');
    buffer.write(_currentSelectedTagIds.join(','));
    buffer.write('|');
    buffer.write(_showFavoritesOnly ? '1' : '0');
    buffer.write('|');
    buffer.write(_favoriteDirectoryIds.join(','));
    return buffer.toString();
  }

  void _emitFilteredState() {
    final filterSignature = _computeFilterSignature();
    final useCachedProjection =
        _hasProjectedCache &&
        _projectedDataRevision == _dataRevision &&
        _projectedFilterSignature == filterSignature &&
        _projectedSortOption == _currentSortOption;

    late final List<DirectoryEntity> sortedAccessible;
    late final List<DirectoryEntity> sortedInaccessible;
    late final List<DirectoryEntity> sortedInvalid;
    if (useCachedProjection) {
      sortedAccessible = _projectedAccessible;
      sortedInaccessible = _projectedInaccessible;
      sortedInvalid = _projectedInvalid;
    } else {
      final filteredAccessible = _filterDirectories(
        _cachedAccessibleDirectories,
      );
      final filteredInaccessible = _filterDirectories(
        _cachedInaccessibleDirectories,
      );
      final filteredInvalid = _filterDirectories(_cachedInvalidDirectories);

      sortedAccessible = List<DirectoryEntity>.unmodifiable(
        _sortDirectories(filteredAccessible),
      );
      sortedInaccessible = List<DirectoryEntity>.unmodifiable(
        _sortDirectories(filteredInaccessible),
      );
      sortedInvalid = List<DirectoryEntity>.unmodifiable(
        _sortDirectories(filteredInvalid),
      );
      _projectedAccessible = sortedAccessible;
      _projectedInaccessible = sortedInaccessible;
      _projectedInvalid = sortedInvalid;
      _projectedDataRevision = _dataRevision;
      _projectedFilterSignature = filterSignature;
      _projectedSortOption = _currentSortOption;
      _hasProjectedCache = true;
    }

    _synchronizeSelectionWithCaches();
    final selectionSnapshot = _snapshotSelection();
    final selectionMode = selectionSnapshot.isNotEmpty && _isSelectionMode;
    _isSelectionMode = selectionMode;

    if (_cachedAccessibleDirectories.isEmpty &&
        _cachedInaccessibleDirectories.isEmpty &&
        _cachedInvalidDirectories.isEmpty) {
      _clearSelectionInternal();
      _lastEmittedSelection = const <String>{};
      state = const DirectoryEmpty();
      return;
    }

    if (_cachedInvalidDirectories.isNotEmpty) {
      state = DirectoryBookmarkInvalid(
        invalidDirectories: sortedInvalid,
        accessibleDirectories: sortedAccessible,
        searchQuery: _currentSearchQuery,
        selectedTagIds: _currentSelectedTagIds,
        columns: _currentColumns,
        sortOption: _currentSortOption,
        selectedDirectoryIds: selectionSnapshot,
        isSelectionMode: selectionMode,
        showFavoritesOnly: _showFavoritesOnly,
      );
      return;
    }

    if (_cachedInaccessibleDirectories.isNotEmpty) {
      state = DirectoryPermissionRevoked(
        inaccessibleDirectories: sortedInaccessible,
        accessibleDirectories: sortedAccessible,
        searchQuery: _currentSearchQuery,
        selectedTagIds: _currentSelectedTagIds,
        columns: _currentColumns,
        sortOption: _currentSortOption,
        selectedDirectoryIds: selectionSnapshot,
        isSelectionMode: selectionMode,
        showFavoritesOnly: _showFavoritesOnly,
      );
      return;
    }

    state = DirectoryLoaded(
      directories: sortedAccessible,
      searchQuery: _currentSearchQuery,
      selectedTagIds: _currentSelectedTagIds,
      columns: _currentColumns,
      sortOption: _currentSortOption,
      selectedDirectoryIds: selectionSnapshot,
      isSelectionMode: selectionMode,
      showFavoritesOnly: _showFavoritesOnly,
    );
  }

  /// Returns a stable selection snapshot, retaining list identity when the
  /// contents are unchanged so select()-based listeners stay quiet.
  Set<String> _snapshotSelection() {
    if (setEquals(_lastEmittedSelection, _selectedDirectoryIds)) {
      return _lastEmittedSelection;
    }
    final snapshot = Set<String>.unmodifiable(_selectedDirectoryIds);
    _lastEmittedSelection = snapshot;
    return snapshot;
  }

  String _fingerprintOf(DirectoryEntity directory) =>
      '${directory.path}|${directory.bookmarkData ?? ''}';

  /// Maximum simultaneous directory validations. Bounds the
  /// [Future.wait] fan-out so a large library never opens unbounded
  /// concurrent validation work.
  static const int validationConcurrency = 8;

  Future<_PartitionedDirectories> _classifyAll(
    List<DirectoryEntity> directories,
  ) async {
    final accessible = <DirectoryEntity>[];
    final inaccessible = <DirectoryEntity>[];
    for (
      var start = 0;
      start < directories.length;
      start += validationConcurrency
    ) {
      final end = (start + validationConcurrency).clamp(0, directories.length);
      final results = await Future.wait(
        directories.sublist(start, end).map((directory) async {
          try {
            final accessible = await _isDirectoryAccessible(directory);
            return MapEntry(directory, accessible);
          } catch (_) {
            return MapEntry(directory, false);
          }
        }),
        eagerError: false,
      );
      for (final entry in results) {
        if (entry.value) {
          accessible.add(entry.key);
        } else {
          inaccessible.add(entry.key);
        }
      }
    }
    return _PartitionedDirectories(
      accessible: accessible,
      inaccessible: inaccessible,
    );
  }

  /// Classifies [directories] reusing cached partitions for entries whose
  /// path/bookmark fingerprint is unchanged. Only new or changed paths pay
  /// for validation; per-path failures fall back to inaccessible.
  Future<_PartitionedDirectories> _classifyIncremental(
    List<DirectoryEntity> directories,
  ) async {
    final accessible = <DirectoryEntity>[];
    final inaccessible = <DirectoryEntity>[];
    final toValidate = <DirectoryEntity>[];
    final reuseDecision = <String, bool>{};
    for (final directory in directories) {
      final previous = _fingerprintById[directory.id];
      if (previous != null &&
          previous == _fingerprintOf(directory) &&
          _partitionById.containsKey(directory.id)) {
        final wasAccessible =
            _partitionById[directory.id] == _DirectoryPartition.accessible;
        reuseDecision[directory.id] = wasAccessible;
      } else {
        toValidate.add(directory);
      }
    }
    final validated = <String, bool>{};
    if (toValidate.isNotEmpty) {
      for (
        var start = 0;
        start < toValidate.length;
        start += validationConcurrency
      ) {
        final end = (start + validationConcurrency).clamp(0, toValidate.length);
        final results = await Future.wait(
          toValidate.sublist(start, end).map((directory) async {
            try {
              return MapEntry(
                directory.id,
                await _isDirectoryAccessible(directory),
              );
            } catch (_) {
              return MapEntry(directory.id, false);
            }
          }),
          eagerError: false,
        );
        for (final entry in results) {
          validated[entry.key] = entry.value;
        }
      }
    }
    for (final directory in directories) {
      final reused = reuseDecision[directory.id];
      final isAccessible = reused ?? validated[directory.id] ?? false;
      if (isAccessible) {
        accessible.add(directory);
      } else {
        inaccessible.add(directory);
      }
    }
    return _PartitionedDirectories(
      accessible: accessible,
      inaccessible: inaccessible,
    );
  }

  /// Incremental catalog refresh after add/recover mutations.
  Future<void> _refreshAfterMutationIncremental() async {
    final requestId = ++_loadRequestId;
    if (!mounted) {
      return;
    }
    final previousCountsById = <String, DirectoryMediaCounts>{
      for (final directory in _entitiesById.values)
        directory.id: directory.mediaCounts,
    };
    final directories = await _getDirectoriesUseCase();
    if (requestId != _loadRequestId || !mounted) {
      return;
    }
    final mediaCountsByDirectory = await _ref
        .read(mediaRepositoryProvider)
        .getDirectoryMediaCounts();
    if (requestId != _loadRequestId || !mounted) {
      return;
    }
    final withCounts = directories
        .map((directory) {
          final fresh = mediaCountsByDirectory[directory.id];
          final previous = previousCountsById[directory.id];
          if (fresh == null) {
            if (previous != null) {
              return directory.copyWith(mediaCounts: previous);
            }
            return directory;
          }
          if (previous != null &&
              previous.totalMediaCount == fresh.totalMediaCount &&
              previous.taggedMediaCount == fresh.taggedMediaCount) {
            // Reuse the previous entity instance when counts are unchanged so
            // unchanged rows retain identity downstream.
            final prior = _entitiesById[directory.id];
            if (prior != null &&
                _fingerprintOf(prior) == _fingerprintOf(directory) &&
                listEquals(prior.tagIds, directory.tagIds) &&
                prior.name == directory.name &&
                prior.thumbnailPath == directory.thumbnailPath &&
                prior.lastModified == directory.lastModified) {
              return prior;
            }
          }
          return _applyMediaCounts(directory, fresh);
        })
        .toList(growable: false);

    final partitioned = await _classifyIncremental(withCounts);
    if (requestId != _loadRequestId || !mounted) {
      return;
    }
    final freshIds = <String>{for (final directory in withCounts) directory.id};
    final retainedInvalid = _cachedInvalidDirectories.isEmpty
        ? const <DirectoryEntity>[]
        : _cachedInvalidDirectories
              .where((directory) => !freshIds.contains(directory.id))
              .toList(growable: false);
    _setPartitions(
      accessible: partitioned.accessible,
      inaccessible: partitioned.inaccessible,
      invalid: retainedInvalid,
    );
    _emitFilteredState();
  }

  /// Removes [id] from every status partition locally without a catalog reload.
  ///
  /// Returns true when an entry was actually removed. Unknown ids leave the
  /// data revision untouched so projections retain list identity.
  bool _removeFromCachesLocal(String id) {
    if (!_entitiesById.containsKey(id)) {
      _selectedDirectoryIds.remove(id);
      _isSelectionMode = _selectedDirectoryIds.isNotEmpty;
      return false;
    }
    _cachedAccessibleDirectories = List<DirectoryEntity>.unmodifiable(
      _cachedAccessibleDirectories.where((d) => d.id != id).toList(),
    );
    _cachedInaccessibleDirectories = List<DirectoryEntity>.unmodifiable(
      _cachedInaccessibleDirectories.where((d) => d.id != id).toList(),
    );
    _cachedInvalidDirectories = List<DirectoryEntity>.unmodifiable(
      _cachedInvalidDirectories.where((d) => d.id != id).toList(),
    );
    _entitiesById.remove(id);
    _partitionById.remove(id);
    _fingerprintById.remove(id);
    _dataRevision++;
    _selectedDirectoryIds.remove(id);
    _isSelectionMode = _selectedDirectoryIds.isNotEmpty;
    return true;
  }

  List<DirectoryEntity> _applySearchIfNeeded(
    List<DirectoryEntity> directories,
    String searchQuery,
  ) {
    if (searchQuery.isEmpty) {
      return directories;
    }
    return _searchDirectoriesUseCase(directories, searchQuery);
  }

  List<DirectoryEntity> _filterDirectories(List<DirectoryEntity> directories) {
    final tagged = _filterDirectoriesByTags(
      directories,
      _currentSelectedTagIds,
    );
    final favoritesFiltered = _filterDirectoriesByFavorites(tagged);
    return _applySearchIfNeeded(favoritesFiltered, _currentSearchQuery);
  }

  List<DirectoryEntity> _filterDirectoriesByFavorites(
    List<DirectoryEntity> directories,
  ) {
    if (!_showFavoritesOnly) {
      return directories;
    }
    if (_favoriteDirectoryIds.isEmpty) {
      return const <DirectoryEntity>[];
    }
    final favoritesSet = _favoriteDirectoryIds.toSet();
    return directories
        .where((directory) => favoritesSet.contains(directory.id))
        .toList(growable: false);
  }

  /// Sets the number of columns for the grid.
  void setColumns(int columns) {
    final clampedColumns = columns.clamp(2, 12);
    _ref.read(gridColumnsProvider.notifier).setColumns(clampedColumns);
  }

  /// Adds a new directory.
  /// [silent] if true, skips recovery dialogs for bookmark failures (used for drag-and-drop).
  Future<void> addDirectory(String path, {bool silent = false}) async {
    final result = await addDirectories(<DirectoryAccessGrant>[
      DirectoryAccessGrant(path: path),
    ], silent: silent);
    if (!mounted) {
      return;
    }
    final failureReasons = result.failureReasonsByPath.values;
    if (failureReasons.isNotEmpty) {
      state = DirectoryError(failureReasons.first);
    }
  }

  /// Adds each unique non-empty path and reloads the grid once.
  ///
  /// Successful additions are retained when another path fails. The returned
  /// result contains a user-facing failure reason for every rejected path.
  Future<DirectoryAddBatchResult> addDirectories(
    Iterable<DirectoryAccessGrant> grants, {
    bool silent = false,
  }) async {
    final uniqueGrantsByPath = <String, DirectoryAccessGrant>{};
    for (final grant in grants) {
      if (grant.path.isNotEmpty) {
        uniqueGrantsByPath[grant.path] = grant;
      }
    }
    if (uniqueGrantsByPath.isEmpty) {
      return (
        successfulPaths: const <String>[],
        failureReasonsByPath: const <String, String>{},
      );
    }

    final successfulPaths = <String>[];
    final failureReasonsByPath = <String, String>{};

    for (final grant in uniqueGrantsByPath.values) {
      try {
        await _addDirectoryUseCase(
          grant.path,
          bookmarkData: grant.bookmarkData,
          silent: silent,
        );
        successfulPaths.add(grant.path);
      } catch (error) {
        failureReasonsByPath[grant.path] = ErrorHandler.getErrorMessage(
          ErrorHandler.toAppError(error),
        );
      }
    }

    if (successfulPaths.isNotEmpty) {
      await _refreshAfterMutationIncremental();
    } else if (_hasProjectedCache) {
      _emitFilteredState();
    } else {
      await loadDirectories();
    }

    return (
      successfulPaths: List<String>.unmodifiable(successfulPaths),
      failureReasonsByPath: Map<String, String>.unmodifiable(
        failureReasonsByPath,
      ),
    );
  }

  /// Removes a directory with a local incremental patch (no catalog reload).
  Future<void> removeDirectory(String id) async {
    try {
      await _removeDirectoryUseCase(id);
      if (!mounted) {
        return;
      }
      _removeFromCachesLocal(id);
      _emitFilteredState();
    } catch (e) {
      if (!mounted) {
        return;
      }
      state = DirectoryError(e.toString());
    }
  }

  /// Recovers directory access by prompting the user to re-select it.
  ///
  /// After the access record is updated, only the recovered path is
  /// revalidated; unchanged directories reuse their cached partition and
  /// counts.
  Future<void> recoverDirectoryBookmark(
    String directoryId,
    String directoryPath,
  ) async {
    try {
      final recoveryResult = await _permissionService.recoverDirectoryAccess(
        directoryPath,
      );
      if (recoveryResult != null) {
        final recoveredPath = recoveryResult.directoryPath;
        final recoveredName = recoveredPath
            .split('/')
            .lastWhere(
              (element) => element.isNotEmpty,
              orElse: () => recoveredPath,
            );
        await _ref.read(updateDirectoryAccessUseCaseProvider)(
          directoryId: directoryId,
          newPath: recoveredPath,
          newName: recoveredName,
          bookmarkData: recoveryResult.bookmarkData,
        );
        await _refreshAfterMutationIncremental();
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      state = DirectoryError(
        'Failed to recover directory access: ${ErrorHandler.getErrorMessage(ErrorHandler.toAppError(e))}',
      );
    }
  }

  /// Clears all directory cache and stored data with a local patch.
  Future<void> clearDirectories() async {
    LoggingService.instance.info('Starting directory cache clear operation');
    try {
      LoggingService.instance.debug('Calling clear directories use case');
      await _clearDirectoriesUseCase();
      if (!mounted) {
        return;
      }
      LoggingService.instance.debug(
        'Clear directories use case completed, patching local state',
      );
      _setPartitions(
        accessible: const [],
        inaccessible: const [],
        invalid: const [],
      );
      _clearSelectionInternal();
      _lastEmittedSelection = const <String>{};
      state = const DirectoryEmpty();
      LoggingService.instance.info(
        'Directory cache clear operation completed successfully',
      );
    } catch (e) {
      LoggingService.instance.error('Failed to clear directory cache: $e');
      if (!mounted) {
        return;
      }
      state = DirectoryError(
        'Failed to clear directory cache: ${ErrorHandler.getErrorMessage(ErrorHandler.toAppError(e))}',
      );
    }
  }

  /// Helper method to filter directories by tags.
  List<DirectoryEntity> _filterDirectoriesByTags(
    List<DirectoryEntity> directories,
    List<String> tagIds,
  ) {
    LoggingService.instance.debug(
      '_filterDirectoriesByTags called with ${directories.length} directories and tagIds: $tagIds',
    );

    if (tagIds.isEmpty) {
      LoggingService.instance.debug(
        'tagIds is empty, returning all ${directories.length} directories (no filtering)',
      );
      return directories;
    }

    LoggingService.instance.debug('Filtering directories by tags...');
    final filtered = directories
        .where((dir) => dir.tagIds.any((tagId) => tagIds.contains(tagId)))
        .toList();

    LoggingService.instance.debug(
      'Filtering result: ${filtered.length} directories match out of ${directories.length}',
    );
    LoggingService.instance.debug('Directories that passed filter:');
    for (final dir in filtered) {
      LoggingService.instance.debug(
        '  ${dir.name}: tagIds=${dir.tagIds}, matched tagIds=${tagIds.where((tagId) => dir.tagIds.contains(tagId)).toList()}',
      );
    }

    LoggingService.instance.debug('Directories that were filtered out:');
    final filteredOut = directories
        .where((dir) => !dir.tagIds.any((tagId) => tagIds.contains(tagId)))
        .toList();
    for (final dir in filteredOut) {
      LoggingService.instance.debug(
        '  ${dir.name}: tagIds=${dir.tagIds}, no match with selected tagIds=$tagIds',
      );
    }

    return filtered;
  }

  /// Helper method to check if a directory is accessible.
  Future<bool> _isDirectoryAccessible(DirectoryEntity directory) async {
    _validationCallCount++;
    try {
      LoggingService.instance.debug('Validating directory: ${directory.path}');
      final result = await _localDirectoryDataSource.validateDirectory(
        directory,
      );
      LoggingService.instance.debug(
        'Directory validation result for ${directory.path}: $result',
      );
      return result;
    } catch (e) {
      LoggingService.instance.error(
        'Error validating directory ${directory.path}: $e',
      );
      rethrow;
    }
  }

  /// Updates the sort option and reapplies sorting to the current state.
  void changeSortOption(DirectorySortOption option) {
    if (_currentSortOption == option) {
      return;
    }
    _currentSortOption = option;
    _emitFilteredState();
  }

  List<DirectoryEntity> _sortDirectories(List<DirectoryEntity> directories) {
    final sorted = List<DirectoryEntity>.from(directories);
    switch (_currentSortOption) {
      case DirectorySortOption.nameAscending:
        sorted.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        break;
      case DirectorySortOption.nameDescending:
        sorted.sort(
          (a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()),
        );
        break;
      case DirectorySortOption.lastModifiedDescending:
        sorted.sort((a, b) => b.lastModified.compareTo(a.lastModified));
        break;
      case DirectorySortOption.lastModifiedAscending:
        sorted.sort((a, b) => a.lastModified.compareTo(b.lastModified));
        break;
      case DirectorySortOption.taggedPercentageAscending:
        sorted.sort(
          (a, b) => _compareByTaggedPercentage(a, b, descending: false),
        );
        break;
      case DirectorySortOption.taggedPercentageDescending:
        sorted.sort(
          (a, b) => _compareByTaggedPercentage(a, b, descending: true),
        );
        break;
    }
    return sorted;
  }

  int _compareByTaggedPercentage(
    DirectoryEntity a,
    DirectoryEntity b, {
    required bool descending,
  }) {
    final percentageComparison = _orderedComparison(
      _taggedPercentage(a),
      _taggedPercentage(b),
      descending: descending,
    );
    if (percentageComparison != 0) {
      return percentageComparison;
    }

    final taggedCountComparison = _orderedComparison(
      a.mediaCounts.taggedMediaCount,
      b.mediaCounts.taggedMediaCount,
      descending: descending,
    );
    if (taggedCountComparison != 0) {
      return taggedCountComparison;
    }

    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  /// Returns a safe tagged ratio for sorting.
  ///
  /// Directories with `0 / 0` media counts are treated as `0%` tagged so the
  /// sort stays deterministic without producing NaN or infinity values.
  double _taggedPercentage(DirectoryEntity directory) {
    final totalMediaCount = directory.mediaCounts.totalMediaCount;
    if (totalMediaCount == 0) {
      return 0;
    }

    return directory.mediaCounts.taggedMediaCount / totalMediaCount;
  }

  int _orderedComparison(num left, num right, {required bool descending}) {
    return descending ? right.compareTo(left) : left.compareTo(right);
  }

  DirectoryEntity _applyMediaCounts(
    DirectoryEntity directory,
    DirectoryMediaCounts? mediaCounts,
  ) {
    return directory.copyWith(
      mediaCounts: mediaCounts ?? const DirectoryMediaCounts(),
    );
  }
}

/// Status partition for a known directory id.
enum _DirectoryPartition { accessible, inaccessible, invalid }

/// Result of partitioning validated directories.
class _PartitionedDirectories {
  const _PartitionedDirectories({
    required this.accessible,
    required this.inaccessible,
  });

  final List<DirectoryEntity> accessible;
  final List<DirectoryEntity> inaccessible;
}

/// Provider for DirectoryViewModel with auto-dispose.
final directoryViewModelProvider =
    StateNotifierProvider.autoDispose<DirectoryViewModel, DirectoryState>(
      (ref) => DirectoryViewModel(
        ref,
        ref.watch(getDirectoriesUseCaseProvider),
        ref.watch(searchDirectoriesUseCaseProvider),
        ref.watch(addDirectoryUseCaseProvider),
        ref.watch(removeDirectoryUseCaseProvider),
        ref.watch(clearDirectoriesUseCaseProvider),
        ref.watch(localDirectoryDataSourceProvider),
        ref.watch(permissionServiceProvider),
      ),
    );

Set<String> _extractDirectorySelection(DirectoryState state) => switch (state) {
  DirectoryLoaded(selectedDirectoryIds: final ids) => ids,
  DirectoryPermissionRevoked(selectedDirectoryIds: final ids) => ids,
  DirectoryBookmarkInvalid(selectedDirectoryIds: final ids) => ids,
  _ => const <String>{},
};

bool _extractDirectorySelectionMode(DirectoryState state) => switch (state) {
  DirectoryLoaded(isSelectionMode: final mode) => mode,
  DirectoryPermissionRevoked(isSelectionMode: final mode) => mode,
  DirectoryBookmarkInvalid(isSelectionMode: final mode) => mode,
  _ => false,
};

/// Provider exposing the current set of selected directory IDs.
///
/// Uses `select` so tag/favorite/count updates that leave the selection
/// untouched do not rebuild selection listeners.
final selectedDirectoryIdsProvider = Provider.autoDispose<Set<String>>((ref) {
  return ref.watch(
    directoryViewModelProvider.select(_extractDirectorySelection),
  );
});

/// Provider exposing whether selection mode is currently enabled for directories.
final directorySelectionModeProvider = Provider.autoDispose<bool>((ref) {
  return ref.watch(
    directoryViewModelProvider.select(_extractDirectorySelectionMode),
  );
});

/// Provider exposing the current directory selection count.
final selectedDirectoryCountProvider = Provider.autoDispose<int>((ref) {
  return ref.watch(
    directoryViewModelProvider.select(
      (state) => _extractDirectorySelection(state).length,
    ),
  );
});

/// Narrow slice of the directory state for the grid body.
///
/// Records compare by value, so selection/column-only emissions retain list
/// identity and skip grid rebuilds until data, filter, or sort changes.
typedef DirectoryGridSlice = ({
  List<DirectoryEntity> accessible,
  List<DirectoryEntity> inaccessible,
  List<DirectoryEntity> invalid,
  int columns,
  String kind,
});

/// Provider exposing the grid body slice via `select`.
final directoryGridSliceProvider = Provider.autoDispose<DirectoryGridSlice>((
  ref,
) {
  return ref.watch(
    directoryViewModelProvider.select(
      (state) => switch (state) {
        DirectoryLoaded(:final directories, :final columns) => (
          accessible: directories,
          inaccessible: const <DirectoryEntity>[],
          invalid: const <DirectoryEntity>[],
          columns: columns,
          kind: 'loaded',
        ),
        DirectoryPermissionRevoked(
          :final accessibleDirectories,
          :final inaccessibleDirectories,
          :final columns,
        ) =>
          (
            accessible: accessibleDirectories,
            inaccessible: inaccessibleDirectories,
            invalid: const <DirectoryEntity>[],
            columns: columns,
            kind: 'revoked',
          ),
        DirectoryBookmarkInvalid(
          :final accessibleDirectories,
          :final invalidDirectories,
          :final columns,
        ) =>
          (
            accessible: accessibleDirectories,
            inaccessible: const <DirectoryEntity>[],
            invalid: invalidDirectories,
            columns: columns,
            kind: 'invalid',
          ),
        DirectoryLoading() => (
          accessible: const <DirectoryEntity>[],
          inaccessible: const <DirectoryEntity>[],
          invalid: const <DirectoryEntity>[],
          columns: 0,
          kind: 'loading',
        ),
        DirectoryError() => (
          accessible: const <DirectoryEntity>[],
          inaccessible: const <DirectoryEntity>[],
          invalid: const <DirectoryEntity>[],
          columns: 0,
          kind: 'error',
        ),
        DirectoryEmpty() => (
          accessible: const <DirectoryEntity>[],
          inaccessible: const <DirectoryEntity>[],
          invalid: const <DirectoryEntity>[],
          columns: 0,
          kind: 'empty',
        ),
      },
    ),
  );
});
