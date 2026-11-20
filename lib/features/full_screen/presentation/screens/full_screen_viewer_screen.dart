import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../similar_media/presentation/similar_media_navigation.dart';
import '../../../media_library/presentation/models/directory_navigation_target.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../../tagging/presentation/view_models/tags_view_model.dart';
import '../../domain/entities/viewer_state_entity.dart';
import '../../domain/paged_media_viewer_source.dart';
import '../models/full_screen_exit_result.dart';
import '../view_models/full_screen_view_model.dart';
import '../widgets/full_screen_controls_overlay.dart';
import '../widgets/full_screen_image_provider.dart';
import '../widgets/full_screen_image_viewer.dart';
import '../widgets/full_screen_video_player.dart';

import '../../../../shared/widgets/permission_issue_panel.dart';
import '../../../../shared/providers/settings_providers.dart';
import '../../../../shared/widgets/finder_media_actions.dart';
import '../../../../shared/widgets/move_copy_media_action.dart';
import '../../../../shared/widgets/reveal_media_action.dart';
import '../../../../shared/widgets/shortcut_help_overlay.dart';
import '../../../../shared/widgets/tag_selection_dialog.dart';
import '../../../../core/constants/ui_constants.dart';
import '../../../../core/services/file_transfer_result.dart';
import '../../../../core/utils/file_size_formatter.dart';
import '../../../../shared/widgets/delete_media_action.dart';
import '../../../../shared/utils/tag_mutation_service.dart';
import '../../../../shared/utils/playback_speed_policy.dart';
import '../../../tagging/presentation/widgets/tag_creation_dialog.dart';

import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

/// Full-screen media viewer screen
class FullScreenViewerScreen extends ConsumerStatefulWidget {
  const FullScreenViewerScreen({
    super.key,
    required this.directoryPath,
    this.directoryName,
    this.initialMediaId,
    this.bookmarkData,
    this.mediaList,
    this.siblingDirectories,
    this.currentDirectoryIndex,
    this.neighborMediaGetter,
    this.activePlayerMediaId,
  }) : pagedSource = null,
       initialAssetId = null;

  const FullScreenViewerScreen.collection({
    super.key,
    required PagedMediaViewerSource source,
    required String assetId,
    this.neighborMediaGetter,
    this.activePlayerMediaId,
  }) : pagedSource = source,
       initialAssetId = assetId,
       directoryPath = '',
       directoryName = null,
       initialMediaId = null,
       bookmarkData = null,
       mediaList = null,
       siblingDirectories = null,
       currentDirectoryIndex = null;

  final PagedMediaViewerSource? pagedSource;
  final String? initialAssetId;

  final String directoryPath;
  final String? directoryName;
  final String? initialMediaId;
  final String? bookmarkData;
  final List<MediaEntity>? mediaList;
  final List<DirectoryNavigationTarget>? siblingDirectories;
  final int? currentDirectoryIndex;

  /// Optional neighbor getter for precaching (usually
  /// `viewModel.neighborMediaGetter`). Null falls back to reading the
  /// loaded media list directly (see [resolveFullScreenNeighbor]).
  final MediaEntity? Function(int offset)? neighborMediaGetter;

  /// Names the media item the shared player should currently drive. Null
  /// (the default) is a no-op that drives the on-screen media (see
  /// [shouldDriveFullScreenPlayer]).
  final String? activePlayerMediaId;

  @override
  ConsumerState<FullScreenViewerScreen> createState() =>
      _FullScreenViewerScreenState();
}

class _FullScreenViewerScreenState
    extends ConsumerState<FullScreenViewerScreen> {
  bool _showControls = true;
  bool _removingMembership = false;
  late final FullScreenViewModel _viewModel;
  Timer? _hideControlsTimer;
  final GlobalKey<FullScreenVideoPlayerState> _videoPlayerKey =
      GlobalKey<FullScreenVideoPlayerState>();
  late final FocusNode _focusNode;
  Offset? _swipeStartPosition;
  Offset? _swipeLatestPosition;
  int? _swipePointerId;
  Stopwatch? _swipeStopwatch;

  // Neighbor precache bookkeeping: only the immediate previous/next eligible
  // images are ever scheduled, keyed by the current item identity so playback
  // ticks and hover never reschedule. [_precacheGeneration] discards obsolete
  // pending work on rapid navigation; the in-flight set bounds concurrent
  // decodes; failures are swallowed without touching viewer state.
  int _precacheGeneration = 0;
  String? _lastPrecacheKey;
  final Set<String> _precacheDone = <String>{};
  final Set<String> _precacheInFlight = <String>{};

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _viewModel = ref.read(fullScreenViewModelProvider.notifier);
    _initializeViewer();
  }

  Future<void> _initializeViewer() async {
    if (widget.pagedSource case final source?) {
      await _viewModel.initializePaged(source, widget.initialAssetId!);
      return;
    }
    await _viewModel.initialize(
      widget.directoryPath,
      directoryName: widget.directoryName,
      initialMediaId: widget.initialMediaId,
      bookmarkData: widget.bookmarkData,
      mediaList: widget.mediaList,
      siblingDirectories: widget.siblingDirectories,
      currentDirectoryIndex: widget.currentDirectoryIndex,
    );
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _videoPlayerKey.currentState?.stopPlayback();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pagedSource
        case final OrganizationalPagedMediaViewerSource source) {
      if (ref.watch(activeProfileIdProvider) != source.profileId) {
        return Scaffold(
          body: Center(
            child: TextButton(
              onPressed: _popWithResult,
              child: const Text('Profile changed. Close collection viewer.'),
            ),
          ),
        );
      }
    }
    // Narrow top-level selection: the scaffold chrome only rebuilds when the
    // viewer switches kind (initial/loading/loaded/revoked/error), never on
    // playback position ticks or hover.
    final stateKind = ref.watch(
      fullScreenViewModelProvider.select(
        (state) => switch (state) {
          FullScreenInitial() => _FullScreenKind.initial,
          FullScreenLoading() => _FullScreenKind.loading,
          FullScreenLoaded() => _FullScreenKind.loaded,
          FullScreenPermissionRevoked() => _FullScreenKind.revoked,
          FullScreenError() => _FullScreenKind.error,
        },
      ),
    );
    // Neighbor precache trigger: identity key only. Position ticks and hover
    // leave the key unchanged, so they never reschedule precache. The key is
    // a record (value equality, no per-evaluation string interpolation) since
    // this select re-evaluates on every state emission including ticks.
    ref.listen<({String id, String path})?>(
      fullScreenViewModelProvider.select(
        (state) => state is FullScreenLoaded
            ? (id: state.currentMedia.id, path: state.currentMedia.path)
            : null,
      ),
      (previous, next) {
        if (next != null && next != previous) {
          _scheduleNeighborPrecache();
        }
      },
    );
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Stack(
          children: [
            // Main content
            Positioned.fill(
              child: switch (stateKind) {
                _FullScreenKind.initial || _FullScreenKind.loading => Center(
                  child: CircularProgressIndicator(
                    color: colorScheme.onSurface,
                  ),
                ),
                _FullScreenKind.loaded => _buildLoadedContent(colorScheme),
                _FullScreenKind.revoked => _buildPermissionRevoked(),
                _FullScreenKind.error => const _FullScreenErrorMessage(),
              },
            ),

            // Overlay controls: metadata/actions and timeline live in
            // narrowly-selected Consumer subtrees inside the overlay, so
            // position-only updates rebuild just the timeline controls.
            if (stateKind == _FullScreenKind.loaded && _showControls)
              FullScreenControlsOverlay(
                onClose: _popWithResult,
                onHelp: () => unawaited(_showShortcutHelp()),
                onToggleFavorite: _toggleFavoriteAndRefreshTags,
                onEditTags: _openTagEditor,
                onRemoveMembership: () =>
                    unawaited(_removeCurrentCollectionMember()),
                onTransfer: _handleOverlayTransfer,
                onDelete: (media) =>
                    unawaited(_handleDeleteCurrentMedia(media)),
                onTagTapped: _handleTagChipTapped,
                onNext: () => unawaited(_handleNextNavigation()),
                onPrevious: () => unawaited(_handlePreviousNavigation()),
                onSeek: _handleSeek,
                removingMembership: _removingMembership,
                activeMediaId: widget.activePlayerMediaId,
              ),
          ],
        ),
      ),
    );
  }

  /// Loaded branch: shows the unavailable-member notice when the paged
  /// window flags the current asset, otherwise the selective media content.
  /// Watches only the current index, so timeline ticks never rebuild this.
  Widget _buildLoadedContent(ColorScheme colorScheme) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(
          fullScreenViewModelProvider.select(
            (state) => state is FullScreenLoaded ? state.currentIndex : -1,
          ),
        );
        final viewModel = ref.read(fullScreenViewModelProvider.notifier);
        final loaded = ref.read(fullScreenViewModelProvider);
        if (loaded is! FullScreenLoaded) {
          return Center(
            child: CircularProgressIndicator(color: colorScheme.onSurface),
          );
        }
        if (!viewModel.currentAssetAvailable) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'This collection member is unavailable.\n${loaded.currentMedia.path}',
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurface),
              ),
            ),
          );
        }
        return _buildMediaContent();
      },
    );
  }

  void _handleOverlayTransfer(TransferMode mode) {
    final state = ref.read(fullScreenViewModelProvider);
    if (state is FullScreenLoaded) {
      unawaited(_handleTransferCurrentMedia(state.currentMedia, mode));
    }
  }

  /// Schedules precache of the immediate previous/next eligible images.
  ///
  /// Keyed strictly by current-item identity: playback ticks and hover leave
  /// the key unchanged, so they never reschedule. Work is deduplicated
  /// ([_lastPrecacheKey], [_precacheDone]), bounded to the two neighbors
  /// with at most two in flight, obsolete pending callbacks are discarded
  /// via [_precacheGeneration], and decode failures are swallowed without
  /// replacing viewer state.
  void _scheduleNeighborPrecache() {
    final current = ref.read(fullScreenViewModelProvider);
    if (current is! FullScreenLoaded) {
      return;
    }
    final key = '${current.currentMedia.id}\n${current.currentMedia.path}';
    if (key == _lastPrecacheKey) {
      return;
    }
    _lastPrecacheKey = key;
    final generation = ++_precacheGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _precacheGeneration) {
        return;
      }
      final latest = ref.read(fullScreenViewModelProvider);
      if (latest is! FullScreenLoaded) {
        return;
      }
      if ('${latest.currentMedia.id}\n${latest.currentMedia.path}' != key) {
        return;
      }
      final mediaQuery = MediaQuery.maybeOf(context);
      final cacheWidth = fullScreenDecodeWidth(
        viewportWidth: mediaQuery?.size.width ?? 0,
        devicePixelRatio: mediaQuery?.devicePixelRatio ?? 1,
      );
      for (final offset in const <int>[-1, 1]) {
        if (_precacheInFlight.length >= 2) {
          break;
        }
        final neighbor = resolveFullScreenNeighbor(
          mediaList: latest.mediaList,
          currentIndex: latest.currentIndex,
          offset: offset,
          neighborGetter: widget.neighborMediaGetter,
        );
        if (neighbor == null) {
          continue;
        }
        final neighborKey = '${neighbor.id}\n${neighbor.path}';
        if (neighborKey == key ||
            _precacheDone.contains(neighborKey) ||
            _precacheInFlight.contains(neighborKey)) {
          continue;
        }
        _precacheInFlight.add(neighborKey);
        final provider = fullScreenImageProvider(
          neighbor,
          cacheWidth: cacheWidth,
        );
        unawaited(
          precacheImage(provider, context).then<void>(
            (_) {
              _precacheInFlight.remove(neighborKey);
              if (!mounted || generation != _precacheGeneration) {
                return;
              }
              _precacheDone.add(neighborKey);
              if (_precacheDone.length > 24) {
                _precacheDone.remove(_precacheDone.first);
              }
            },
            onError: (Object _, StackTrace __) {
              _precacheInFlight.remove(neighborKey);
            },
          ),
        );
      }
    });
  }

  /// Media surface subtree. Selects identity (id/path/type/tag-list
  /// instance) plus the playback settings the player must observe — never
  /// position/duration, so ticks rebuild only the timeline overlay.
  /// Same-ID path or tag changes still rebuild: a path change swaps the
  /// path value and every tag mutation installs a new tagIds list instance
  /// (see TagMutationService.toggleTagForMedia and
  /// FullScreenViewModel.setTagsForCurrentMedia), while position-only
  /// updates reuse the identical list via copyWith — so selecting the list
  /// itself (identity equality) fires exactly when tags change and costs no
  /// per-tick join allocation.
  Widget _buildMediaContent() {
    return Consumer(
      builder: (context, ref, _) {
        final selection = ref.watch(
          fullScreenViewModelProvider.select(
            (state) => state is FullScreenLoaded
                ? (
                    id: state.currentMedia.id,
                    path: state.currentMedia.path,
                    type: state.currentMedia.type,
                    tagIds: state.currentMedia.tagIds,
                    isPlaying: state.isPlaying,
                    isMuted: state.isMuted,
                    isLooping: state.isLooping,
                    playbackSpeed: state.playbackSpeed,
                  )
                : null,
          ),
        );
        if (selection == null) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white),
          );
        }
        final loaded = ref.read(fullScreenViewModelProvider);
        if (loaded is! FullScreenLoaded) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white),
          );
        }
        final media = loaded.currentMedia;
        if (media.id != selection.id || media.path != selection.path) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white),
          );
        }
        return _buildMediaSurface(media);
      },
    );
  }

  Widget _buildMediaSurface(MediaEntity media) {
    final colorScheme = Theme.of(context).colorScheme;
    final isMobilePlatform = _isMobilePlatform();

    return Listener(
      onPointerDown: isMobilePlatform ? _handleSwipeStart : null,
      onPointerMove: isMobilePlatform ? _handleSwipeUpdate : null,
      onPointerUp: isMobilePlatform ? _handleSwipeEnd : null,
      onPointerCancel: isMobilePlatform ? _handleSwipeCancel : null,
      child: GestureDetector(
        onLongPress: () =>
            _showMediaInfo(media), // Long-press to show media info
        onSecondaryTap: () =>
            _showContextMenu(media), // Right-click context menu
        child: MouseRegion(
          onHover: (_) {
            _hideControlsTimer?.cancel();
            // Avoid redundant rebuilds when the controls are already visible.
            if (!_showControls) {
              setState(() => _showControls = true);
            }
          },
          onExit: (_) {
            _hideControlsTimer?.cancel();
            _hideControlsTimer = Timer(const Duration(seconds: 3), () {
              if (mounted) setState(() => _showControls = false);
            });
          },
          child: switch (media.type) {
            MediaType.image => FullScreenImageViewer(
              media: media,
              onToggleControls: () =>
                  setState(() => _showControls = !_showControls),
              activeMediaId: widget.activePlayerMediaId,
            ),
            MediaType.video => _buildVideoContent(media),
            MediaType.audio => _buildVideoContent(media),
            MediaType.text => Center(
              child: Text(
                'Text file viewing not implemented',
                style: TextStyle(color: colorScheme.onSurface),
              ),
            ),
            MediaType.directory => Center(
              child: Text(
                'Directory viewing not supported',
                style: TextStyle(color: colorScheme.onSurface),
              ),
            ),
          },
        ),
      ),
    );
  }

  void _showMediaInfo(MediaEntity media) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(media.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Path: ${media.path}'),
            Text('Type: ${media.type.name}'),
            Text('Size: ${formatFileSize(media.size)}'),
            Text('Modified: ${_formatDate(media.lastModified)}'),
            if (media.tagIds.isNotEmpty) Text('Tags: ${media.tagIds.length}'),
          ],
        ),
        actions: [
          TextButton(onPressed: _popWithResult, child: const Text('Close')),
        ],
      ),
    );
  }

  void _showContextMenu(MediaEntity media) {
    if (!_viewModel.currentAssetAvailable) {
      showMenu<void>(
        context: context,
        position: UiPosition.contextMenu,
        items: <PopupMenuEntry<void>>[
          if (_viewModel.canRemoveCurrentMembership)
            PopupMenuItem<void>(
              onTap: _removeCurrentCollectionMember,
              child: const Text('Remove from collection'),
            ),
          PopupMenuItem<void>(
            onTap: () => copyMediaPath(context, media),
            child: const Text('Copy path'),
          ),
        ],
      );
      return;
    }
    final viewerState = ref.read(fullScreenViewModelProvider);
    final framePosition = viewerState is FullScreenLoaded
        ? viewerState.currentPosition
        : null;
    showMenu(
      context: context,
      position: UiPosition.contextMenu,
      items: [
        if (_viewModel.canRemoveCurrentMembership)
          PopupMenuItem(
            onTap: _removeCurrentCollectionMember,
            child: const Text('Remove from collection'),
          ),
        PopupMenuItem(
          child: const Text('Info'),
          onTap: () => _showMediaInfo(media),
        ),
        if (Platform.isMacOS &&
            (media.type == MediaType.image || media.type == MediaType.video))
          PopupMenuItem(
            child: const Text('Search for Similar Media'),
            onTap: () => unawaited(_searchSimilarMedia(media)),
          ),
        if (Platform.isMacOS &&
            media.type == MediaType.video &&
            framePosition != null)
          PopupMenuItem(
            child: const Text('Search using this frame'),
            onTap: () => unawaited(
              _searchSimilarMedia(media, sourceTimestamp: framePosition),
            ),
          ),
        PopupMenuItem(
          child: const Text('Favorite'),
          onTap: () => _toggleFavoriteAndRefreshTags(),
        ),
        PopupMenuItem(
          // Tagging was already here by button and by shortcut, but not in the
          // menu people now reach for.
          onTap: () => _openTagEditor(media),
          child: const Text('Tag…'),
        ),
        PopupMenuItem(
          // `media` is the item on screen right now, which after paging through
          // a tag's results may live in a different directory than the one this
          // viewer was opened with.
          onTap: () => revealMediaInLibrary(context, media),
          child: const Text('Go to directory'),
        ),
        if (supportsFinderActions)
          PopupMenuItem(
            onTap: () => revealMediaInFinder(context, media),
            child: const Text('Reveal in Finder'),
          ),
        PopupMenuItem(
          onTap: () => copyMediaPath(context, media),
          child: const Text('Copy path'),
        ),
        if (Platform.isMacOS) ...[
          PopupMenuItem(
            onTap: () => _handleTransferCurrentMedia(media, TransferMode.move),
            child: const Text('Move to…'),
          ),
          PopupMenuItem(
            onTap: () => _handleTransferCurrentMedia(media, TransferMode.copy),
            child: const Text('Copy to…'),
          ),
          PopupMenuItem(
            onTap: () => _handleDeleteCurrentMedia(media),
            child: const Text('Move to Trash'),
          ),
        ],
      ],
    );
  }

  Future<void> _removeCurrentCollectionMember() async {
    if (_removingMembership || !_collectionScopeIsCurrent) {
      return;
    }
    setState(() => _removingMembership = true);
    try {
      _videoPlayerKey.currentState?.stopPlayback();
      final hasMore = await _viewModel.removeCurrentMembership();
      if (!mounted || !_collectionScopeIsCurrent) {
        return;
      }
      ref.read(collectionsRevisionProvider.notifier).state++;
      if (!hasMore) {
        _popWithResult();
      }
    } catch (error) {
      if (mounted) {
        _showTagFeedback('Could not remove membership: $error', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _removingMembership = false);
      }
    }
  }

  bool get _collectionScopeIsCurrent =>
      widget.pagedSource is! OrganizationalPagedMediaViewerSource ||
      (widget.pagedSource as OrganizationalPagedMediaViewerSource).profileId ==
          ref.read(activeProfileIdProvider);

  Future<void> _searchSimilarMedia(
    MediaEntity media, {
    Duration? sourceTimestamp,
  }) async {
    _viewModel.updatePlayingState(false);
    if (!mounted) {
      return;
    }
    await openSimilarMediaSearch(
      context,
      media: media.copyWith(
        bookmarkData: media.bookmarkData ?? widget.bookmarkData,
      ),
      sourceTimestamp: sourceTimestamp,
    );
  }

  /// Moves or copies the current media into another folder.
  ///
  /// A move takes the item out of this directory, so the viewer advances past
  /// it; a copy leaves it where it is, so the viewer stays put.
  Future<void> _handleTransferCurrentMedia(
    MediaEntity media,
    TransferMode mode,
  ) async {
    // Pick the destination before touching playback: the user may cancel, and
    // stopping a video they are still watching would be rude.
    final transferred = await pickDestinationAndTransferMedia(
      context,
      media,
      mode: mode,
    );
    if (transferred == null || !mounted) {
      return;
    }

    // The grid behind us updates itself from the mutation the transfer
    // published; it does not need to be torn down and rescanned.
    if (mode == TransferMode.copy) {
      // The item on screen is untouched by a copy.
      _focusNode.requestFocus();
      return;
    }

    // A cross-volume move unlinks the file underneath the player, so let go of
    // it before advancing.
    _videoPlayerKey.currentState?.stopPlayback();
    final hasMore = await _viewModel.removeCurrentMedia();
    if (!mounted) {
      return;
    }
    if (hasMore) {
      _focusNode.requestFocus();
    } else {
      _popWithResult();
    }
  }

  /// Moves the current media to the Trash and advances the viewer (closing it
  /// when nothing is left). The grid behind us drops the item from the mutation
  /// the delete published, so it is already correct on return.
  Future<void> _handleDeleteCurrentMedia(MediaEntity media) async {
    _videoPlayerKey.currentState?.stopPlayback();
    final deleted = await confirmAndDeleteMedia(context, media);
    if (!deleted || !mounted) {
      return;
    }

    final hasMore = await _viewModel.removeCurrentMedia();
    if (!mounted) {
      return;
    }
    if (hasMore) {
      _focusNode.requestFocus();
    } else {
      _popWithResult();
    }
  }

  Future<void> _toggleFavoriteAndRefreshTags() async {
    final outcome = await _viewModel.toggleFavorite();
    if (!mounted) {
      return;
    }
    // Surface the outcome: a null outcome means nothing to report (the
    // viewer was not on a loaded item, or it navigated away mid-toggle
    // while the store still committed). Anything else completed, so the
    // user gets confirmation or — critically — a visible failure instead
    // of a silent no-op.
    if (outcome != null) {
      _showTagFeedback(
        outcome.hasChanges
            ? (outcome.added > 0
                  ? 'Added to favorites'
                  : 'Removed from favorites')
            : 'Couldn\'t update favorite. Please try again.',
        isError: !outcome.hasChanges,
      );
    }
    await ref.read(tagsViewModelProvider.notifier).refreshFavorites();
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _handleTagChipTapped(TagEntity tag) async {
    try {
      final result = await _viewModel.toggleTagOnCurrentMedia(tag);
      if (!mounted) {
        return;
      }

      final message = switch (result.outcome) {
        TagMutationOutcome.added => 'Added "${tag.name}"',
        TagMutationOutcome.removed => 'Removed "${tag.name}"',
        TagMutationOutcome.unchanged => 'No changes to "${tag.name}"',
      };
      _showTagFeedback(message);
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showTagFeedback('Failed to update "${tag.name}": $error', isError: true);
    }
  }

  void _showTagFeedback(String message, {bool isError = false}) {
    if (!mounted) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final colorScheme = Theme.of(context).colorScheme;
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? colorScheme.error : colorScheme.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleTagShortcut(TagEntity tag) async {
    await _handleTagChipTapped(tag);
  }

  bool _isPrimaryModifierPressed(Set<LogicalKeyboardKey> pressed) {
    return pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
  }

  bool _isAltPressed(Set<LogicalKeyboardKey> pressed) {
    return pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
  }

  int? _digitLogicalKeyToIndex(LogicalKeyboardKey key) {
    switch (key) {
      case LogicalKeyboardKey.digit1:
      case LogicalKeyboardKey.numpad1:
        return 0;
      case LogicalKeyboardKey.digit2:
      case LogicalKeyboardKey.numpad2:
        return 1;
      case LogicalKeyboardKey.digit3:
      case LogicalKeyboardKey.numpad3:
        return 2;
      case LogicalKeyboardKey.digit4:
      case LogicalKeyboardKey.numpad4:
        return 3;
      case LogicalKeyboardKey.digit5:
      case LogicalKeyboardKey.numpad5:
        return 4;
      case LogicalKeyboardKey.digit6:
      case LogicalKeyboardKey.numpad6:
        return 5;
      case LogicalKeyboardKey.digit7:
      case LogicalKeyboardKey.numpad7:
        return 6;
      case LogicalKeyboardKey.digit8:
      case LogicalKeyboardKey.numpad8:
        return 7;
      case LogicalKeyboardKey.digit9:
      case LogicalKeyboardKey.numpad9:
        return 8;
      case LogicalKeyboardKey.digit0:
      case LogicalKeyboardKey.numpad0:
        return 9;
      default:
        return null;
    }
  }

  bool _isQuestionMark(KeyEvent event) {
    if (event.character == '?') {
      return true;
    }

    if (event.logicalKey == LogicalKeyboardKey.slash) {
      final pressed = HardwareKeyboard.instance.logicalKeysPressed;
      return pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
    }

    return false;
  }

  Future<void> _showShortcutHelp() async {
    await ShortcutHelpOverlay.show(context);
    if (mounted) {
      _focusNode.requestFocus();
    }
  }

  /// Player subtree. Selects playback settings only — never position or
  /// duration — so timeline ticks update the overlay without rebuilding (or
  /// re-creating the controller of) the player, while real setting changes
  /// still reach it. Tracks same-ID path changes via the path.
  Widget _buildVideoContent(MediaEntity media) {
    return Consumer(
      builder: (context, ref, _) {
        final selection = ref.watch(
          fullScreenViewModelProvider.select(
            (state) =>
                state is FullScreenLoaded &&
                    state.currentMedia.id == media.id &&
                    state.currentMedia.path == media.path
                ? (
                    isPlaying: state.isPlaying,
                    isMuted: state.isMuted,
                    isLooping: state.isLooping,
                    playbackSpeed: state.playbackSpeed,
                  )
                : null,
          ),
        );
        if (selection == null) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white),
          );
        }
        // Only drive the player for the active item; the default null
        // input keeps driving the on-screen media.
        final drivePlayer = shouldDriveFullScreenPlayer(
          currentMediaId: media.id,
          activeMediaId: widget.activePlayerMediaId,
        );

        return FullScreenVideoPlayer(
          key: _videoPlayerKey,
          media: media,
          isPlaying: drivePlayer && selection.isPlaying,
          isMuted: selection.isMuted,
          isLooping: selection.isLooping,
          playbackSpeed: selection.playbackSpeed,
          onPositionUpdate: _viewModel.updateVideoPosition,
          onDurationUpdate: _viewModel.updateVideoDuration,
          onPlayingStateUpdate: _viewModel.updatePlayingState,
          onPlaybackSpeedRejected: _handlePlaybackSpeedRejected,
        );
      },
    );
  }

  void _handlePlaybackSpeedRejected(
    double attemptedSpeed,
    double fallbackSpeed,
  ) {
    if (!mounted) {
      return;
    }

    _viewModel.setPlaybackSpeed(fallbackSpeed);
    _showTagFeedback(
      '${PlaybackSpeedPolicy.format(attemptedSpeed)}x playback is not '
      'supported for this media. Restored '
      '${PlaybackSpeedPolicy.format(fallbackSpeed)}x.',
      isError: true,
    );
  }

  void _handleSeek(Duration position) {
    _videoPlayerKey.currentState?.seekTo(position);
    _viewModel.seekTo(position);
  }

  bool _isMobilePlatform() {
    return Platform.isAndroid || Platform.isIOS;
  }

  void _handleSwipeStart(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch || _swipePointerId != null) {
      return;
    }

    _swipePointerId = event.pointer;
    _swipeStartPosition = event.position;
    _swipeLatestPosition = event.position;
    _swipeStopwatch = Stopwatch()..start();
  }

  void _handleSwipeUpdate(PointerMoveEvent event) {
    if (event.pointer != _swipePointerId) {
      return;
    }

    _swipeLatestPosition = event.position;
  }

  void _handleSwipeEnd(PointerUpEvent event) {
    if (event.pointer != _swipePointerId) {
      return;
    }

    final start = _swipeStartPosition;
    final end = _swipeLatestPosition ?? event.position;
    final elapsedMs = _swipeStopwatch?.elapsedMilliseconds ?? 0;
    _resetSwipeTracking();

    if (start == null || elapsedMs == 0) {
      return;
    }

    final delta = end - start;
    final absDx = delta.dx.abs();
    final absDy = delta.dy.abs();
    final velocity = delta.distance / elapsedMs;
    const minSwipeDistance = 150.0;
    const minSwipeVelocity = 0.25;

    if (absDx > absDy &&
        absDx > minSwipeDistance &&
        velocity > minSwipeVelocity) {
      if (delta.dx < 0) {
        unawaited(_handleNextNavigation());
      } else {
        unawaited(_handlePreviousNavigation());
      }
      return;
    }

    if (delta.dy > minSwipeDistance &&
        absDy > absDx &&
        velocity > minSwipeVelocity) {
      _popWithResult();
    }
  }

  void _handleSwipeCancel(PointerCancelEvent event) {
    if (event.pointer != _swipePointerId) {
      return;
    }

    _resetSwipeTracking();
  }

  void _resetSwipeTracking() {
    _swipePointerId = null;
    _swipeStartPosition = null;
    _swipeLatestPosition = null;
    _swipeStopwatch?.stop();
    _swipeStopwatch = null;
  }

  Future<void> _promptDirectoryNavigation(
    DirectoryNavigationTarget target, {
    required bool forward,
  }) async {
    final directionLabel = forward ? 'next' : 'previous';
    final shouldNavigate =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Continue to sibling directory?'),
            content: Text(
              'You have reached the ${forward ? 'end' : 'beginning'} of this directory. Go to the $directionLabel directory "${target.name}"?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Stay'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Go'),
              ),
            ],
          ),
        ) ??
        false;

    if (shouldNavigate) {
      await _viewModel.navigateToDirectoryTarget(target, startAtEnd: !forward);
    }
  }

  Future<void> _handleNextNavigation() async {
    if (_removingMembership || !_collectionScopeIsCurrent) {
      return;
    }
    final navigationResult = await _viewModel.nextMedia();
    if (!navigationResult.mediaAdvanced &&
        navigationResult.hasDirectoryOption &&
        navigationResult.directoryTarget != null) {
      await _handleSiblingDirectoryNavigation(
        navigationResult.directoryTarget!,
        forward: true,
      );
    }
  }

  Future<void> _handlePreviousNavigation() async {
    if (_removingMembership || !_collectionScopeIsCurrent) {
      return;
    }
    final navigationResult = await _viewModel.previousMedia();
    if (!navigationResult.mediaAdvanced &&
        navigationResult.hasDirectoryOption &&
        navigationResult.directoryTarget != null) {
      await _handleSiblingDirectoryNavigation(
        navigationResult.directoryTarget!,
        forward: false,
      );
    }
  }

  Future<void> _handleSiblingDirectoryNavigation(
    DirectoryNavigationTarget target, {
    required bool forward,
  }) async {
    final autoNavigate = ref.read(autoNavigateSiblingDirectoriesProvider);
    if (autoNavigate) {
      await _viewModel.navigateToDirectoryTarget(target, startAtEnd: !forward);
      return;
    }

    await _promptDirectoryNavigation(target, forward: forward);
  }

  void _popWithResult() {
    _videoPlayerKey.currentState?.stopPlayback();
    final currentDirectory = _viewModel.currentDirectory;
    if (currentDirectory == null) {
      Navigator.of(context).pop();
      return;
    }

    Navigator.of(context).pop(
      FullScreenExitResult(
        currentDirectory: currentDirectory,
        currentDirectoryIndex: _viewModel.currentDirectoryIndex,
        siblingDirectories: _viewModel.siblingDirectories,
      ),
    );
  }

  /// Opens the tag editor for [media].
  ///
  /// Reached from the overlay button, the keyboard shortcut, and the right-click
  /// menu — takes the media rather than the whole viewer state so all three can
  /// call it.
  Future<void> _openTagEditor(MediaEntity media) async {
    final result = await showDialog<TagUpdateResult>(
      context: context,
      builder: (context) => TagSelectionDialog<TagUpdateResult>(
        title: 'Edit Tags',
        assignmentTargetLabel: 'Assign tags to "${media.name}"',
        initialSelectedTagIds: media.tagIds,
        onConfirm: (selectedIds) =>
            _viewModel.setTagsForCurrentMedia(selectedIds),
        confirmLabel: 'Save Tags',
        cancelLabel: 'Close',
        cancelResult: null,
        showCreateButton: true,
        onCreateTag: (context) => TagCreationDialog.show(context),
        showDeleteButtons: false,
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    final message = (result.addedCount == 0 && result.removedCount == 0)
        ? 'No tag changes applied'
        : 'Updated tags (${result.addedCount} added, ${result.removedCount} removed)';
    _showTagFeedback(message);
  }

  Widget _buildPermissionRevoked() {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: PermissionIssuePanel(
        message: 'The permissions for this directory are no longer available.',
        helpText:
            'This can happen when security-scoped bookmarks expire or when directory permissions change.',
        footerText:
            'Return to the media grid and re-select the directory to restore full access.',
        recoverLabel: 'Try to Recover',
        recoverIcon: Icons.refresh,
        backLabel: 'Back to Grid',
        backIcon: Icons.arrow_back,
        accentColor: colorScheme.error,
        backgroundColor: colorScheme.surface.withValues(alpha: 0.9),
        borderColor: colorScheme.error,
        onRecover: () async {
          final directory = _viewModel.currentDirectory;
          final success = await _viewModel.attemptPermissionRecovery(
            directory?.path ?? widget.directoryPath,
            bookmarkData: directory?.bookmarkData ?? widget.bookmarkData,
          );

          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  success
                      ? 'Access recovered successfully!'
                      : 'Recovery failed. Please go back and re-select the directory.',
                ),
                backgroundColor: success
                    ? colorScheme.primary
                    : colorScheme.error,
              ),
            );
          }
        },
        onBack: _popWithResult,
      ),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!_collectionScopeIsCurrent || _removingMembership) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        _popWithResult();
      }
      return KeyEventResult.handled;
    }

    if (_isQuestionMark(event)) {
      unawaited(_showShortcutHelp());
      return KeyEventResult.handled;
    }

    final state = ref.read(fullScreenViewModelProvider);
    if (state is! FullScreenLoaded) return KeyEventResult.ignored;

    final pressedKeys = HardwareKeyboard.instance.logicalKeysPressed;
    if (!_viewModel.currentAssetAvailable &&
        event.logicalKey != LogicalKeyboardKey.escape &&
        event.logicalKey != LogicalKeyboardKey.arrowLeft &&
        event.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.handled;
    }
    if (_isPrimaryModifierPressed(pressedKeys) && _isAltPressed(pressedKeys)) {
      final shortcutIndex = _digitLogicalKeyToIndex(event.logicalKey);
      if (shortcutIndex != null && shortcutIndex < state.shortcutTags.length) {
        unawaited(_handleTagShortcut(state.shortcutTags[shortcutIndex]));
        return KeyEventResult.handled;
      }
    }

    // Checked ahead of the switch below, which ignores modifiers: bare M and L
    // are already mute and loop, so the transfer shortcuts have to be the
    // command-key variants.
    if (Platform.isMacOS && _isPrimaryModifierPressed(pressedKeys)) {
      switch (event.logicalKey) {
        case LogicalKeyboardKey.keyM:
          unawaited(
            _handleTransferCurrentMedia(state.currentMedia, TransferMode.move),
          );
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyD:
          unawaited(
            _handleTransferCurrentMedia(state.currentMedia, TransferMode.copy),
          );
          return KeyEventResult.handled;
      }
    }

    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        _popWithResult();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        unawaited(_handlePreviousNavigation());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        unawaited(_handleNextNavigation());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.home:
        if (state.mediaList.isNotEmpty) {
          _viewModel.goToMedia(0);
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.end:
        if (state.mediaList.isNotEmpty) {
          _viewModel.goToMedia(state.mediaList.length - 1);
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageUp:
        final newIndex = (state.currentIndex - 10).clamp(
          0,
          state.mediaList.length - 1,
        );
        _viewModel.goToMedia(newIndex);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageDown:
        final newIndex = (state.currentIndex + 10).clamp(
          0,
          state.mediaList.length - 1,
        );
        _viewModel.goToMedia(newIndex);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.space:
        if (state.currentMedia.type.isTimeBased) {
          _viewModel.togglePlayPause();
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyM:
        if (state.currentMedia.type.isTimeBased) {
          _viewModel.toggleMute();
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyL:
        if (state.currentMedia.type.isTimeBased) {
          _viewModel.toggleLoop();
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyF:
        _toggleFavoriteAndRefreshTags();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyI:
        _showMediaInfo(state.currentMedia);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.delete:
      case LogicalKeyboardKey.backspace:
        if (Platform.isMacOS) {
          unawaited(_handleDeleteCurrentMedia(state.currentMedia));
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      case LogicalKeyboardKey.f11:
        // Toggle full-screen (though already full-screen, could toggle immersive mode)
        setState(() => _showControls = !_showControls);
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }
}

/// Coarse viewer kind watched by the scaffold chrome. Changing kind rebuilds
/// the shell; everything finer-grained (position ticks, tags, settings)
/// rebuilds only its own selective subtree.
enum _FullScreenKind { initial, loading, loaded, revoked, error }

/// Error branch. Selects only the message, so unrelated updates never
/// rebuild it.
class _FullScreenErrorMessage extends ConsumerWidget {
  const _FullScreenErrorMessage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = ref.watch(
      fullScreenViewModelProvider.select(
        (state) => state is FullScreenError ? state.message : 'Unknown error',
      ),
    );
    return Center(
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      ),
    );
  }
}
