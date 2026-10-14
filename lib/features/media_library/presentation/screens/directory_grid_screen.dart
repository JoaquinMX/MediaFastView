import 'dart:async';

import 'dart:developer' as developer;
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

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  List<String> _lastLoggedSelectedTagIds = const [];
  List<String> _lastLoggedAvailableTags = const [];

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

    final state = ref.watch(directoryViewModelProvider);
    final viewModel = ref.read(directoryViewModelProvider.notifier);
    final selectedDirectoryIds = ref.watch(selectedDirectoryIdsProvider);
    final isSelectionMode = ref.watch(directorySelectionModeProvider);
    final showTaggedMediaCounts = ref.watch(
      showDirectoryTaggedMediaCountsProvider,
    );
    final currentSortOption = switch (state) {
      DirectoryLoaded(:final sortOption) => sortOption,
      DirectoryPermissionRevoked(:final sortOption) => sortOption,
      DirectoryBookmarkInvalid(:final sortOption) => sortOption,
      _ => viewModel.currentSortOption,
    };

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
            appBar: isSelectionMode
                ? _buildDirectorySelectionAppBar(
                    viewModel.selectedDirectoryCount,
                    viewModel,
                    state,
                    selectedDirectoryIds,
                  )
                : _buildDirectoryNormalAppBar(
                    currentSortOption,
                    viewModel,
                    ref,
                  ),
            body: DropTarget(
              onDragDone: (details) => _onDragDone(details, viewModel),
              onDragEntered: (_) => setState(() => _isDragging = true),
              onDragExited: (_) => setState(() => _isDragging = false),
              child: Stack(
                children: [
                  Column(
                    children: [
                      const DirectorySearchBar(),
                      _buildTagFilter(viewModel),
                      Expanded(
                        child: switch (state) {
                          DirectoryLoading() => const Center(
                            child: CircularProgressIndicator(),
                          ),
                          DirectoryLoaded(:final directories, :final columns) =>
                            _buildGrid(
                              directories,
                              columns,
                              viewModel,
                              selectedDirectoryIds,
                              isSelectionMode,
                              showTaggedMediaCounts,
                            ),
                          DirectoryPermissionRevoked(
                            :final inaccessibleDirectories,
                            :final accessibleDirectories,
                            :final columns,
                          ) =>
                            _buildPermissionRevokedGrid(
                              accessibleDirectories,
                              inaccessibleDirectories,
                              columns,
                              viewModel,
                              selectedDirectoryIds,
                              isSelectionMode,
                              showTaggedMediaCounts,
                            ),
                          DirectoryBookmarkInvalid(
                            :final invalidDirectories,
                            :final accessibleDirectories,
                            :final columns,
                          ) =>
                            _buildBookmarkInvalidGrid(
                              accessibleDirectories,
                              invalidDirectories,
                              columns,
                              viewModel,
                              selectedDirectoryIds,
                              isSelectionMode,
                              showTaggedMediaCounts,
                            ),
                          DirectoryError(:final message) => _buildError(
                            message,
                            viewModel,
                          ),
                          DirectoryEmpty() => _buildEmpty(viewModel),
                        },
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

  AppBar _buildDirectoryNormalAppBar(
    DirectorySortOption currentSortOption,
    DirectoryViewModel viewModel,
    WidgetRef ref,
  ) {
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
          onPressed: () => _showAddDirectoryDialog(context, ref),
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
          onPressed: () => _showColumnSelector(context, ref),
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
          onPressed: _showShortcutHelp,
        ),
      ],
    );
  }

  /// Duplicate cleanup means moving files to the Trash, which is macOS-only in
  /// this app, so the entry point follows the same gate as the folder
  /// move/delete actions.
  bool get _isMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  AppBar _buildDirectorySelectionAppBar(
    int selectedCount,
    DirectoryViewModel viewModel,
    DirectoryState state,
    Set<String> selectedDirectoryIds,
  ) {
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
              unawaited(_assignTagsToSelectedDirectories(viewModel)),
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
            _toggleSelectedDirectoryFavorites(state, selectedDirectoryIds),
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
          onPressed: _showShortcutHelp,
          icon: const Icon(Icons.help_outline),
          tooltip: 'Keyboard shortcuts (?)',
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  void _onDragDone(DropDoneDetails details, DirectoryViewModel viewModel) {
    setState(() => _isDragging = false);

    for (final file in details.files) {
      // Only add directories, not files
      if (file.path.endsWith('/') || !file.path.contains('.')) {
        viewModel.addDirectory(file.path, silent: true);
      }
    }
  }

  Future<void> _assignTagsToSelectedDirectories(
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

    if (!mounted || !applied) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Updated tags for $selectionCount directories')),
    );
  }

  Future<void> _toggleSelectedDirectoryFavorites(
    DirectoryState state,
    Set<String> selectedDirectoryIds,
  ) async {
    if (selectedDirectoryIds.isEmpty) {
      return;
    }

    final directories = switch (state) {
      DirectoryLoaded(:final directories) => directories,
      DirectoryPermissionRevoked(:final accessibleDirectories) =>
        accessibleDirectories,
      DirectoryBookmarkInvalid(:final accessibleDirectories) =>
        accessibleDirectories,
      _ => const <DirectoryEntity>[],
    };

    final selectedDirectories = directories
        .where((directory) => selectedDirectoryIds.contains(directory.id))
        .toList(growable: false);

    if (selectedDirectories.isEmpty) {
      return;
    }

    final favoritesViewModel = ref.read(favoritesViewModelProvider.notifier);
    final result = await favoritesViewModel.toggleFavoritesForDirectories(
      selectedDirectories,
    );

    if (!mounted) {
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

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildTagFilter(DirectoryViewModel viewModel) {
    final tagState = ref.watch(tagViewModelProvider);
    final directoryState = ref.watch(directoryViewModelProvider);
    final selectedTagIds = switch (directoryState) {
      DirectoryLoaded(:final selectedTagIds) => selectedTagIds,
      DirectoryPermissionRevoked(:final selectedTagIds) => selectedTagIds,
      DirectoryBookmarkInvalid(:final selectedTagIds) => selectedTagIds,
      _ => const <String>[],
    };
    final showFavoritesOnly = switch (directoryState) {
      DirectoryLoaded(:final showFavoritesOnly) => showFavoritesOnly,
      DirectoryPermissionRevoked(:final showFavoritesOnly) => showFavoritesOnly,
      DirectoryBookmarkInvalid(:final showFavoritesOnly) => showFavoritesOnly,
      _ => viewModel.showFavoritesOnly,
    };
    final normalizedSelectedTagIds = List<String>.from(selectedTagIds);

    _logDirectoryTagSelection(normalizedSelectedTagIds);

    final favoritesState = ref.watch(favoritesViewModelProvider);
    final hasFavoriteDirectories = switch (favoritesState) {
      FavoritesLoaded(:final directoryFavorites) =>
        directoryFavorites.isNotEmpty,
      _ => false,
    };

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
            child: switch (tagState) {
              TagLoading() => const Center(child: CircularProgressIndicator()),
              TagError(:final message) => Center(
                child: Text(
                  'Error loading tags: $message',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              TagEmpty() => const SizedBox.shrink(),
              TagLoaded(:final tags) => _buildDirectoryTagFilterStrip(
                tags,
                normalizedSelectedTagIds,
                viewModel,
              ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDirectoryTagFilterStrip(
    List<TagEntity> tags,
    List<String> selectedTagIds,
    DirectoryViewModel viewModel,
  ) {
    final tagNames = tags.map((tag) => tag.name).toList(growable: false);
    if (!listEquals(_lastLoggedAvailableTags, tagNames)) {
      _lastLoggedAvailableTags = List<String>.from(tagNames);
      _logDirectoryDebug(
        'DirectoryGridScreen: Available tags: $_lastLoggedAvailableTags',
      );
    }

    return SelectableTagChipStrip(
      tags: tags,
      selectedTagIds: selectedTagIds,
      onSelectionChanged: (newSelection) {
        _logDirectoryDebug(
          'DirectoryGridScreen: Tag selection changed: $newSelection',
        );
        viewModel.filterByTags(newSelection);
      },
    );
  }

  Widget _buildGrid(
    List<DirectoryEntity> directories,
    int columns,
    DirectoryViewModel viewModel,
    Set<String> selectedDirectoryIds,
    bool isSelectionMode,
    bool showTaggedMediaCounts,
  ) {
    _pruneDirectoryItemKeys(directories);
    final gridView = GridView.builder(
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
        final isSelected = selectedDirectoryIds.contains(directory.id);
        final itemKey = _directoryItemKeys.putIfAbsent(
          directory.id,
          () => GlobalKey(),
        );
        return DirectoryGridItem(
          key: itemKey,
          directory: directory,
          onTap: () =>
              _navigateToMediaGrid(context, directory, directories, index),
          onDelete: () =>
              _showDeleteConfirmation(context, directory, viewModel),
          onAssignTags: (tagIds) => _assignTagsToDirectory(directory, tagIds),
          onSelectionToggle: () =>
              viewModel.toggleDirectorySelection(directory.id),
          isSelected: isSelected,
          isSelectionMode: isSelectionMode,
          showTaggedMediaCounts: showTaggedMediaCounts,
        );
      },
    );
    return _buildDirectoryMarqueeWrapper(viewModel: viewModel, child: gridView);
  }

  void _logDirectoryTagSelection(List<String> normalizedSelectedTagIds) {
    if (listEquals(_lastLoggedSelectedTagIds, normalizedSelectedTagIds)) {
      return;
    }
    _lastLoggedSelectedTagIds = List<String>.from(normalizedSelectedTagIds);
    _logDirectoryDebug(
      'DirectoryGridScreen: Building tag filter with selectedTagIds: $_lastLoggedSelectedTagIds',
    );
  }

  void _logDirectoryDebug(String message) {
    if (!kDebugMode) {
      return;
    }
    developer.log(message, name: 'DirectoryGridScreen');
  }

  Widget _buildPermissionRevokedGrid(
    List<DirectoryEntity> accessibleDirectories,
    List<DirectoryEntity> inaccessibleDirectories,
    int columns,
    DirectoryViewModel viewModel,
    Set<String> selectedDirectoryIds,
    bool isSelectionMode,
    bool showTaggedMediaCounts,
  ) {
    final allDirectories = [
      ...accessibleDirectories,
      ...inaccessibleDirectories,
    ];
    _pruneDirectoryItemKeys(allDirectories);

    return Column(
      children: [
        if (inaccessibleDirectories.isNotEmpty)
          PermissionIssuePanel(
            title: 'Access to some directories has been revoked',
            message:
                '${inaccessibleDirectories.length} directory(ies) are inaccessible due to permission changes.',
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
            onRecover: () async => _showReGrantPermissionsDialog(
              context,
              inaccessibleDirectories,
              viewModel,
            ),
          ),
        Expanded(
          child: _buildDirectoryMarqueeWrapper(
            viewModel: viewModel,
            child: GridView.builder(
              padding: UiSpacing.gridPadding,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: UiGrid.crossAxisSpacing,
                mainAxisSpacing: UiGrid.mainAxisSpacing,
                childAspectRatio: UiGrid.childAspectRatio,
              ),
              itemCount: allDirectories.length,
              itemBuilder: (context, index) {
                final directory = allDirectories[index];
                final isInaccessible = inaccessibleDirectories.contains(
                  directory,
                );

                final isSelected = selectedDirectoryIds.contains(directory.id);
                final itemKey = _directoryItemKeys.putIfAbsent(
                  directory.id,
                  () => GlobalKey(),
                );
                return Opacity(
                  opacity: isInaccessible ? UiOpacity.disabled : 1.0,
                  child: DirectoryGridItem(
                    key: itemKey,
                    directory: directory,
                    onTap: isInaccessible
                        ? () {}
                        : () => _navigateToMediaGrid(
                            context,
                            directory,
                            allDirectories,
                            index,
                          ),
                    onDelete: () =>
                        _showDeleteConfirmation(context, directory, viewModel),
                    onAssignTags: (tagIds) =>
                        _assignTagsToDirectory(directory, tagIds),
                    onSelectionToggle: () =>
                        viewModel.toggleDirectorySelection(directory.id),
                    isSelected: isSelected,
                    isSelectionMode: isSelectionMode,
                    showTaggedMediaCounts: showTaggedMediaCounts,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBookmarkInvalidGrid(
    List<DirectoryEntity> accessibleDirectories,
    List<DirectoryEntity> invalidDirectories,
    int columns,
    DirectoryViewModel viewModel,
    Set<String> selectedDirectoryIds,
    bool isSelectionMode,
    bool showTaggedMediaCounts,
  ) {
    final allDirectories = [...accessibleDirectories, ...invalidDirectories];
    _pruneDirectoryItemKeys(allDirectories);

    return Column(
      children: [
        if (invalidDirectories.isNotEmpty)
          Container(
            padding: UiSpacing.gridPadding,
            color: Colors.red.shade50,
            child: Row(
              children: [
                Icon(Icons.error, color: UiColors.red),
                SizedBox(width: UiSpacing.smallGap),
                Expanded(
                  child: Text(
                    '${invalidDirectories.length} directory(ies) have invalid bookmarks. '
                    'Click "Recover Bookmarks" to re-select directories.',
                    style: TextStyle(color: UiColors.red),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => _showRecoverBookmarksDialog(
                    context,
                    invalidDirectories,
                    viewModel,
                  ),
                  child: const Text('Recover Bookmarks'),
                ),
              ],
            ),
          ),
        Expanded(
          child: _buildDirectoryMarqueeWrapper(
            viewModel: viewModel,
            child: GridView.builder(
              padding: UiSpacing.gridPadding,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: UiGrid.crossAxisSpacing,
                mainAxisSpacing: UiGrid.mainAxisSpacing,
                childAspectRatio: UiGrid.childAspectRatio,
              ),
              itemCount: allDirectories.length,
              itemBuilder: (context, index) {
                final directory = allDirectories[index];
                final isInvalid = invalidDirectories.contains(directory);

                final isSelected = selectedDirectoryIds.contains(directory.id);
                final itemKey = _directoryItemKeys.putIfAbsent(
                  directory.id,
                  () => GlobalKey(),
                );
                return Opacity(
                  opacity: isInvalid ? UiOpacity.disabled : 1.0,
                  child: DirectoryGridItem(
                    key: itemKey,
                    directory: directory,
                    onTap: isInvalid
                        ? () {}
                        : () => _navigateToMediaGrid(
                            context,
                            directory,
                            allDirectories,
                            index,
                          ),
                    onDelete: () =>
                        _showDeleteConfirmation(context, directory, viewModel),
                    onAssignTags: (tagIds) =>
                        _assignTagsToDirectory(directory, tagIds),
                    onSelectionToggle: () =>
                        viewModel.toggleDirectorySelection(directory.id),
                    isSelected: isSelected,
                    isSelectionMode: isSelectionMode,
                    showTaggedMediaCounts: showTaggedMediaCounts,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDirectoryMarqueeWrapper({
    required Widget child,
    required DirectoryViewModel viewModel,
  }) {
    final selectionState = ref.watch(directorySelectionViewModelProvider);
    final selectionNotifier = ref.read(
      directorySelectionViewModelProvider.notifier,
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) =>
          _handleDirectoryPointerDown(event, viewModel, selectionNotifier),
      onPointerMove: (event) =>
          _handleDirectoryPointerMove(event, viewModel, selectionNotifier),
      onPointerUp: (_) => selectionNotifier.endMarquee(),
      onPointerCancel: (_) => selectionNotifier.endMarquee(),
      child: Stack(
        key: _directoryGridOverlayKey,
        children: [
          Positioned.fill(child: child),
          if (selectionState case DirectorySelectionActive(
            :final selectionRect,
          ))
            Positioned.fromRect(
              rect: selectionRect,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withOpacity(0.12),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: UiSizing.borderWidth,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _handleDirectoryPointerDown(
    PointerDownEvent event,
    DirectoryViewModel viewModel,
    DirectorySelectionViewModel selectionNotifier,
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

    final cachedItemRects = _computeDirectoryItemRects();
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
  ) {
    final selectionState = ref.read(directorySelectionViewModelProvider);
    if (selectionState is! DirectorySelectionActive) {
      return;
    }

    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryMouseButton) == 0) {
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

    final localPosition = overlayBox.globalToLocal(event.position);
    final cachedItemRects = _computeDirectoryItemRects();

    selectionNotifier.updateMarqueeDrag(
      currentPosition: localPosition,
      cachedItemRects: cachedItemRects,
    );

    _updateDirectoryMarqueeSelection(viewModel, selectionNotifier);
  }

  void _updateDirectoryMarqueeSelection(
    DirectoryViewModel viewModel,
    DirectorySelectionViewModel selectionNotifier,
  ) {
    final selectionState = ref.read(directorySelectionViewModelProvider);
    if (selectionState is! DirectorySelectionActive) {
      return;
    }

    final active = selectionState as DirectorySelectionActive;
    final intersectingIds = <String>{};

    for (final entry in active.cachedItemRects.entries) {
      if (entry.value.overlaps(active.selectionRect)) {
        intersectingIds.add(entry.key);
      }
    }

    final desiredSelection = active.appendMode
        ? {...active.marqueeBaseSelection, ...intersectingIds}
        : intersectingIds;

    if (setEquals(desiredSelection, active.lastMarqueeSelection)) {
      return;
    }

    selectionNotifier.updateMarqueeSelection(
      desiredSelection: desiredSelection,
    );
    viewModel.selectDirectoryRange(desiredSelection, append: false);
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
      _directoryItemKeys.remove(id);
    }

    return rects;
  }

  void _pruneDirectoryItemKeys(Iterable<DirectoryEntity> directories) {
    final validIds = directories.map((directory) => directory.id).toSet();
    _directoryItemKeys.removeWhere((id, _) => !validIds.contains(id));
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

  Widget _buildError(String message, DirectoryViewModel viewModel) {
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

  Widget _buildEmpty(DirectoryViewModel viewModel) {
    return Consumer(
      builder: (context, ref, child) {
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
                onPressed: () => _showAddDirectoryDialog(context, ref),
                child: const Text('Add Directories'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showAddDirectoryDialog(BuildContext context, WidgetRef ref) {
    final description = _isMacOS
        ? 'You can drag and drop one or more directories onto the screen, '
              'or browse for directories one at a time.'
        : _isIOS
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
          if (!_isIOS) {
            return directoryPickerService.pickDirectories();
          }
          final grant = await directoryPickerService.pickSingleDirectory();
          return grant == null
              ? const <DirectoryAccessGrant>[]
              : <DirectoryAccessGrant>[grant];
        },
        pickParentDirectory: _isIOS
            ? () => directoryPickerService.pickSingleDirectory(
                dialogTitle: 'Choose a Parent Folder',
              )
            : null,
        listChildDirectories: _isIOS
            ? directoryBrowserService.listChildren
            : null,
        createChildGrants: _isIOS ? directoryBrowserService.createGrants : null,
        addDirectories: (grants) {
          return ref
              .read(directoryViewModelProvider.notifier)
              .addDirectories(grants);
        },
      ),
    );
  }

  void _showColumnSelector(BuildContext context, WidgetRef ref) {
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

  void _showReGrantPermissionsDialog(
    BuildContext context,
    List<DirectoryEntity> inaccessibleDirectories,
    DirectoryViewModel viewModel,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Re-grant Permissions'),
        content: Text(
          'This will prompt you to re-select '
          '${inaccessibleDirectories.length} directory(ies) to restore access.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              for (final directory in inaccessibleDirectories) {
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

  void _showRecoverBookmarksDialog(
    BuildContext context,
    List<DirectoryEntity> invalidDirectories,
    DirectoryViewModel viewModel,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Recover Bookmarks'),
        content: Text(
          'This will prompt you to re-select ${invalidDirectories.length} directory(ies) to recover bookmarks. '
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
              for (final directory in invalidDirectories) {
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

class _ClearDirectorySelectionIntent extends Intent {
  const _ClearDirectorySelectionIntent();
}
