import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/constants/ui_constants.dart';
import '../../../../core/services/file_transfer_result.dart';
import '../../../profiles/presentation/widgets/profile_switcher.dart';
import '../../../../shared/providers/media_mutation_bus.dart';
import '../../../../shared/providers/navigation_provider.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/widgets/confirmation_dialog.dart';
import '../../../../shared/widgets/delete_media_action.dart';
import '../../../../shared/widgets/media_marquee_selector.dart';
import '../../../../shared/widgets/move_copy_media_action.dart';
import '../../domain/entities/saved_filter_entity.dart';
import '../widgets/bulk_tag_assignment_dialog.dart';
import '../widgets/save_filter_dialog.dart';
import '../widgets/saved_filter_chip_strip.dart';

import '../../../favorites/presentation/screens/slideshow_screen.dart';
import '../../../favorites/presentation/view_models/favorites_view_model.dart';
import '../../../full_screen/presentation/screens/full_screen_viewer_screen.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/directory_tree_node.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/presentation/widgets/media_grid_item.dart';
import '../../../media_library/presentation/widgets/column_selector_popup.dart';
import '../../domain/enums/tag_filter_mode.dart';
import '../../domain/enums/tag_media_type_filter.dart';
import '../view_models/tags_view_model.dart';
import '../widgets/directory_filter_tree.dart';
import '../widgets/tag_directory_chip.dart';
import '../widgets/tag_management_dialog.dart';
import '../../../../shared/providers/grid_columns_provider.dart';
import '../../../../shared/utils/directory_tree_builder.dart';

/// What the tag, media-type and directory filters derive from the library.
///
/// Cached across rebuilds so that selecting tiles — which changes none of it —
/// does not pay for it again. See [_TagsLoadedBodyState._filterView].
class _TagsFilterView {
  const _TagsFilterView({
    required this.selectedSections,
    required this.filteredMedia,
    required this.directoryTree,
    required this.selectedDirectories,
  });

  final List<TagSection> selectedSections;
  final List<MediaEntity> filteredMedia;
  final List<DirectoryTreeNode> directoryTree;
  final List<TagDirectoryContent> selectedDirectories;
}

/// The filter inputs a rebuild depends on.
///
/// Everything the filter view derives, and nothing the grid selection owns.
/// `selectedMediaIds` and `isSelectionMode` are deliberately absent: they
/// change on every pointer move of a marquee drag, and they change nothing in
/// the headers, the directory tree, or the derived media list.
///
/// Record `==` compares the collection fields by identity and the rest by
/// value. The view model reuses the same immutable bucket instances
/// (`identical`) for fields a selection edit does not touch, so a selection
/// toggle yields an equal record and no rebuild; any filter edit hands over a
/// new bucket (or a different [sectionsMeta]) and rebuilds.
///
/// [sectionsMeta] fingerprints the displayed tag metadata — id, name, colour,
/// item count, favorites flag, and per-directory name/count — rather than just
/// ids. `TagEntity` equality is id-only, so an id-only selector would miss a
/// rename or recolour that keeps every id; the fingerprint observes it.
typedef _TagsFilterDeps = ({
  List<TagSection> sections,
  String sectionsMeta,
  Set<String> selectedTagIds,
  Set<String> optionalTagIds,
  Set<String> excludedTagIds,
  TagFilterMode filterMode,
  TagMediaTypeFilter mediaTypeFilter,
  TagSelectionMode selectionMode,
  List<DirectoryEntity> libraryDirectories,
  Set<String> selectedDirectoryPaths,
  Map<String, MediaEntity> mediaById,
});

/// 0 loading, 1 loaded, 2 empty, 3 error. Screen-status boundary: the body
/// switches on this alone, so selection toggles never touch loading/empty.
int _tagsStatusKind(TagsState state) {
  if (state is TagsLoading) {
    return 0;
  }
  if (state is TagsLoaded) {
    return 1;
  }
  if (state is TagsEmpty) {
    return 2;
  }
  return 3;
}

String _tagsErrorMessage(TagsState state) {
  if (state is TagsError) {
    return state.message;
  }
  return '';
}

_TagsFilterDeps _tagsFilterDeps(TagsState state) {
  if (state is! TagsLoaded) {
    return (
      sections: const <TagSection>[],
      sectionsMeta: '',
      selectedTagIds: const <String>{},
      optionalTagIds: const <String>{},
      excludedTagIds: const <String>{},
      filterMode: TagFilterMode.any,
      mediaTypeFilter: TagMediaTypeFilter.all,
      selectionMode: TagSelectionMode.required,
      libraryDirectories: const <DirectoryEntity>[],
      selectedDirectoryPaths: const <String>{},
      mediaById: const <String, MediaEntity>{},
    );
  }
  return (
    sections: state.sections,
    sectionsMeta: _sectionsDisplayFingerprintCached(state.sections),
    selectedTagIds: state.selectedTagIds,
    optionalTagIds: state.optionalTagIds,
    excludedTagIds: state.excludedTagIds,
    filterMode: state.filterMode,
    mediaTypeFilter: state.mediaTypeFilter,
    selectionMode: state.selectionMode,
    libraryDirectories: state.libraryDirectories,
    selectedDirectoryPaths: state.selectedDirectoryPaths,
    mediaById: state.mediaById,
  );
}

/// Last sections list the display fingerprint was built for, and its result.
///
/// [_tagsFilterDeps] runs on every state emission — including selection-only
/// ones that keep the same sections list — so rebuilding the fingerprint
/// (O(sections * directories)) each time would tax every marquee tick. Keyed
/// on list identity: a new generation recomputes once, selection edits hit.
/// A pure-function cache, so sharing it across tests is contamination-free.
List<TagSection>? _lastMetaSections;
String? _lastMetaString;

String _sectionsDisplayFingerprintCached(List<TagSection> sections) {
  if (!identical(sections, _lastMetaSections)) {
    _lastMetaSections = sections;
    _lastMetaString = _sectionsDisplayFingerprint(sections);
  }
  return _lastMetaString!;
}

/// Displayed tag metadata, not just ids (see [_TagsFilterDeps]).
String _sectionsDisplayFingerprint(List<TagSection> sections) {
  final buffer = StringBuffer();
  for (final section in sections) {
    buffer.write(section.id);
    buffer.write('\x00');
    buffer.write(section.name);
    buffer.write('\x00');
    buffer.write(section.color);
    buffer.write('\x00');
    buffer.write(section.itemCount);
    buffer.write('\x00');
    buffer.write(section.isFavorites);
    buffer.write('\x00');
    buffer.write(section.directories.length);
    for (final content in section.directories) {
      buffer.write('\x00');
      buffer.write(content.directory.id);
      buffer.write('\x00');
      buffer.write(content.directory.name);
      buffer.write('\x00');
      buffer.write(content.mediaIds.length);
    }
    buffer.write('\x01');
  }
  return buffer.toString();
}

List<TagSection> _resolveFilterSections(
  List<TagSection> allSections,
  List<TagSection> requiredSections,
  List<TagSection> optionalSections,
  bool hasSelectedTags,
) {
  if (hasSelectedTags) {
    return _mergeSections(requiredSections, optionalSections);
  }
  return allSections;
}

List<TagSection> _mergeSections(
  List<TagSection> requiredSections,
  List<TagSection> optionalSections,
) {
  final map = <String, TagSection>{
    for (final section in requiredSections) section.id: section,
  };
  for (final section in optionalSections) {
    map.putIfAbsent(section.id, () => section);
  }
  return map.values.toList();
}

List<TagSection> _filterSectionsByDirectory(
  List<TagSection> sections,
  Set<String> selectedDirectoryPaths,
  Map<String, MediaEntity> mediaById,
) {
  if (selectedDirectoryPaths.isEmpty) {
    return sections;
  }

  bool isInSelectedDirectory(String mediaId) {
    final media = mediaById[mediaId];
    return media != null &&
        _isInSelectedDirectory(media, selectedDirectoryPaths);
  }

  final filtered = <TagSection>[];

  for (final section in sections) {
    final filteredDirectories = section.directories
        .map(
          (content) => TagDirectoryContent(
            directory: content.directory,
            mediaIds: content.mediaIds
                .where(isInSelectedDirectory)
                .toList(growable: false),
          ),
        )
        .where((content) => content.mediaIds.isNotEmpty)
        .toList();

    final filteredMedia = section.mediaIds
        .where(isInSelectedDirectory)
        .toList();

    if (filteredDirectories.isEmpty && filteredMedia.isEmpty) {
      continue;
    }

    filtered.add(
      TagSection(
        id: section.id,
        name: section.name,
        isFavorites: section.isFavorites,
        directories: filteredDirectories,
        mediaIds: filteredMedia,
        itemCount:
            filteredMedia.length +
            filteredDirectories.fold<int>(
              0,
              (sum, entry) => sum + entry.mediaIds.length,
            ),
        color: section.color,
      ),
    );
  }

  return filtered;
}

List<MediaEntity> _filterMediaByDirectory(
  List<MediaEntity> media,
  Set<String> selectedDirectoryPaths,
) {
  if (selectedDirectoryPaths.isEmpty) {
    return media;
  }

  return media
      .where((item) => _isInSelectedDirectory(item, selectedDirectoryPaths))
      .toList();
}

/// A media item matches when the directory it sits *directly* in is selected.
///
/// Selecting a folder cascades over its subtree in the view model, so this
/// stays a single set lookup rather than an ancestor walk per item.
bool _isInSelectedDirectory(
  MediaEntity media,
  Set<String> selectedDirectoryPaths,
) {
  return selectedDirectoryPaths.contains(p.dirname(p.normalize(media.path)));
}

List<MediaEntity> _filterMediaByType(
  List<MediaEntity> media,
  TagMediaTypeFilter filter,
) {
  // The unfiltered view is by far the common case; pass the list through
  // instead of paying an O(media) where+copy per filter-view build.
  if (filter == TagMediaTypeFilter.all) {
    return media;
  }
  return media.where((item) {
    switch (filter) {
      case TagMediaTypeFilter.images:
        return item.type == MediaType.image;
      case TagMediaTypeFilter.videos:
        return item.type == MediaType.video;
      case TagMediaTypeFilter.audio:
        return item.type == MediaType.audio;
      case TagMediaTypeFilter.all:
        return item.type == MediaType.image ||
            item.type == MediaType.video ||
            item.type == MediaType.audio;
    }
  }).toList();
}

List<MediaEntity> _collectMediaFromSections(
  List<TagSection> allSections,
  List<TagSection> requiredSections,
  List<TagSection> optionalSections,
  TagFilterMode filterMode,
  Set<String> excludedTagIds,
  Map<String, MediaEntity> mediaById,
) {
  if (allSections.isEmpty) {
    return const <MediaEntity>[];
  }

  final excludedSet = excludedTagIds;
  final requiredIds = {for (final section in requiredSections) section.id};
  final optionalIds = {for (final section in optionalSections) section.id};
  final hasRequired = requiredSections.isNotEmpty;
  final hasOptional = optionalSections.isNotEmpty;

  final sectionsToScan = filterMode.isHybrid
      ? _resolveFilterSections(
          allSections,
          requiredSections,
          optionalSections,
          hasRequired || hasOptional,
        )
      : (hasRequired ? requiredSections : allSections);

  if (sectionsToScan.isEmpty) {
    return const <MediaEntity>[];
  }

  final matchedMediaById = <String, MediaEntity>{};
  final requiredCount = <String, int>{};
  final optionalCount = <String, int>{};

  for (final section in sectionsToScan) {
    final seenInSection = <String>{};
    for (final mediaId in section.allMediaIds) {
      final media = mediaById[mediaId];
      if (media == null) {
        continue;
      }
      if (excludedSet.isNotEmpty && media.tagIds.any(excludedSet.contains)) {
        continue;
      }
      matchedMediaById[media.id] = media;
      if (seenInSection.add(media.id)) {
        if (requiredIds.contains(section.id)) {
          requiredCount.update(
            media.id,
            (value) => value + 1,
            ifAbsent: () => 1,
          );
        }
        if (optionalIds.contains(section.id)) {
          optionalCount.update(
            media.id,
            (value) => value + 1,
            ifAbsent: () => 1,
          );
        }
      }
    }
  }

  if (!filterMode.isHybrid) {
    final requireAll = hasRequired && filterMode.matchesAll;
    if (!requireAll) {
      return matchedMediaById.values.toList();
    }

    final requiredMatches = requiredSections.length;
    return requiredCount.entries
        .where((entry) => entry.value == requiredMatches)
        .map((entry) => matchedMediaById[entry.key]!)
        .toList();
  }

  return matchedMediaById.values.where((media) {
    final mediaId = media.id;
    if (hasRequired) {
      if ((requiredCount[mediaId] ?? 0) != requiredSections.length) {
        return false;
      }
    }
    if (hasOptional) {
      if ((optionalCount[mediaId] ?? 0) == 0) {
        return false;
      }
    }
    return true;
  }).toList();
}

List<TagDirectoryContent> _collectDirectoriesFromSections(
  List<TagSection> sections,
  Set<String> excludedTagIds,
  Map<String, MediaEntity> mediaById,
) {
  if (sections.isEmpty) {
    return const <TagDirectoryContent>[];
  }

  final excludedSet = excludedTagIds;
  // Growable per-directory buckets, merged once at the end. The previous shape
  // re-copied the accumulated set on every section sharing a directory —
  // O(sections^2 * media) for a directory every tag section names — while this
  // concatenates (amortized O(1) per id) and dedupes once per directory.
  // First-occurrence order is preserved, matching the old spread-merge order.
  // Registration happens on the first kept id, mirroring the old
  // `map.update(ifAbsent:)` which only keyed directories with surviving media.
  final mediaIdsByDirectory = <String, List<String>>{};
  final directoryById = <String, DirectoryEntity>{};
  for (final section in sections) {
    for (final directoryContent in section.directories) {
      if (excludedSet.isNotEmpty &&
          directoryContent.directory.tagIds.any(excludedSet.contains)) {
        continue;
      }
      List<String>? kept;
      for (final mediaId in directoryContent.mediaIds) {
        final media = mediaById[mediaId];
        if (media == null) {
          continue;
        }
        if (excludedSet.isNotEmpty &&
            media.tagIds.any(excludedSet.contains)) {
          continue;
        }
        (kept ??= <String>[]).add(mediaId);
      }
      if (kept == null) {
        continue;
      }
      final bucket = mediaIdsByDirectory.putIfAbsent(
        directoryContent.directory.id,
        () {
          directoryById[directoryContent.directory.id] =
              directoryContent.directory;
          return <String>[];
        },
      );
      bucket.addAll(kept);
    }
  }

  final directories = <TagDirectoryContent>[];
  mediaIdsByDirectory.forEach((id, ids) {
    if (ids.isEmpty) {
      return;
    }
    directories.add(
      TagDirectoryContent(
        directory: directoryById[id]!,
        mediaIds: LinkedHashSet<String>.of(ids).toList(growable: false),
      ),
    );
  });
  directories.sort((a, b) => a.directory.name.compareTo(b.directory.name));
  return directories;
}

/// Drops keys for media the filters no longer show, so the map the marquee
/// scans does not grow without bound.
void _pruneMediaItemKeys(
  Map<String, GlobalKey> keys,
  Iterable<MediaEntity> media,
) {
  final visibleIds = media.map((item) => item.id).toSet();
  keys.removeWhere((id, _) => !visibleIds.contains(id));
}

bool _hasSelection(int selectedCount, int optionalCount) {
  return selectedCount + optionalCount > 0;
}

void _openFullScreen(
  BuildContext context,
  List<MediaEntity> mediaList,
  MediaEntity media,
) {
  if (media.type == MediaType.directory) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FullScreenViewerScreen(
          directoryPath: media.path,
          directoryName: media.name,
          bookmarkData: media.bookmarkData,
        ),
      ),
    );
    return;
  }

  final directoryPath = p.dirname(media.path);
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => FullScreenViewerScreen(
        directoryPath: directoryPath,
        directoryName: p.basename(directoryPath),
        initialMediaId: media.id,
        mediaList: mediaList,
      ),
    ),
  );
}

void _openDirectoryFullScreen(
  BuildContext context,
  TagDirectoryContent directoryContent,
) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => FullScreenViewerScreen(
        directoryPath: directoryContent.directory.path,
        directoryName: directoryContent.directory.name,
        bookmarkData: directoryContent.directory.bookmarkData,
        initialMediaId: directoryContent.mediaIds.isNotEmpty
            ? directoryContent.mediaIds.first
            : null,
      ),
    ),
  );
}

void _startSlideshow(BuildContext context, List<MediaEntity> media) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => SlideshowScreen(mediaList: media),
    ),
  );
}

Future<void> _assignTagsToSelection(
  BuildContext context,
  WidgetRef ref,
) async {
  final viewModel = ref.read(tagsViewModelProvider.notifier);
  final count = viewModel.selectedMedia().length;

  final applied = await BulkTagAssignmentDialog.show(
    context,
    title: 'Assign Tags ($count selected)',
    description:
        'Choose the tags that should be applied to every selected media item. '
        'Existing tags will be replaced.',
    initialTagIds: viewModel.commonTagIdsForSelection(),
    onTagsAssigned: viewModel.applyTagsToSelection,
  );

  if (!context.mounted || !applied) {
    return;
  }

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Updated tags for $count media items')),
  );
}

Future<void> _toggleFavoritesForSelection(
  BuildContext context,
  WidgetRef ref,
) async {
  final selection = ref.read(tagsViewModelProvider.notifier).selectedMedia();
  if (selection.isEmpty) {
    return;
  }

  await ref
      .read(favoritesViewModelProvider.notifier)
      .toggleFavoritesForMedia(selection);

  if (!context.mounted) {
    return;
  }
  await ref.read(tagsViewModelProvider.notifier).refreshFavorites();
}

Future<void> _transferSelection(
  BuildContext context,
  WidgetRef ref,
  TransferMode mode,
) async {
  final selection = ref.read(tagsViewModelProvider.notifier).selectedMedia();
  if (selection.isEmpty) {
    return;
  }

  // The mutation bus listener in build() rebuilds the sections afterwards, so
  // the moved items leave the grid on their own.
  await pickDestinationAndTransferMediaBatch(context, selection, mode: mode);
}

Future<void> _deleteSelection(BuildContext context, WidgetRef ref) async {
  final selection = ref.read(tagsViewModelProvider.notifier).selectedMedia();
  if (selection.isEmpty) {
    return;
  }

  await confirmAndDeleteMediaBatch(context, selection);

  if (!context.mounted) {
    return;
  }
  // Whatever survived is no longer selected — the reload prunes the ids, but
  // leaving selection mode on with nothing in it would strand the app bar.
  ref.read(tagsViewModelProvider.notifier).clearMediaSelection();
}

SavedFilterEntity? _appliedFilter(WidgetRef ref) {
  final state = ref.read(tagsViewModelProvider);
  if (state is! TagsLoaded || state.appliedFilterId == null) {
    return null;
  }
  final filters = ref.read(savedFiltersProvider).valueOrNull ?? const [];
  return filters.where((filter) => filter.id == state.appliedFilterId).firstOrNull;
}

/// The bookmark menu: save the current query, or update the one applied.
Future<void> _showSavedFilterMenu(BuildContext context, WidgetRef ref) async {
  final viewModel = ref.read(tagsViewModelProvider.notifier);
  final applied = _appliedFilter(ref);
  final isModified = viewModel.isAppliedFilterModified;

  final action = await showMenu<String>(
    context: context,
    position: UiPosition.contextMenu,
    items: [
      const PopupMenuItem(value: 'save', child: Text('Save current filter…')),
      if (applied != null && isModified)
        PopupMenuItem(
          value: 'update',
          child: Text('Update "${applied.name}"'),
        ),
    ],
  );

  if (action == null || !context.mounted) {
    return;
  }

  if (action == 'save') {
    await _saveCurrentFilter(context, ref);
  } else {
    await _updateFilterFromCurrent(context, ref, applied!);
  }
}

Future<void> _saveCurrentFilter(BuildContext context, WidgetRef ref) async {
  final viewModel = ref.read(tagsViewModelProvider.notifier);
  final definition = viewModel.currentFilter();

  // A filter that selects nothing is the unfiltered view with a name on it.
  if (definition.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Select at least one tag or directory before saving a filter',
        ),
      ),
    );
    return;
  }

  final saved = await SaveFilterDialog.show(context, definition: definition);
  if (saved == null || !context.mounted) {
    return;
  }

  // The filter we just saved becomes the applied one, and is not "modified".
  viewModel.setAppliedFilter(saved.id);
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('Saved filter "${saved.name}"')));
}

/// Overwrites [filter]'s query with whatever the tab is showing now.
Future<void> _updateFilterFromCurrent(
  BuildContext context,
  WidgetRef ref,
  SavedFilterEntity filter,
) async {
  final viewModel = ref.read(tagsViewModelProvider.notifier);
  final definition = viewModel.currentFilter();
  if (definition.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Select at least one tag or directory first'),
      ),
    );
    return;
  }

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(saveFilterUseCaseProvider)(
      name: filter.name,
      definition: definition,
      existingId: filter.id,
    );
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('Failed to update filter: $error'),
        backgroundColor: Colors.red,
      ),
    );
    return;
  }

  ref.invalidate(savedFiltersProvider);
  // Re-baseline: the applied filter now matches what is on screen.
  viewModel.setAppliedFilter(filter.id);
  messenger.showSnackBar(SnackBar(content: Text('Updated "${filter.name}"')));
}

void _applySavedFilter(
  BuildContext context,
  WidgetRef ref,
  SavedFilterEntity filter,
) {
  final result = ref.read(tagsViewModelProvider.notifier).applySavedFilter(filter);

  if (result.isIntact) {
    return;
  }

  // A saved filter outlives the things it names. Say what was dropped rather
  // than quietly showing the wrong results.
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        '${result.describeDropped()} in "${filter.name}" no longer exist '
        'and were skipped',
      ),
    ),
  );
}

Future<void> _handleSavedFilterAction(
  BuildContext context,
  WidgetRef ref,
  SavedFilterEntity filter,
  SavedFilterAction action,
) async {
  switch (action) {
    case SavedFilterAction.update:
      await _updateFilterFromCurrent(context, ref, filter);
    case SavedFilterAction.rename:
      final renamed = await SaveFilterDialog.show(
        context,
        definition: filter.definition,
        existing: filter,
      );
      if (renamed != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Renamed to "${renamed.name}"')),
        );
      }
    case SavedFilterAction.delete:
      await _deleteSavedFilter(context, ref, filter);
  }
}

Future<void> _deleteSavedFilter(
  BuildContext context,
  WidgetRef ref,
  SavedFilterEntity filter,
) async {
  final confirmed = await ConfirmationDialog.show(
    context: context,
    title: 'Delete filter',
    content:
        'Delete "${filter.name}"? The tags and media it selects are not '
        'affected — only the saved query is removed.',
    confirmText: 'Delete',
    confirmColor: Colors.red,
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(deleteSavedFilterUseCaseProvider)(filter.id);
  } catch (error) {
    if (!context.mounted) {
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text('Failed to delete filter: $error'),
        backgroundColor: Colors.red,
      ),
    );
    return;
  }

  ref.invalidate(savedFiltersProvider);

  if (!context.mounted) {
    return;
  }
  // The applied filter is gone; the query stays on screen, it is just no
  // longer "a saved filter".
  final viewModel = ref.read(tagsViewModelProvider.notifier);
  if (viewModel.appliedFilterId == filter.id) {
    viewModel.setAppliedFilter(null);
  }
}

/// Opens the manage-tags dialog, then reloads so a rename or recolour is
/// reflected in the chips and the sections re-sort by the new name.
Future<void> _showTagManagement(BuildContext context, WidgetRef ref) async {
  await TagManagementDialog.show(context);
  if (!context.mounted) {
    return;
  }
  await ref.read(tagsViewModelProvider.notifier).refreshTags();
}

void _showColumnSelector(BuildContext context, WidgetRef ref) {
  final currentColumns = ref.read(gridColumnsProvider);
  showDialog(
    context: context,
    builder: (context) => ColumnSelectorPopup(
      currentColumns: currentColumns,
      onColumnsSelected: (columns) {
        ref.read(gridColumnsProvider.notifier).setColumns(columns);
        Navigator.of(context).pop();
      },
    ),
  );
}

class TagsScreen extends ConsumerStatefulWidget {
  const TagsScreen({super.key});

  @override
  ConsumerState<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends ConsumerState<TagsScreen> {
  late final TextEditingController _searchController;
  String _searchQuery = '';

  /// Media id to the key on its tile, so the marquee can find it on screen.
  ///
  /// Shared by reference with [_TagsLoadedBody]: the same map object survives
  /// every selection toggle (the loaded body never recreates it), so each
  /// media id keeps the same [GlobalKey] and scrolling never loses tiles.
  final Map<String, GlobalKey> _mediaItemKeys = <String, GlobalKey>{};

  /// Holds the keyboard focus for the tab, so the [Shortcuts] above it are on
  /// the path a key event walks up. See [_takeFocusOnTabChange].
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchController.addListener(_onSearchChanged);
    _focusNode = FocusNode(debugLabel: 'TagsScreen');
    Future.microtask(() async {
      await ref.read(tagsViewModelProvider.notifier).loadTags();
      await ref.read(favoritesViewModelProvider.notifier).loadFavorites();
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Claims the keyboard focus whenever this tab comes to the front.
  ///
  /// The tabs are children of an `IndexedStack`, which hides the ones it is not
  /// showing behind `ExcludeFocus` — so a backgrounded tab cannot hold the focus,
  /// and the tab brought forward is handed nothing. Without this the focus sits
  /// on the enclosing route scope, above this screen's [Shortcuts], and every key
  /// press here is delivered somewhere it means nothing.
  ///
  /// It has to wait for the end of the frame. The listener runs while the tab is
  /// still the hidden one, where `ExcludeFocus` refuses the request outright.
  void _takeFocusOnTabChange() {
    ref.listen<AppTab>(selectedTabProvider, (previous, next) {
      if (next != AppTab.tags) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusNode.requestFocus();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    // Deleting or moving an item from this grid used to leave its tile behind:
    // nothing here ever refreshed. The rows have already been rewritten by the
    // time this fires, so re-reading them is enough — and it sets no loading
    // state, so the screen doesn't flash.
    ref.listen(mediaMutationBusProvider, (_, __) {
      unawaited(ref.read(tagsViewModelProvider.notifier).refreshTags());
    });

    _takeFocusOnTabChange();

    // Deliberately watches nothing from the tags view model: selection toggles
    // must not rebuild this level at all, or every filter header would rebuild
    // with it. Status, app bar, and content subscribe narrowly below.
    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.escape):
            const _ClearTagsSelectionIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ClearTagsSelectionIntent: CallbackAction<_ClearTagsSelectionIntent>(
            onInvoke: (_) {
              ref.read(tagsViewModelProvider.notifier).clearMediaSelection();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _focusNode,
          child: Scaffold(
            appBar: const _TagsAppBar(),
            body: _TagsBody(
              searchQuery: _searchQuery,
              searchController: _searchController,
              mediaItemKeys: _mediaItemKeys,
            ),
          ),
        ),
      ),
    );
  }

  void _onSearchChanged() {
    setState(() {
      _searchQuery = _searchController.text;
    });
  }
}

/// Selection controls boundary.
///
/// Watches only whether selection mode is on and how many media are selected —
/// the two displayed facts the app bar owns. Toggling one tile changes the
/// count (so this rebuilds, as it should) while the filter headers below do
/// not subscribe to either and stay put.
class _TagsAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const _TagsAppBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(
      tagsViewModelProvider.select(
        (state) => state is TagsLoaded
            ? (state.isSelectionMode, state.selectedMediaIds.length)
            : (false, 0),
      ),
    );
    final isSelecting = selection.$1;
    if (!isSelecting) {
      return AppBar(
        title: const ProfileSwitcher(fallbackTitle: 'Tags'),
        actions: [
          IconButton(
            icon: const Icon(Icons.bookmark_outline),
            tooltip: 'Saved filters',
            onPressed: () => _showSavedFilterMenu(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.sell_outlined),
            tooltip: 'Manage tags',
            onPressed: () => _showTagManagement(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload tags',
            onPressed: () =>
                ref.read(tagsViewModelProvider.notifier).loadTags(),
          ),
          IconButton(
            icon: const Icon(Icons.view_module),
            tooltip: 'Change grid columns',
            onPressed: () => _showColumnSelector(context, ref),
          ),
        ],
      );
    }

    final count = selection.$2;
    final theme = Theme.of(context);
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: 'Clear selection',
        onPressed: () =>
            ref.read(tagsViewModelProvider.notifier).clearMediaSelection(),
      ),
      title: Text('$count selected', style: theme.textTheme.titleLarge),
      actions: [
        TextButton.icon(
          onPressed: count == 0
              ? null
              : () => unawaited(_assignTagsToSelection(context, ref)),
          icon: const Icon(Icons.tag),
          label: const Text('Assign Tags'),
        ),
        TextButton.icon(
          onPressed: count == 0
              ? null
              : () => unawaited(_toggleFavoritesForSelection(context, ref)),
          icon: const Icon(Icons.favorite),
          label: const Text('Favorite'),
        ),
        if (Platform.isMacOS) ...[
          MenuAnchor(
            menuChildren: [
              MenuItemButton(
                onPressed: () =>
                    unawaited(_transferSelection(context, ref, TransferMode.move)),
                child: const Text('Move to…'),
              ),
              MenuItemButton(
                onPressed: () =>
                    unawaited(_transferSelection(context, ref, TransferMode.copy)),
                child: const Text('Copy to…'),
              ),
            ],
            builder: (context, controller, _) => TextButton.icon(
              onPressed: count == 0
                  ? null
                  : () => controller.isOpen
                        ? controller.close()
                        : controller.open(),
              icon: const Icon(Icons.drive_file_move_outline),
              label: const Text('Move'),
            ),
          ),
          TextButton.icon(
            onPressed: count == 0
                ? null
                : () => unawaited(_deleteSelection(context, ref)),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(width: 8),
      ],
    );
  }
}

/// Screen-status boundary.
///
/// Switches on the loading/loaded/empty/error kind (plus the error message,
/// the only displayed metadata an error owns). Selection edits never change
/// the kind, so they never rebuild this level.
class _TagsBody extends ConsumerWidget {
  const _TagsBody({
    required this.searchQuery,
    required this.searchController,
    required this.mediaItemKeys,
  });

  final String searchQuery;
  final TextEditingController searchController;
  final Map<String, GlobalKey> mediaItemKeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(tagsViewModelProvider.select(_tagsStatusKind));
    return switch (kind) {
      0 => const Center(child: CircularProgressIndicator()),
      2 => const _TagsEmptyView(),
      3 => const _TagsErrorView(),
      _ => _TagsLoadedBody(
          searchQuery: searchQuery,
          searchController: searchController,
          mediaItemKeys: mediaItemKeys,
        ),
    };
  }
}

class _TagsEmptyView extends ConsumerWidget {
  const _TagsEmptyView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.label_off, size: 64, color: Colors.grey),
          const SizedBox(height: 16),
          const Text('No tags or favorites found yet'),
          const SizedBox(height: 8),
          const Text(
            'Create tags or favorite media items to organize your library.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () =>
                ref.read(tagsViewModelProvider.notifier).loadTags(),
            child: const Text('Refresh'),
          ),
        ],
      ),
    );
  }
}

class _TagsErrorView extends ConsumerWidget {
  const _TagsErrorView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = ref.watch(tagsViewModelProvider.select(_tagsErrorMessage));
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error, size: 64, color: Colors.red),
          const SizedBox(height: 16),
          Text('Error: $message'),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () =>
                ref.read(tagsViewModelProvider.notifier).loadTags(),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Saved-filter strip boundary.
///
/// Watches the saved-filter list (its own provider) plus the applied filter id
/// (the only tags state the strip displays). Selection edits change neither.
class _TagsSavedStrip extends ConsumerWidget {
  const _TagsSavedStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final savedFilters =
        ref.watch(savedFiltersProvider).valueOrNull ?? const [];
    if (savedFilters.isEmpty) {
      return const SizedBox.shrink();
    }
    final appliedFilterId = ref.watch(
      tagsViewModelProvider.select(
        (state) => state is TagsLoaded ? state.appliedFilterId : null,
      ),
    );
    return SavedFilterChipStrip(
      filters: savedFilters,
      appliedFilterId: appliedFilterId,
      onApply: (filter) => _applySavedFilter(context, ref, filter),
      onClear: () =>
          ref.read(tagsViewModelProvider.notifier).clearSavedFilter(),
      onAction: (filter, action) =>
          _handleSavedFilterAction(context, ref, filter, action),
    );
  }
}

/// Filter-headers + marquee + populated-grid boundary.
///
/// Watches only [_tagsFilterDeps] — every filter input, none of the selection
/// state — so toggling one tile in settled selection mode does not rebuild
/// this level at all: zero filter-header and directory-tree rebuilds. The
/// derived [_TagsFilterView] is cached with identity-based invalidation (the
/// same references the view model reuses for untouched buckets hit the cache).
///
/// The marquee subscribes to selection through a nested [Consumer] whose
/// scroll-view `child` is built once per filter change and reused: the marquee
/// rebuilds on every drag update while the cached headers and grid shell do
/// not. Tiles subscribe per media id in [_TagsMediaTile], so only the
/// affected tile rebuilds.
class _TagsLoadedBody extends ConsumerStatefulWidget {
  const _TagsLoadedBody({
    required this.searchQuery,
    required this.searchController,
    required this.mediaItemKeys,
  });

  final String searchQuery;
  final TextEditingController searchController;
  final Map<String, GlobalKey> mediaItemKeys;

  @override
  ConsumerState<_TagsLoadedBody> createState() => _TagsLoadedBodyState();
}

class _TagsLoadedBodyState extends ConsumerState<_TagsLoadedBody> {
  /// The last derived filter view, and the deps it came from. See [_filterView].
  _TagsFilterView? _filterViewCache;
  _TagsFilterDeps? _filterViewFromDeps;

  /// Everything the filters derive from the library, cached between rebuilds.
  ///
  /// This is the expensive part of the screen — several passes over every media
  /// item, each normalising paths — and **none of it depends on which tiles are
  /// selected**. Recomputing it per frame made marquee-dragging crawl: at 20k
  /// media the directory facet and the directory filter alone cost ~21ms, and
  /// the frame budget is 16.7ms.
  _TagsFilterView _filterView(_TagsFilterDeps deps) {
    final cached = _filterViewCache;
    if (cached != null && _filterViewFromDeps == deps) {
      return cached;
    }

    final sections = deps.sections;
    final selectedTagIds = deps.selectedTagIds;
    final optionalTagIds = deps.optionalTagIds;
    final excludedTagIds = deps.excludedTagIds;
    final selectedSections = sections
        .where((section) => selectedTagIds.contains(section.id))
        .toList();
    final optionalSections = sections
        .where((section) => optionalTagIds.contains(section.id))
        .toList();
    final hasSelectedTags =
        selectedSections.isNotEmpty || optionalSections.isNotEmpty;

    final aggregatedMedia = _collectMediaFromSections(
      sections,
      selectedSections,
      optionalSections,
      deps.filterMode,
      excludedTagIds,
      deps.mediaById,
    );
    // The directory facet is built *before* the directory filter is applied.
    // Counting the already-narrowed set instead would collapse every other
    // folder to zero the moment you picked one, leaving no way to widen back.
    final mediaMatchingType = _filterMediaByType(
      aggregatedMedia,
      deps.mediaTypeFilter,
    );
    final directoryTree = buildDirectoryTree(
      roots: deps.libraryDirectories,
      media: mediaMatchingType,
    );

    final selectedDirectoryPaths = deps.selectedDirectoryPaths;
    final filteredMedia = _filterMediaByDirectory(
      mediaMatchingType,
      selectedDirectoryPaths,
    );

    final resolvedSections = _resolveFilterSections(
      sections,
      selectedSections,
      optionalSections,
      hasSelectedTags,
    );
    final sectionsForDirectories = selectedDirectoryPaths.isEmpty
        ? resolvedSections
        : _filterSectionsByDirectory(
            resolvedSections,
            selectedDirectoryPaths,
            deps.mediaById,
          );
    final selectedDirectories = _collectDirectoriesFromSections(
      sectionsForDirectories,
      excludedTagIds,
      deps.mediaById,
    );

    // The marquee scans these keys, so they follow the result set — and pruning
    // them is itself O(media), so it belongs behind the cache too.
    _pruneMediaItemKeys(widget.mediaItemKeys, filteredMedia);

    final view = _TagsFilterView(
      selectedSections: selectedSections,
      filteredMedia: filteredMedia,
      directoryTree: directoryTree,
      selectedDirectories: selectedDirectories,
    );
    _filterViewFromDeps = deps;
    _filterViewCache = view;
    return view;
  }

  @override
  Widget build(BuildContext context) {
    final deps = ref.watch(tagsViewModelProvider.select(_tagsFilterDeps));
    final gridColumns = ref.watch(gridColumnsProvider);
    final view = _filterView(deps);

    final headerWidgets = <Widget>[
      const _TagsSavedStrip(),
      const SizedBox(height: 12),
      _buildSearchField(),
      const SizedBox(height: 12),
      _buildDirectoryFilter(view, deps),
      const SizedBox(height: 12),
      _buildTagSelectionChips(deps),
      const SizedBox(height: 12),
      _buildFilterModeToggle(deps),
      if (deps.filterMode.isHybrid) ...[
        const SizedBox(height: 12),
        _buildSelectionModeToggle(deps),
      ],
      const SizedBox(height: 12),
      _buildMediaTypeFilter(deps),
      const SizedBox(height: 24),
    ];

    if (view.selectedSections.isEmpty &&
        deps.excludedTagIds.isEmpty &&
        deps.selectedDirectoryPaths.isEmpty) {
      headerWidgets.add(_buildSelectionPlaceholder());
    } else {
      headerWidgets.addAll([
        _buildSelectionSummary(view, deps),
        const SizedBox(height: 12),
      ]);

      if (view.selectedDirectories.isNotEmpty) {
        headerWidgets.addAll([
          _buildDirectorySection(view.selectedDirectories),
          const SizedBox(height: 24),
        ]);
      }

      if (view.filteredMedia.isEmpty) {
        headerWidgets.add(_buildNoResultsMessage());
      } else {
        headerWidgets.add(const SizedBox(height: 12));
      }
    }

    final slivers = <Widget>[
      SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverList(delegate: SliverChildListDelegate(headerWidgets)),
      ),
    ];

    final hasDirectoryFilter = deps.selectedDirectoryPaths.isNotEmpty;

    if (view.filteredMedia.isNotEmpty &&
        (view.selectedSections.isNotEmpty ||
            deps.excludedTagIds.isNotEmpty ||
            hasDirectoryFilter)) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: gridColumns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final mediaItem = view.filteredMedia[index];
              return _TagsMediaTile(
                media: mediaItem,
                collection: view.filteredMedia,
                mediaItemKeys: widget.mediaItemKeys,
              );
            }, childCount: view.filteredMedia.length),
          ),
        ),
      );
    } else {
      // Nothing to select, so let go of any keys the last result set left behind.
      _pruneMediaItemKeys(widget.mediaItemKeys, const <MediaEntity>[]);
    }

    final scrollChild = RefreshIndicator(
      onRefresh: () => ref.read(tagsViewModelProvider.notifier).loadTags(),
      // The marquee wraps the whole scroll view because the grid is one sliver
      // among the filter cards. It scopes itself to the grid: a drag that starts
      // above the first tile — over the tag chips or the directory tree — is not
      // a rubber-band.
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: slivers,
      ),
    );

    // Marquee-handling boundary: subscribes to the selection the marquee
    // reports on, while `child` (headers + grid shell above) is built once per
    // filter change and reused — so drag updates rebuild the marquee overlay,
    // never the headers.
    return Consumer(
      builder: (context, ref, child) {
        final selection = ref.watch(
          tagsViewModelProvider.select(
            (state) => state is TagsLoaded
                ? state.selectedMediaIds
                : const <String>{},
          ),
        );
        final isSelectionMode = ref.watch(
          tagsViewModelProvider.select(
            (state) => state is TagsLoaded && state.isSelectionMode,
          ),
        );
        final viewModel = ref.read(tagsViewModelProvider.notifier);
        return MediaMarqueeSelector(
          itemKeys: widget.mediaItemKeys,
          selection: selection,
          isSelectionMode: isSelectionMode,
          onSelectionChanged: (ids) =>
              viewModel.selectMediaRange(ids, append: false),
          onEnableSelectionMode: viewModel.enableMediaSelectionMode,
          onClearSelection: viewModel.clearMediaSelection,
          child: child!,
        );
      },
      child: scrollChild,
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: widget.searchController,
      decoration: const InputDecoration(
        labelText: 'Search tags',
        prefixIcon: Icon(Icons.search),
        border: OutlineInputBorder(),
      ),
    );
  }

  Widget _buildDirectoryFilter(
    _TagsFilterView view,
    _TagsFilterDeps deps,
  ) {
    if (view.directoryTree.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final selected = deps.selectedDirectoryPaths;

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Filter by directory', style: theme.textTheme.titleMedium),
                if (selected.isNotEmpty)
                  TextButton(
                    onPressed: () => ref
                        .read(tagsViewModelProvider.notifier)
                        .clearDirectorySelection(),
                    child: const Text('Clear directory filter'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            DirectoryFilterTree(
              nodes: view.directoryTree,
              selectedPaths: selected,
              onToggle: (path) => ref
                  .read(tagsViewModelProvider.notifier)
                  .toggleDirectorySelection(path),
            ),
            if (selected.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Select directories to limit results. Expand one to narrow '
                  'down to a sub-directory. Hover to preview their contents.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTagSelectionChips(_TagsFilterDeps deps) {
    final query = widget.searchQuery.trim().toLowerCase();
    final filteredSections = deps.sections.where((section) {
      if (query.isEmpty) {
        return true;
      }
      return section.name.toLowerCase().contains(query);
    }).toList();

    if (filteredSections.isEmpty) {
      return Card(
        elevation: 1,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No tags match your search.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      );
    }

    final selectedTagIds = deps.selectedTagIds;
    final optionalTagIds = deps.optionalTagIds;
    final excludedTagIds = deps.excludedTagIds;

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: filteredSections.map((section) {
            final isSelected = selectedTagIds.contains(section.id);
            final isOptional = optionalTagIds.contains(section.id);
            final isExcluded = excludedTagIds.contains(section.id);
            final labelText = StringBuffer(section.name)
              ..write(' • ${section.itemCount} ')
              ..write('item${section.itemCount == 1 ? '' : 's'}');
            if (isExcluded) {
              labelText.write(' (excluded)');
            } else if (isOptional) {
              labelText.write(' (optional)');
            }

            return GestureDetector(
              onLongPress: () => ref
                  .read(tagsViewModelProvider.notifier)
                  .setTagExcluded(section.id, !isExcluded),
              onSecondaryTap: () => ref
                  .read(tagsViewModelProvider.notifier)
                  .setTagExcluded(section.id, !isExcluded),
              child: FilterChip(
                label: Text(labelText.toString()),
                avatar: section.isFavorites
                    ? const Icon(Icons.star, color: Colors.amber)
                    : section.color != null
                    ? CircleAvatar(backgroundColor: section.color, radius: 12)
                    : null,
                selected: isSelected || isOptional || isExcluded,
                selectedColor: isExcluded
                    ? Theme.of(
                        context,
                      ).colorScheme.errorContainer.withValues(alpha: 0.9)
                    : isOptional
                    ? Theme.of(
                        context,
                      ).colorScheme.secondaryContainer.withValues(alpha: 0.9)
                    : null,
                checkmarkColor: isExcluded
                    ? Theme.of(context).colorScheme.onErrorContainer
                    : isOptional
                    ? Theme.of(context).colorScheme.onSecondaryContainer
                    : null,
                labelStyle: isExcluded
                    ? TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      )
                    : isOptional
                    ? TextStyle(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSecondaryContainer,
                      )
                    : null,
                onSelected: (selected) => ref
                    .read(tagsViewModelProvider.notifier)
                    .setTagSelected(section.id, selected),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildSelectionPlaceholder() {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select tags to view their media',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Use the chips above to choose which tags or favorites to display.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Long press (mobile) or right-click (desktop) a tag to exclude it.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Hybrid mode lets you mix must-include and match-any tags.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionSummary(
    _TagsFilterView view,
    _TagsFilterDeps deps,
  ) {
    final theme = Theme.of(context);
    final aggregatedMedia = view.filteredMedia;
    final filterMode = deps.filterMode;
    final selectedTagCount = deps.selectedTagIds.length;
    final optionalTagCount = deps.optionalTagIds.length;
    final excludedTagCount = deps.excludedTagIds.length;
    final filterDescription = switch (filterMode) {
      TagFilterMode.hybrid => 'Hybrid match',
      _ when filterMode.matchesAll => 'Matching all selected tags',
      _ => 'Matching any selected tag',
    };
    final requiredDescription = selectedTagCount > 0
        ? 'Must include $selectedTagCount tag${selectedTagCount == 1 ? '' : 's'}'
        : null;
    final optionalDescription = optionalTagCount > 0
        ? 'Match any of $optionalTagCount tag${optionalTagCount == 1 ? '' : 's'}'
        : null;
    final exclusionDescription = excludedTagCount > 0
        ? 'Excluding $excludedTagCount tag${excludedTagCount == 1 ? '' : 's'}'
        : null;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Showing ${aggregatedMedia.length} '
                'item${aggregatedMedia.length == 1 ? '' : 's'}',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                [
                  if (filterMode.isHybrid &&
                      _hasSelection(selectedTagCount, optionalTagCount))
                    filterDescription,
                  if (filterMode.isHybrid && requiredDescription != null)
                    requiredDescription,
                  if (filterMode.isHybrid && optionalDescription != null)
                    optionalDescription,
                  if (!filterMode.isHybrid && selectedTagCount > 0)
                    selectedTagCount <= 1
                        ? filterDescription
                        : '$filterDescription ($selectedTagCount tags)',
                  if (!filterMode.isHybrid && selectedTagCount == 0)
                    'No tags selected',
                  if (filterMode.isHybrid &&
                      !_hasSelection(selectedTagCount, optionalTagCount))
                    'No tags selected',
                  if (exclusionDescription != null) exclusionDescription,
                ].where((text) => text.isNotEmpty).join(' • '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: () =>
              ref.read(tagsViewModelProvider.notifier).clearSelection(),
          child: const Text('Clear selection'),
        ),
        if (aggregatedMedia.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.slideshow),
            tooltip: 'Start slideshow',
            onPressed: () => _startSlideshow(context, aggregatedMedia),
          ),
      ],
    );
  }

  Widget _buildNoResultsMessage() {
    final theme = Theme.of(context);
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'No media found for the selected tags',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Try choosing different tags or adjust the media type filter.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterModeToggle(_TagsFilterDeps deps) {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tag matching',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              children: TagFilterMode.values.map((mode) {
                return ChoiceChip(
                  label: Text(mode.label),
                  selected: deps.filterMode == mode,
                  onSelected: (_) => ref
                      .read(tagsViewModelProvider.notifier)
                      .setFilterMode(mode),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            Text(
              deps.filterMode.helperText,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionModeToggle(_TagsFilterDeps deps) {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Selection mode',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              children: TagSelectionMode.values.map((mode) {
                return ChoiceChip(
                  label: Text(mode.label),
                  selected: deps.selectionMode == mode,
                  onSelected: (_) => ref
                      .read(tagsViewModelProvider.notifier)
                      .setSelectionMode(mode),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            Text(
              deps.selectionMode.helperText,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaTypeFilter(_TagsFilterDeps deps) {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Media type', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              children: TagMediaTypeFilter.values.map((filter) {
                final isSelected = deps.mediaTypeFilter == filter;
                return ChoiceChip(
                  label: Text(filter.label),
                  selected: isSelected,
                  onSelected: (_) => ref
                      .read(tagsViewModelProvider.notifier)
                      .setMediaTypeFilter(filter),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDirectorySection(List<TagDirectoryContent> directories) {
    final theme = Theme.of(context);
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Directories', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: directories
                  .map(
                    (content) => TagDirectoryChip(
                      directory: content.directory,
                      mediaCount: content.mediaIds.length,
                      onTap: () => _openDirectoryFullScreen(context, content),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Per-media selection boundary.
///
/// Subscribes to exactly two displayed booleans for one media id — whether the
/// grid is in selection mode, and whether this id is selected — so toggling an
/// unrelated tile leaves this tile untouched. The set itself is never watched:
/// `contains` folds it to a `bool` with value equality.
///
/// Displayed media metadata (thumbnail, name) arrives through [media], which
/// refreshes when the filter deps above rebuild — never on selection toggles.
/// `TagEntity`/`MediaEntity` equality is id-only, so watching the entity (or
/// the id list) would miss renames; this watches the derived booleans plus the
/// filter-driven [media] prop instead.
class _TagsMediaTile extends ConsumerWidget {
  const _TagsMediaTile({
    required this.media,
    required this.collection,
    required this.mediaItemKeys,
  });

  final MediaEntity media;
  final List<MediaEntity> collection;
  final Map<String, GlobalKey> mediaItemKeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(
      tagsViewModelProvider.select(
        (state) => state is TagsLoaded
            ? (state.isSelectionMode, state.selectedMediaIds.contains(media.id))
            : (false, false),
      ),
    );
    final isSelectionMode = selection.$1;
    final isSelected = selection.$2;

    return MediaGridItem(
      key: mediaItemKeys.putIfAbsent(media.id, GlobalKey.new),
      media: media,
      // While selecting, a tap picks the item rather than opening it — the same
      // bargain the Library grid makes.
      onTap: isSelectionMode
          ? () => ref
                .read(tagsViewModelProvider.notifier)
                .toggleMediaSelection(media.id)
          : () => _openFullScreen(context, collection, media),
      onFavoriteToggle: (_) => unawaited(
        ref.read(tagsViewModelProvider.notifier).refreshFavorites(),
      ),
      onSelectionToggle: () => ref
          .read(tagsViewModelProvider.notifier)
          .toggleMediaSelection(media.id),
      isSelected: isSelected,
      isSelectionMode: isSelectionMode,
    );
  }
}

/// Escape: leave selection mode, matching the Library tab's grids.
class _ClearTagsSelectionIntent extends Intent {
  const _ClearTagsSelectionIntent();
}
