import 'dart:async';

import 'dart:ui';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/ui_constants.dart';
import '../../../../core/services/directory_access_grant.dart';
import '../../../../core/services/directory_browser_service.dart';
import '../../../../core/services/directory_picker_service.dart';
import '../../../duplicates/presentation/screens/duplicate_management_screen.dart';
import '../../../duplicates/presentation/screens/image_lookup_screen.dart';
import '../../../duplicates/presentation/view_models/image_lookup_view_model.dart';
import '../../../similar_media/presentation/similar_media_navigation.dart';
import '../../../profiles/presentation/widgets/profile_switcher.dart';

import '../../../../shared/providers/grid_columns_provider.dart';
import '../../../../shared/providers/navigation_provider.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/providers/settings_providers.dart';
import '../../../../shared/providers/similar_media_providers.dart';
import '../../../../shared/widgets/permission_issue_panel.dart';
import '../../../../shared/widgets/shortcut_help_overlay.dart';
import '../../domain/entities/tag_entity.dart';
import '../../../tagging/presentation/states/tag_state.dart';
import '../../../tagging/presentation/view_models/tag_management_view_model.dart';
import '../../../tagging/presentation/widgets/bulk_tag_assignment_dialog.dart';
import '../../../tagging/presentation/widgets/selectable_tag_chip_strip.dart';
import '../../../tagging/presentation/widgets/tag_creation_dialog.dart';
import '../../../favorites/presentation/view_models/favorites_view_model.dart';
import '../../domain/entities/directory_entity.dart';
import '../models/directory_navigation_target.dart';
import '../view_models/directory_grid_view_model.dart';
import '../view_models/directory_selection_view_model.dart';
import '../widgets/directory_grid_item.dart';
import '../widgets/directory_search_bar.dart';
import '../widgets/column_selector_popup.dart';
import '../widgets/add_directories_dialog.dart';
import 'media_grid_screen.dart';

/// Screen for displaying directories in a customizable grid layout.
class DirectoryGridScreen extends ConsumerStatefulWidget {
  const DirectoryGridScreen({super.key});

  @override
  ConsumerState<DirectoryGridScreen> createState() =>
      _DirectoryGridScreenState();
}

class _DirectoryGridScreenState extends ConsumerState<DirectoryGridScreen> {
  bool _isDragging = false;
  final GlobalKey _directoryGridOverlayKey = GlobalKey();
  final Map<String, GlobalKey> _directoryItemKeys = <String, GlobalKey>{};
  late final FocusNode _focusNode;
  late final ScrollController _gridScrollController;

  /// Coalesced marquee pointer state: moves within a frame collapse into one
  /// geometry pass + one view-model emission.
  Offset? _marqueePendingPosition;
  bool _marqueeFrameScheduled = false;

  /// Mounted-tile geometry reused until scroll/layout/data invalidates it.
  Map<String, Rect> _marqueeRectCache = <String, Rect>{};
  String _marqueeGeometryKey = '';
  Size? _marqueeCachedSize;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _gridScrollController = ScrollController();
    _gridScrollController.addListener(_invalidateMarqueeGeometry);
  }

  @override
  void dispose() {
    _gridScrollController.removeListener(_invalidateMarqueeGeometry);
    _gridScrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _invalidateMarqueeGeometry() {
    _marqueeGeometryKey = '';
    _marqueeRectCache = <String, Rect>{};
    _marqueeCachedSize = null;
  }

  void _unregisterDirectoryItemKey(String id) {
    _directoryItemKeys.remove(id);
    _marqueeRectCache.remove(id);
  }

  @override
  Widget build(BuildContext context) {
    // The tabs share an `IndexedStack`, which hides the backgrounded ones behind
    // `ExcludeFocus`: leaving this tab drops the focus this screen was autofocused
    // with, and coming back does not re-run `autofocus`, which fires once. So take
    // the focus back — at the end of the frame, since until this tab is the one
    // being shown, `ExcludeFocus` refuses the request.
    ref.listen<AppTab>(selectedTabProvider, (previous, next) {
      if (next != AppTab.library) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusNode.requestFocus();
        }
      });
    });

    final viewModel = ref.read(directoryViewModelProvider.notifier);

    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.escape):
            _ClearDirectorySelectionIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ClearDirectorySelectionIntent:
              CallbackAction<_ClearDirectorySelectionIntent>(
                onInvoke: (_) {
                  final hasSelection = ref.read(directorySelectionModeProvider);
                  if (hasSelection) {
                    ref
                        .read(directoryViewModelProvider.notifier)
                        .clearDirectorySelection();
                  }
                  return null;
                },
              ),
        },
        child: Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Scaffold(
            appBar: _DirectoryScreenAppBar(onShowHelp: _showShortcutHelp),
            body: DropTarget(
              onDragDone: (details) => _onDragDone(details, viewModel),
              onDragEntered: (_) => setState(() => _isDragging = true),
              onDragExited: (_) => setState(() => _isDragging = false),
              child: Stack(
                children: [
                  Column(
                    children: [
                      const DirectorySearchBar(),
                      const _DirectoryTagFilter(),
                      Expanded(
                        child: _DirectoryStatusBody(
                          scrollController: _gridScrollController,
                          overlayKey: _directoryGridOverlayKey,
                          itemKeys: _directoryItemKeys,
                          onPruneKeys: _pruneDirectoryItemKeys,
                          geometryKeyFor: _geometryKeyFor,
                          marqueeBuilder: (viewModel, geometryKey, child) =>
                              _buildDirectoryMarqueeWrapper(
                                viewModel: viewModel,
                                geometryKey: geometryKey,
                                child: child,
                              ),
                          onNavigate: (context, directory, siblings, index) =>
                              _navigateToMediaGrid(
                                context,
                                directory,
                                siblings,
                                index,
                              ),
                          onDelete: (context, directory, vm) =>
                              _showDeleteConfirmation(context, directory, vm),
                          onAssignTags: _assignTagsToDirectory,
                        ),
                      ),
                    ],
                  ),
                  if (_isDragging)
                    Container(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: UiOpacity.subtle),
                      child: Center(
                        child: Container(
                          padding: UiSpacing.dialogPadding,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(
                              UiSizing.borderRadiusMedium,
                            ),
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: UiSizing.borderWidth,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.folder, size: UiSizing.iconExtraLarge),
                              SizedBox(height: UiSpacing.verticalGap),
                              const Text('Drop directories here to add them'),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Duplicate cleanup means moving files to the Trash, which is macOS-only in
  /// this app, so the entry point follows the same gate as the folder
  /// move/delete actions.
  void _onDragDone(DropDoneDetails details, DirectoryViewModel viewModel) {
    setState(() => _isDragging = false);

    for (final file in details.files) {
      // Only add directories, not files
      if (file.path.endsWith('/') || !file.path.contains('.')) {
        viewModel.addDirectory(file.path, silent: true);
      }
    }
  }

  String _geometryKeyFor(List<DirectoryEntity> directories, int columns) {
    final buffer = StringBuffer()
      ..write(columns)
      ..write(':');
    for (final directory in directories) {
      buffer
        ..write(directory.id)
        ..write(';');
    }
    return buffer.toString();
  }

  Widget _buildDirectoryMarqueeWrapper({
    required Widget child,
    required DirectoryViewModel viewModel,
    required String geometryKey,
  }) {
    final selectionNotifier = ref.read(
      directorySelectionViewModelProvider.notifier,
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _handleDirectoryPointerDown(
        event,
        viewModel,
        selectionNotifier,
        geometryKey,
      ),
      onPointerMove: (event) => _handleDirectoryPointerMove(
        event,
        viewModel,
        selectionNotifier,
        geometryKey,
      ),
      onPointerUp: (_) {
        _marqueePendingPosition = null;
        _marqueeFrameScheduled = false;
        selectionNotifier.endMarquee();
      },
      onPointerCancel: (_) {
        _marqueePendingPosition = null;
        _marqueeFrameScheduled = false;
        selectionNotifier.endMarquee();
      },
      child: Stack(
        key: _directoryGridOverlayKey,
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: child),
          const _DirectoryMarqueeOverlay(),
        ],
      ),
    );
  }

  void _handleDirectoryPointerDown(
    PointerDownEvent event,
    DirectoryViewModel viewModel,
    DirectorySelectionViewModel selectionNotifier,
    String geometryKey,
  ) {
    if (event.kind != PointerDeviceKind.mouse ||
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }

    final overlayContext = _directoryGridOverlayKey.currentContext;
    if (overlayContext == null) {
      return;
    }
    final overlayBox = overlayContext.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.attached) {
      return;
    }

    final cachedItemRects = _resolveMarqueeRects(geometryKey);
    final localPosition = overlayBox.globalToLocal(event.position);
    if (_isPointInsideAnyRect(localPosition, cachedItemRects.values)) {
      return;
    }

    final baseSelection = viewModel.selectedDirectoryIds;
    final appendMode = _isMultiSelectModifierPressed();

    selectionNotifier.startMarquee(
      baseSelection: baseSelection,
      dragStart: localPosition,
      appendMode: appendMode,
      cachedItemRects: cachedItemRects,
    );

    _updateDirectoryMarqueeSelection(viewModel, selectionNotifier);
  }

  void _handleDirectoryPointerMove(
    PointerMoveEvent event,
    DirectoryViewModel viewModel,
    DirectorySelectionViewModel selectionNotifier,
    String geometryKey,
  ) {
    final selectionState = ref.read(directorySelectionViewModelProvider);
    if (selectionState is! DirectorySelectionActive) {
      return;
    }

    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryMouseButton) == 0) {
      _marqueePendingPosition = null;
      _marqueeFrameScheduled = false;
      selectionNotifier.endMarquee();
      return;
    }

    final overlayContext = _directoryGridOverlayKey.currentContext;
    if (overlayContext == null) {
      return;
    }
    final overlayBox = overlayContext.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.attached) {
      return;
    }

    // Coalesce moves within a frame: only the latest position is applied.
    _marqueePendingPosition = overlayBox.globalToLocal(event.position);
    if (_marqueeFrameScheduled) {
      return;
    }
    _marqueeFrameScheduled = true;
    WidgetsBinding.instance.scheduleFrameCallback((_) {
      _marqueeFrameScheduled = false;
      if (!mounted) {
        return;
      }
      final pending = _marqueePendingPosition;
      _marqueePendingPosition = null;
      if (pending == null) {
        return;
      }
      final currentState = ref.read(directorySelectionViewModelProvider);
      if (currentState is! DirectorySelectionActive) {
        return;
      }
      final rects = _resolveMarqueeRects(geometryKey);
      selectionNotifier.updateMarqueeDrag(
        currentPosition: pending,
        cachedItemRects: rects,
      );
      _updateDirectoryMarqueeSelection(viewModel, selectionNotifier);
    });
  }

  void _updateDirectoryMarqueeSelection(
    DirectoryViewModel viewModel,
    DirectorySelectionViewModel selectionNotifier,
  ) {
    final selectionState = ref.read(directorySelectionViewModelProvider);
    if (selectionState is! DirectorySelectionActive) {
      return;
    }

    final intersectingIds = <String>{};

    for (final entry in selectionState.cachedItemRects.entries) {
      if (entry.value.overlaps(selectionState.selectionRect)) {
        intersectingIds.add(entry.key);
      }
    }

    final desiredSelection = selectionState.appendMode
        ? {...selectionState.marqueeBaseSelection, ...intersectingIds}
        : intersectingIds;

    if (setEquals(desiredSelection, selectionState.lastMarqueeSelection)) {
      return;
    }

    selectionNotifier.updateMarqueeSelection(
      desiredSelection: desiredSelection,
    );
    viewModel.selectDirectoryRange(desiredSelection, append: false);
  }

  Map<String, Rect> _resolveMarqueeRects(String geometryKey) {
    final overlayContext = _directoryGridOverlayKey.currentContext;
    final overlayBox = overlayContext?.findRenderObject() as RenderBox?;
    final overlaySize = (overlayBox != null && overlayBox.attached)
        ? overlayBox.size
        : null;
    if (_marqueeGeometryKey == geometryKey &&
        overlaySize != null &&
        overlaySize == _marqueeCachedSize &&
        _marqueeRectCache.isNotEmpty) {
      return _marqueeRectCache;
    }
    final rects = _computeDirectoryItemRects();
    _marqueeRectCache = rects;
    _marqueeGeometryKey = geometryKey;
    _marqueeCachedSize = overlaySize;
    return rects;
  }

  Map<String, Rect> _computeDirectoryItemRects() {
    final overlayContext = _directoryGridOverlayKey.currentContext;
    if (overlayContext == null) {
      return <String, Rect>{};
    }

    final overlayBox = overlayContext.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.attached) {
      return <String, Rect>{};
    }

    final rects = <String, Rect>{};
    final staleKeys = <String>[];
    _directoryItemKeys.forEach((id, key) {
      final context = key.currentContext;
      if (context == null) {
        staleKeys.add(id);
        return;
      }
      final renderObject = context.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.attached) {
        staleKeys.add(id);
        return;
      }
      final topLeft = renderObject.localToGlobal(
        Offset.zero,
        ancestor: overlayBox,
      );
      rects[id] = Rect.fromLTWH(
        topLeft.dx,
        topLeft.dy,
        renderObject.size.width,
        renderObject.size.height,
      );
    });

    for (final id in staleKeys) {
      _unregisterDirectoryItemKey(id);
    }

    return rects;
  }

  void _pruneDirectoryItemKeys(Iterable<DirectoryEntity> directories) {
    final validIds = directories.map((directory) => directory.id).toSet();
    // Deferred: this runs inside _DirectorySharedGrid.build, and pruning the
    // selection view model synchronously would mutate a provider mid-build.
    // The post-frame callback keeps the same pruning, just outside the build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final removed = <String>[];
      _directoryItemKeys.removeWhere((id, _) {
        final drop = !validIds.contains(id);
        if (drop) {
          removed.add(id);
        }
        return drop;
      });
      for (final id in removed) {
        _marqueeRectCache.remove(id);
      }
      if (removed.isNotEmpty) {
        _marqueeGeometryKey = '';
        final notifier = ref.read(
          directorySelectionViewModelProvider.notifier,
        );
        notifier.pruneCachedRects(validIds);
      }
    });
  }

  bool _isPointInsideAnyRect(Offset point, Iterable<Rect> rects) {
    for (final rect in rects) {
      if (rect.contains(point)) {
        return true;
      }
    }
    return false;
  }

  bool _isMultiSelectModifierPressed() {
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight) ||
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight) ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
  }

  List<DirectoryNavigationTarget> _mapDirectoriesToNavigationTargets(
    List<DirectoryEntity> directories,
  ) {
    return directories
        .map(
          (directory) => DirectoryNavigationTarget(
            path: directory.path,
            name: directory.name,
            bookmarkData: directory.bookmarkData,
          ),
        )
        .toList();
  }

  void _navigateToMediaGrid(
    BuildContext context,
    DirectoryEntity directory,
    List<DirectoryEntity> siblingDirectories,
    int currentIndex,
  ) {
    final navigationTargets = _mapDirectoriesToNavigationTargets(
      siblingDirectories,
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => MediaGridScreen(
          directoryPath: directory.path,
          directoryName: directory.name,
          bookmarkData: directory.bookmarkData,
          siblingDirectories: navigationTargets,
          currentDirectoryIndex: currentIndex,
        ),
      ),
    );
  }

  void _showDeleteConfirmation(
    BuildContext context,
    DirectoryEntity directory,
    DirectoryViewModel viewModel,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Directory'),
        content: Text(
          'Are you sure you want to remove "${directory.name}" from the library?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              viewModel.removeDirectory(directory.id);
              Navigator.of(context).pop();
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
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

  Future<void> _assignTagsToDirectory(
    DirectoryEntity directory,
    List<String> tagIds,
  ) async {
    final assignTagUseCase = ref.read(assignTagUseCaseProvider);

    try {
      await assignTagUseCase.setTagsForDirectory(directory.id, tagIds);
      await ref.read(directoryViewModelProvider.notifier).loadDirectories();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to assign tags: $e')));
      }
      rethrow;
    }
  }
}

DirectorySortOption _extractDirectorySortOption(DirectoryState state) =>
    switch (state) {
      DirectoryLoaded(:final sortOption) => sortOption,
      DirectoryPermissionRevoked(:final sortOption) => sortOption,
      DirectoryBookmarkInvalid(:final sortOption) => sortOption,
      _ => DirectorySortOption.nameAscending,
    };

List<String> _extractDirectorySelectedTagIds(DirectoryState state) =>
    switch (state) {
      DirectoryLoaded(:final selectedTagIds) => selectedTagIds,
      DirectoryPermissionRevoked(:final selectedTagIds) => selectedTagIds,
      DirectoryBookmarkInvalid(:final selectedTagIds) => selectedTagIds,
      _ => const <String>[],
    };

bool _extractDirectoryShowFavoritesOnly(DirectoryState state) =>
    switch (state) {
      DirectoryLoaded(:final showFavoritesOnly) => showFavoritesOnly,
      DirectoryPermissionRevoked(:final showFavoritesOnly) => showFavoritesOnly,
      DirectoryBookmarkInvalid(:final showFavoritesOnly) => showFavoritesOnly,
      _ => false,
    };

/// Marquee overlay isolated from the grid body.
///
/// Watches only the marquee rect via `select`, so per-frame drag updates
/// repaint this overlay without rebuilding directory tiles.
class _DirectoryMarqueeOverlay extends ConsumerWidget {
  const _DirectoryMarqueeOverlay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectionRect = ref.watch(directoryMarqueeRectProvider);
    if (selectionRect == null) {
      return const SizedBox.shrink();
    }
    return Positioned.fromRect(
      rect: selectionRect,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.primary.withValues(alpha: 0.12),
            border: Border.all(
              color: Theme.of(context).colorScheme.primary,
              width: UiSizing.borderWidth,
            ),
          ),
        ),
      ),
    );
  }
}

/// AppBar boundary: watches only selection mode.
class _DirectoryScreenAppBar extends ConsumerWidget
    implements PreferredSizeWidget {
  const _DirectoryScreenAppBar({required this.onShowHelp});

  /// Shows the shortcut help and refocuses the grid on close.
  final Future<void> Function() onShowHelp;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelectionMode = ref.watch(directorySelectionModeProvider);
    if (isSelectionMode) {
      return _DirectorySelectionAppBar(onShowHelp: onShowHelp);
    }
    return _DirectoryNormalAppBar(onShowHelp: onShowHelp);
  }
}

/// Normal toolbar boundary: watches only sort + lookup/busy slices.
class _DirectoryNormalAppBar extends ConsumerWidget
    implements PreferredSizeWidget {
  const _DirectoryNormalAppBar({required this.onShowHelp});

  /// Shows the shortcut help and refocuses the grid on close.
  final Future<void> Function() onShowHelp;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  bool get _isMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentSortOption = ref.watch(
      directoryViewModelProvider.select(_extractDirectorySortOption),
    );
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    final imageLookupState = ref.watch(imageLookupViewModelProvider);
    final similarSearchBusy =
        _isMacOS &&
        ref.watch(
          similarMediaViewModelProvider.select(
            (state) => state.modes.values.any((mode) => mode.isBusy),
          ),
        );
    return AppBar(
      title: const ProfileSwitcher(fallbackTitle: 'Directories'),
      actions: [
        IconButton(
          icon: const Icon(Icons.add),
          onPressed: () => _showAddDialog(context, ref),
        ),
        IconButton(
          icon: const Icon(Icons.tag),
          onPressed: () => TagCreationDialog.show(context),
        ),
        PopupMenuButton<DirectorySortOption>(
          icon: const Icon(Icons.sort),
          tooltip: 'Sort',
          onSelected: viewModel.changeSortOption,
          itemBuilder: (context) => [
            for (final option in DirectorySortOption.values)
              CheckedPopupMenuItem<DirectorySortOption>(
                value: option,
                checked: option == currentSortOption,
                child: Text(option.label),
              ),
          ],
        ),
        IconButton(
          icon: const Icon(Icons.view_module),
          onPressed: () => _showColumns(context, ref),
        ),
        if (_isMacOS)
          IconButton(
            icon: const Icon(Icons.difference_outlined),
            tooltip: 'Find duplicate images',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => const DuplicateManagementScreen(),
              ),
            ),
          ),
        if (_isMacOS)
          IconButton(
            icon: Badge(
              isLabelVisible:
                  imageLookupState.isBusy ||
                  imageLookupState.phase is ImageLookupResults,
              child: const Icon(Icons.perm_media_outlined),
            ),
            tooltip: imageLookupState.isBusy
                ? 'Media lookup running in background'
                : 'Find matches for images or videos',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => const ImageLookupScreen(),
              ),
            ),
          ),
        if (_isMacOS)
          IconButton(
            icon: Badge(
              isLabelVisible: similarSearchBusy,
              child: const Icon(Icons.manage_search_outlined),
            ),
            tooltip: similarSearchBusy
                ? 'Similar media search running in background'
                : 'Search for Similar Media',
            onPressed: () => unawaited(openSimilarMediaSearch(context)),
          ),
        IconButton(
          icon: const Icon(Icons.help_outline),
          tooltip: 'Keyboard shortcuts (?)',
          onPressed: () => unawaited(onShowHelp()),
        ),
      ],
    );
  }
}

void _showAddDialog(BuildContext context, WidgetRef ref) {
  final isMacOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
  final isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  final description = isMacOS
      ? 'You can drag and drop one or more directories onto the screen, '
            'or browse for directories one at a time.'
      : isIOS
      ? 'Choose one parent folder, then select several folders inside it. '
            'You can also add individual folders from different locations.'
      : 'Browse for directories and stage them before adding them.';
  const directoryPickerService = DirectoryPickerService();
  final directoryBrowserService = DirectoryBrowserService();
  showDialog(
    context: context,
    builder: (context) => AddDirectoriesDialog(
      description: description,
      pickDirectories: () async {
        if (!isIOS) {
          return directoryPickerService.pickDirectories();
        }
        final grant = await directoryPickerService.pickSingleDirectory();
        return grant == null
            ? const <DirectoryAccessGrant>[]
            : <DirectoryAccessGrant>[grant];
      },
      pickParentDirectory: isIOS
          ? () => directoryPickerService.pickSingleDirectory(
              dialogTitle: 'Choose a Parent Folder',
            )
          : null,
      listChildDirectories: isIOS ? directoryBrowserService.listChildren : null,
      createChildGrants: isIOS ? directoryBrowserService.createGrants : null,
      addDirectories: (grants) {
        return ref
            .read(directoryViewModelProvider.notifier)
            .addDirectories(grants);
      },
    ),
  );
}

void _showColumns(BuildContext context, WidgetRef ref) {
  final currentColumns = ref.read(gridColumnsProvider);
  showDialog(
    context: context,
    builder: (context) => ColumnSelectorPopup(
      currentColumns: currentColumns,
      onColumnsSelected: (columns) {
        ref.read(directoryViewModelProvider.notifier).setColumns(columns);
        Navigator.of(context).pop();
      },
    ),
  );
}

/// Selection toolbar boundary: watches only count + ids + accessible list.
class _DirectorySelectionAppBar extends ConsumerWidget
    implements PreferredSizeWidget {
  const _DirectorySelectionAppBar({required this.onShowHelp});

  /// Shows the shortcut help and refocuses the grid on close.
  final Future<void> Function() onShowHelp;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedCount = ref.watch(selectedDirectoryCountProvider);
    final selectedIds = ref.watch(selectedDirectoryIdsProvider);
    final accessible = ref.watch(
      directoryGridSliceProvider.select((slice) => slice.accessible),
    );
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: 'Clear selection',
        onPressed: viewModel.clearDirectorySelection,
      ),
      title: Text(
        '$selectedCount selected',
        style: theme.textTheme.titleLarge?.copyWith(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
      actions: [
        FilledButton.icon(
          onPressed: () =>
              unawaited(_assignTagsToSelection(context, ref, viewModel)),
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
            _toggleFavorites(context, ref, accessible, selectedIds),
          ),
          icon: const Icon(Icons.favorite),
          label: const Text('Toggle Favorites'),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: const TextStyle(fontSize: 12),
          ),
        ),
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

Future<void> _assignTagsToSelection(
  BuildContext context,
  WidgetRef ref,
  DirectoryViewModel viewModel,
) async {
  final selectionCount = viewModel.selectedDirectoryCount;
  final initialTags = viewModel.commonTagIdsForSelection();
  final applied = await BulkTagAssignmentDialog.show(
    context,
    title: 'Assign Tags ($selectionCount selected)',
    description:
        'Choose the tags that should be applied to every selected directory. '
        'Existing tags will be replaced.',
    initialTagIds: initialTags,
    onTagsAssigned: viewModel.applyTagsToSelection,
  );
  if (!context.mounted || !applied) {
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Updated tags for $selectionCount directories')),
  );
}

Future<void> _toggleFavorites(
  BuildContext context,
  WidgetRef ref,
  List<DirectoryEntity> accessibleDirectories,
  Set<String> selectedDirectoryIds,
) async {
  if (selectedDirectoryIds.isEmpty) {
    return;
  }
  final selectedDirectories = accessibleDirectories
      .where((directory) => selectedDirectoryIds.contains(directory.id))
      .toList(growable: false);
  if (selectedDirectories.isEmpty) {
    return;
  }
  final favoritesViewModel = ref.read(favoritesViewModelProvider.notifier);
  final result = await favoritesViewModel.toggleFavoritesForDirectories(
    selectedDirectories,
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
      'Added $added and removed $removed directory favorites',
    (final added, _) when added > 0 =>
      'Added $added director${added == 1 ? 'y' : 'ies'} to favorites',
    (_, final removed) when removed > 0 =>
      'Removed $removed director${removed == 1 ? 'y' : 'ies'} from favorites',
    _ => 'No changes to directory favorites',
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Tag-filter boundary with narrow selects; never watches selection sets.
class _DirectoryTagFilter extends ConsumerWidget {
  const _DirectoryTagFilter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tagSlice = ref.watch(
      tagViewModelProvider.select(
        (state) => switch (state) {
          TagLoading() => (
            kind: 'loading',
            tags: const <TagEntity>[],
            message: '',
          ),
          TagError(:final message) => (
            kind: 'error',
            tags: const <TagEntity>[],
            message: message,
          ),
          TagEmpty() => (kind: 'empty', tags: const <TagEntity>[], message: ''),
          TagLoaded(:final tags) => (kind: 'loaded', tags: tags, message: ''),
        },
      ),
    );
    final selectedTagIds = ref.watch(
      directoryViewModelProvider.select(_extractDirectorySelectedTagIds),
    );
    final showFavoritesOnly = ref.watch(
      directoryViewModelProvider.select(_extractDirectoryShowFavoritesOnly),
    );
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    final hasFavoriteDirectories = ref.watch(
      favoritesViewModelProvider.select(
        (state) => switch (state) {
          FavoritesLoaded(:final directoryFavorites) =>
            directoryFavorites.isNotEmpty,
          _ => false,
        },
      ),
    );
    final shouldShowFavoritesChip = hasFavoriteDirectories || showFavoritesOnly;
    return Container(
      height: UiSizing.tagFilterHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          if (shouldShowFavoritesChip) ...[
            FilterChip(
              label: const Text('Favorites'),
              avatar: const Icon(Icons.star, color: Colors.amber),
              selected: showFavoritesOnly,
              onSelected: (value) {
                if (!hasFavoriteDirectories && value) {
                  return;
                }
                viewModel.setShowFavoritesOnly(value);
              },
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: switch (tagSlice.kind) {
              'loading' => const Center(child: CircularProgressIndicator()),
              'error' => Center(
                child: Text(
                  'Error loading tags: ${tagSlice.message}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              'empty' => const SizedBox.shrink(),
              _ => SelectableTagChipStrip(
                tags: tagSlice.tags,
                selectedTagIds: selectedTagIds,
                onSelectionChanged: (newSelection) {
                  viewModel.filterByTags(newSelection);
                },
              ),
            },
          ),
        ],
      ),
    );
  }
}

/// Status/body boundary: watches only the grid slice kind + data.
class _DirectoryStatusBody extends ConsumerWidget {
  const _DirectoryStatusBody({
    required this.scrollController,
    required this.overlayKey,
    required this.itemKeys,
    required this.onPruneKeys,
    required this.geometryKeyFor,
    required this.marqueeBuilder,
    required this.onNavigate,
    required this.onDelete,
    required this.onAssignTags,
  });

  final ScrollController scrollController;
  final GlobalKey overlayKey;
  final Map<String, GlobalKey> itemKeys;
  final void Function(Iterable<DirectoryEntity> directories) onPruneKeys;
  final String Function(List<DirectoryEntity> directories, int columns)
  geometryKeyFor;
  final Widget Function(
    DirectoryViewModel viewModel,
    String geometryKey,
    Widget child,
  )
  marqueeBuilder;
  final void Function(
    BuildContext context,
    DirectoryEntity directory,
    List<DirectoryEntity> siblings,
    int index,
  )
  onNavigate;
  final void Function(
    BuildContext context,
    DirectoryEntity directory,
    DirectoryViewModel viewModel,
  )
  onDelete;
  final Future<void> Function(DirectoryEntity directory, List<String> tagIds)
  onAssignTags;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slice = ref.watch(directoryGridSliceProvider);
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    return switch (slice.kind) {
      'loading' => const Center(child: CircularProgressIndicator()),
      'loaded' => _DirectorySharedGrid(
        directories: slice.accessible,
        columns: slice.columns,
        dimmedIds: const <String>{},
        scrollController: scrollController,
        overlayKey: overlayKey,
        itemKeys: itemKeys,
        onPruneKeys: onPruneKeys,
        geometryKeyFor: geometryKeyFor,
        marqueeBuilder: marqueeBuilder,
        onNavigate: onNavigate,
        onDelete: onDelete,
        onAssignTags: onAssignTags,
      ),
      'revoked' => Column(
        children: [
          PermissionIssuePanel(
            title: 'Access to some directories has been revoked',
            message:
                '${slice.inaccessible.length} directory(ies) are inaccessible due to permission changes.',
            helpText: 'Select "Re-grant Permissions" to restore access.',
            recoverLabel: 'Re-grant Permissions',
            recoverIcon: Icons.verified_user,
            accentColor: Theme.of(context).colorScheme.error,
            borderColor: Theme.of(context).colorScheme.error,
            backgroundColor: Theme.of(context).colorScheme.surface,
            margin: UiSpacing.gridPadding,
            padding: const EdgeInsets.all(16),
            fullWidth: true,
            dense: true,
            onRecover: () async =>
                _showReGrantDialog(context, ref, slice.inaccessible, viewModel),
          ),
          Expanded(
            child: _DirectorySharedGrid(
              directories: [...slice.accessible, ...slice.inaccessible],
              columns: slice.columns,
              dimmedIds: {for (final d in slice.inaccessible) d.id},
              scrollController: scrollController,
              overlayKey: overlayKey,
              itemKeys: itemKeys,
              onPruneKeys: onPruneKeys,
              geometryKeyFor: geometryKeyFor,
              marqueeBuilder: marqueeBuilder,
              onNavigate: onNavigate,
              onDelete: onDelete,
              onAssignTags: onAssignTags,
            ),
          ),
        ],
      ),
      'invalid' => Column(
        children: [
          Container(
            padding: UiSpacing.gridPadding,
            color: Colors.red.shade50,
            child: Row(
              children: [
                Icon(Icons.error, color: UiColors.red),
                SizedBox(width: UiSpacing.smallGap),
                Expanded(
                  child: Text(
                    '${slice.invalid.length} directory(ies) have invalid bookmarks. '
                    'Click "Recover Bookmarks" to re-select directories.',
                    style: TextStyle(color: UiColors.red),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => _showRecoverDialog(
                    context,
                    ref,
                    slice.invalid,
                    viewModel,
                  ),
                  child: const Text('Recover Bookmarks'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _DirectorySharedGrid(
              directories: [...slice.accessible, ...slice.invalid],
              columns: slice.columns,
              dimmedIds: {for (final d in slice.invalid) d.id},
              scrollController: scrollController,
              overlayKey: overlayKey,
              itemKeys: itemKeys,
              onPruneKeys: onPruneKeys,
              geometryKeyFor: geometryKeyFor,
              marqueeBuilder: marqueeBuilder,
              onNavigate: onNavigate,
              onDelete: onDelete,
              onAssignTags: onAssignTags,
            ),
          ),
        ],
      ),
      'error' => _DirectoryErrorBody(),
      _ => _DirectoryEmptyBody(),
    };
  }
}

Future<void> _showReGrantDialog(
  BuildContext context,
  WidgetRef ref,
  List<DirectoryEntity> inaccessible,
  DirectoryViewModel viewModel,
) async {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Re-grant Permissions'),
      content: Text(
        'This will prompt you to re-select '
        '${inaccessible.length} directory(ies) to restore access.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () async {
            Navigator.of(context).pop();
            for (final directory in inaccessible) {
              await viewModel.recoverDirectoryBookmark(
                directory.id,
                directory.path,
              );
            }
          },
          child: const Text('Re-grant Permissions'),
        ),
      ],
    ),
  );
}

Future<void> _showRecoverDialog(
  BuildContext context,
  WidgetRef ref,
  List<DirectoryEntity> invalid,
  DirectoryViewModel viewModel,
) async {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Recover Bookmarks'),
      content: Text(
        'This will prompt you to re-select ${invalid.length} directory(ies) to recover bookmarks. '
        'You will need to select the same directories again.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () async {
            Navigator.of(context).pop();
            for (final directory in invalid) {
              await viewModel.recoverDirectoryBookmark(
                directory.id,
                directory.path,
              );
            }
          },
          child: const Text('Recover Bookmarks'),
        ),
      ],
    ),
  );
}

class _DirectoryErrorBody extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = ref.watch(
      directoryViewModelProvider.select(
        (state) => switch (state) {
          DirectoryError(:final message) => message,
          _ => 'Unknown error',
        },
      ),
    );
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error, size: UiSizing.iconHuge, color: UiColors.red),
          SizedBox(height: UiSpacing.verticalGap),
          Text('Error: $message'),
          SizedBox(height: UiSpacing.verticalGap),
          ElevatedButton(
            onPressed: viewModel.loadDirectories,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _DirectoryEmptyBody extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_open,
            size: UiSizing.iconHuge,
            color: UiColors.grey,
          ),
          SizedBox(height: UiSpacing.verticalGap),
          const Text('No directories found'),
          SizedBox(height: UiSpacing.verticalGap),
          ElevatedButton(
            onPressed: () => _showAddDialog(context, ref),
            child: const Text('Add Directories'),
          ),
        ],
      ),
    );
  }
}

/// Grid boundary: watches only accessible list identity + columns via the
/// slice parent; tiles below watch per-id membership.
class _DirectorySharedGrid extends ConsumerWidget {
  const _DirectorySharedGrid({
    required this.directories,
    required this.columns,
    required this.dimmedIds,
    required this.scrollController,
    required this.overlayKey,
    required this.itemKeys,
    required this.onPruneKeys,
    required this.geometryKeyFor,
    required this.marqueeBuilder,
    required this.onNavigate,
    required this.onDelete,
    required this.onAssignTags,
  });

  final List<DirectoryEntity> directories;
  final int columns;
  final Set<String> dimmedIds;
  final ScrollController scrollController;
  final GlobalKey overlayKey;
  final Map<String, GlobalKey> itemKeys;
  final void Function(Iterable<DirectoryEntity> directories) onPruneKeys;
  final String Function(List<DirectoryEntity> directories, int columns)
  geometryKeyFor;
  final Widget Function(
    DirectoryViewModel viewModel,
    String geometryKey,
    Widget child,
  )
  marqueeBuilder;
  final void Function(
    BuildContext context,
    DirectoryEntity directory,
    List<DirectoryEntity> siblings,
    int index,
  )
  onNavigate;
  final void Function(
    BuildContext context,
    DirectoryEntity directory,
    DirectoryViewModel viewModel,
  )
  onDelete;
  final Future<void> Function(DirectoryEntity directory, List<String> tagIds)
  onAssignTags;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    onPruneKeys(directories);
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    final gridView = GridView.builder(
      controller: scrollController,
      padding: UiSpacing.gridPadding,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: UiGrid.crossAxisSpacing,
        mainAxisSpacing: UiGrid.mainAxisSpacing,
        childAspectRatio: UiGrid.childAspectRatio,
      ),
      itemCount: directories.length,
      itemBuilder: (context, index) {
        final directory = directories[index];
        final itemKey = itemKeys.putIfAbsent(directory.id, () => GlobalKey());
        return _DirectoryGridTile(
          key: itemKey,
          directory: directory,
          siblings: directories,
          index: index,
          dimmed: dimmedIds.contains(directory.id),
          onNavigate: onNavigate,
          onDelete: onDelete,
          onAssignTags: onAssignTags,
        );
      },
    );
    return marqueeBuilder(
      viewModel,
      geometryKeyFor(directories, columns),
      gridView,
    );
  }
}

/// Keyed tile membership boundary: watches only this tile's membership +
/// selection mode + tagged-counts flag.
class _DirectoryGridTile extends ConsumerWidget {
  const _DirectoryGridTile({
    super.key,
    required this.directory,
    required this.siblings,
    required this.index,
    required this.dimmed,
    required this.onNavigate,
    required this.onDelete,
    required this.onAssignTags,
  });

  final DirectoryEntity directory;
  final List<DirectoryEntity> siblings;
  final int index;
  final bool dimmed;
  final void Function(
    BuildContext context,
    DirectoryEntity directory,
    List<DirectoryEntity> siblings,
    int index,
  )
  onNavigate;
  final void Function(
    BuildContext context,
    DirectoryEntity directory,
    DirectoryViewModel viewModel,
  )
  onDelete;
  final Future<void> Function(DirectoryEntity directory, List<String> tagIds)
  onAssignTags;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelected = ref.watch(
      selectedDirectoryIdsProvider.select((ids) => ids.contains(directory.id)),
    );
    final isSelectionMode = ref.watch(directorySelectionModeProvider);
    final showTaggedMediaCounts = ref.watch(
      showDirectoryTaggedMediaCountsProvider,
    );
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    final tile = DirectoryGridItem(
      directory: directory,
      onTap: dimmed
          ? () {}
          : () => onNavigate(context, directory, siblings, index),
      onDelete: () => onDelete(context, directory, viewModel),
      onAssignTags: (tagIds) => onAssignTags(directory, tagIds),
      onSelectionToggle: () => viewModel.toggleDirectorySelection(directory.id),
      isSelected: isSelected,
      isSelectionMode: isSelectionMode,
      showTaggedMediaCounts: showTaggedMediaCounts,
    );
    if (!dimmed) {
      return tile;
    }
    return Opacity(opacity: UiOpacity.disabled, child: tile);
  }
}

class _ClearDirectorySelectionIntent extends Intent {
  const _ClearDirectorySelectionIntent();
}
