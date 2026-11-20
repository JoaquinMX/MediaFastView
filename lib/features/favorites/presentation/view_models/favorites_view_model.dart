import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/logging_service.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../domain/entities/favorite_entity.dart';
import '../../domain/entities/favorite_item_type.dart';
import '../../domain/repositories/favorites_repository.dart';
import '../../domain/use_cases/favorite_media_use_case.dart';

/// Sealed class representing the state of favorites.
sealed class FavoritesState {
  const FavoritesState();
}

/// Initial state before any favorites have been loaded.
class FavoritesInitial extends FavoritesState {
  const FavoritesInitial();
}

/// Loading state when favorites are being fetched.
class FavoritesLoading extends FavoritesState {
  const FavoritesLoading();
}

/// Loaded state with favorites data.
class FavoritesLoaded extends FavoritesState {
  const FavoritesLoaded({
    required this.favorites,
    required this.media,
    required this.directoryFavorites,
  });

  final List<String> favorites;
  final List<MediaEntity> media;
  final List<String> directoryFavorites;

  FavoritesLoaded copyWith({
    List<String>? favorites,
    List<MediaEntity>? media,
    List<String>? directoryFavorites,
  }) {
    return FavoritesLoaded(
      favorites: favorites ?? this.favorites,
      media: media ?? this.media,
      directoryFavorites: directoryFavorites ?? this.directoryFavorites,
    );
  }
}

/// Error state when an operation fails.
class FavoritesError extends FavoritesState {
  const FavoritesError(this.message);

  final String message;
}

/// Empty state when no favorites are available.
class FavoritesEmpty extends FavoritesState {
  const FavoritesEmpty();
}

/// ViewModel for managing favorites state and operations.
///
/// Batch toggles take a single typed ID snapshot per batch and decide from
/// set membership. Conflicting mutations are serialized through a chain so
/// a later toggle always snapshots after the earlier one commits, and a
/// generation counter invalidates in-flight loads whose reads predate a
/// commit, so stale snapshots never decide later toggles nor overwrite
/// fresher state.
class FavoritesViewModel extends StateNotifier<FavoritesState> {
  FavoritesViewModel(
    this._favoritesRepository,
    this._favoriteMediaUseCase, {
    void Function(Set<String> pendingItemIds)? onPendingIdsChanged,
  }) : _onPendingIdsChanged = onPendingIdsChanged,
       super(const FavoritesInitial());

  final FavoritesRepository _favoritesRepository;
  final FavoriteMediaUseCase _favoriteMediaUseCase;
  final void Function(Set<String> pendingItemIds)? _onPendingIdsChanged;

  bool _hasLoadedFavorites = false;

  /// Tracks whether an initial load has completed.
  bool get hasLoadedFavorites => _hasLoadedFavorites;

  /// Epoch bumped by every load start and every committed mutation.
  ///
  /// Loads capture the epoch when they start and publish only when it is
  /// still current, so a load whose reads predate a newer mutation or load
  /// is dropped instead of overwriting fresher state.
  int _generation = 0;

  /// Serializes conflicting mutations so snapshots are never stale.
  Future<void> _mutationChain = Future<void>.value();

  bool _loadInProgress = false;
  bool _refreshRequested = false;
  Future<void>? _currentLoad;

  /// Item ids with a mutation currently in flight.
  final Set<String> _pendingIds = <String>{};

  /// Loads favorites and their corresponding media.
  ///
  /// The media and directory id lists are fetched concurrently. When loaded
  /// content is already visible the refresh runs silently (no loading flash
  /// and no content loss); a refresh that fails while content is visible
  /// retains that content. Overlapping loads coalesce: a second caller
  /// joins the in-flight load and triggers one rerun instead of racing it.
  Future<void> loadFavorites() {
    if (_loadInProgress) {
      _refreshRequested = true;
      return _currentLoad ?? Future<void>.value();
    }
    return _startLoad(background: state is FavoritesLoaded);
  }

  /// Toggles favorite status for a media item.
  Future<void> toggleFavorite(MediaEntity media) async {
    await toggleFavoritesForMedia(<MediaEntity>[media]);
  }

  /// Toggles favorites for a collection of media items.
  ///
  /// Takes one typed ID snapshot for the whole batch. A selection where
  /// every item is already a favorite removes all of them; otherwise the
  /// missing items are added. Duplicate selections are processed once.
  Future<FavoritesBatchResult> toggleFavoritesForMedia(
    List<MediaEntity> mediaItems,
  ) {
    if (mediaItems.isEmpty) {
      return Future.value(const FavoritesBatchResult.empty());
    }
    final seen = <String>{};
    final uniqueItems = <MediaEntity>[];
    for (final item in mediaItems) {
      if (seen.add(item.id)) {
        uniqueItems.add(item);
      }
    }
    return _serialize(() => _toggleMediaBatch(uniqueItems));
  }

  /// Toggles favorites for directory entities.
  ///
  /// Takes one typed ID snapshot for the whole batch and inverts each
  /// selected directory independently. Duplicate selections are processed
  /// once.
  Future<FavoritesBatchResult> toggleFavoritesForDirectories(
    List<DirectoryEntity> directories,
  ) {
    if (directories.isEmpty) {
      return Future.value(const FavoritesBatchResult.empty());
    }
    final seen = <String>{};
    final uniqueDirectories = <DirectoryEntity>[];
    for (final directory in directories) {
      if (seen.add(directory.id)) {
        uniqueDirectories.add(directory);
      }
    }
    return _serialize(() => _toggleDirectoryBatch(uniqueDirectories));
  }

  /// Checks if a media item is favorited.
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async {
    try {
      return await _favoritesRepository.isFavorite(itemId, type: type);
    } catch (e) {
      // A broken store must not silently present items as not-favorited;
      // log the library-relative id so the read failure stays diagnosable.
      LoggingService.instance.warning(
        'Failed to check favorite status for $itemId: $e',
      );
      return false;
    }
  }

  /// Checks the in-memory state for a favorite.
  bool isFavoriteInState(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) {
    final currentState = state;
    if (currentState is FavoritesLoaded) {
      return switch (type) {
        FavoriteItemType.media => currentState.favorites.contains(itemId),
        FavoriteItemType.directory => currentState.directoryFavorites.contains(
          itemId,
        ),
      };
    }
    return false;
  }

  /// Clears all favorites.
  Future<void> clearAllFavorites() {
    return _serialize(() async {
      _generation++;
      try {
        // Typed id reads only: no hydrated FavoriteEntity fetch. Both lists
        // are fetched concurrently, unioned, and removed in one typeless
        // batch.
        final results = await Future.wait(<Future<List<String>>>[
          _favoritesRepository.getFavoriteMediaIds(),
          _favoritesRepository.getFavoriteDirectoryIds(),
        ]);
        final ids = <String>{...results[0], ...results[1]};
        if (ids.isEmpty) {
          if (mounted) {
            state = const FavoritesEmpty();
          }
          return;
        }

        _trackPending(ids, true);
        try {
          await _favoritesRepository.removeFavorites(ids.toList());
          // Invalidate loads that read before this commit.
          _generation++;
          if (!mounted) {
            return;
          }
          state = const FavoritesEmpty();
        } finally {
          _trackPending(ids, false);
        }
      } catch (e) {
        LoggingService.instance.error('Failed to clear favorites: $e');
        if (mounted) {
          // State keeps a stable prefix; raw detail stays in the log above.
          state = const FavoritesError('Failed to clear favorites.');
        }
      }
    });
  }

  Future<T> _serialize<T>(Future<T> Function() task) {
    final next = _mutationChain.then((_) => task());
    _mutationChain = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<FavoritesBatchResult> _toggleMediaBatch(
    List<MediaEntity> items,
  ) async {
    final selectedIds = <String>{for (final item in items) item.id};
    _trackPending(selectedIds, true);
    try {
      var snapshot = await _snapshotMediaIds();
      if (!mounted) {
        return const FavoritesBatchResult.empty();
      }
      if (!_isCurrentEpoch(snapshot.$2)) {
        // A concurrent load started while the snapshot was in flight; take
        // a fresh snapshot so a stale membership set never decides this
        // toggle.
        snapshot = await _snapshotMediaIds();
        if (!mounted || !_isCurrentEpoch(snapshot.$2)) {
          return const FavoritesBatchResult.empty();
        }
      }
      final membership = snapshot.$1;
      final mediaById = <String, MediaEntity>{
        for (final item in items) item.id: item,
      };

      final additions = <FavoriteEntity>[];
      final removals = <String>[];
      if (items.every((item) => membership.contains(item.id))) {
        removals.addAll(selectedIds);
      } else {
        for (final item in items) {
          if (!membership.contains(item.id)) {
            additions.add(
              FavoriteEntity(
                itemId: item.id,
                itemType: FavoriteItemType.media,
                addedAt: DateTime.now(),
                metadata: {
                  'name': item.name,
                  'path': item.path,
                  'type': item.type.name,
                },
              ),
            );
          }
        }
      }

      if (additions.isNotEmpty) {
        await _favoritesRepository.addFavorites(additions);
        await _favoriteMediaUseCase.persistMediaBatch(<MediaEntity>[
          for (final addition in additions) mediaById[addition.itemId]!,
        ]);
      }
      if (removals.isNotEmpty) {
        await _favoritesRepository.removeFavorites(removals);
      }

      // Invalidate loads that read before this commit.
      _generation++;
      final committed = FavoritesBatchResult(
        added: additions.length,
        removed: removals.length,
      );
      if (!mounted) {
        return committed;
      }

      _applyMediaCommit(
        additions: additions,
        removals: removals,
        mediaById: mediaById,
      );
      // Reconcile in the background: the committed outcome above is final,
      // so user-visible feedback must never wait on unbounded resolution.
      // Awaiting the reload wedged the toggle (no heart flip, no SnackBar,
      // quiet console) whenever a load was slow or stuck, whatever the
      // stall source: the toggle joined the in-flight load (see the
      // `_startLoad` coalescing above).
      final background = state is FavoritesLoaded;
      unawaited(_refreshAfterCommit(background));

      return committed;
    } catch (e) {
      LoggingService.instance.error('Favorites batch toggle failed: $e');
      if (mounted) {
        // State keeps a stable message; raw detail stays in the log above.
        state = const FavoritesError('Favorites update failed.');
      }
      return const FavoritesBatchResult.empty();
    } finally {
      _trackPending(selectedIds, false);
    }
  }

  Future<FavoritesBatchResult> _toggleDirectoryBatch(
    List<DirectoryEntity> directories,
  ) async {
    final selectedIds = <String>{
      for (final directory in directories) directory.id,
    };
    _trackPending(selectedIds, true);
    try {
      var snapshot = await _snapshotDirectoryIds();
      if (!mounted) {
        return const FavoritesBatchResult.empty();
      }
      if (!_isCurrentEpoch(snapshot.$2)) {
        snapshot = await _snapshotDirectoryIds();
        if (!mounted || !_isCurrentEpoch(snapshot.$2)) {
          return const FavoritesBatchResult.empty();
        }
      }
      final membership = snapshot.$1;

      final additions = <FavoriteEntity>[];
      final removals = <String>[];
      for (final directory in directories) {
        if (membership.contains(directory.id)) {
          removals.add(directory.id);
        } else {
          additions.add(
            FavoriteEntity(
              itemId: directory.id,
              itemType: FavoriteItemType.directory,
              addedAt: DateTime.now(),
              metadata: {'name': directory.name, 'path': directory.path},
            ),
          );
        }
      }

      if (additions.isNotEmpty) {
        await _favoritesRepository.addFavorites(additions);
      }
      if (removals.isNotEmpty) {
        await _favoritesRepository.removeFavorites(removals);
      }

      _generation++;
      final committed = FavoritesBatchResult(
        added: additions.length,
        removed: removals.length,
      );
      if (!mounted) {
        return committed;
      }

      _applyDirectoryCommit(additions: additions, removals: removals);
      // Same background-reconciliation contract as [_toggleMediaBatch]:
      // the committed outcome is final; never gate it on the reload.
      final background = state is FavoritesLoaded;
      unawaited(_refreshAfterCommit(background));

      return committed;
    } catch (e) {
      LoggingService.instance.error('Favorites batch toggle failed: $e');
      if (mounted) {
        // State keeps a stable message; raw detail stays in the log above.
        state = const FavoritesError('Favorites update failed.');
      }
      return const FavoritesBatchResult.empty();
    } finally {
      _trackPending(selectedIds, false);
    }
  }

  /// Best-effort post-commit refresh shared by the toggle batches.
  ///
  /// Never awaited by toggles: the commit result is already final, and
  /// awaiting unbounded resolution wedged user feedback with zero logging.
  /// Failures log loudly instead of failing silently.
  Future<void> _refreshAfterCommit(bool background) async {
    if (!mounted) {
      // A refresh that never runs (disposed view model) leaves no trace by
      // design; log it so a missing refresh stays distinguishable from a
      // hung one in device logs.
      LoggingService.instance.debug(
        'Background favorites refresh skipped: view model disposed.',
      );
      return;
    }
    try {
      await _startLoad(background: background);
    } catch (error, stackTrace) {
      LoggingService.instance.error(
        'Background favorites refresh failed: $error',
      );
      LoggingService.instance.debug(
        'Background refresh stack trace: $stackTrace',
      );
    }
  }

  /// Single typed snapshot of media membership plus the epoch it was taken at.
  Future<(Set<String>, int)> _snapshotMediaIds() async {
    final epoch = ++_generation;
    final ids = await _favoritesRepository.getFavoriteMediaIds();
    return (Set<String>.of(ids), epoch);
  }

  /// Single typed snapshot of directory membership plus the epoch it was taken at.
  Future<(Set<String>, int)> _snapshotDirectoryIds() async {
    final epoch = ++_generation;
    final ids = await _favoritesRepository.getFavoriteDirectoryIds();
    return (Set<String>.of(ids), epoch);
  }

  bool _isCurrentEpoch(int epoch) => epoch == _generation;

  /// Applies a committed media toggle to the visible state so the committed
  /// membership is retained while the background refresh reconciles.
  void _applyMediaCommit({
    required List<FavoriteEntity> additions,
    required List<String> removals,
    required Map<String, MediaEntity> mediaById,
  }) {
    final current = state;
    if (current is FavoritesEmpty) {
      // Empty authoritatively means zero favorites of either type, so an
      // add batch publishes its exact result instead of leaving selectors
      // stale until the background refresh lands. (A removal-only batch
      // from Empty is a no-op the refresh confirms.)
      if (additions.isEmpty) {
        return;
      }
      state = FavoritesLoaded(
        favorites: [for (final addition in additions) addition.itemId],
        media: [for (final addition in additions) mediaById[addition.itemId]!],
        directoryFavorites: const <String>[],
      );
      return;
    }
    if (current is! FavoritesLoaded) {
      return;
    }
    if (additions.isEmpty && removals.isEmpty) {
      return;
    }
    final removalSet = removals.toSet();
    final nextFavorites = <String>[
      for (final id in current.favorites)
        if (!removalSet.contains(id)) id,
      for (final addition in additions) addition.itemId,
    ];
    final nextMedia = <MediaEntity>[
      for (final media in current.media)
        if (!removalSet.contains(media.id)) media,
      for (final addition in additions) mediaById[addition.itemId]!,
    ];
    state = FavoritesLoaded(
      favorites: nextFavorites,
      media: nextMedia,
      directoryFavorites: current.directoryFavorites,
    );
  }

  /// Applies a committed directory toggle to the visible state. An add
  /// batch from [FavoritesEmpty] publishes its exact result (Empty means
  /// zero of either type); anything else outside [FavoritesLoaded] waits
  /// for the background refresh.
  void _applyDirectoryCommit({
    required List<FavoriteEntity> additions,
    required List<String> removals,
  }) {
    final current = state;
    if (current is FavoritesEmpty) {
      if (additions.isEmpty) {
        return;
      }
      state = FavoritesLoaded(
        favorites: const <String>[],
        media: const <MediaEntity>[],
        directoryFavorites: [
          for (final addition in additions) addition.itemId,
        ],
      );
      return;
    }
    if (current is! FavoritesLoaded) {
      return;
    }
    if (additions.isEmpty && removals.isEmpty) {
      return;
    }
    final removalSet = removals.toSet();
    final nextDirectories = <String>[
      for (final id in current.directoryFavorites)
        if (!removalSet.contains(id)) id,
      for (final addition in additions) addition.itemId,
    ];
    state = current.copyWith(directoryFavorites: nextDirectories);
  }

  Future<void> _startLoad({required bool background}) {
    if (_loadInProgress) {
      _refreshRequested = true;
      return _currentLoad ?? Future<void>.value();
    }
    _loadInProgress = true;
    _refreshRequested = false;
    final future = _runLoadLoop(background: background);
    _currentLoad = future;
    return future;
  }

  Future<void> _runLoadLoop({required bool background}) async {
    try {
      var silent = background;
      do {
        _refreshRequested = false;
        await _runSingleLoad(background: silent);
        // Reruns triggered by a mutation landing mid-load stay silent:
        // content is already visible and must be retained.
        silent = true;
      } while (_refreshRequested && mounted);
    } finally {
      _loadInProgress = false;
      _currentLoad = null;
    }
  }

  Future<void> _runSingleLoad({required bool background}) async {
    final epoch = ++_generation;
    final hadContent = state is FavoritesLoaded;
    final silent = background || hadContent;
    if (!silent) {
      if (!mounted) {
        return;
      }
      state = const FavoritesLoading();
    }
    try {
      // Fetch both id lists concurrently.
      final mediaIdsFuture = _favoritesRepository.getFavoriteMediaIds();
      final directoryIdsFuture = _favoritesRepository.getFavoriteDirectoryIds();
      final results = await Future.wait(<Future<List<String>>>[
        mediaIdsFuture,
        directoryIdsFuture,
      ]);
      if (!mounted || !_isCurrentEpoch(epoch)) {
        return;
      }
      final favoriteIds = results[0];
      final directoryFavoriteIds = results[1];
      LoggingService.instance.info('Loaded ${favoriteIds.length} favorite IDs');
      if (favoriteIds.isEmpty && directoryFavoriteIds.isEmpty) {
        if (mounted && _isCurrentEpoch(epoch)) {
          state = const FavoritesEmpty();
        }
        return;
      }

      // Get media entities for favorite IDs
      final media = favoriteIds.isEmpty
          ? const <MediaEntity>[]
          : await _favoriteMediaUseCase.resolveMediaForFavorites(favoriteIds);
      // Stale, disposed, or profile-replaced notifiers never publish.
      if (!mounted || !_isCurrentEpoch(epoch)) {
        return;
      }
      if (media.isEmpty && favoriteIds.isNotEmpty) {
        LoggingService.instance.warning(
          'No media found for favorite IDs, setting media list empty',
        );
      }
      state = FavoritesLoaded(
        favorites: favoriteIds,
        media: media,
        directoryFavorites: directoryFavoriteIds,
      );
    } catch (e) {
      // Stale, disposed, or profile-replaced notifiers never publish; a
      // background refresh failure retains the loaded content instead of
      // clobbering it with an error.
      if (!mounted || !_isCurrentEpoch(epoch)) {
        return;
      }
      if (silent && state is FavoritesLoaded) {
        LoggingService.instance.warning(
          'Background favorites refresh failed; retaining loaded content: $e',
        );
        return;
      }
      LoggingService.instance.error('Failed to load favorites: $e');
      // State keeps a stable message; raw detail stays in the log above.
      state = const FavoritesError('Failed to load favorites.');
    } finally {
      _hasLoadedFavorites = true;
    }
  }

  void _trackPending(Set<String> ids, bool pending) {
    if (ids.isEmpty) {
      return;
    }
    var changed = false;
    for (final id in ids) {
      changed =
          (pending ? _pendingIds.add(id) : _pendingIds.remove(id)) || changed;
    }
    if (!changed) {
      return;
    }
    if (!mounted) {
      return;
    }
    final callback = _onPendingIdsChanged;
    if (callback == null) {
      return;
    }
    try {
      callback(Set<String>.unmodifiable(_pendingIds));
    } catch (_) {
      // The observing provider is gone (e.g. scope disposed); the pending
      // set itself stays authoritative for the next observer.
    }
  }
}

/// Result describing the outcome of a batch favorites toggle.
class FavoritesBatchResult {
  const FavoritesBatchResult({required this.added, required this.removed});

  const FavoritesBatchResult.empty() : added = 0, removed = 0;

  final int added;
  final int removed;

  bool get hasChanges => added > 0 || removed > 0;
}

/// Item ids with a favorite mutation currently in flight.
///
/// Updated by [FavoritesViewModel]; widgets combine it with
/// [favoritesLoadingProvider] through [isFavoriteBusyProvider] so each
/// button only watches its own membership plus its own busy state.
final favoritesPendingIdsProvider = StateProvider.autoDispose<Set<String>>(
  (ref) => const <String>{},
);

/// Set-backed snapshot of favorited media ids from the latest loaded state.
///
/// Watches only the media id list via [ProviderContainer.select], so a
/// directory-only change (same list identity) neither rebuilds this provider
/// nor allocates a new set.
final favoriteMediaIdsProvider = Provider.autoDispose<Set<String>>((ref) {
  final favorites = ref.watch(
    favoritesViewModelProvider.select(
      (state) => state is FavoritesLoaded ? state.favorites : const <String>[],
    ),
  );
  if (favorites.isEmpty) {
    return const <String>{};
  }
  return Set<String>.unmodifiable(favorites);
});

/// Set-backed snapshot of favorited directory ids from the latest loaded state.
///
/// Watches only the directory id list via [ProviderContainer.select], so a
/// media-only change (same list identity) neither rebuilds this provider
/// nor allocates a new set.
final favoriteDirectoryIdsProvider = Provider.autoDispose<Set<String>>((ref) {
  final directoryFavorites = ref.watch(
    favoritesViewModelProvider.select(
      (state) => state is FavoritesLoaded
          ? state.directoryFavorites
          : const <String>[],
    ),
  );
  if (directoryFavorites.isEmpty) {
    return const <String>{};
  }
  return Set<String>.unmodifiable(directoryFavorites);
});

/// Membership selector for a single media id.
///
/// Rebuilds dependents only when this id's membership flips, so another
/// item's membership change does not rebuild this selector.
final isMediaFavoriteProvider = Provider.autoDispose.family<bool, String>((
  ref,
  itemId,
) {
  return ref.watch(
    favoriteMediaIdsProvider.select((ids) => ids.contains(itemId)),
  );
});

/// Membership selector for a single directory id.
///
/// Rebuilds dependents only when this id's membership flips, so another
/// item's membership change does not rebuild this selector.
final isDirectoryFavoriteProvider = Provider.autoDispose.family<bool, String>((
  ref,
  itemId,
) {
  return ref.watch(
    favoriteDirectoryIdsProvider.select((ids) => ids.contains(itemId)),
  );
});

/// True while a load is running without visible content yet.
final favoritesLoadingProvider = Provider.autoDispose<bool>((ref) {
  return ref.watch(
    favoritesViewModelProvider.select((state) => state is FavoritesLoading),
  );
});

/// Busy state for a single item: the initial load, or its own mutation.
///
/// Rebuilds dependents only when this item's busy state flips.
final isFavoriteBusyProvider = Provider.autoDispose.family<bool, String>((
  ref,
  itemId,
) {
  if (ref.watch(favoritesLoadingProvider)) {
    return true;
  }
  return ref.watch(
    favoritesPendingIdsProvider.select((ids) => ids.contains(itemId)),
  );
});

/// Provider for FavoritesViewModel with auto-dispose.
final favoritesViewModelProvider =
    StateNotifierProvider.autoDispose<FavoritesViewModel, FavoritesState>((
      ref,
    ) {
      final viewModel = FavoritesViewModel(
        ref.watch(favoritesRepositoryProvider),
        ref.watch(favoriteMediaUseCaseProvider),
        onPendingIdsChanged: (ids) {
          try {
            ref.read(favoritesPendingIdsProvider.notifier).state = ids;
          } catch (_) {
            // Scope is gone; the view model is authoritative and checks
            // `mounted` before publishing anything else.
          }
        },
      );
      viewModel.loadFavorites();
      return viewModel;
    });
