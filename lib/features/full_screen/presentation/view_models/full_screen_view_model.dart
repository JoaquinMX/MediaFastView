import 'dart:async';
import 'dart:collection';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../favorites/domain/repositories/favorites_repository.dart';
import '../../../favorites/presentation/view_models/favorites_view_model.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/presentation/models/directory_navigation_target.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../../tagging/domain/use_cases/assign_tag_use_case.dart';
import '../../../settings/domain/entities/playback_settings.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/providers/settings_providers.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../../../shared/utils/tag_cache_refresher.dart';
import '../../../../shared/utils/tag_lookup.dart';
import '../../../../shared/utils/tag_mutation_service.dart';
import '../../../../shared/utils/tag_usage_ranker.dart';
import '../../../../shared/utils/playback_speed_policy.dart';
import '../../domain/use_cases/load_media_for_viewing_use_case.dart';
import '../../domain/entities/viewer_state_entity.dart';
import '../../domain/paged_media_viewer_source.dart';
import '../../../../core/services/logging_service.dart';

/// ViewModel for full-screen media viewing.
///
/// Overlapping-command policy (bounded):
///
/// * Initialization is guarded by a monotonic [_viewerGeneration]. Every
///   `initialize`/`initializePaged` call bumps the generation, clears paged
///   and derived caches, and resets the navigation lane. Async completions
///   commit state only when `mounted` and their captured generation still
///   matches; stale completions are discarded, so an older load can never
///   restore an older selection or overwrite newer playback state. Terminal
///   writes are direct, guarded, and awaited so each init entry finishes
///   after its observable terminal state; ONLY the initial `Loading` write is
///   deferred behind a guarded microtask (the screen calls these entries from
///   `initState`, so a synchronous write would execute while the widget tree
///   is building, which Riverpod asserts against in debug). The deferred
///   `Loading` additionally requires the state to be untouched since entry,
///   so a same-tick terminal write (e.g. an empty-list error with supplied
///   media) is never overwritten by it.
/// * Directory-lane commands (`next`/`previous`/`goTo`) serialize FIFO behind
///   [_navigationLane]. Each command re-reads state when it reaches the front
///   of the lane, so no step is lost and no stale read commits.
/// * Paged commands never block local steps on a prefetch: at most one
///   [loadWindow] future is in flight per viewer generation ([_pagedPrefetch]
///   with [_pagedPrefetchGeneration]). Near-boundary local steps trigger that
///   single shared prefetch without awaiting it; only a step whose requested
///   item is unavailable locally awaits it. Stale prefetch results are
///   discarded.
class FullScreenViewModel extends StateNotifier<FullScreenState> {
  FullScreenViewModel(
    this._loadMediaUseCase,
    this._favoritesViewModel,
    this._favoritesRepository,
    this._assignTagUseCase,
    this._tagLookup,
    this._tagCacheRefresher,
    PlaybackSettings playbackSettings, {
    TagMutationService? tagMutationService,
    TagUsageRanker? tagUsageRanker,
  }) : _playbackSettings = playbackSettings,
       _tagMutationService =
           tagMutationService ??
           TagMutationService(
             assignTagUseCase: _assignTagUseCase,
             tagLookup: _tagLookup,
             tagCacheRefresher: _tagCacheRefresher,
           ),
       _tagUsageRanker = tagUsageRanker ?? const TagUsageRanker(),
       super(const FullScreenInitial());

  final LoadMediaForViewingUseCase _loadMediaUseCase;
  final FavoritesViewModel _favoritesViewModel;
  final FavoritesRepository _favoritesRepository;
  final AssignTagUseCase _assignTagUseCase;
  final TagLookup _tagLookup;
  final TagCacheRefresher _tagCacheRefresher;
  final TagMutationService _tagMutationService;
  final TagUsageRanker _tagUsageRanker;

  PlaybackSettings _playbackSettings;
  bool _loopOverridden = false;
  DirectoryNavigationTarget? _currentDirectory;
  List<DirectoryNavigationTarget> _siblingDirectories = const [];
  int _currentDirectoryIndex = 0;
  PagedMediaViewerSource? _pagedSource;
  PagedMediaViewerWindow? _pagedWindow;
  int _viewerGeneration = 0;

  /// FIFO lane serializing directory-mode navigation commits so overlapping
  /// `next`/`previous`/`goTo` commands each re-read fresh state instead of
  /// committing stale reads. Reset on every init entry.
  Future<void> _navigationLane = Future<void>.value();

  /// The single in-flight paged prefetch/recenter window, shared by every
  /// boundary-crossing step of the active viewer generation. Local steps
  /// trigger it without awaiting it.
  Future<PagedMediaViewerWindow>? _pagedPrefetch;
  int _pagedPrefetchGeneration = -1;

  /// Cached derived shortcut data, reused while window/list membership is
  /// unchanged. Invalidated on init, tag mutation, removal, and refresh.
  /// Never retained across viewer generations.
  String? _shortcutCacheKey;
  List<TagEntity>? _cachedShortcutTags;

  bool get canRemoveCurrentMembership =>
      _pagedSource is OrganizationalPagedMediaViewerSource;

  /// P1-consumable neighbor getter.
  ///
  /// Exact API: `MediaEntity? Function(int offset)?`. Returns at most the
  /// immediate previous (`offset == -1`) or next (`offset == 1`) AVAILABLE
  /// image, or `null` for any other offset, when no media is loaded, when the
  /// neighbor index is out of range, when the neighbor is not an image, or —
  /// for paged sources — when the window flags the neighbor unavailable.
  /// Availability comes from paged window membership only; no file probing.
  /// P1 keeps compiling regardless: its `widget.neighborMediaGetter` input
  /// stays `MediaEntity? Function(int offset)?` and nullable with a
  /// loaded-list fallback, so callers may pass
  /// `viewModel.neighborMediaGetter` directly or keep passing `null`.
  MediaEntity? Function(int offset)? get neighborMediaGetter =>
      getNeighborMedia;

  /// Returns the immediate previous/next AVAILABLE image for [offset].
  /// See [neighborMediaGetter] for the exact contract.
  MediaEntity? getNeighborMedia(int offset) {
    if (offset != -1 && offset != 1) {
      return null;
    }
    final current = state;
    if (current is! FullScreenLoaded) {
      return null;
    }
    final targetIndex = current.currentIndex + offset;
    if (targetIndex < 0 || targetIndex >= current.mediaList.length) {
      return null;
    }
    final window = _pagedWindow;
    if (window != null) {
      if (targetIndex >= window.items.length) {
        return null;
      }
      final item = window.items[targetIndex];
      if (!item.available || !item.media.type.isImage) {
        return null;
      }
      return item.media;
    }
    final media = current.mediaList[targetIndex];
    if (!media.type.isImage) {
      return null;
    }
    return media;
  }

  /// Removes organization only, leaving originals and other collections intact.
  Future<bool> removeCurrentMembership() async {
    final source = _pagedSource;
    final current = state;
    final window = _pagedWindow;
    if (source is! OrganizationalPagedMediaViewerSource ||
        current is! FullScreenLoaded ||
        window == null) {
      return false;
    }
    final generation = _viewerGeneration;
    final assetId = window.items[current.currentIndex].assetId;
    await source.removeMember(assetId);
    if (!mounted || generation != _viewerGeneration) {
      return false;
    }
    final latest = state;
    final latestWindow = _pagedWindow;
    if (latest is FullScreenLoaded &&
        latestWindow != null &&
        latestWindow.items[latest.currentIndex].assetId != assetId) {
      await _installPagedWindow(
        await source.loadWindow(
          latestWindow.items[latest.currentIndex].assetId,
        ),
        generation,
      );
      return true;
    }
    return removeCurrentMedia();
  }

  bool get currentAssetAvailable {
    final current = state;
    final window = _pagedWindow;
    if (window == null || current is! FullScreenLoaded) {
      return true;
    }
    return window.items[current.currentIndex].available;
  }

  /// Opens a collection source without creating a filesystem navigation target.
  ///
  /// Guarded init entry: bumps [_viewerGeneration], clears paged and derived
  /// caches, schedules `Loading` via a guarded microtask (never a synchronous
  /// build-phase write), and only commits a terminal state when still
  /// `mounted` on the captured generation. Awaits the terminal write before
  /// returning; stale completions are discarded.
  Future<void> initializePaged(
    PagedMediaViewerSource source,
    String anchorAssetId,
  ) async {
    final generation = ++_viewerGeneration;
    _pagedSource = source;
    _pagedWindow = null;
    _pagedPrefetch = null;
    _pagedPrefetchGeneration = -1;
    _invalidateShortcutCache();
    _navigationLane = Future<void>.value();
    _currentDirectory = null;
    _siblingDirectories = const <DirectoryNavigationTarget>[];
    // Defer ONLY the initial Loading write: the screen calls this entry from
    // initState, so a synchronous write would execute while the widget tree
    // is building (Riverpod asserts in debug). The identical-state guard
    // keeps a same-tick terminal write (e.g. an empty-window error) from
    // being overwritten by the deferred Loading.
    final previousState = state;
    unawaited(
      Future(() {
        if (mounted &&
            generation == _viewerGeneration &&
            identical(state, previousState)) {
          state = const FullScreenLoading();
        }
      }),
    );
    try {
      final window = await source.loadWindow(anchorAssetId);
      await _installPagedWindow(window, generation);
    } catch (error) {
      if (mounted && generation == _viewerGeneration) {
        state = FullScreenError('Could not load collection: $error');
      }
    }
  }

  Future<void> _installPagedWindow(
    PagedMediaViewerWindow window,
    int generation, {
    bool preservePlayback = false,
  }) async {
    if (!mounted || generation != _viewerGeneration) {
      return;
    }
    if (window.items.isEmpty) {
      _pagedWindow = window;
      _invalidateShortcutCache();
      state = const FullScreenError(
        'This collection has no remaining members.',
      );
      return;
    }
    final previous = state;
    final previousLoaded = previous is FullScreenLoaded ? previous : null;
    final index = window.currentIndex.clamp(0, window.items.length - 1);
    final media = window.items[index].media;

    // Reuse the media list and derived shortcut data while window membership
    // (asset identity plus tag assignments) is unchanged; otherwise rebuild
    // from one resolved tag snapshot.
    final sameMembership =
        _pagedWindow != null && _samePagedMembership(_pagedWindow!, window);
    final List<MediaEntity> mediaList;
    if (sameMembership && previousLoaded != null) {
      mediaList = previousLoaded.mediaList;
    } else {
      mediaList = window.items
          .map((item) => item.media)
          .toList(growable: false);
    }

    // One concurrent load: the favorite check runs alongside the single tag
    // snapshot read that warms the TagLookup cache. Current and shortcut tags
    // are then derived from that one snapshot with no further cold reads.
    final favoriteFuture = _favoritesRepository.isFavorite(media.id);
    final snapshotFuture = _loadTagSnapshot();
    final List<Object> resolved = await Future.wait<Object>([
      favoriteFuture,
      snapshotFuture,
    ]);
    if (!mounted || generation != _viewerGeneration) {
      return;
    }
    final isFavorite = resolved[0] as bool;
    final snapshot = resolved[1] as _TagSnapshot;
    final tags = snapshot.resolve(media.tagIds);
    final List<TagEntity> shortcutTags;
    if (sameMembership && _cachedShortcutTags != null) {
      shortcutTags = _cachedShortcutTags!;
    } else {
      shortcutTags = snapshot.resolveRanked(mediaList, _tagUsageRanker);
      _storeShortcutCache(mediaList, shortcutTags);
    }
    if (!mounted || generation != _viewerGeneration) {
      return;
    }
    _pagedWindow = window;
    _loopOverridden = false;

    final carryPlayback =
        preservePlayback &&
        previousLoaded != null &&
        previousLoaded.currentMedia.id == media.id;
    state = FullScreenLoaded(
      mediaList: mediaList,
      currentIndex: index,
      isPlaying: carryPlayback
          ? previousLoaded.isPlaying
          : window.items[index].available &&
                media.type.isTimeBased &&
                _playbackSettings.autoplayVideos,
      isMuted: carryPlayback
          ? previousLoaded.isMuted
          : media.type.isTimeBased && _playbackSettings.startMuted,
      isLooping: carryPlayback
          ? previousLoaded.isLooping
          : media.type.isTimeBased && _playbackSettings.loopVideos,
      playbackSpeed: carryPlayback ? previousLoaded.playbackSpeed : 1,
      currentPosition: carryPlayback
          ? previousLoaded.currentPosition
          : Duration.zero,
      totalDuration: carryPlayback
          ? previousLoaded.totalDuration
          : Duration.zero,
      isFavorite: isFavorite,
      currentMediaTags: tags,
      allTags: snapshot.allTags,
      shortcutTags: shortcutTags,
    );
  }

  /// Shared single-flight prefetch: at most one [loadWindow] future is in
  /// flight (or cached completed-but-unconsumed) per viewer generation.
  /// Concurrent boundary steps share it; it is cleared when a crossing
  /// consumes it, on error, and on every init entry. Completed results are
  /// retained until consumed so a full near-boundary zone triggers exactly
  /// one load per refill cycle instead of one load per step.
  Future<PagedMediaViewerWindow> _sharedPrefetch(
    PagedMediaViewerSource source,
    String anchorAssetId,
    int generation,
  ) {
    final inFlight = _pagedPrefetch;
    if (inFlight != null && _pagedPrefetchGeneration == generation) {
      return inFlight;
    }
    final future = source.loadWindow(anchorAssetId);
    _pagedPrefetch = future;
    _pagedPrefetchGeneration = generation;
    future.then<void>(
      (_) {
        // Keep the completed window cached until a boundary crossing
        // consumes it, so near-boundary local steps keep sharing one load.
      },
      onError: (Object _, StackTrace __) {
        if (identical(_pagedPrefetch, future)) {
          _pagedPrefetch = null;
        }
      },
    );
    return future;
  }

  Future<NavigationAttemptResult> _navigatePaged(int direction) async {
    final source = _pagedSource;
    final current = state;
    final window = _pagedWindow;
    if (source == null ||
        window == null ||
        current is! FullScreenLoaded ||
        !mounted) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    final generation = _viewerGeneration;
    final index = current.currentIndex;
    final nextIndex = index + direction;

    // Fast path: the requested item is available locally, so the step
    // completes without waiting on any prefetch. A near-boundary step warms
    // the single shared prefetch in the background.
    if (nextIndex >= 0 && nextIndex < window.items.length) {
      final nearBoundary = direction > 0
          ? window.hasLater && window.items.length - nextIndex <= 20
          : window.hasEarlier && nextIndex < 20;
      if (nearBoundary) {
        final anchor = window.items[index].assetId;
        try {
          _sharedPrefetch(source, anchor, generation);
        } catch (_) {
          // Prefetch failures surface only when a step actually needs them.
        }
      }
      final advanced = await _commitPagedIndex(
        current,
        window,
        nextIndex,
        generation,
      );
      return NavigationAttemptResult(mediaAdvanced: advanced);
    }

    // Slow path: the requested item is unavailable locally. Wait for the one
    // shared recenter window, then step from the re-anchored position. This
    // is the only paged path that blocks on loadWindow.
    final hasFurther = direction > 0 ? window.hasLater : window.hasEarlier;
    if (!hasFurther) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    final anchor = window.items[index].assetId;
    final PagedMediaViewerWindow refilled;
    try {
      refilled = await _sharedPrefetch(source, anchor, generation);
    } catch (_) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    if (!mounted || generation != _viewerGeneration) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    final anchorIndex = refilled.items.indexWhere(
      (item) => item.assetId == anchor,
    );
    if (anchorIndex >= 0) {
      // The shared prefetch is consumed by this crossing.
      _pagedPrefetch = null;
      final targetIndex = anchorIndex + direction;
      if (targetIndex < 0 || targetIndex >= refilled.items.length) {
        // Recenter landed but the step still has nowhere to go (stale edge
        // flags): preserve the selected asset by installing the refilled
        // window around the anchor without advancing.
        await _installRefilledWindow(refilled, anchor, generation);
        return const NavigationAttemptResult(mediaAdvanced: false);
      }
      final advanced = await _commitPagedIndex(
        current,
        refilled,
        targetIndex,
        generation,
      );
      return NavigationAttemptResult(mediaAdvanced: advanced);
    }
    // The shared window no longer contains the selected asset (stale
    // prefetch): drop it and recenter directly around the live selection so
    // a stale result can never restore an older selection.
    _pagedPrefetch = null;
    final PagedMediaViewerWindow fresh;
    try {
      fresh = await source.loadWindow(anchor);
    } catch (_) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    if (!mounted || generation != _viewerGeneration) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    await _installRefilledWindow(fresh, anchor, generation);
    if (!mounted || generation != _viewerGeneration) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    final reseated = state;
    final reseatedWindow = _pagedWindow;
    if (reseated is! FullScreenLoaded ||
        reseatedWindow == null ||
        !identical(reseatedWindow, fresh)) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    final freshAnchorIndex = fresh.items.indexWhere(
      (item) => item.assetId == anchor,
    );
    final freshTarget = freshAnchorIndex + direction;
    if (freshAnchorIndex < 0 ||
        freshTarget < 0 ||
        freshTarget >= fresh.items.length) {
      return const NavigationAttemptResult(mediaAdvanced: false);
    }
    final advanced = await _commitPagedIndex(
      reseated,
      fresh,
      freshTarget,
      generation,
    );
    return NavigationAttemptResult(mediaAdvanced: advanced);
  }

  /// Commits a paged step to a locally available [targetIndex], reusing the
  /// window's media list and derived shortcut data (membership unchanged by
  /// construction) and resolving only favorite + tag snapshot concurrently.
  Future<bool> _commitPagedIndex(
    FullScreenLoaded current,
    PagedMediaViewerWindow window,
    int targetIndex,
    int generation,
  ) async {
    return _commitPagedIndexInto(
      current,
      window,
      targetIndex,
      generation,
      preservePlaybackOnSameAsset: false,
    );
  }

  Future<bool> _commitPagedIndexInto(
    FullScreenLoaded current,
    PagedMediaViewerWindow window,
    int targetIndex,
    int generation, {
    required bool preservePlaybackOnSameAsset,
  }) async {
    if (!mounted || generation != _viewerGeneration) {
      return false;
    }
    final targetMedia = window.items[targetIndex].media;
    final favoriteFuture = _favoritesRepository.isFavorite(targetMedia.id);
    final snapshotFuture = _loadTagSnapshot();
    final List<Object> resolved = await Future.wait<Object>([
      favoriteFuture,
      snapshotFuture,
    ]);
    if (!mounted || generation != _viewerGeneration) {
      return false;
    }
    // Stale-commit guard: never overwrite a newer selection or playback
    // state installed while metadata was resolving. The commit proceeds
    // only when the loaded list identity and selection are untouched, so a
    // concurrent init, mutation, or removal discards this completion.
    final latest = state;
    if (latest is! FullScreenLoaded ||
        !identical(latest.mediaList, current.mediaList) ||
        latest.currentIndex != current.currentIndex) {
      return false;
    }
    final base = latest;
    if (base.currentIndex == targetIndex &&
        identical(base.mediaList, current.mediaList) &&
        identical(_pagedWindow, window)) {
      return true;
    }
    final snapshot = resolved[1] as _TagSnapshot;
    final targetTags = snapshot.resolve(targetMedia.tagIds);
    if (!mounted || generation != _viewerGeneration) {
      return false;
    }
    // Shortcut tags follow the committed window: reuse the cache only while
    // window membership is unchanged (the local-step case); a refilled window
    // with different membership recomputes from this snapshot's ranking —
    // mirroring [_installRefilledWindow] — so tags never go stale across a
    // boundary refill.
    final sameMembership =
        _pagedWindow != null && _samePagedMembership(_pagedWindow!, window);
    final windowMediaList = window.items
        .map((item) => item.media)
        .toList(growable: false);
    final List<TagEntity> shortcutTags;
    if (sameMembership && _cachedShortcutTags != null) {
      shortcutTags = _cachedShortcutTags!;
    } else {
      shortcutTags = snapshot.resolveRanked(windowMediaList, _tagUsageRanker);
      _storeShortcutCache(windowMediaList, shortcutTags);
    }
    if (!mounted || generation != _viewerGeneration) {
      return false;
    }
    _pagedWindow = window;
    _loopOverridden = false;
    final carryPlayback =
        preservePlaybackOnSameAsset && latest.currentMedia.id == targetMedia.id;
    state = latest.copyWith(
      mediaList: windowMediaList,
      currentIndex: targetIndex,
      isFavorite: resolved[0] as bool,
      currentPosition: carryPlayback ? latest.currentPosition : Duration.zero,
      totalDuration: carryPlayback ? latest.totalDuration : Duration.zero,
      isPlaying: carryPlayback
          ? latest.isPlaying
          : window.items[targetIndex].available &&
                targetMedia.type.isTimeBased &&
                _playbackSettings.autoplayVideos,
      isMuted: carryPlayback
          ? latest.isMuted
          : targetMedia.type.isTimeBased && _playbackSettings.startMuted,
      isLooping: carryPlayback
          ? latest.isLooping
          : targetMedia.type.isTimeBased && _playbackSettings.loopVideos,
      currentMediaTags: targetTags,
      allTags: snapshot.allTags,
      shortcutTags: shortcutTags,
    );
    return true;
  }

  /// Installs a refilled (recentered) window while preserving the selected
  /// asset, its bookmark/availability from the window items, and its playback
  /// state — never a fresh select when the anchor survives.
  Future<void> _installRefilledWindow(
    PagedMediaViewerWindow window,
    String anchorAssetId,
    int generation,
  ) async {
    final anchorIndex = window.items.indexWhere(
      (item) => item.assetId == anchorAssetId,
    );
    if (anchorIndex < 0) {
      await _installPagedWindow(window, generation);
      return;
    }
    final current = state;
    if (current is! FullScreenLoaded) {
      await _installPagedWindow(window, generation);
      return;
    }
    final favoriteFuture = _favoritesRepository.isFavorite(
      window.items[anchorIndex].media.id,
    );
    final snapshotFuture = _loadTagSnapshot();
    final List<Object> resolved = await Future.wait<Object>([
      favoriteFuture,
      snapshotFuture,
    ]);
    if (!mounted || generation != _viewerGeneration) {
      return;
    }
    final latest = state;
    if (latest is! FullScreenLoaded) {
      return;
    }
    final snapshot = resolved[1] as _TagSnapshot;
    final media = window.items[anchorIndex].media;
    final sameMembership =
        _pagedWindow != null && _samePagedMembership(_pagedWindow!, window);
    final windowMediaList = window.items
        .map((item) => item.media)
        .toList(growable: false);
    final List<TagEntity> shortcutTags;
    if (sameMembership && _cachedShortcutTags != null) {
      shortcutTags = _cachedShortcutTags!;
    } else {
      shortcutTags = snapshot.resolveRanked(windowMediaList, _tagUsageRanker);
      _storeShortcutCache(windowMediaList, shortcutTags);
    }
    if (!mounted || generation != _viewerGeneration) {
      return;
    }
    _pagedWindow = window;
    final carryPlayback = latest.currentMedia.id == media.id;
    state = latest.copyWith(
      mediaList: window.items.map((item) => item.media).toList(growable: false),
      currentIndex: anchorIndex,
      isFavorite: resolved[0] as bool,
      currentMediaTags: snapshot.resolve(media.tagIds),
      allTags: snapshot.allTags,
      shortcutTags: shortcutTags,
      isPlaying: carryPlayback
          ? latest.isPlaying
          : window.items[anchorIndex].available &&
                media.type.isTimeBased &&
                _playbackSettings.autoplayVideos,
      currentPosition: carryPlayback ? latest.currentPosition : Duration.zero,
      totalDuration: carryPlayback ? latest.totalDuration : Duration.zero,
    );
  }

  bool _samePagedMembership(
    PagedMediaViewerWindow a,
    PagedMediaViewerWindow b,
  ) {
    if (identical(a, b) || a.items.length != b.items.length) {
      return identical(a, b);
    }
    for (var i = 0; i < a.items.length; i++) {
      final first = a.items[i];
      final second = b.items[i];
      if (first.assetId != second.assetId ||
          first.available != second.available ||
          !_sameTagIds(first.media.tagIds, second.media.tagIds)) {
        return false;
      }
    }
    return true;
  }

  bool _sameTagIds(List<String> a, List<String> b) {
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

  DirectoryNavigationTarget? get currentDirectory => _currentDirectory;
  int get currentDirectoryIndex => _currentDirectoryIndex;
  List<DirectoryNavigationTarget> get siblingDirectories =>
      List<DirectoryNavigationTarget>.unmodifiable(_siblingDirectories);

  DirectoryNavigationTarget? _nextDirectoryTarget() {
    if (_siblingDirectories.isEmpty) return null;
    final nextIndex = _currentDirectoryIndex + 1;
    if (nextIndex >= _siblingDirectories.length) return null;
    return _siblingDirectories[nextIndex];
  }

  DirectoryNavigationTarget? _previousDirectoryTarget() {
    if (_siblingDirectories.isEmpty) return null;
    final previousIndex = _currentDirectoryIndex - 1;
    if (previousIndex < 0) return null;
    return _siblingDirectories[previousIndex];
  }

  Future<void> navigateToDirectoryTarget(
    DirectoryNavigationTarget target, {
    bool startAtEnd = false,
  }) async {
    if (_siblingDirectories.isEmpty ||
        !_siblingDirectories.any(
          (directory) => directory.path == target.path,
        )) {
      _siblingDirectories = [..._siblingDirectories, target];
    }

    final resolvedIndex = _siblingDirectories.indexWhere(
      (directory) => directory.path == target.path,
    );

    _currentDirectoryIndex = resolvedIndex == -1 ? 0 : resolvedIndex;
    _currentDirectory = target;

    await initialize(
      target.path,
      directoryName: target.name,
      bookmarkData: target.bookmarkData,
      siblingDirectories: _siblingDirectories,
      currentDirectoryIndex: _currentDirectoryIndex,
      startAtEnd: startAtEnd,
    );
  }

  void _applyNavigationContext(
    String directoryPath, {
    String? directoryName,
    String? bookmarkData,
    List<DirectoryNavigationTarget>? siblingDirectories,
    int? currentIndex,
  }) {
    _siblingDirectories = List<DirectoryNavigationTarget>.from(
      siblingDirectories ?? _siblingDirectories,
    );

    if (_siblingDirectories.isNotEmpty) {
      final resolvedIndex =
          currentIndex ??
          _siblingDirectories.indexWhere(
            (directory) => directory.path == directoryPath,
          );

      final safeIndex = (resolvedIndex == -1 ? 0 : resolvedIndex).clamp(
        0,
        _siblingDirectories.length - 1,
      );
      _currentDirectoryIndex = safeIndex;
      _currentDirectory = _siblingDirectories[_currentDirectoryIndex];
    } else {
      _currentDirectory = DirectoryNavigationTarget(
        path: directoryPath,
        name: directoryName ?? directoryPath.split('/').last,
        bookmarkData: bookmarkData,
      );
      _currentDirectoryIndex = 0;
    }
  }

  /// Initialize the viewer with media from a directory or provided media list.
  ///
  /// Guarded init entry: bumps [_viewerGeneration] (capturing the requested
  /// selection for this generation), clears paged and derived caches, keeps
  /// the supplied-media fast path (no scan when [mediaList] is provided, no
  /// scan for paged sources anywhere here), schedules `Loading` via a
  /// guarded microtask (never a synchronous build-phase write), and commits
  /// every terminal state directly under `mounted` + generation guards.
  /// Returns only after the terminal state is observable; stale completions
  /// never restore an older selection or overwrite newer playback state.
  Future<void> initialize(
    String directoryPath, {
    String? directoryName,
    String? initialMediaId,
    String? bookmarkData,
    List<MediaEntity>? mediaList,
    List<DirectoryNavigationTarget>? siblingDirectories,
    int? currentDirectoryIndex,
    int? initialIndex,
    bool startAtEnd = false,
  }) async {
    final generation = ++_viewerGeneration;
    _pagedSource = null;
    _pagedWindow = null;
    _pagedPrefetch = null;
    _pagedPrefetchGeneration = -1;
    _invalidateShortcutCache();
    _navigationLane = Future<void>.value();
    LoggingService.instance.info(
      'Initializing with directoryPath: $directoryPath, initialMediaId: $initialMediaId, mediaList provided: ${mediaList != null}',
    );
    // Defer ONLY the initial Loading write: the screen calls this entry from
    // initState, so a synchronous write would execute while the widget tree
    // is building (Riverpod asserts in debug). The identical-state guard
    // keeps a same-tick terminal write (e.g. an empty-list error with
    // supplied media) from being overwritten by the deferred Loading.
    final previousState = state;
    unawaited(
      Future(() {
        if (mounted &&
            generation == _viewerGeneration &&
            identical(state, previousState)) {
          state = const FullScreenLoading();
        }
      }),
    );

    try {
      final List<MediaEntity> finalMediaList;

      if (mediaList != null) {
        // Use provided media list (e.g., favorites): fast path, no scan.
        finalMediaList = mediaList;
        LoggingService.instance.info(
          'Using provided mediaList with ${finalMediaList.length} items',
        );
      } else {
        // Load media from directory
        // Generate directoryId from path for consistency
        final directoryId = generateDirectoryId(directoryPath);
        LoggingService.instance.debug('Generated directoryId: $directoryId');

        LoggingService.instance.debug(
          'Calling _loadMediaUseCase.call($directoryPath, $directoryId, bookmarkData: $bookmarkData)',
        );
        finalMediaList = await _loadMediaUseCase.call(
          directoryPath,
          directoryId,
          bookmarkData: bookmarkData,
        );
        LoggingService.instance.info(
          'Received mediaList with ${finalMediaList.length} items',
        );
      }

      if (!mounted || generation != _viewerGeneration) {
        return;
      }

      if (finalMediaList.isEmpty) {
        LoggingService.instance.warning(
          'mediaList is empty, setting error state',
        );
        if (mounted && generation == _viewerGeneration) {
          state = const FullScreenError('No media found');
        }
        return;
      }

      _applyNavigationContext(
        directoryPath,
        bookmarkData: bookmarkData,
        directoryName: directoryName,
        siblingDirectories: siblingDirectories,
        currentIndex: currentDirectoryIndex,
      );

      final requestedIndex = initialMediaId != null
          ? finalMediaList.indexWhere((media) => media.id == initialMediaId)
          : (startAtEnd ? finalMediaList.length - 1 : (initialIndex ?? 0));

      if (initialMediaId != null && requestedIndex == -1) {
        if (mounted && generation == _viewerGeneration) {
          state = const FullScreenError('Initial media not found');
        }
        return;
      }

      final currentIndex = requestedIndex.clamp(0, finalMediaList.length - 1);
      final currentMedia = finalMediaList[currentIndex];
      final isPlayable = currentMedia.type.isTimeBased;

      _loopOverridden = false;

      // One concurrent load: the favorite check runs alongside the single tag
      // snapshot read that warms the TagLookup cache (a single cold read, so
      // the missing in-flight dedup in TagLookup is never stressed). Current
      // and shortcut tags are then derived from that one snapshot, preserving
      // incoming order and usage ranking.
      final favoriteFuture = _favoritesRepository.isFavorite(currentMedia.id);
      final snapshotFuture = _loadTagSnapshot();
      final List<Object> resolved = await Future.wait<Object>([
        favoriteFuture,
        snapshotFuture,
      ]);
      if (!mounted || generation != _viewerGeneration) {
        return;
      }
      final snapshot = resolved[1] as _TagSnapshot;
      final currentTags = snapshot.resolve(currentMedia.tagIds);
      final shortcutTags = snapshot.resolveRanked(
        finalMediaList,
        _tagUsageRanker,
      );
      _storeShortcutCache(finalMediaList, shortcutTags);
      if (!mounted || generation != _viewerGeneration) {
        return;
      }

      state = FullScreenLoaded(
        mediaList: finalMediaList,
        currentIndex: currentIndex,
        isPlaying: isPlayable && _playbackSettings.autoplayVideos,
        isMuted: isPlayable && _playbackSettings.startMuted,
        isLooping: isPlayable && _playbackSettings.loopVideos,
        playbackSpeed: 1.0,
        currentPosition: Duration.zero,
        totalDuration: Duration.zero,
        isFavorite: resolved[0] as bool,
        currentMediaTags: currentTags,
        allTags: snapshot.allTags,
        shortcutTags: shortcutTags,
      );
    } catch (e) {
      LoggingService.instance.error('Error during initialization: $e');
      if (!mounted || generation != _viewerGeneration) {
        return;
      }
      // Check if this is a permission-related error
      final errorMessage = e.toString();
      if (_isPermissionError(errorMessage)) {
        LoggingService.instance.warning('Permission error detected');
        state = const FullScreenPermissionRevoked();
      } else {
        state = FullScreenError(errorMessage);
      }
    }
  }

  /// Attempt to recover permissions for the current directory
  Future<bool> attemptPermissionRecovery(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    final permissionService = PermissionService();
    permissionService.logPermissionEvent(
      'fullscreen_recovery_attempt',
      path: directoryPath,
      details: 'bookmark_present=${bookmarkData != null}',
    );

    try {
      // Try to re-initialize with the same parameters
      await initialize(directoryPath, bookmarkData: bookmarkData);
      permissionService.logPermissionEvent(
        'fullscreen_recovery_success',
        path: directoryPath,
      );
      return true;
    } catch (e) {
      permissionService.logPermissionEvent(
        'fullscreen_recovery_failed',
        path: directoryPath,
        error: e.toString(),
      );
      return false;
    }
  }

  /// Navigate to next media
  Future<NavigationAttemptResult> nextMedia() async {
    if (_pagedSource != null) {
      return _navigatePaged(1);
    }
    return _moveDirectory(1);
  }

  /// Navigate to previous media
  Future<NavigationAttemptResult> previousMedia() async {
    if (_pagedSource != null) {
      return _navigatePaged(-1);
    }
    return _moveDirectory(-1);
  }

  /// Relative directory-lane step, FIFO-serialized with [goToMedia] so
  /// overlapping commands each re-read fresh state.
  Future<NavigationAttemptResult> _moveDirectory(int direction) async {
    final previous = _navigationLane;
    final gate = Completer<void>();
    _navigationLane = gate.future;
    await previous;
    try {
      final currentState = state;
      if (currentState is! FullScreenLoaded || _pagedSource != null) {
        return const NavigationAttemptResult(mediaAdvanced: false);
      }
      final generation = _viewerGeneration;
      final targetIndex = currentState.currentIndex + direction;
      if (targetIndex < 0 || targetIndex >= currentState.mediaList.length) {
        return NavigationAttemptResult(
          mediaAdvanced: false,
          directoryTarget: direction > 0
              ? _nextDirectoryTarget()
              : _previousDirectoryTarget(),
        );
      }
      final advanced = await _commitDirectoryIndex(
        currentState,
        targetIndex,
        generation,
      );
      if (advanced) {
        return const NavigationAttemptResult(mediaAdvanced: true);
      }
      return const NavigationAttemptResult(mediaAdvanced: false);
    } finally {
      gate.complete();
    }
  }

  /// Commits a directory-lane move to an already-validated [targetIndex],
  /// reusing the media list and derived shortcut data and resolving only
  /// favorite + tag snapshot concurrently. Discards the commit when a newer
  /// generation or selection landed while metadata was resolving.
  Future<bool> _commitDirectoryIndex(
    FullScreenLoaded current,
    int targetIndex,
    int generation,
  ) async {
    final nextMedia = current.mediaList[targetIndex];
    final favoriteFuture = _favoritesRepository.isFavorite(nextMedia.id);
    final snapshotFuture = _loadTagSnapshot();
    final List<Object> resolved = await Future.wait<Object>([
      favoriteFuture,
      snapshotFuture,
    ]);
    if (!mounted || generation != _viewerGeneration) {
      return false;
    }
    final latest = state;
    if (latest is! FullScreenLoaded ||
        !identical(latest.mediaList, current.mediaList) ||
        latest.currentIndex != current.currentIndex) {
      return false;
    }
    final snapshot = resolved[1] as _TagSnapshot;
    final nextTags = snapshot.resolve(nextMedia.tagIds);
    if (!mounted || generation != _viewerGeneration) {
      return false;
    }
    state = latest.copyWith(
      currentIndex: targetIndex,
      isFavorite: resolved[0] as bool,
      currentPosition: Duration.zero,
      totalDuration: Duration.zero,
      isPlaying: nextMedia.type.isTimeBased && _playbackSettings.autoplayVideos,
      isMuted: nextMedia.type.isTimeBased && _playbackSettings.startMuted,
      isLooping: nextMedia.type.isTimeBased && _playbackSettings.loopVideos,
      currentMediaTags: nextTags,
      allTags: snapshot.allTags,
    );

    _loopOverridden = false;
    return true;
  }

  /// Toggles a [tag] assignment for the currently selected media item.
  Future<TagMutationResult> toggleTagOnCurrentMedia(TagEntity tag) async {
    final currentState = state;
    if (currentState is! FullScreenLoaded) {
      return const TagMutationResult(outcome: TagMutationOutcome.unchanged);
    }
    final generation = _viewerGeneration;

    try {
      final result = await _tagMutationService.toggleTagForMedia(
        currentState.currentMedia,
        tag,
      );

      if (result.updatedMedia == null) {
        return const TagMutationResult(outcome: TagMutationOutcome.unchanged);
      }
      if (!mounted || generation != _viewerGeneration) {
        return result;
      }

      final updatedMediaList = [...currentState.mediaList];
      updatedMediaList[currentState.currentIndex] = result.updatedMedia!;
      final shortcutTags = await _buildShortcutTags(updatedMediaList);
      if (!mounted || generation != _viewerGeneration) {
        return result;
      }
      _syncPagedWindowMedia(currentState.currentMedia.id, result.updatedMedia!);

      state = currentState.copyWith(
        mediaList: updatedMediaList,
        currentMediaTags: result.resolvedTags,
        shortcutTags: shortcutTags,
      );

      return result;
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to toggle tag on media: $error');
      LoggingService.instance.debug('Toggle tag stack trace: $stackTrace');
      throw Exception('Failed to update tag "${tag.name}": $error');
    }
  }

  /// Replaces the current media's tag assignments with [tagIds].
  Future<TagUpdateResult> setTagsForCurrentMedia(List<String> tagIds) async {
    final currentState = state;
    if (currentState is! FullScreenLoaded) {
      return const TagUpdateResult(addedCount: 0, removedCount: 0);
    }
    final generation = _viewerGeneration;

    final media = currentState.currentMedia;
    final sanitizedTagIds = LinkedHashSet<String>.from(
      tagIds.where((id) => id.isNotEmpty),
    );
    final updatedTagIds = List<String>.unmodifiable(sanitizedTagIds);
    final previousTagSet = media.tagIds.toSet();
    final newTagSet = sanitizedTagIds;
    // Content-identical save: the durable write and cache refreshes below
    // still run (they also pick up external edits), but no state is emitted
    // so identity-based selects correctly report no change — matching the
    // old join-based behavior where an equal join never rebuilt.

    try {
      await _assignTagUseCase.setTagsForMedia([media.id], updatedTagIds);

      final updatedMedia = media.copyWith(tagIds: updatedTagIds);
      final updatedMediaList = [...currentState.mediaList];
      updatedMediaList[currentState.currentIndex] = updatedMedia;

      final resolvedTags = await _tagLookup.getTagsByIds(updatedTagIds);
      final shortcutTags = await _buildShortcutTags(updatedMediaList);
      if (!mounted || generation != _viewerGeneration) {
        return TagUpdateResult(
          addedCount: newTagSet.difference(previousTagSet).length,
          removedCount: previousTagSet.difference(newTagSet).length,
        );
      }
      final tagsUnchanged =
          newTagSet.length == previousTagSet.length &&
          newTagSet.containsAll(previousTagSet);
      if (!tagsUnchanged) {
        _syncPagedWindowMedia(media.id, updatedMedia);

        state = currentState.copyWith(
          mediaList: updatedMediaList,
          currentMediaTags: resolvedTags,
          shortcutTags: shortcutTags,
        );
      }

      await _refreshTagCaches();

      final addedCount = newTagSet.difference(previousTagSet).length;
      final removedCount = previousTagSet.difference(newTagSet).length;

      return TagUpdateResult(
        addedCount: addedCount,
        removedCount: removedCount,
      );
    } catch (error, stackTrace) {
      LoggingService.instance.error('Failed to set tags for media: $error');
      LoggingService.instance.debug('Set tags stack trace: $stackTrace');
      throw Exception('Failed to save tags: $error');
    }
  }

  /// Keeps the active paged window consistent with tag mutations applied to
  /// the loaded list, so later steps never resurrect pre-mutation tags.
  void _syncPagedWindowMedia(String mediaId, MediaEntity updatedMedia) {
    final window = _pagedWindow;
    if (window == null) {
      return;
    }
    var changed = false;
    final items = <PagedMediaViewerItem>[];
    for (final item in window.items) {
      if (item.media.id == mediaId) {
        changed = true;
        items.add(
          PagedMediaViewerItem(
            assetId: item.assetId,
            media: updatedMedia,
            available: item.available,
          ),
        );
      } else {
        items.add(item);
      }
    }
    if (changed) {
      _pagedWindow = PagedMediaViewerWindow(
        items: items,
        currentIndex: window.currentIndex,
        hasEarlier: window.hasEarlier,
        hasLater: window.hasLater,
      );
    }
  }

  /// Toggle play/pause for video
  void togglePlayPause() {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    if (currentState.currentMedia.type.isTimeBased) {
      state = currentState.copyWith(isPlaying: !currentState.isPlaying);
    }
  }

  /// Toggle mute for video
  void toggleMute() {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    if (currentState.currentMedia.type.isTimeBased) {
      final newMuted = !currentState.isMuted;
      state = currentState.copyWith(isMuted: newMuted);
    }
  }

  /// Toggle loop for video
  void toggleLoop() {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    if (currentState.currentMedia.type.isTimeBased) {
      final newLooping = !currentState.isLooping;
      state = currentState.copyWith(isLooping: newLooping);
      _loopOverridden = true;
    }
  }

  /// Update playback speed for the current video.
  void setPlaybackSpeed(double speed) {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    final normalizedSpeed = PlaybackSpeedPolicy.normalize(speed);
    if (currentState.currentMedia.type.isTimeBased &&
        normalizedSpeed != null &&
        normalizedSpeed != currentState.playbackSpeed) {
      state = currentState.copyWith(playbackSpeed: normalizedSpeed);
    }
  }

  /// Update the persisted playback preferences.
  void updatePlaybackPreferences(PlaybackSettings settings) {
    _playbackSettings = settings;

    final currentState = state;
    if (_loopOverridden) return;

    if (currentState is FullScreenLoaded &&
        currentState.currentMedia.type.isTimeBased &&
        currentState.isLooping != settings.loopVideos) {
      state = currentState.copyWith(isLooping: settings.loopVideos);
    }
  }

  /// Seek to position in video
  void seekTo(Duration position) {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    if (currentState.currentMedia.type.isTimeBased) {
      if (currentState.currentPosition == position) {
        return;
      }
      state = currentState.copyWith(currentPosition: position);
    }
  }

  /// Toggle favorite status.
  ///
  /// Reports the committed outcome: the viewer signal flips only when the
  /// store actually added or removed the item, so a failure or no-op never
  /// presents an assumed inversion. A navigation that lands mid-toggle
  /// keeps its own freshly loaded signal and is left untouched.
  ///
  /// Returns `null` when there is no outcome to report (nothing loaded, or
  /// the viewer navigated to a different item mid-toggle). Any non-null
  /// result describes a completed attempt: [FavoritesBatchResult.hasChanges]
  /// tells success from a failure/no-op, so the UI can surface feedback
  /// instead of failing silently.
  Future<FavoritesBatchResult?> toggleFavorite() async {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return null;

    try {
      final result = await _favoritesViewModel.toggleFavoritesForMedia(
        <MediaEntity>[currentState.currentMedia],
      );
      if (!mounted) {
        // Disposed mid-toggle (review-a nit): the outcome has nowhere to
        // go; the store already committed. Made explicit rather than
        // relying on the catch below to absorb the disposed `state` read.
        return null;
      }
      final nextState = state;
      if (nextState is! FullScreenLoaded ||
          nextState.currentMedia.id != currentState.currentMedia.id) {
        // Navigated away mid-toggle; the store still committed.
        return null;
      }
      if (!result.hasChanges) {
        // Failure or no-op: do not report an assumed inversion; the
        // caller surfaces this as a failure instead of staying silent.
        return result;
      }
      state = nextState.copyWith(isFavorite: result.added > 0);
      return result;
    } catch (e) {
      LoggingService.instance.error('Fullscreen favorite toggle failed: $e');
      return const FavoritesBatchResult.empty();
    }
  }

  /// Update video position (called by video player widget). Identical
  /// positions emit no new state.
  void updateVideoPosition(Duration position) {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    if (currentState.currentPosition == position) {
      return;
    }
    state = currentState.copyWith(currentPosition: position);
  }

  /// Update video duration (called by video player widget). Identical
  /// durations emit no new state.
  void updateVideoDuration(Duration duration) {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    if (currentState.totalDuration == duration) {
      return;
    }
    state = currentState.copyWith(totalDuration: duration);
  }

  /// Update playing state. Identical values emit no new state.
  void updatePlayingState(bool isPlaying) {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return;

    if (currentState.isPlaying == isPlaying) {
      return;
    }
    state = currentState.copyWith(isPlaying: isPlaying);
  }

  /// Single tag snapshot backing an install path: exactly one [TagLookup]
  /// cold read ([getAllTags]) whose result answers both the current-media
  /// and shortcut resolutions below with incoming/rank order preserved.
  Future<_TagSnapshot> _loadTagSnapshot() async {
    final allTags = await _tagLookup.getAllTags();
    return _TagSnapshot(allTags);
  }

  void _invalidateShortcutCache() {
    _shortcutCacheKey = null;
    _cachedShortcutTags = null;
  }

  void _storeShortcutCache(
    List<MediaEntity> mediaList,
    List<TagEntity> shortcutTags,
  ) {
    _shortcutCacheKey = _shortcutCacheKeyFor(mediaList);
    _cachedShortcutTags = shortcutTags;
  }

  String _shortcutCacheKeyFor(List<MediaEntity> mediaList) {
    final buffer = StringBuffer()
      ..write(mediaList.length)
      ..write('|');
    for (final media in mediaList) {
      buffer.write(media.id);
      buffer.write(':');
      buffer.write(media.tagIds.join(','));
      buffer.write(';');
    }
    return buffer.toString();
  }

  Future<List<TagEntity>> _buildShortcutTags(
    List<MediaEntity> mediaList,
  ) async {
    final rankedTagIds = _tagUsageRanker.rank(mediaList);
    if (rankedTagIds.isEmpty) {
      _storeShortcutCache(mediaList, const <TagEntity>[]);
      return const <TagEntity>[];
    }

    final key = _shortcutCacheKeyFor(mediaList);
    final cached = _cachedShortcutTags;
    if (key == _shortcutCacheKey && cached != null) {
      return cached;
    }

    final resolvedTags = await _tagLookup.getTagsByIds(rankedTagIds);
    if (resolvedTags.isEmpty) {
      _storeShortcutCache(mediaList, const <TagEntity>[]);
      return const <TagEntity>[];
    }

    final tagsById = {for (final tag in resolvedTags) tag.id: tag};

    final ordered = [
      for (final tagId in rankedTagIds)
        if (tagsById.containsKey(tagId)) tagsById[tagId]!,
    ];
    _storeShortcutCache(mediaList, ordered);
    return ordered;
  }

  Future<void> _refreshTagCaches() async {
    try {
      await _tagLookup.refresh();
    } catch (error, stackTrace) {
      LoggingService.instance.error(
        'Failed to refresh tag lookup cache: $error',
      );
      LoggingService.instance.debug(
        'Tag lookup refresh stack trace: $stackTrace',
      );
    }

    try {
      await _tagCacheRefresher.refresh();
    } catch (error, stackTrace) {
      LoggingService.instance.error(
        'Failed to refresh tag view models: $error',
      );
      LoggingService.instance.debug(
        'Tag cache refresh stack trace: $stackTrace',
      );
    }
  }

  /// Go to specific media by index. Shares the directory navigation lane with
  /// [nextMedia]/[previousMedia]; paged targets resolve within the active
  /// window without any directory scan.
  Future<void> goToMedia(int index) async {
    if (_pagedSource != null) {
      await _goToPaged(index);
      return;
    }
    final previous = _navigationLane;
    final gate = Completer<void>();
    _navigationLane = gate.future;
    await previous;
    try {
      final currentState = state;
      if (currentState is! FullScreenLoaded || _pagedSource != null) return;

      if (index < 0 || index >= currentState.mediaList.length) return;
      if (index == currentState.currentIndex) return;

      await _commitDirectoryIndex(currentState, index, _viewerGeneration);
    } finally {
      gate.complete();
    }
  }

  Future<void> _goToPaged(int index) async {
    final current = state;
    final window = _pagedWindow;
    if (current is! FullScreenLoaded || window == null || !mounted) {
      return;
    }
    if (index < 0 || index >= window.items.length) return;
    if (index == current.currentIndex && identical(_pagedWindow, window)) {
      return;
    }
    await _commitPagedIndex(current, window, index, _viewerGeneration);
  }

  /// Removes the current media from the in-memory list after it has been
  /// deleted from disk, advancing to the next item (or clamping to the new
  /// last item). Returns `false` when the list becomes empty, signalling that
  /// the viewer should close.
  Future<bool> removeCurrentMedia() async {
    final currentState = state;
    if (currentState is! FullScreenLoaded) return false;

    if (_pagedWindow case final window?) {
      final items = [...window.items]..removeAt(currentState.currentIndex);
      if (items.isEmpty) {
        return false;
      }
      await _installPagedWindow(
        PagedMediaViewerWindow(
          items: items,
          currentIndex: currentState.currentIndex.clamp(0, items.length - 1),
          hasEarlier: window.hasEarlier,
          hasLater: window.hasLater,
        ),
        _viewerGeneration,
      );
      return true;
    }

    final updatedList = [...currentState.mediaList]
      ..removeAt(currentState.currentIndex);

    if (updatedList.isEmpty) {
      return false;
    }

    final newIndex = currentState.currentIndex.clamp(0, updatedList.length - 1);
    final newMedia = updatedList[newIndex];
    final generation = _viewerGeneration;
    final favoriteFuture = _favoritesRepository.isFavorite(newMedia.id);
    final snapshotFuture = _loadTagSnapshot();
    final List<Object> resolved = await Future.wait<Object>([
      favoriteFuture,
      snapshotFuture,
    ]);
    // Generation + selection guards (mirroring [_commitDirectoryIndex]): a
    // concurrent initialize installs the newer list, so this stale completion
    // must not restore the removed-from media or clobber newer ticks with an
    // older snapshot. Returning true keeps the viewer open on the newer
    // state — a stale removal never proved the newer list empty.
    if (!mounted || generation != _viewerGeneration) {
      return true;
    }
    final latest = state;
    if (latest is! FullScreenLoaded ||
        !identical(latest.mediaList, currentState.mediaList) ||
        latest.currentIndex != currentState.currentIndex) {
      return true;
    }
    final snapshot = resolved[1] as _TagSnapshot;
    final newTags = snapshot.resolve(newMedia.tagIds);
    final shortcutTags = snapshot.resolveRanked(updatedList, _tagUsageRanker);
    _storeShortcutCache(updatedList, shortcutTags);

    state = latest.copyWith(
      mediaList: updatedList,
      currentIndex: newIndex,
      isFavorite: resolved[0] as bool,
      currentPosition: Duration.zero,
      totalDuration: Duration.zero,
      isPlaying: newMedia.type.isTimeBased && _playbackSettings.autoplayVideos,
      isMuted: newMedia.type.isTimeBased && _playbackSettings.startMuted,
      isLooping: newMedia.type.isTimeBased && _playbackSettings.loopVideos,
      currentMediaTags: newTags,
      allTags: snapshot.allTags,
      shortcutTags: shortcutTags,
    );

    _loopOverridden = false;
    return true;
  }

  /// Helper method to check if an error is permission-related.
  bool _isPermissionError(String errorMessage) {
    return errorMessage.contains('Operation not permitted') ||
        errorMessage.contains('errno = 1') ||
        errorMessage.contains('Permission denied') ||
        errorMessage.contains('FileSystemError');
  }
}

/// Single resolved tag snapshot for one install/load.
///
/// Produced by exactly one [TagLookup.getAllTags] read so install paths never
/// issue concurrent cold reads. Resolutions preserve the requested order
/// (incoming id order, or usage-rank order) and skip unresolvable ids — the
/// same semantics as [TagLookup.getTagsByIds] without further reads.
class _TagSnapshot {
  _TagSnapshot(this.allTags) : _byId = {for (final tag in allTags) tag.id: tag};

  final List<TagEntity> allTags;
  final Map<String, TagEntity> _byId;

  List<TagEntity> resolve(Iterable<String> ids) {
    final uniqueIds = LinkedHashSet<String>.from(ids);
    return [
      for (final id in uniqueIds)
        if (_byId.containsKey(id)) _byId[id]!,
    ];
  }

  List<TagEntity> resolveRanked(
    List<MediaEntity> mediaList,
    TagUsageRanker ranker,
  ) {
    final rankedTagIds = ranker.rank(mediaList);
    return [
      for (final tagId in rankedTagIds)
        if (_byId.containsKey(tagId)) _byId[tagId]!,
    ];
  }
}

extension on MediaType {
  bool get isImage => this == MediaType.image;
}

/// Summary describing how many tags were added or removed by a batch update.
class TagUpdateResult {
  const TagUpdateResult({required this.addedCount, required this.removedCount});

  final int addedCount;
  final int removedCount;

  bool get hasChanges => addedCount > 0 || removedCount > 0;
}

/// Result of attempting to move to the next or previous media item.
class NavigationAttemptResult {
  const NavigationAttemptResult({
    required this.mediaAdvanced,
    this.directoryTarget,
  });

  final bool mediaAdvanced;
  final DirectoryNavigationTarget? directoryTarget;

  bool get hasDirectoryOption => directoryTarget != null;
}

/// Provider for FullScreenViewModel
final fullScreenViewModelProvider =
    StateNotifierProvider.autoDispose<FullScreenViewModel, FullScreenState>((
      ref,
    ) {
      final viewModel = FullScreenViewModel(
        ref.watch(loadMediaForViewingUseCaseProvider),
        // Watched, not read: the viewer holds this notifier for the whole
        // session, so it must subscribe and keep the auto-dispose view
        // model alive. A bare read leaves it unlistened; it is disposed
        // and every toggle through it silently no-ops on `mounted`.
        // Watching the notifier (not the state) rebuilds this provider
        // only if the notifier instance itself is recreated; per-toggle
        // state changes do not rebuild the viewer. Residual, pre-existing:
        // the viewer heart re-syncs on its own toggle or on navigation,
        // not on a favorite changed elsewhere while it stays on one item.
        ref.watch(favoritesViewModelProvider.notifier),
        ref.watch(favoritesRepositoryProvider),
        ref.watch(assignTagUseCaseProvider),
        ref.watch(tagLookupProvider),
        ref.watch(tagCacheRefresherProvider),
        ref.read(videoPlaybackSettingsProvider),
        tagMutationService: ref.watch(tagMutationServiceProvider),
      );

      ref.listen<PlaybackSettings>(videoPlaybackSettingsProvider, (
        previous,
        next,
      ) {
        viewModel.updatePlaybackPreferences(next);
      });

      return viewModel;
    });
