import 'dart:async';

import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/features/collections/presentation/save_to_collection.dart';

import '../../../../core/constants/ui_constants.dart';
import '../../../../core/utils/file_utils.dart';
import '../../../../core/utils/file_size_formatter.dart';
import '../../../../core/services/directory_picker_service.dart';
import '../../../../shared/providers/grid_columns_provider.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/providers/settings_providers.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../../../shared/utils/grid_scroll_offset.dart';
import '../../../../core/services/file_transfer_result.dart';
import '../../../../shared/widgets/delete_media_action.dart';
import '../../../../shared/widgets/media_marquee_selector.dart';
import '../../../../shared/widgets/move_copy_media_action.dart';
import '../../../../shared/widgets/permission_issue_panel.dart';
import '../../../../shared/widgets/shortcut_help_overlay.dart';

import '../../../favorites/presentation/view_models/favorites_view_model.dart';
import '../../../full_screen/presentation/screens/full_screen_viewer_screen.dart';
import '../../../full_screen/presentation/models/full_screen_exit_result.dart';
import '../../../similar_media/presentation/similar_media_navigation.dart';
import '../../../tagging/presentation/widgets/bulk_tag_assignment_dialog.dart';
import '../../../tagging/presentation/widgets/tag_filter_chips.dart';
import '../../../tagging/presentation/widgets/tag_management_dialog.dart';
import '../../domain/entities/media_entity.dart';
import '../models/directory_navigation_target.dart';
import '../providers/directory_cover_controller.dart';
import '../providers/directory_cover_providers.dart';
import '../view_models/directory_grid_view_model.dart';
import '../view_models/media_grid_view_model.dart';
import '../widgets/media_grid_item.dart';
import '../widgets/column_selector_popup.dart';
import '../widgets/directory_cover_picker_dialog.dart';
import '../widgets/directory_cover_selection_action.dart';

/// How long a revealed item stays called out. Long enough for the eye to land on
/// it after the scroll, short enough not to be mistaken for a selection.
const Duration _revealHighlightDuration = Duration(milliseconds: 2500);

/// Returns a valid cover selection in the current visible grid order.
///
/// An empty result means the complete selection cannot be used as a cover.
@visibleForTesting
List<MediaEntity> directoryCoverImagesForSelection({
  required List<MediaEntity> visibleMedia,
  required Set<String> selectedMediaIds,
}) {
  if (selectedMediaIds.isEmpty || selectedMediaIds.length > 4) {
    return const <MediaEntity>[];
  }

  final selectedImages = visibleMedia
      .where((item) => selectedMediaIds.contains(item.id))
      .toList(growable: false);
  if (selectedImages.length != selectedMediaIds.length ||
      selectedImages.any(
        (item) =>
            item.type != MediaType.image || isExcludedMediaFileName(item.name),
      )) {
    return const <MediaEntity>[];
  }
  return selectedImages;
}

/// Screen for displaying media in a customizable grid layout.
class MediaGridScreen extends ConsumerStatefulWidget {
  const MediaGridScreen({
    super.key,
    required this.directoryPath,
    required this.directoryName,
    this.bookmarkData,
    this.siblingDirectories,
    this.currentDirectoryIndex,
    this.initialMediaId,
  });

  final String directoryPath;
  final String directoryName;
  final String? bookmarkData;
  final List<DirectoryNavigationTarget>? siblingDirectories;
  final int? currentDirectoryIndex;

  /// Media to scroll to and briefly highlight once the grid has loaded.
  ///
  /// Set when the user was brought here to find a specific item ("go to
  /// directory" in the viewer). Mirrors `FullScreenViewerScreen.initialMediaId`,
  /// and like it, an id that is not in the list is simply ignored.
  final String? initialMediaId;

  @override
  ConsumerState<MediaGridScreen> createState() => _MediaGridScreenState();
}

/// Sibling target for navigating away after the current directory is deleted.
///
/// Returns the sibling to replace the deleted directory with (the next one,
/// or the previous one when already at the end) along with the sibling list
/// minus the deleted entry, or null when there are no other siblings and the
/// caller must pop instead. Pure so the preference-gated navigation decision
/// is unit-testable without driving a real delete.
@visibleForTesting
({
  String path,
  String name,
  String? bookmarkData,
  List<DirectoryNavigationTarget> siblings,
  int index,
})?
siblingNavigationAfterDelete({
  required List<DirectoryNavigationTarget> siblings,
  required int currentIndex,
}) {
  if (siblings.length < 2 ||
      currentIndex < 0 ||
      currentIndex >= siblings.length) {
    return null;
  }

  final int targetIndex;
  if (currentIndex + 1 < siblings.length) {
    targetIndex = currentIndex + 1;
  } else if (currentIndex - 1 >= 0) {
    targetIndex = currentIndex - 1;
  } else {
    return null;
  }

  final target = siblings[targetIndex];
  // Hand the next screen a sibling list without the just-deleted directory.
  final updatedSiblings = <DirectoryNavigationTarget>[
    for (var i = 0; i < siblings.length; i++)
      if (i != currentIndex) siblings[i],
  ];
  final updatedIndex = updatedSiblings.indexWhere(
    (directory) => directory.path == target.path,
  );

  return (
    path: target.path,
    name: target.name,
    bookmarkData: target.bookmarkData,
    siblings: updatedSiblings,
    index: updatedIndex == -1 ? 0 : updatedIndex,
  );
}

class _MediaGridScreenState extends ConsumerState<MediaGridScreen> {
  MediaViewModelParams? _params;
  MediaViewModel? _viewModel;
  final GlobalKey _mediaGridOverlayKey = GlobalKey();
  final Map<String, GlobalKey> _mediaItemKeys = <String, GlobalKey>{};
  final ScrollController _gridScrollController = ScrollController();
  List<MediaEntity> _visibleMediaCache = const [];

  /// Item currently called out by the reveal, cleared once the highlight fades.
  String? _revealedMediaId;
  Timer? _revealHighlightTimer;

  /// The reveal is a one-shot on arrival — re-running it on every rebuild would
  /// yank the grid back under a user who has since scrolled away.
  bool _hasRevealed = false;
  List<DirectoryNavigationTarget> _siblingNavigationTargets = const [];
  int _currentDirectoryNavigationIndex = 0;
  late final FocusNode _focusNode;
  Size? _lastLoggedScreenSize;
  String? _lastLoggedDirectoryName;

  bool get _isMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _gridScrollController.addListener(_onGridScroll);
    _applyNavigationContext(
      widget.siblingDirectories,
      widget.currentDirectoryIndex,
    );
  }

  @override
  void dispose() {
    _revealHighlightTimer?.cancel();
    _gridScrollController.removeListener(_onGridScroll);
    _gridScrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Loads pages near the viewport. Fires when the grid nears its edge so
  /// distant content arrives before the user reaches it, while distant pages
  /// are evicted by the view model to keep residence bounded.
  void _onGridScroll() {
    final viewModel = _viewModel;
    if (viewModel == null || !_gridScrollController.hasClients) {
      return;
    }
    final position = _gridScrollController.position;
    // Near the bottom edge: fetch the next page. The view model guards
    // duplicate fetches and reports `hasMore`, so this stays cheap.
    if (position.pixels >= position.maxScrollExtent - 800) {
      unawaited(viewModel.loadMore());
    }
  }

  @override
  void didUpdateWidget(covariant MediaGridScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.siblingDirectories != oldWidget.siblingDirectories ||
        widget.currentDirectoryIndex != oldWidget.currentDirectoryIndex) {
      _applyNavigationContext(
        widget.siblingDirectories,
        widget.currentDirectoryIndex,
        withSetState: true,
      );
    }
  }

  void _applyNavigationContext(
    List<DirectoryNavigationTarget>? siblings,
    int? currentIndex, {
    bool withSetState = false,
  }) {
    void updater() {
      _siblingNavigationTargets = List<DirectoryNavigationTarget>.from(
        siblings ?? const [],
      );
      if (_siblingNavigationTargets.isEmpty) {
        _currentDirectoryNavigationIndex = 0;
        return;
      }

      final maxIndex = _siblingNavigationTargets.length - 1;
      final safeIndex = (currentIndex ?? 0).clamp(0, maxIndex);
      _currentDirectoryNavigationIndex = safeIndex;
    }

    if (withSetState) {
      setState(updater);
    } else {
      updater();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Retain the cover-controller lifetime without subscribing to irrelevant
    // AsyncValue changes: listening keeps the provider alive while this
    // screen is mounted, but rebuilds only happen on narrow slices below.
    ref.listen<AsyncValue<void>>(
      directoryCoverControllerProvider(widget.directoryPath),
      (_, _) {},
    );
    final screenSize = MediaQuery.of(context).size;
    if (_shouldLogBuild(screenSize)) {
      _logMediaDebug(
        'MediaGridScreen: Building for ${widget.directoryName}, screen size: $screenSize',
      );
    }
    _params = MediaViewModelParams(
      directoryPath: widget.directoryPath,
      directoryName: widget.directoryName,
      bookmarkData: widget.bookmarkData,
      navigateToDirectory:
          (
            path,
            name,
            bookmarkData,
            siblingDirectories,
            currentIndex, {
            bool replaceCurrentRoute = false,
          }) {
            final targetIndex =
                currentIndex ?? _currentDirectoryNavigationIndex;
            final hasSiblingNavigation =
                (siblingDirectories?.isNotEmpty ?? false) &&
                _siblingNavigationTargets.isNotEmpty;
            final isBackwardNavigation =
                replaceCurrentRoute && hasSiblingNavigation
                ? targetIndex < _currentDirectoryNavigationIndex
                : false;

            final route = PageRouteBuilder(
              transitionDuration: const Duration(milliseconds: 250),
              reverseTransitionDuration: const Duration(milliseconds: 250),
              pageBuilder: (context, animation, secondaryAnimation) =>
                  MediaGridScreen(
                    directoryPath: path,
                    directoryName: name,
                    bookmarkData: bookmarkData,
                    siblingDirectories: siblingDirectories,
                    currentDirectoryIndex: currentIndex,
                  ),
              transitionsBuilder:
                  (context, animation, secondaryAnimation, child) {
                    final beginOffset = isBackwardNavigation
                        ? const Offset(-1, 0)
                        : const Offset(1, 0);
                    final tween = Tween(
                      begin: beginOffset,
                      end: Offset.zero,
                    ).chain(CurveTween(curve: Curves.easeInOutCubic));

                    return SlideTransition(
                      position: animation.drive(tween),
                      child: child,
                    );
                  },
            );

            if (replaceCurrentRoute) {
              Navigator.of(context).pushReplacement(route);
            } else {
              Navigator.of(context).push(route);
            }
          },
      onPermissionRecoveryNeeded: () async {
        try {
          final directoryPickerService = DirectoryPickerService();
          return await directoryPickerService.pickSingleDirectory();
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to select directory: $e')),
            );
          }
          return null;
        }
      },
    );
    _viewModel = ref.read(mediaViewModelProvider(_params!).notifier);
    // Viewer navigation context without rebuilding the screen scope:
    // listens keep the last resident window fresh for viewer/transfer/delete
    // paths while rebuilds happen only in the narrow Consumers below.
    ref.listen<MediaState>(mediaViewModelProvider(_params!), (previous, next) {
      if (next case MediaLoaded(:final media)) {
        _visibleMediaCache = media;
        _scheduleReveal();
      }
    });
    final initialState = ref.read(mediaViewModelProvider(_params!));
    if (initialState case MediaLoaded(:final media)) {
      _visibleMediaCache = media;
      _scheduleReveal();
    }
    final hasSiblingNavigation = _siblingNavigationTargets.length > 1;

    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.escape): _ClearMediaSelectionIntent(),
        if (_isMacOS)
          LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyA):
              const _SelectAllMediaIntent(),
        if (_isMacOS)
          LogicalKeySet(LogicalKeyboardKey.delete):
              const _DeleteSelectedMediaIntent(),
        if (_isMacOS)
          LogicalKeySet(LogicalKeyboardKey.backspace):
              const _DeleteSelectedMediaIntent(),
        if (hasSiblingNavigation)
          LogicalKeySet(LogicalKeyboardKey.arrowLeft):
              const _NavigateToPreviousDirectoryIntent(),
        if (hasSiblingNavigation)
          LogicalKeySet(LogicalKeyboardKey.arrowRight):
              const _NavigateToNextDirectoryIntent(),
        LogicalKeySet(
          _isMacOS ? LogicalKeyboardKey.meta : LogicalKeyboardKey.control,
          LogicalKeyboardKey.keyR,
        ): const _RefreshMediaIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ClearMediaSelectionIntent:
              CallbackAction<_ClearMediaSelectionIntent>(
                onInvoke: (_) {
                  final selectionActive = ref.read(
                    mediaSelectionModeProvider(_params!),
                  );
                  if (selectionActive) {
                    ref
                        .read(mediaViewModelProvider(_params!).notifier)
                        .clearMediaSelection();
                  }
                  return null;
                },
              ),
          if (_isMacOS)
            _SelectAllMediaIntent: CallbackAction<_SelectAllMediaIntent>(
              onInvoke: (_) {
                if (_viewModel == null) {
                  return null;
                }
                // Whole-result semantics: select-all covers the entire query,
                // not just the resident window.
                unawaited(_viewModel!.selectAll());
                return null;
              },
            ),
          if (_isMacOS)
            _DeleteSelectedMediaIntent:
                CallbackAction<_DeleteSelectedMediaIntent>(
                  onInvoke: (_) {
                    final selectionActive = ref.read(
                      mediaSelectionModeProvider(_params!),
                    );
                    if (!selectionActive || _viewModel == null) {
                      return null;
                    }
                    unawaited(
                      _deleteSelectedMedia(
                        _visibleMediaCache,
                        ref.read(selectedMediaIdsProvider(_params!)),
                        _viewModel!,
                      ),
                    );
                    return null;
                  },
                ),
          _NavigateToPreviousDirectoryIntent:
              CallbackAction<_NavigateToPreviousDirectoryIntent>(
                onInvoke: (_) {
                  _navigateToSibling(-1);
                  return null;
                },
              ),
          _NavigateToNextDirectoryIntent:
              CallbackAction<_NavigateToNextDirectoryIntent>(
                onInvoke: (_) {
                  _navigateToSibling(1);
                  return null;
                },
              ),
          _RefreshMediaIntent: CallbackAction<_RefreshMediaIntent>(
            onInvoke: (_) {
              unawaited(_viewModel?.loadMedia() ?? Future<void>.value());
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Scaffold(
            appBar: _MediaGridAppBar(
              params: _params!,
              onDeleteCurrentDirectory: _deleteCurrentDirectory,
              onShowHelp: _showShortcutHelp,
            ),
            body: Stack(
              children: [
                Column(
                  children: [
                    _MediaTagFilter(params: _params!),
                    Expanded(
                      child: _MediaStatusBody(
                        params: _params!,
                        scrollController: _gridScrollController,
                        overlayKey: _mediaGridOverlayKey,
                        itemKeys: _mediaItemKeys,
                        revealedId: _revealedMediaId,
                        onTap: (media) => _onMediaTap(context, media),
                        onDoubleTap: (media) =>
                            _onMediaDoubleTap(context, media),
                        onLongPress: (media) =>
                            _onMediaLongPress(context, media),
                        onSecondaryTap: (media) =>
                            _onMediaSecondaryTap(context, media),
                        onPruneKeys: _pruneMediaItemKeys,
                      ),
                    ),
                  ],
                ),
                if (hasSiblingNavigation) ...[
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragEnd: _handleSiblingSwipe,
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton(
                        onPressed: _currentDirectoryNavigationIndex > 0
                            ? () => _navigateToSibling(-1)
                            : null,
                        icon: Icon(
                          Icons.chevron_left,
                          color: Theme.of(context).colorScheme.onSurface,
                          size: 36,
                        ),
                        tooltip: 'Previous directory',
                      ),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton(
                        onPressed:
                            _currentDirectoryNavigationIndex <
                                _siblingNavigationTargets.length - 1
                            ? () => _navigateToSibling(1)
                            : null,
                        icon: Icon(
                          Icons.chevron_right,
                          color: Theme.of(context).colorScheme.onSurface,
                          size: 36,
                        ),
                        tooltip: 'Next directory',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Queues the one-shot scroll-to-and-highlight for [MediaGridScreen.initialMediaId].
  ///
  /// Called from `build` the first time the media list arrives; the actual work
  /// waits for the frame, because the grid has no scroll position (and no width)
  /// until it has been laid out at least once.
  void _scheduleReveal() {
    if (_hasRevealed || widget.initialMediaId == null) {
      return;
    }
    _hasRevealed = true;

    final mediaId = widget.initialMediaId!;
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealMedia(mediaId));
  }

  void _revealMedia(String mediaId) {
    if (!mounted) {
      return;
    }

    final viewModel = _viewModel;
    if (viewModel == null) {
      return;
    }
    // Bounded reveal: ensure the page holding the id is resident without
    // loading every entity, then scroll within the resident window.
    unawaited(() async {
      final localIndex = await viewModel.ensureMediaVisible(mediaId);
      if (!mounted || localIndex == null) {
        // The item isn't here — it may have been moved or deleted since.
        // Opening the folder is still the useful half of the request.
        return;
      }
      _scrollToIndex(localIndex);

      setState(() => _revealedMediaId = mediaId);
      _revealHighlightTimer?.cancel();
      _revealHighlightTimer = Timer(_revealHighlightDuration, () {
        if (mounted) {
          setState(() => _revealedMediaId = null);
        }
      });
    }());
  }

  void _scrollToIndex(int index) {
    if (!_gridScrollController.hasClients) {
      return;
    }

    // The grid's own width, not the screen's: the offset depends on tile size,
    // which depends on how wide the grid actually is.
    final gridBox =
        _mediaGridOverlayKey.currentContext?.findRenderObject() as RenderBox?;
    if (gridBox == null || !gridBox.hasSize) {
      return;
    }

    final offset = gridScrollOffsetForIndex(
      index: index,
      columns: ref.read(gridColumnsProvider),
      viewportWidth: gridBox.size.width,
    );

    final position = _gridScrollController.position;
    _gridScrollController.jumpTo(
      offset.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  bool _shouldLogBuild(Size screenSize) {
    final hasDirectoryChanged =
        _lastLoggedDirectoryName != widget.directoryName;
    final hasScreenChanged = _lastLoggedScreenSize != screenSize;
    if (hasDirectoryChanged || hasScreenChanged) {
      _lastLoggedDirectoryName = widget.directoryName;
      _lastLoggedScreenSize = screenSize;
      return true;
    }
    return false;
  }

  void _logMediaDebug(String message) {
    if (!kDebugMode) {
      return;
    }
    developer.log(message, name: 'MediaGridScreen');
  }

  void _pruneMediaItemKeys(Iterable<MediaEntity> media) {
    final validIds = media.map((item) => item.id).toSet();
    _mediaItemKeys.removeWhere((id, _) => !validIds.contains(id));
  }

  /// Moves every selected file and subfolder to the Trash, then refreshes the
  /// grid. Subfolders take their contents with them, so a selection that mixes
  /// a folder with files inside it still results in a single folder delete
  /// (handled by [FileOperationsViewModel.deleteMediaBatch]).
  Future<void> _deleteSelectedMedia(
    List<MediaEntity> media,
    Set<String> selectedMediaIds,
    MediaViewModel viewModel,
  ) async {
    if (selectedMediaIds.isEmpty) {
      return;
    }

    final selected = media
        .where((item) => selectedMediaIds.contains(item.id))
        .toList(growable: false);
    if (selected.isEmpty) {
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    final result = await confirmAndDeleteMediaBatch(context, selected);
    if (result == null || !result.hasSuccesses || !mounted) {
      return;
    }

    final deletedIds = result.successfulIds.toSet();
    final deletedDirectories = selected.where(
      (item) =>
          item.type == MediaType.directory && deletedIds.contains(item.id),
    );
    await _dropLibraryEntriesFor(deletedDirectories, container);

    // The tiles are dropped by the mutation the delete published, and the
    // selection prunes itself down to whatever survived — so anything that
    // failed stays on screen and stays selected, ready to be retried.
  }

  /// Removes library/cache state for any trashed folder that also happened to
  /// be a tracked library root (possible when both a parent and a child folder
  /// were added to the library).
  Future<void> _dropLibraryEntriesFor(
    Iterable<MediaEntity> deletedDirectories,
    ProviderContainer container,
  ) async {
    if (deletedDirectories.isEmpty) {
      return;
    }

    final directoryRepository = container.read(directoryRepositoryProvider);
    // Match by path: the scan derives subdirectory ids from a normalized path,
    // which can differ from the tracked root's id.
    final trackedDirectories = await directoryRepository.getDirectories();
    final trackedByPath = {
      for (final directory in trackedDirectories) directory.path: directory,
    };

    // The cached rows under each trashed folder were already purged by the
    // delete itself; only the library entry is left to remove.
    var removedTrackedRoot = false;
    for (final deleted in deletedDirectories) {
      final trackedRoot = trackedByPath[deleted.path];
      if (trackedRoot != null) {
        await directoryRepository.removeDirectory(trackedRoot.id);
        removedTrackedRoot = true;
      }
    }

    if (removedTrackedRoot) {
      container.invalidate(directoryViewModelProvider);
    }
  }

  void _navigateToSibling(int offset) {
    if (_siblingNavigationTargets.length < 2 || _viewModel == null) {
      return;
    }

    final targetIndex = _currentDirectoryNavigationIndex + offset;
    if (targetIndex < 0 || targetIndex >= _siblingNavigationTargets.length) {
      return;
    }

    final target = _siblingNavigationTargets[targetIndex];
    _viewModel!.navigateToDirectory(
      target.path,
      target.name,
      bookmarkData: target.bookmarkData,
      siblingDirectories: _siblingNavigationTargets,
      currentIndex: targetIndex,
      replaceCurrentRoute: true,
    );
  }

  /// Moves the directory currently being viewed to the Trash, cleans up any
  /// dangling library/cache state, and either moves to a sibling directory
  /// (when the preference is on) or pops back to the previous route.
  Future<void> _deleteCurrentDirectory() async {
    final params = _params!;
    final media = _currentDirectoryAsMedia(params);
    final container = ProviderScope.containerOf(context, listen: false);
    final directoryRepository = container.read(directoryRepositoryProvider);

    // Determine up front whether this is a tracked library root (vs. a
    // subdirectory), while the folder still exists on disk.
    final trackedRoot = await directoryRepository.getDirectoryById(media.id);
    if (!mounted) return;

    final deleted = await confirmAndDeleteMedia(context, media);
    if (!deleted || !mounted) return;

    // The folder is now in the Trash. Its cached rows were purged by the delete
    // itself, and the parent grid drops its tile from the mutation that was
    // published — so the only thing left is the library entry, if it was one.
    if (trackedRoot != null) {
      await directoryRepository.removeDirectory(trackedRoot.id);
      container.invalidate(directoryViewModelProvider);
    }
    if (!mounted) return;

    // Optionally move to a sibling directory instead of going back.
    final goToSibling = container.read(
      navigateToSiblingAfterDirectoryDeleteProvider,
    );
    final navigatedToSibling = goToSibling && _navigateToSiblingAfterDelete();

    if (!navigatedToSibling) {
      if (!mounted) return;
      Navigator.of(context).pop();
    }
  }

  /// Replaces the current route with a sibling directory — the next one, or
  /// the previous one when already at the end. Returns false when there are
  /// no other siblings (the caller then falls back to popping).
  bool _navigateToSiblingAfterDelete() {
    final target = siblingNavigationAfterDelete(
      siblings: _siblingNavigationTargets,
      currentIndex: _currentDirectoryNavigationIndex,
    );
    if (target == null || _viewModel == null) {
      return false;
    }

    _viewModel!.navigateToDirectory(
      target.path,
      target.name,
      bookmarkData: target.bookmarkData,
      siblingDirectories: target.siblings.isEmpty ? null : target.siblings,
      currentIndex: target.index,
      replaceCurrentRoute: true,
    );
    return true;
  }

  void _handleSiblingSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity < -100) {
      _navigateToSibling(1);
    } else if (velocity > 100) {
      _navigateToSibling(-1);
    }
  }

  List<DirectoryNavigationTarget> _buildSiblingNavigationTargetsFromCache() {
    return _visibleMediaCache
        .where((media) => media.type == MediaType.directory)
        .map(
          (media) => DirectoryNavigationTarget(
            path: media.path,
            name: media.name,
            bookmarkData: media.bookmarkData,
          ),
        )
        .toList();
  }

  Future<void> _onMediaTap(BuildContext context, MediaEntity media) async {
    if (media.type == MediaType.directory) {
      final siblingNavigation = _buildSiblingNavigationTargetsFromCache();
      final targetIndex = siblingNavigation.indexWhere(
        (directory) => directory.path == media.path,
      );
      _viewModel!.navigateToDirectory(
        media.path,
        media.name,
        bookmarkData: media.bookmarkData,
        siblingDirectories: siblingNavigation.isEmpty
            ? null
            : siblingNavigation,
        currentIndex: targetIndex == -1 ? null : targetIndex,
      );
    } else {
      // Open full-screen viewer with whole-result semantics: the resident
      // window is usually the whole result; when paging has bounded it,
      // resolve the whole result through bounded page fetches.
      List<MediaEntity>? viewerList = _visibleMediaCache.isNotEmpty
          ? _visibleMediaCache
          : null;
      final viewModel = _viewModel;
      if (viewModel != null &&
          viewerList != null &&
          viewModel.totalCount > viewerList.length) {
        try {
          final whole = await viewModel.wholeResultForViewerResult();
          if (whole.items.isNotEmpty) {
            viewerList = whole.items;
          }
          if (whole.truncated) {
            developer.log(
              'Viewer list truncated at ${whole.items.length} of '
              '${whole.totalCount} items',
              name: 'MediaGridScreen',
            );
          }
        } catch (_) {
          // Fall back to the resident window.
        }
      }
      if (!context.mounted) {
        return;
      }
      final result = await Navigator.of(context).push<FullScreenExitResult?>(
        MaterialPageRoute(
          builder: (context) => FullScreenViewerScreen(
            directoryPath: widget.directoryPath,
            directoryName: widget.directoryName,
            initialMediaId: media.id,
            bookmarkData: widget.bookmarkData,
            mediaList: viewerList,
            siblingDirectories: _siblingNavigationTargets,
            currentDirectoryIndex: _currentDirectoryNavigationIndex,
          ),
        ),
      );

      if (!context.mounted || result == null) return;

      _applyNavigationContext(
        result.siblingDirectories,
        result.currentDirectoryIndex,
        withSetState: true,
      );

      if (result.currentDirectory.path != widget.directoryPath) {
        _viewModel?.navigateToDirectory(
          result.currentDirectory.path,
          result.currentDirectory.name,
          bookmarkData: result.currentDirectory.bookmarkData,
          siblingDirectories: result.siblingDirectories,
          currentIndex: result.currentDirectoryIndex,
          replaceCurrentRoute: true,
        );
      }
    }
  }

  void _onMediaDoubleTap(BuildContext context, MediaEntity media) {
    // Double-tap opens full-screen viewer
    _onMediaTap(context, media);
  }

  void _onMediaLongPress(BuildContext context, MediaEntity media) {
    // Long-press shows media info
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
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _onMediaSecondaryTap(BuildContext context, MediaEntity media) {
    // Right-click shows context menu
    showMenu(
      context: context,
      position: UiPosition.contextMenu,
      items: [
        PopupMenuItem(
          child: const Text('Open'),
          onTap: () => _onMediaTap(context, media),
        ),
        PopupMenuItem(
          child: const Text('Info'),
          onTap: () => _onMediaLongPress(context, media),
        ),
        if (_isMacOS &&
            (media.type == MediaType.image || media.type == MediaType.video))
          PopupMenuItem(
            child: const Text('Search for Similar Media'),
            onTap: () => unawaited(
              openSimilarMediaSearch(
                context,
                media: media.copyWith(
                  bookmarkData: media.bookmarkData ?? widget.bookmarkData,
                ),
              ),
            ),
          ),
        if (media.type == MediaType.image)
          PopupMenuItem(
            child: const Text('Use as Folder Cover'),
            onTap: () => unawaited(_useAsFolderCover(media)),
          ),
        if (_isMacOS) ...[
          PopupMenuItem(
            child: const Text('Move to…'),
            // Routed through the State's context, not the menu's: the menu is
            // gone by the time the destination picker opens.
            onTap: () => unawaited(_transferMedia(media, TransferMode.move)),
          ),
          PopupMenuItem(
            child: const Text('Copy to…'),
            onTap: () => unawaited(_transferMedia(media, TransferMode.copy)),
          ),
        ],
        // Delete option is handled by FileOperationButton
      ],
    );
  }

  /// The grid updates itself from the mutation the transfer publishes, so there
  /// is nothing to do here afterwards.
  Future<void> _transferMedia(MediaEntity media, TransferMode mode) {
    return pickDestinationAndTransferMedia(context, media, mode: mode);
  }

  Future<void> _useAsFolderCover(MediaEntity media) async {
    await ref
        .read(directoryCoverControllerProvider(widget.directoryPath).notifier)
        .setCover(media);
    if (!mounted) {
      return;
    }
    final result = ref.read(
      directoryCoverControllerProvider(widget.directoryPath),
    );
    result.when(
      data: (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${media.name} is now the folder cover.')),
        );
      },
      loading: () {},
      error: (error, _) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not set folder cover: $error')),
        );
      },
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }

    if (_isQuestionMark(event)) {
      unawaited(_showShortcutHelp());
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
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

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }
}

/// AppBar boundary: watches only selection-mode to pick normal vs selection.
///
/// The screen scope no longer watches selection, so toggling a tile does not
/// rebuild this boundary's parent.
class _MediaGridAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const _MediaGridAppBar({
    required this.params,
    required this.onDeleteCurrentDirectory,
    required this.onShowHelp,
  });

  final MediaViewModelParams params;
  final VoidCallback onDeleteCurrentDirectory;

  /// Shows the shortcut help and refocuses the grid on close.
  final Future<void> Function() onShowHelp;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelectionMode = ref.watch(mediaSelectionModeProvider(params));
    if (isSelectionMode) {
      return _MediaSelectionAppBar(params: params, onShowHelp: onShowHelp);
    }
    return _MediaNormalAppBar(
      params: params,
      onDeleteCurrentDirectory: onDeleteCurrentDirectory,
      onShowHelp: onShowHelp,
    );
  }
}

/// Normal toolbar boundary: watches only sort + cover-presence.
class _MediaNormalAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const _MediaNormalAppBar({
    required this.params,
    required this.onDeleteCurrentDirectory,
    required this.onShowHelp,
  });

  final MediaViewModelParams params;
  final VoidCallback onDeleteCurrentDirectory;

  /// Shows the shortcut help and refocuses the grid on close.
  final Future<void> Function() onShowHelp;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  bool get _isMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sortOption = ref.watch(mediaGridSortProvider(params));
    final hasCustomCover =
        ref.watch(directoryCoverProvider(params.directoryPath)).valueOrNull !=
        null;
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return AppBar(
      title: Text(params.directoryName),
      actions: [
        IconButton(
          icon: const Icon(Icons.create_new_folder_outlined),
          tooltip: 'Save displayed results',
          onPressed: () {
            final current = ref.read(mediaViewModelProvider(params));
            if (current is MediaLoaded) {
              unawaited(
                saveToCollection(
                  context,
                  ref,
                  items: current.media.map(CollectionSelectionItem.new),
                  source: 'Library',
                  displayedResults: true,
                ),
              );
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.tag),
          tooltip: 'Manage Tags',
          onPressed: () => TagManagementDialog.show(context),
        ),
        PopupMenuButton<_CurrentDirectoryCoverAction>(
          icon: const Icon(Icons.image_outlined),
          tooltip: 'Directory cover',
          onSelected: (action) =>
              _handleCoverAction(context, ref, params, action),
          itemBuilder: (context) => [
            const PopupMenuItem(
              value: _CurrentDirectoryCoverAction.choose,
              child: Text('Choose Cover…'),
            ),
            if (hasCustomCover)
              const PopupMenuItem(
                value: _CurrentDirectoryCoverAction.reset,
                child: Text('Reset Cover'),
              ),
          ],
        ),
        PopupMenuButton<MediaSortOption>(
          icon: const Icon(Icons.sort),
          tooltip: 'Sort',
          onSelected: viewModel.changeSortOption,
          itemBuilder: (context) => [
            for (final option in MediaSortOption.values)
              CheckedPopupMenuItem<MediaSortOption>(
                value: option,
                checked: option == sortOption,
                child: Text(option.label),
              ),
          ],
        ),
        IconButton(
          icon: const Icon(Icons.view_module),
          onPressed: () => _showColumns(context, ref, params),
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: _isMacOS ? 'Refresh (⌘R)' : 'Refresh (Ctrl+R)',
          onPressed: () => unawaited(viewModel.loadMedia()),
        ),
        IconButton(
          icon: const Icon(Icons.help_outline),
          tooltip: 'Keyboard shortcuts (?)',
          onPressed: () => unawaited(onShowHelp()),
        ),
        if (_isMacOS)
          IconButton(
            icon: const Icon(Icons.drive_file_move_outline),
            tooltip: 'Move this folder',
            onPressed: () =>
                unawaited(_moveCurrentDirectory(context, ref, params)),
          ),
        if (_isMacOS)
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete this folder',
            onPressed: onDeleteCurrentDirectory,
          ),
      ],
    );
  }
}

Future<void> _handleCoverAction(
  BuildContext context,
  WidgetRef ref,
  MediaViewModelParams params,
  _CurrentDirectoryCoverAction action,
) async {
  switch (action) {
    case _CurrentDirectoryCoverAction.choose:
      await DirectoryCoverPickerDialog.show(
        context,
        directoryPath: params.directoryPath,
        directoryName: params.directoryName,
        bookmarkData: params.bookmarkData,
      );
    case _CurrentDirectoryCoverAction.reset:
      await ref
          .read(directoryCoverControllerProvider(params.directoryPath).notifier)
          .resetCover();
  }
}

void _showColumns(
  BuildContext context,
  WidgetRef ref,
  MediaViewModelParams params,
) {
  final currentColumns = ref.read(gridColumnsProvider);
  showDialog(
    context: context,
    builder: (context) => ColumnSelectorPopup(
      currentColumns: currentColumns,
      onColumnsSelected: (columns) {
        ref.read(mediaViewModelProvider(params).notifier).setColumns(columns);
        Navigator.of(context).pop();
      },
    ),
  );
}

MediaEntity _currentDirectoryAsMedia(MediaViewModelParams params) {
  final id = generateDirectoryId(params.directoryPath);
  return MediaEntity(
    id: id,
    path: params.directoryPath,
    name: params.directoryName,
    type: MediaType.directory,
    size: 0,
    lastModified: DateTime.now(),
    tagIds: const [],
    directoryId: id,
    bookmarkData: params.bookmarkData,
  );
}

Future<void> _moveCurrentDirectory(
  BuildContext context,
  WidgetRef ref,
  MediaViewModelParams params,
) async {
  final media = _currentDirectoryAsMedia(params);
  final container = ProviderScope.containerOf(context, listen: false);
  final trackedRoot = await container
      .read(directoryRepositoryProvider)
      .getDirectoryById(media.id);
  if (!context.mounted) return;
  final moved = await pickDestinationAndTransferMedia(
    context,
    media,
    mode: TransferMode.move,
  );
  if (moved == null || !context.mounted) return;
  if (trackedRoot != null) {
    container.invalidate(directoryViewModelProvider);
  }
  if (!context.mounted) return;
  ref
      .read(mediaViewModelProvider(params).notifier)
      .navigateToDirectory(
        moved.path,
        moved.name,
        bookmarkData: trackedRoot?.bookmarkData ?? params.bookmarkData,
        replaceCurrentRoute: true,
      );
}

/// Selection toolbar boundary: watches only count + ids + resident media +
/// favorites, never the full grid state.
class _MediaSelectionAppBar extends ConsumerWidget
    implements PreferredSizeWidget {
  const _MediaSelectionAppBar({required this.params, required this.onShowHelp});

  final MediaViewModelParams params;

  /// Shows the shortcut help and refocuses the grid on close.
  final Future<void> Function() onShowHelp;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  bool get _isMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedCount = ref.watch(selectedMediaCountProvider(params));
    final selectedIds = ref.watch(selectedMediaIdsProvider(params));
    final media = ref.watch(mediaGridItemsProvider(params));
    final favoritesState = ref.watch(favoritesViewModelProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final favoriteActionLabel = _mediaFavoriteLabel(
      favoritesState,
      selectedIds,
    );
    final selectedCoverImages = directoryCoverImagesForSelection(
      visibleMedia: media,
      selectedMediaIds: selectedIds,
    );
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: 'Clear selection',
        onPressed: viewModel.clearMediaSelection,
      ),
      title: Text(
        '$selectedCount selected',
        style: theme.textTheme.titleLarge?.copyWith(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.create_new_folder_outlined),
          tooltip: 'Save to collection',
          onPressed: () => unawaited(
            saveToCollection(
              context,
              ref,
              items: media
                  .where((m) => selectedIds.contains(m.id))
                  .map(CollectionSelectionItem.new),
              source: 'Library',
            ),
          ),
        ),
        if (selectedCoverImages.isNotEmpty) ...[
          DirectoryCoverSelectionAction(
            directoryPath: params.directoryPath,
            selectedImages: selectedCoverImages,
            onSaved: viewModel.clearMediaSelection,
          ),
          const SizedBox(width: 8),
        ],
        FilledButton.icon(
          onPressed: () =>
              unawaited(_assignTags(context, ref, params, viewModel)),
          icon: const Icon(Icons.tag),
          label: const Text('Assign Tags'),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: const TextStyle(fontSize: 12),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => unawaited(
            _toggleFavorites(context, ref, params, media, selectedIds),
          ),
          icon: const Icon(Icons.favorite),
          label: Text(favoriteActionLabel),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: const TextStyle(fontSize: 12),
          ),
        ),
        if (_isMacOS) ...[
          const SizedBox(width: 8),
          MenuAnchor(
            menuChildren: [
              MenuItemButton(
                onPressed: () => unawaited(
                  _transferSelection(
                    context,
                    media,
                    selectedIds,
                    TransferMode.move,
                  ),
                ),
                child: const Text('Move to…'),
              ),
              MenuItemButton(
                onPressed: () => unawaited(
                  _transferSelection(
                    context,
                    media,
                    selectedIds,
                    TransferMode.copy,
                  ),
                ),
                child: const Text('Copy to…'),
              ),
            ],
            builder: (context, controller, _) => FilledButton.icon(
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              icon: const Icon(Icons.drive_file_move_outline),
              label: const Text('Move'),
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => unawaited(
              _deleteSelection(context, ref, params, media, selectedIds),
            ),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: const TextStyle(fontSize: 12),
            ),
          ),
        ],
        IconButton(
          onPressed: () => unawaited(onShowHelp()),
          icon: const Icon(Icons.help_outline),
          tooltip: 'Keyboard shortcuts (?)',
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

String _mediaFavoriteLabel(
  FavoritesState favoritesState,
  Set<String> selectedMediaIds,
) {
  if (selectedMediaIds.isEmpty) {
    return 'Favorite All';
  }
  if (favoritesState is FavoritesLoaded) {
    final favoritesSet = favoritesState.favorites.toSet();
    final allSelectedAreFavorites = selectedMediaIds.every(
      (id) => favoritesSet.contains(id),
    );
    if (allSelectedAreFavorites) {
      return 'Unfavorite All';
    }
    return 'Favorite All';
  }
  if (favoritesState is FavoritesEmpty) {
    return 'Favorite All';
  }
  return 'Toggle Favorites';
}

Future<void> _assignTags(
  BuildContext context,
  WidgetRef ref,
  MediaViewModelParams params,
  MediaViewModel viewModel,
) async {
  final selectionCount = viewModel.selectedMediaCount;
  final initialTags = viewModel.commonTagIdsForSelection();
  final applied = await BulkTagAssignmentDialog.show(
    context,
    title: 'Assign Tags ($selectionCount selected)',
    description:
        'Choose the tags that should be applied to every selected media item. '
        'Existing tags will be replaced.',
    initialTagIds: initialTags,
    onTagsAssigned: viewModel.applyTagsToSelection,
  );
  if (!context.mounted || !applied) {
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Updated tags for $selectionCount media items')),
  );
}

Future<void> _toggleFavorites(
  BuildContext context,
  WidgetRef ref,
  MediaViewModelParams params,
  List<MediaEntity> media,
  Set<String> selectedMediaIds,
) async {
  if (selectedMediaIds.isEmpty) {
    return;
  }
  final favoritesViewModel = ref.read(favoritesViewModelProvider.notifier);
  final selectedMedia = media
      .where((item) => selectedMediaIds.contains(item.id))
      .toList(growable: false);
  final result = await favoritesViewModel.toggleFavoritesForMedia(
    selectedMedia,
  );
  if (!context.mounted) {
    return;
  }
  final favoritesState = ref.read(favoritesViewModelProvider);
  if (favoritesState is FavoritesError) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(favoritesState.message)));
    return;
  }
  final message = switch ((result.added, result.removed)) {
    (final added, final removed) when added > 0 && removed > 0 =>
      'Added $added and removed $removed favorites',
    (final added, _) when added > 0 =>
      'Added $added item${added == 1 ? '' : 's'} to favorites',
    (_, final removed) when removed > 0 =>
      'Removed $removed item${removed == 1 ? '' : 's'} from favorites',
    _ => 'No changes to favorites',
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _transferSelection(
  BuildContext context,
  List<MediaEntity> media,
  Set<String> selectedMediaIds,
  TransferMode mode,
) async {
  final selected = media
      .where((item) => selectedMediaIds.contains(item.id))
      .toList(growable: false);
  if (selected.isEmpty) {
    return;
  }
  await pickDestinationAndTransferMediaBatch(context, selected, mode: mode);
}

Future<void> _deleteSelection(
  BuildContext context,
  WidgetRef ref,
  MediaViewModelParams params,
  List<MediaEntity> media,
  Set<String> selectedMediaIds,
) async {
  if (selectedMediaIds.isEmpty) {
    return;
  }
  final selected = media
      .where((item) => selectedMediaIds.contains(item.id))
      .toList(growable: false);
  if (selected.isEmpty) {
    return;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  final result = await confirmAndDeleteMediaBatch(context, selected);
  if (result == null || !result.hasSuccesses || !context.mounted) {
    return;
  }
  final deletedIds = result.successfulIds.toSet();
  final deletedDirectories = selected.where(
    (item) => item.type == MediaType.directory && deletedIds.contains(item.id),
  );
  if (deletedDirectories.isNotEmpty) {
    final directoryRepository = container.read(directoryRepositoryProvider);
    final trackedDirectories = await directoryRepository.getDirectories();
    final trackedByPath = {
      for (final directory in trackedDirectories) directory.path: directory,
    };
    var removedTrackedRoot = false;
    for (final deleted in deletedDirectories) {
      final trackedRoot = trackedByPath[deleted.path];
      if (trackedRoot != null) {
        await directoryRepository.removeDirectory(trackedRoot.id);
        removedTrackedRoot = true;
      }
    }
    if (removedTrackedRoot) {
      container.invalidate(directoryViewModelProvider);
    }
  }
}

IconData _mediaTypeIcon(MediaType type) => switch (type) {
  MediaType.image => Icons.image_outlined,
  MediaType.video => Icons.movie_creation_outlined,
  MediaType.audio => Icons.audiotrack,
  MediaType.directory => Icons.folder,
  MediaType.text => Icons.description_outlined,
};

/// Tag-filter boundary: watches filter slices + selection union narrowly.
class _MediaTagFilter extends ConsumerWidget {
  const _MediaTagFilter({required this.params});

  final MediaViewModelParams params;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelectionMode = ref.watch(mediaSelectionModeProvider(params));
    final selectedTagIds = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaLoaded(selectedTagIds: final ids) => ids,
          _ => const <String>[],
        },
      ),
    );
    final showFavoritesOnly = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaLoaded(showFavoritesOnly: final v) => v,
          _ => false,
        },
      ),
    );
    final showUntaggedOnly = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaLoaded(showUntaggedOnly: final v) => v,
          _ => false,
        },
      ),
    );
    final visibleMediaTypes = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaLoaded(visibleMediaTypes: final v) => v,
          _ => const <MediaType>{
            MediaType.image,
            MediaType.video,
            MediaType.audio,
            MediaType.directory,
          },
        },
      ),
    );
    final selectionUnion = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaLoaded(media: final media, selectedMediaIds: final ids) =>
            _tagUnionFor(media, ids),
          _ => const <String>[],
        },
      ),
    );
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return Container(
      padding: UiSpacing.tagFilterPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final type in [
                MediaType.image,
                MediaType.video,
                MediaType.audio,
                MediaType.directory,
              ])
                FilterChip(
                  label: Text(type.label),
                  avatar: Icon(_mediaTypeIcon(type)),
                  selected: visibleMediaTypes.contains(type),
                  onSelected: (selected) {
                    final updated = Set<MediaType>.from(visibleMediaTypes);
                    if (selected) {
                      updated.add(type);
                    } else {
                      if (updated.length == 1) {
                        return;
                      }
                      updated.remove(type);
                    }
                    viewModel.setVisibleMediaTypes(updated);
                  },
                ),
              FilterChip(
                label: const Text('Favorites'),
                avatar: const Icon(Icons.star, color: Colors.amber),
                selected: showFavoritesOnly,
                onSelected: viewModel.setShowFavoritesOnly,
              ),
              FilterChip(
                label: const Text('Untagged'),
                avatar: const Icon(Icons.label_off),
                selected: showUntaggedOnly,
                onSelected: (value) async {
                  await viewModel.setShowUntaggedOnly(value);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          TagFilterChips(
            selectedTagIds: isSelectionMode ? selectionUnion : selectedTagIds,
            onSelectionChanged: isSelectionMode
                ? (_) {}
                : viewModel.filterByTags,
            onTagTapped: isSelectionMode
                ? (tag, _) => viewModel.toggleTagForSelection(tag)
                : null,
            showAllButton: !isSelectionMode,
          ),
        ],
      ),
    );
  }
}

List<String> _tagUnionFor(List<MediaEntity> media, Set<String> ids) {
  if (ids.isEmpty) {
    return const <String>[];
  }
  final union = <String>{};
  for (final item in media) {
    if (ids.contains(item.id)) {
      union.addAll(item.tagIds);
    }
  }
  return List<String>.unmodifiable(union.toList()..sort());
}

/// Status/body boundary: watches only the status kind, never selection.
class _MediaStatusBody extends ConsumerWidget {
  const _MediaStatusBody({
    required this.params,
    required this.scrollController,
    required this.overlayKey,
    required this.itemKeys,
    required this.revealedId,
    required this.onTap,
    required this.onDoubleTap,
    required this.onLongPress,
    required this.onSecondaryTap,
    required this.onPruneKeys,
  });

  final MediaViewModelParams params;
  final ScrollController scrollController;
  final GlobalKey overlayKey;
  final Map<String, GlobalKey> itemKeys;
  final String? revealedId;
  final void Function(MediaEntity media) onTap;
  final void Function(MediaEntity media) onDoubleTap;
  final void Function(MediaEntity media) onLongPress;
  final void Function(MediaEntity media) onSecondaryTap;
  final void Function(Iterable<MediaEntity> media) onPruneKeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaLoading() => 'loading',
          MediaLoaded() => 'loaded',
          MediaPermissionRevoked() => 'revoked',
          MediaError() => 'error',
          MediaEmpty() => 'empty',
        },
      ),
    );
    return switch (kind) {
      'loading' => const Center(child: CircularProgressIndicator()),
      'loaded' => _MediaLoadedGrid(
        params: params,
        scrollController: scrollController,
        overlayKey: overlayKey,
        itemKeys: itemKeys,
        revealedId: revealedId,
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        onLongPress: onLongPress,
        onSecondaryTap: onSecondaryTap,
        onPruneKeys: onPruneKeys,
      ),
      'revoked' => _MediaRevokedBody(params: params),
      'error' => _MediaErrorBody(params: params),
      _ => _MediaEmptyBody(params: params),
    };
  }
}

class _MediaRevokedBody extends ConsumerWidget {
  const _MediaRevokedBody({required this.params});

  final MediaViewModelParams params;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revoked = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaPermissionRevoked(:final directoryPath, :final directoryName) =>
            (path: directoryPath, name: directoryName),
          _ => (path: params.directoryPath, name: params.directoryName),
        },
      ),
    );
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return Center(
      child: PermissionIssuePanel(
        message:
            'The permissions for "${revoked.name}" are no longer available.',
        helpText:
            'This can happen when security-scoped bookmarks expire or when directory permissions change.',
        recoverLabel: 'Re-select Directory',
        recoverIcon: Icons.folder_open,
        tryAgainIcon: Icons.refresh,
        backIcon: Icons.arrow_back,
        tryAgainLabel: 'Try Again',
        backLabel: 'Go Back',
        onRecover: () async {
          try {
            await viewModel.recoverPermissions();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Permissions recovered successfully!'),
                  backgroundColor: Colors.green,
                ),
              );
            }
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Failed to recover permissions: $e'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          }
        },
        onTryAgain: viewModel.loadMedia,
        onBack: () => Navigator.of(context).pop(),
      ),
    );
  }
}

class _MediaErrorBody extends ConsumerWidget {
  const _MediaErrorBody({required this.params});

  final MediaViewModelParams params;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = ref.watch(
      mediaViewModelProvider(params).select(
        (s) => switch (s) {
          MediaError(:final message) => message,
          _ => 'Unknown error',
        },
      ),
    );
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error, size: UiSizing.iconHuge, color: UiColors.red),
          SizedBox(height: UiSpacing.verticalGap),
          Text('Error: $message'),
          SizedBox(height: UiSpacing.verticalGap),
          ElevatedButton(
            onPressed: viewModel.loadMedia,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _MediaEmptyBody extends ConsumerWidget {
  const _MediaEmptyBody({required this.params});

  final MediaViewModelParams params;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.image_not_supported,
            size: UiSizing.iconHuge,
            color: UiColors.grey,
          ),
          SizedBox(height: UiSpacing.verticalGap),
          const Text('No media files found in this directory'),
          SizedBox(height: UiSpacing.verticalGap),
          ElevatedButton(
            onPressed: viewModel.loadMedia,
            child: const Text('Refresh'),
          ),
        ],
      ),
    );
  }
}

/// Grid boundary: watches only items + columns, never selection.
class _MediaLoadedGrid extends ConsumerWidget {
  const _MediaLoadedGrid({
    required this.params,
    required this.scrollController,
    required this.overlayKey,
    required this.itemKeys,
    required this.revealedId,
    required this.onTap,
    required this.onDoubleTap,
    required this.onLongPress,
    required this.onSecondaryTap,
    required this.onPruneKeys,
  });

  final MediaViewModelParams params;
  final ScrollController scrollController;
  final GlobalKey overlayKey;
  final Map<String, GlobalKey> itemKeys;
  final String? revealedId;
  final void Function(MediaEntity media) onTap;
  final void Function(MediaEntity media) onDoubleTap;
  final void Function(MediaEntity media) onLongPress;
  final void Function(MediaEntity media) onSecondaryTap;
  final void Function(Iterable<MediaEntity> media) onPruneKeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(mediaGridItemsProvider(params));
    final columns = ref.watch(mediaGridColumnsProvider(params));
    onPruneKeys(media);
    final gridView = GridView.builder(
      controller: scrollController,
      padding: UiSpacing.gridPadding,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: UiGrid.crossAxisSpacing,
        mainAxisSpacing: UiGrid.mainAxisSpacing,
        childAspectRatio: UiGrid.childAspectRatio,
      ),
      itemCount: media.length,
      itemBuilder: (context, index) {
        final mediaItem = media[index];
        final itemKey = itemKeys.putIfAbsent(mediaItem.id, () => GlobalKey());
        return _MediaGridTile(
          key: itemKey,
          params: params,
          media: mediaItem,
          bookmarkData: params.bookmarkData,
          isHighlighted: mediaItem.id == revealedId,
          onTap: () => onTap(mediaItem),
          onDoubleTap: () => onDoubleTap(mediaItem),
          onLongPress: () => onLongPress(mediaItem),
          onSecondaryTap: () => onSecondaryTap(mediaItem),
        );
      },
    );
    return _MediaGridMarquee(
      params: params,
      overlayKey: overlayKey,
      itemKeys: itemKeys,
      child: gridView,
    );
  }
}

/// Keyed tile membership boundary: watches only this tile's membership +
/// selection mode, so a membership change rebuilds this tile (and the toolbar
/// count) while unchanged tiles stay quiet.
class _MediaGridTile extends ConsumerWidget {
  const _MediaGridTile({
    super.key,
    required this.params,
    required this.media,
    required this.bookmarkData,
    required this.isHighlighted,
    required this.onTap,
    required this.onDoubleTap,
    required this.onLongPress,
    required this.onSecondaryTap,
  });

  final MediaViewModelParams params;
  final MediaEntity media;
  final String? bookmarkData;
  final bool isHighlighted;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onLongPress;
  final VoidCallback onSecondaryTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelected = ref.watch(
      selectedMediaIdsProvider(params).select((ids) => ids.contains(media.id)),
    );
    final isSelectionMode = ref.watch(mediaSelectionModeProvider(params));
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return MediaGridItem(
      media: media,
      bookmarkData: bookmarkData,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      onLongPress: onLongPress,
      onSecondaryTap: onSecondaryTap,
      onSelectionToggle: () => viewModel.toggleMediaSelection(media.id),
      isSelected: isSelected,
      isSelectionMode: isSelectionMode,
      isHighlighted: isHighlighted,
    );
  }
}

/// Marquee wrapper boundary: reads selection via narrow providers.
class _MediaGridMarquee extends ConsumerWidget {
  const _MediaGridMarquee({
    required this.params,
    required this.overlayKey,
    required this.itemKeys,
    required this.child,
  });

  final MediaViewModelParams params;
  final GlobalKey overlayKey;
  final Map<String, GlobalKey> itemKeys;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(selectedMediaIdsProvider(params));
    final isSelectionMode = ref.watch(mediaSelectionModeProvider(params));
    final viewModel = ref.read(mediaViewModelProvider(params).notifier);
    return MediaMarqueeSelector(
      key: overlayKey,
      itemKeys: itemKeys,
      selection: selection,
      isSelectionMode: isSelectionMode,
      onSelectionChanged: (ids) =>
          viewModel.selectMediaRange(ids, append: false),
      onEnableSelectionMode: viewModel.enableSelectionMode,
      onClearSelection: viewModel.clearMediaSelection,
      child: child,
    );
  }
}

class _ClearMediaSelectionIntent extends Intent {
  const _ClearMediaSelectionIntent();
}

enum _CurrentDirectoryCoverAction { choose, reset }

class _SelectAllMediaIntent extends Intent {
  const _SelectAllMediaIntent();
}

class _DeleteSelectedMediaIntent extends Intent {
  const _DeleteSelectedMediaIntent();
}

class _NavigateToPreviousDirectoryIntent extends Intent {
  const _NavigateToPreviousDirectoryIntent();
}

class _RefreshMediaIntent extends Intent {
  const _RefreshMediaIntent();
}

class _NavigateToNextDirectoryIntent extends Intent {
  const _NavigateToNextDirectoryIntent();
}
