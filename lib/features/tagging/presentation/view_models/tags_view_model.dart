import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/services/logging_service.dart';
import '../../../favorites/domain/repositories/favorites_repository.dart';
import '../../../media_library/data/isar/isar_media_data_source.dart';
import '../../../media_library/data/models/media_model.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../tagging/domain/entities/saved_filter_entity.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../../tagging/domain/enums/tag_filter_mode.dart';
import '../../../tagging/domain/enums/tag_media_type_filter.dart';
import '../../../tagging/domain/use_cases/assign_tag_use_case.dart';
import '../../../tagging/domain/use_cases/filter_by_tags_use_case.dart';
import '../../../tagging/domain/use_cases/get_tags_use_case.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/utils/directory_tree_builder.dart';
import 'directory_selection_index.dart';
import 'tag_section_builder.dart';

@immutable
class TagDirectoryContent {
  const TagDirectoryContent({required this.directory, required this.mediaIds});

  final DirectoryEntity directory;
  final List<String> mediaIds;

  int get itemCount => mediaIds.length;
}

@immutable
class TagSection {
  const TagSection({
    required this.id,
    required this.name,
    required this.isFavorites,
    required this.directories,
    required this.mediaIds,
    required this.itemCount,
    this.color,
  });

  final String id;
  final String name;
  final bool isFavorites;
  final List<TagDirectoryContent> directories;
  final List<String> mediaIds;
  final int itemCount;
  final Color? color;

  Iterable<String> get allMediaIds sync* {
    yield* mediaIds;
    for (final directory in directories) {
      yield* directory.mediaIds;
    }
  }
}

/// What was lost when a saved filter was applied.
///
/// A saved filter outlives the things it names: tags get deleted, library roots
/// get removed. Rather than apply it blind and show the wrong results, the view
/// model prunes and reports, so the screen can say so.
@immutable
class SavedFilterApplied {
  const SavedFilterApplied({
    this.droppedTagCount = 0,
    this.droppedDirectoryCount = 0,
  });

  final int droppedTagCount;
  final int droppedDirectoryCount;

  bool get isIntact => droppedTagCount == 0 && droppedDirectoryCount == 0;

  /// "2 tags and 1 folder", dropping whichever half is zero. Empty when intact.
  String describeDropped() {
    final parts = <String>[
      if (droppedTagCount > 0)
        '$droppedTagCount tag${droppedTagCount == 1 ? '' : 's'}',
      if (droppedDirectoryCount > 0)
        '$droppedDirectoryCount folder${droppedDirectoryCount == 1 ? '' : 's'}',
    ];
    return parts.join(' and ');
  }
}

sealed class TagsState {
  const TagsState();
}

enum TagSelectionMode { required, optional, excluded }

extension TagSelectionModeX on TagSelectionMode {
  String get label => switch (this) {
    TagSelectionMode.required => 'Must include',
    TagSelectionMode.optional => 'Match any',
    TagSelectionMode.excluded => 'Exclude',
  };

  String get helperText => switch (this) {
    TagSelectionMode.required => 'Media must include every required tag.',
    TagSelectionMode.optional =>
      'Media must include at least one optional tag.',
    TagSelectionMode.excluded => 'Media must not include excluded tags.',
  };
}

class TagsLoading extends TagsState {
  const TagsLoading();
}

class TagsLoaded extends TagsState {
  const TagsLoaded({
    required this.sections,
    required this.selectedTagIds,
    required this.optionalTagIds,
    required this.excludedTagIds,
    required this.filterMode,
    required this.mediaTypeFilter,
    required this.selectionMode,
    required this.libraryDirectories,
    required this.selectedDirectoryPaths,
    required this.mediaById,
    this.selectedMediaIds = const <String>{},
    this.isSelectionMode = false,
    this.appliedFilterId,
    this.tagOrder,
  });

  final List<TagSection> sections;
  final Set<String> selectedTagIds;
  final Set<String> optionalTagIds;
  final Set<String> excludedTagIds;
  final TagFilterMode filterMode;
  final TagMediaTypeFilter mediaTypeFilter;
  final TagSelectionMode selectionMode;
  final List<DirectoryEntity> libraryDirectories;

  /// Normalized paths of the directories whose direct media is included.
  ///
  /// Empty means no directory filtering at all. Holds paths at any depth, so a
  /// media item matches when this contains `p.dirname(media.path)`.
  final Set<String> selectedDirectoryPaths;

  final Map<String, MediaEntity> mediaById;

  /// Media picked out of the grid for a bulk action.
  ///
  /// Unlike the Library grid, whose selection lives in a `MediaViewModel` keyed
  /// on one directory, this selection spans every directory the tag filter
  /// matched.
  final Set<String> selectedMediaIds;

  /// Whether the grid is showing its checkboxes. Kept separate from
  /// [selectedMediaIds] so an empty selection can still be "in selection mode",
  /// which is what lets a drag start from nothing.
  final bool isSelectionMode;

  /// The saved filter currently applied, if any — which chip reads as selected.
  final String? appliedFilterId;

  /// The section ids in section order, cached per section generation.
  ///
  /// Built once by the view model when it assembles [sections] and reused by
  /// the ordered-tag getters instead of re-scanning the sections every time.
  /// Null means "derive from [sections]"; a snapshot whose length no longer
  /// matches [sections] is ignored the same way.
  final List<String>? tagOrder;

  List<String> get orderedSelectedTagIds {
    return _orderedTagIds(selectedTagIds);
  }

  List<String> get orderedOptionalTagIds {
    return _orderedTagIds(optionalTagIds);
  }

  List<String> get orderedExcludedTagIds {
    return _orderedTagIds(excludedTagIds);
  }

  List<String> _orderedTagIds(Set<String> ids) {
    final cachedOrder = tagOrder;
    if (cachedOrder != null && cachedOrder.length == sections.length) {
      var matchesSections = true;
      for (var index = 0; index < sections.length; index += 1) {
        if (sections[index].id != cachedOrder[index]) {
          matchesSections = false;
          break;
        }
      }
      if (matchesSections) {
        final ordered = <String>[
          for (final id in cachedOrder)
            if (ids.contains(id)) id,
        ];
        if (ordered.length == ids.length) {
          return ordered;
        }
        // Unknown ids sort after the known ones, as without the snapshot.
        final missing = ids.difference(ordered.toSet()).toList()..sort();
        return <String>[...ordered, ...missing];
      }
    }
    final orderedBySection = sections
        .where((section) => ids.contains(section.id))
        .map((section) => section.id)
        .toList(growable: false);
    if (orderedBySection.length == ids.length) {
      return orderedBySection;
    }

    final missing = ids.difference(orderedBySection.toSet()).toList()..sort();
    return <String>[...orderedBySection, ...missing];
  }

  TagsLoaded copyWith({
    List<TagSection>? sections,
    Set<String>? selectedTagIds,
    Set<String>? optionalTagIds,
    Set<String>? excludedTagIds,
    TagFilterMode? filterMode,
    TagMediaTypeFilter? mediaTypeFilter,
    TagSelectionMode? selectionMode,
    List<DirectoryEntity>? libraryDirectories,
    Set<String>? selectedDirectoryPaths,
    Map<String, MediaEntity>? mediaById,
    Set<String>? selectedMediaIds,
    bool? isSelectionMode,
    String? appliedFilterId,
    // `?? this.x` cannot express "set this back to null", and un-applying a
    // filter is exactly that.
    bool clearAppliedFilter = false,
    List<String>? tagOrder,
  }) {
    final resolvedSections = sections ?? this.sections;
    return TagsLoaded(
      sections: resolvedSections,
      selectedTagIds: selectedTagIds ?? this.selectedTagIds,
      optionalTagIds: optionalTagIds ?? this.optionalTagIds,
      excludedTagIds: excludedTagIds ?? this.excludedTagIds,
      filterMode: filterMode ?? this.filterMode,
      mediaTypeFilter: mediaTypeFilter ?? this.mediaTypeFilter,
      selectionMode: selectionMode ?? this.selectionMode,
      libraryDirectories: libraryDirectories ?? this.libraryDirectories,
      selectedDirectoryPaths:
          selectedDirectoryPaths ?? this.selectedDirectoryPaths,
      mediaById: mediaById ?? this.mediaById,
      selectedMediaIds: selectedMediaIds ?? this.selectedMediaIds,
      isSelectionMode: isSelectionMode ?? this.isSelectionMode,
      appliedFilterId: clearAppliedFilter
          ? null
          : (appliedFilterId ?? this.appliedFilterId),
      // A new sections list invalidates the cached order; a selection-only
      // update keeps passing the same list through, so it keeps the snapshot.
      tagOrder:
          tagOrder ??
          (identical(resolvedSections, this.sections) ? this.tagOrder : null),
    );
  }
}

class TagsEmpty extends TagsState {
  const TagsEmpty();
}

class TagsError extends TagsState {
  const TagsError(this.message);

  final String message;
}

class TagsViewModel extends StateNotifier<TagsState> {
  TagsViewModel(
    this._getTagsUseCase,
    this._filterByTagsUseCase,
    this._favoritesRepository,
    this._mediaDataSource,
    this._directoryRepository,
    this._assignTagUseCase,
  ) : super(const TagsLoading());

  final GetTagsUseCase _getTagsUseCase;
  final FilterByTagsUseCase _filterByTagsUseCase;
  final FavoritesRepository _favoritesRepository;
  final IsarMediaDataSource _mediaDataSource;
  final DirectoryRepository _directoryRepository;
  final AssignTagUseCase _assignTagUseCase;
  Set<String> _selectedTagIds = <String>{};
  Set<String> _optionalTagIds = <String>{};
  Set<String> _excludedTagIds = <String>{};
  Set<String> _selectedDirectoryPaths = <String>{};
  Set<String> _selectedMediaIds = <String>{};
  bool _isMediaSelectionMode = false;
  String? _appliedFilterId;

  /// The applied filter as it landed *after pruning* — the baseline the dirty
  /// check compares against.
  SavedFilterDefinition? _appliedFilterDefinition;
  TagFilterMode _filterMode = TagFilterMode.any;
  TagMediaTypeFilter _mediaTypeFilter = TagMediaTypeFilter.all;
  TagSelectionMode _selectionMode = TagSelectionMode.required;
  List<DirectoryEntity> _libraryDirectories = const [];
  Map<String, String> _rootIdByNormalizedPath = const {};

  /// Every directory path the library knows about, derived from *all* cached
  /// media rather than the filtered subset, so that checking a folder includes
  /// its whole subtree even where the current tag filter hides part of it.
  Set<String> _knownDirectoryPaths = const <String>{};

  /// Parent/child adjacency over [_knownDirectoryPaths], rebuilt per reload.
  ///
  /// Toggle enumeration walks only the toggled subtree; the published
  /// selection sets still cost O(selected + subtree) to freeze.
  DirectorySelectionIndex _directoryIndex = DirectorySelectionIndex.empty();

  /// The last published [TagsLoaded], for reusing unchanged snapshots.
  ///
  /// Kept across the [TagsLoading] reset of [loadTags] so a reload can hand
  /// back the same immutable bucket instances when nothing changed; cleared
  /// on [TagsEmpty]/[TagsError], whose buckets are gone.
  TagsLoaded? _lastLoadedForReuse;

  @override
  set state(TagsState value) {
    if (value is TagsLoaded) {
      _lastLoadedForReuse = value;
    } else if (value is! TagsLoading) {
      _lastLoadedForReuse = null;
    }
    super.state = value;
  }

  /// Section-id order for the current sections generation (see [TagsLoaded.tagOrder]).
  final TagOrderCache _tagOrderCache = TagOrderCache();

  Future<void> loadTags() async {
    state = const TagsLoading();
    await _reloadSections();
  }

  Future<void> refreshTags() async {
    await _reloadSections();
  }

  Future<void> refreshFavorites() async {
    try {
      final favoritesSection = await _buildFavoritesSection();
      if (!mounted) {
        return;
      }

      final currentState = state;
      if (currentState is TagsLoaded) {
        final otherSections = currentState.sections
            .where((section) => !section.isFavorites)
            .toList();

        if (favoritesSection != null) {
          final updatedSections = [favoritesSection, ...otherSections];
          state = TagsLoaded(
            sections: updatedSections,
            selectedTagIds: _syncSelectionWithSections(
              updatedSections,
              currentState.selectedTagIds,
            ),
            optionalTagIds: _syncOptionalWithSections(
              updatedSections,
              currentState.optionalTagIds,
            ),
            excludedTagIds: _syncExclusionsWithSections(
              updatedSections,
              currentState.excludedTagIds,
            ),
            filterMode: _filterMode,
            mediaTypeFilter: _mediaTypeFilter,
            selectionMode: _selectionMode,
            libraryDirectories: _libraryDirectories,
            selectedDirectoryPaths: Set<String>.unmodifiable(
              _selectedDirectoryPaths,
            ),
            mediaById: currentState.mediaById,
            selectedMediaIds: Set<String>.unmodifiable(_selectedMediaIds),
            isSelectionMode: _isMediaSelectionMode,
            tagOrder: _tagOrderCache.orderFor(updatedSections),
          );
        } else if (otherSections.isEmpty) {
          _selectedTagIds = <String>{};
          _optionalTagIds = <String>{};
          _excludedTagIds = <String>{};
          _tagOrderCache.invalidate();
          state = const TagsEmpty();
        } else {
          state = TagsLoaded(
            sections: otherSections,
            selectedTagIds: _syncSelectionWithSections(
              otherSections,
              currentState.selectedTagIds,
            ),
            optionalTagIds: _syncOptionalWithSections(
              otherSections,
              currentState.optionalTagIds,
            ),
            excludedTagIds: _syncExclusionsWithSections(
              otherSections,
              currentState.excludedTagIds,
            ),
            filterMode: _filterMode,
            mediaTypeFilter: _mediaTypeFilter,
            selectionMode: _selectionMode,
            libraryDirectories: _libraryDirectories,
            selectedDirectoryPaths: Set<String>.unmodifiable(
              _selectedDirectoryPaths,
            ),
            mediaById: currentState.mediaById,
            selectedMediaIds: Set<String>.unmodifiable(_selectedMediaIds),
            isSelectionMode: _isMediaSelectionMode,
            tagOrder: _tagOrderCache.orderFor(otherSections),
          );
        }
      } else {
        await _reloadSections();
      }
    } catch (e) {
      LoggingService.instance.error('Failed to refresh favorites: $e');
    }
  }

  Future<void> _reloadSections() async {
    try {
      final sections = <TagSection>[];

      await _directoryRepository.refreshChangedLibraryRoots();

      final allDirectories =
          await _filterByTagsUseCase.filterDirectories(const []);
      _libraryDirectories = extractTopLevelDirectories(allDirectories);
      _rootIdByNormalizedPath = <String, String>{
        for (final directory in _libraryDirectories)
          p.normalize(directory.path): directory.id,
      };

      final cachedMediaModels = await _mediaDataSource.getMedia();
      final cachedMediaEntities = List<MediaEntity>.generate(
        cachedMediaModels.length,
        (index) => _toEntity(cachedMediaModels[index]),
        growable: false,
      );

      // One pass over the cached rows: index by id for the grid and feed the
      // section grouping in source order, so every bucket arrives ordered and
      // no per-tag intersection scan or bucket re-sort is needed.
      final cachedMediaById = <String, MediaEntity>{};
      final grouping = TagSectionGrouping(
        rootsInDisplayOrder: _libraryDirectories,
      );
      for (final media in cachedMediaEntities) {
        cachedMediaById[media.id] = media;
        grouping.add(
          media.id,
          media.tagIds,
          _findTopDirectoryIdForPath(media.path),
        );
      }

      _knownDirectoryPaths = collectDirectoryPaths(
        roots: _libraryDirectories,
        media: cachedMediaEntities,
      );
      _directoryIndex = DirectorySelectionIndex.build(_knownDirectoryPaths);

      final favoritesSection = await _buildFavoritesSection(
        cachedMediaById: cachedMediaById,
      );
      if (favoritesSection != null) {
        sections.add(favoritesSection);
      }

      final untaggedSection = grouping.buildUntaggedSection();
      if (untaggedSection != null) {
        sections.add(untaggedSection);
      }

      final List<TagEntity> tags = await _getTagsUseCase()
        ..sort((a, b) => a.name.compareTo(b.name));
      sections.addAll(grouping.buildSections(tags));

      if (!mounted) {
        return;
      }

      final previousLoaded = _lastLoadedForReuse;

      _selectedDirectoryPaths = _selectedDirectoryPaths.intersection(
        _knownDirectoryPaths,
      );
      _pruneMediaSelection(cachedMediaById);

      if (sections.isEmpty) {
        _selectedTagIds = <String>{};
        _optionalTagIds = <String>{};
        _excludedTagIds = <String>{};
        _tagOrderCache.invalidate();
        state = const TagsEmpty();
      } else {
        state = TagsLoaded(
          sections: sections,
          selectedTagIds: _syncSelectionWithSections(
            sections,
            previousLoaded?.selectedTagIds,
          ),
          optionalTagIds: _syncOptionalWithSections(
            sections,
            previousLoaded?.optionalTagIds,
          ),
          excludedTagIds: _syncExclusionsWithSections(
            sections,
            previousLoaded?.excludedTagIds,
          ),
          filterMode: _filterMode,
          mediaTypeFilter: _mediaTypeFilter,
          selectionMode: _selectionMode,
          libraryDirectories: _libraryDirectories,
          selectedDirectoryPaths: _freezeUnchanged(
            _selectedDirectoryPaths,
            previousLoaded?.selectedDirectoryPaths,
          ),
          mediaById: cachedMediaById,
          selectedMediaIds: _freezeUnchanged(
            _selectedMediaIds,
            previousLoaded?.selectedMediaIds,
          ),
          isSelectionMode: _isMediaSelectionMode,
          tagOrder: _tagOrderCache.orderFor(sections),
        );
      }
    } catch (e) {
      LoggingService.instance.error('Failed to load tags: $e');
      if (!mounted) {
        return;
      }
      state = TagsError(e.toString());
    }
  }

  void setTagSelected(String tagId, bool isSelected) {
    final selectionMode = _filterMode.isHybrid
        ? _selectionMode
        : TagSelectionMode.required;
    switch (selectionMode) {
      case TagSelectionMode.required:
        _updateRequired(tagId, isSelected);
      case TagSelectionMode.optional:
        _updateOptional(tagId, isSelected);
      case TagSelectionMode.excluded:
        setTagExcluded(tagId, isSelected);
    }
  }

  void setSelectionMode(TagSelectionMode mode) {
    if (_selectionMode == mode) {
      return;
    }

    _selectionMode = mode;
    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(selectionMode: _selectionMode);
    }
  }

  void _updateRequired(String tagId, bool isSelected) {
    final updatedSelection = <String>{..._selectedTagIds};
    if (isSelected) {
      updatedSelection.add(tagId);
      _optionalTagIds.remove(tagId);
      _excludedTagIds.remove(tagId);
    } else {
      updatedSelection.remove(tagId);
    }
    _updateSelection(updatedSelection);
  }

  void _updateOptional(String tagId, bool isSelected) {
    final updatedOptional = <String>{..._optionalTagIds};
    if (isSelected) {
      updatedOptional.add(tagId);
      _selectedTagIds.remove(tagId);
      _excludedTagIds.remove(tagId);
    } else {
      updatedOptional.remove(tagId);
    }
    _updateOptionalSelection(updatedOptional);
  }

  void setTagExcluded(String tagId, bool isExcluded) {
    final updatedExclusions = <String>{..._excludedTagIds};
    if (isExcluded) {
      updatedExclusions.add(tagId);
      _selectedTagIds.remove(tagId);
      _optionalTagIds.remove(tagId);
    } else {
      updatedExclusions.remove(tagId);
    }
    _updateExclusions(updatedExclusions);
  }

  void clearSelection() {
    if (_selectedTagIds.isEmpty &&
        _optionalTagIds.isEmpty &&
        _excludedTagIds.isEmpty) {
      return;
    }
    _selectedTagIds = <String>{};
    _optionalTagIds = <String>{};
    _excludedTagIds = <String>{};
    _publishTagBuckets();
  }

  /// Intersects the required bucket with the sections on screen.
  Set<String> _syncSelectionWithSections(
    List<TagSection> sections, [
    Set<String>? previousPublished,
  ]) {
    _selectedTagIds = _selectedTagIds.intersection(_sectionIdsOf(sections));
    return _freezeUnchanged(_selectedTagIds, previousPublished);
  }

  Set<String> _syncOptionalWithSections(
    List<TagSection> sections, [
    Set<String>? previousPublished,
  ]) {
    _optionalTagIds = _optionalTagIds
        .intersection(_sectionIdsOf(sections))
        .difference(_selectedTagIds);
    return _freezeUnchanged(_optionalTagIds, previousPublished);
  }

  Set<String> _syncExclusionsWithSections(
    List<TagSection> sections, [
    Set<String>? previousPublished,
  ]) {
    _excludedTagIds = _excludedTagIds
        .intersection(_sectionIdsOf(sections))
        .difference(_selectedTagIds)
        .difference(_optionalTagIds);
    return _freezeUnchanged(_excludedTagIds, previousPublished);
  }

  /// The ids of [sections], memoized by list identity.
  ///
  /// Every reload syncs three buckets against the same sections list, so the
  /// first sync builds the set and the other two reuse it instead of each
  /// scanning the sections again.
  List<TagSection>? _lastSyncedSections;
  Set<String>? _lastSyncedIds;

  Set<String> _sectionIdsOf(List<TagSection> sections) {
    if (!identical(sections, _lastSyncedSections)) {
      _lastSyncedSections = sections;
      _lastSyncedIds = <String>{
        for (final section in sections) section.id,
      };
    }
    return _lastSyncedIds!;
  }

  /// Returns the previously published snapshot when it already equals
  /// [current], so reloads and selection edits reuse the immutable instance
  /// instead of allocating (and emitting) a new one for an unchanged bucket.
  Set<String> _freezeUnchanged(
    Set<String> current,
    Set<String>? previousPublished,
  ) {
    if (previousPublished != null && setEquals(current, previousPublished)) {
      return previousPublished;
    }
    return Set<String>.unmodifiable(current);
  }

  /// Publishes the tag buckets in at most one emission.
  ///
  /// Buckets that did not change keep their published snapshot; when every
  /// bucket already matches, nothing is emitted at all.
  void _publishTagBuckets() {
    final currentState = state;
    if (currentState is! TagsLoaded || !mounted) {
      return;
    }
    final selected = _freezeUnchanged(
      _selectedTagIds,
      currentState.selectedTagIds,
    );
    final optional = _freezeUnchanged(
      _optionalTagIds,
      currentState.optionalTagIds,
    );
    final excluded = _freezeUnchanged(
      _excludedTagIds,
      currentState.excludedTagIds,
    );
    if (identical(selected, currentState.selectedTagIds) &&
        identical(optional, currentState.optionalTagIds) &&
        identical(excluded, currentState.excludedTagIds)) {
      return;
    }
    state = currentState.copyWith(
      selectedTagIds: selected,
      optionalTagIds: optional,
      excludedTagIds: excluded,
    );
  }

  void _updateSelection(Set<String> newSelection) {
    _selectedTagIds = newSelection;
    _publishTagBuckets();
  }

  void _updateOptionalSelection(Set<String> newOptional) {
    _optionalTagIds = newOptional;
    _publishTagBuckets();
  }

  void _updateExclusions(Set<String> newExclusions) {
    _excludedTagIds = newExclusions;
    _publishTagBuckets();
  }

  void setFilterMode(TagFilterMode mode) {
    if (_filterMode == mode) {
      return;
    }

    _filterMode = mode;
    if (!_filterMode.isHybrid && _optionalTagIds.isNotEmpty) {
      _selectedTagIds = <String>{..._selectedTagIds, ..._optionalTagIds};
      _optionalTagIds = <String>{};
    }
    if (!_filterMode.isHybrid) {
      _selectionMode = TagSelectionMode.required;
    }
    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(
        filterMode: _filterMode,
        selectedTagIds: Set<String>.unmodifiable(_selectedTagIds),
        optionalTagIds: Set<String>.unmodifiable(_optionalTagIds),
        selectionMode: _selectionMode,
      );
    }
  }

  void setMediaTypeFilter(TagMediaTypeFilter filter) {
    if (_mediaTypeFilter == filter) {
      return;
    }

    _mediaTypeFilter = filter;
    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(mediaTypeFilter: _mediaTypeFilter);
    }
  }

  /// Includes or excludes [directoryPath] together with everything below it.
  ///
  /// The whole subtree moves as one, so a fully-selected folder clears, and a
  /// partially-selected or unselected one fills. Unchecking a single child
  /// afterwards is what leaves its parent partially selected.
  void toggleDirectorySelection(String directoryPath) {
    final normalized = p.normalize(directoryPath);
    final subtree = _directoryIndex.subtreeOf(normalized);
    if (subtree.isEmpty) {
      return;
    }

    final isFullySelected = subtree.every(_selectedDirectoryPaths.contains);
    _selectedDirectoryPaths = isFullySelected
        ? _selectedDirectoryPaths.difference(subtree)
        : <String>{..._selectedDirectoryPaths, ...subtree};

    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(
        selectedDirectoryPaths: _freezeUnchanged(
          _selectedDirectoryPaths,
          currentState.selectedDirectoryPaths,
        ),
      );
    }
  }

  void clearDirectorySelection() {
    if (_selectedDirectoryPaths.isEmpty) {
      return;
    }

    _selectedDirectoryPaths = <String>{};
    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(
        selectedDirectoryPaths: const <String>{},
      );
    }
  }

  /// Adds or removes [mediaId] from the grid selection.
  void toggleMediaSelection(String mediaId) {
    final updated = Set<String>.from(_selectedMediaIds);
    if (!updated.remove(mediaId)) {
      updated.add(mediaId);
    }
    _applyMediaSelection(updated, isSelectionMode: true);
  }

  /// Replaces the selection with [mediaIds], or adds to it when [append].
  ///
  /// The marquee's entry point: it reports what its rectangle covers on every
  /// pointer move.
  void selectMediaRange(Iterable<String> mediaIds, {bool append = false}) {
    final updated = append
        ? (Set<String>.from(_selectedMediaIds)..addAll(mediaIds))
        : Set<String>.from(mediaIds);
    _applyMediaSelection(updated, isSelectionMode: true);
  }

  /// Turns on selection mode without changing what is selected.
  ///
  /// A long-press drag starts here, before the rectangle has covered anything.
  void enableMediaSelectionMode() {
    if (_isMediaSelectionMode) {
      return;
    }
    _applyMediaSelection(_selectedMediaIds, isSelectionMode: true);
  }

  void clearMediaSelection() {
    if (_selectedMediaIds.isEmpty && !_isMediaSelectionMode) {
      return;
    }
    _applyMediaSelection(const <String>{}, isSelectionMode: false);
  }

  void _applyMediaSelection(
    Set<String> mediaIds, {
    required bool isSelectionMode,
  }) {
    if (setEquals(_selectedMediaIds, mediaIds) &&
        _isMediaSelectionMode == isSelectionMode) {
      return;
    }
    _selectedMediaIds = mediaIds;
    _isMediaSelectionMode = isSelectionMode;

    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(
        selectedMediaIds: _freezeUnchanged(
          _selectedMediaIds,
          currentState.selectedMediaIds,
        ),
        isSelectionMode: _isMediaSelectionMode,
      );
    }
  }

  /// The query the tab is currently expressing.
  SavedFilterDefinition currentFilter() {
    return SavedFilterDefinition(
      requiredTagIds: Set<String>.unmodifiable(_selectedTagIds),
      optionalTagIds: Set<String>.unmodifiable(_optionalTagIds),
      excludedTagIds: Set<String>.unmodifiable(_excludedTagIds),
      filterMode: _filterMode,
      mediaTypeFilter: _mediaTypeFilter,
      directoryPaths: Set<String>.unmodifiable(_selectedDirectoryPaths),
    );
  }

  /// Restores a saved filter, dropping anything it refers to that is gone.
  ///
  /// A saved filter can outlive the things it names: a tag can be deleted, and a
  /// library root can be removed, taking its directory paths with it. Both are
  /// pruned here rather than being applied blind, and the [SavedFilterApplied]
  /// report says what was dropped so the screen can tell the user instead of
  /// quietly showing the wrong results.
  SavedFilterApplied applySavedFilter(SavedFilterEntity filter) {
    final definition = filter.definition;

    final knownTagIds = switch (state) {
      TagsLoaded(:final sections) =>
        sections.map((section) => section.id).toSet(),
      _ => const <String>{},
    };

    Set<String> keepTags(Set<String> ids) => ids.intersection(knownTagIds);

    final required = keepTags(definition.requiredTagIds);
    final optional = keepTags(definition.optionalTagIds);
    final excluded = keepTags(definition.excludedTagIds);
    final directories =
        definition.directoryPaths.intersection(_knownDirectoryPaths);

    // Distinct ids that vanished. Counting per bucket would double-count a tag
    // the filter names in two of them, and comparing a de-duplicated total
    // against the sum of the bucket sizes would go negative.
    final droppedTags =
        definition.allTagIds.toSet().difference(knownTagIds).length;
    final droppedDirectories =
        definition.directoryPaths.difference(_knownDirectoryPaths).length;

    _selectedTagIds = required;
    _optionalTagIds = optional;
    _excludedTagIds = excluded;
    _filterMode = definition.filterMode;
    _mediaTypeFilter = definition.mediaTypeFilter;
    _selectedDirectoryPaths = directories;

    // A non-hybrid mode has no optional bucket, so the input mode must not be
    // left pointing at one.
    if (!_filterMode.isHybrid) {
      _selectionMode = TagSelectionMode.required;
    }

    // The baseline for "has this been modified?" is the *pruned* filter, not the
    // stored one — otherwise a prune would mark the filter dirty the instant it
    // was applied.
    final applied = currentFilter();
    _appliedFilterId = filter.id;
    _appliedFilterDefinition = applied;

    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(
        selectedTagIds: Set<String>.unmodifiable(_selectedTagIds),
        optionalTagIds: Set<String>.unmodifiable(_optionalTagIds),
        excludedTagIds: Set<String>.unmodifiable(_excludedTagIds),
        filterMode: _filterMode,
        mediaTypeFilter: _mediaTypeFilter,
        selectionMode: _selectionMode,
        selectedDirectoryPaths: Set<String>.unmodifiable(
          _selectedDirectoryPaths,
        ),
        appliedFilterId: _appliedFilterId,
      );
    }

    return SavedFilterApplied(
      droppedTagCount: droppedTags,
      droppedDirectoryCount: droppedDirectories,
    );
  }

  /// Whether the applied filter has been edited since it was applied.
  ///
  /// Drives the "Update 'X'" option. `null` when no filter is applied.
  bool get isAppliedFilterModified {
    final baseline = _appliedFilterDefinition;
    return baseline != null && baseline != currentFilter();
  }

  String? get appliedFilterId => _appliedFilterId;

  /// Marks [filterId] as the applied filter, taking the current query as its
  /// baseline.
  ///
  /// Pass `null` to forget the applied filter **without changing the query** —
  /// which is what deleting a saved filter does: the results you are looking at
  /// stay, they are just no longer "a saved filter". To actually undo a filter,
  /// use [clearSavedFilter].
  void setAppliedFilter(String? filterId) {
    _appliedFilterId = filterId;
    _appliedFilterDefinition = filterId == null ? null : currentFilter();

    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(
        appliedFilterId: _appliedFilterId,
        clearAppliedFilter: filterId == null,
      );
    }
  }

  /// Un-applies the saved filter, restoring the unfiltered view.
  ///
  /// What tapping the applied chip a second time does. It has to undo the whole
  /// query — every field [applySavedFilter] set — and not merely deselect the
  /// chip, or the results would stay filtered by something that no longer looks
  /// applied.
  void clearSavedFilter() {
    _selectedTagIds = <String>{};
    _optionalTagIds = <String>{};
    _excludedTagIds = <String>{};
    _filterMode = TagFilterMode.any;
    _mediaTypeFilter = TagMediaTypeFilter.all;
    _selectionMode = TagSelectionMode.required;
    _selectedDirectoryPaths = <String>{};
    _appliedFilterId = null;
    _appliedFilterDefinition = null;

    final currentState = state;
    if (currentState is TagsLoaded && mounted) {
      state = currentState.copyWith(
        selectedTagIds: const <String>{},
        optionalTagIds: const <String>{},
        excludedTagIds: const <String>{},
        filterMode: _filterMode,
        mediaTypeFilter: _mediaTypeFilter,
        selectionMode: _selectionMode,
        selectedDirectoryPaths: const <String>{},
        clearAppliedFilter: true,
      );
    }
  }

  /// The media currently selected, as entities.
  List<MediaEntity> selectedMedia() {
    final currentState = state;
    if (currentState is! TagsLoaded) {
      return const [];
    }
    return _selectedMediaIds
        .map((id) => currentState.mediaById[id])
        .whereType<MediaEntity>()
        .toList(growable: false);
  }

  /// Tags every selected item already shares — what the bulk dialog opens with.
  List<String> commonTagIdsForSelection() {
    final selection = selectedMedia();
    if (selection.isEmpty) {
      return const [];
    }

    final common = LinkedHashSet<String>.from(selection.first.tagIds);
    for (final media in selection.skip(1)) {
      common.retainAll(media.tagIds);
    }
    return List<String>.unmodifiable(common);
  }

  /// Replaces the tags on every selected item with [tagIds].
  Future<void> applyTagsToSelection(List<String> tagIds) async {
    if (_selectedMediaIds.isEmpty) {
      return;
    }

    final sanitized = List<String>.unmodifiable(
      LinkedHashSet<String>.from(tagIds),
    );

    await _assignTagUseCase.setTagsForMedia(
      _selectedMediaIds.toList(growable: false),
      sanitized,
    );

    // The tag sections are derived from these rows, so they have to be rebuilt —
    // a media item may have just left or joined the very section it is sitting in.
    await _reloadSections();
  }

  /// Drops selected ids that the current filters no longer show.
  ///
  /// Called after a reload: a bulk delete, or a tag change that narrows the
  /// result set, would otherwise leave the selection pointing at media the grid
  /// is no longer displaying. Takes the id map itself rather than a materialized
  /// key set, so pruning costs O(selected) lookups instead of an O(media) copy.
  void _pruneMediaSelection(Map<String, MediaEntity> visibleMediaById) {
    if (_selectedMediaIds.isEmpty) {
      return;
    }
    _selectedMediaIds = _selectedMediaIds
        .where(visibleMediaById.containsKey)
        .toSet();
    if (_selectedMediaIds.isEmpty) {
      _isMediaSelectionMode = false;
    }
  }

  Future<TagSection?> _buildFavoritesSection({
    Map<String, MediaEntity>? cachedMediaById,
  }) async {
    final favoriteIds = await _favoritesRepository.getFavoriteMediaIds();
    if (favoriteIds.isEmpty) {
      return null;
    }

    final favoritesMedia = await _loadMediaByIds(
      favoriteIds,
      cachedMediaById: cachedMediaById,
    );
    if (favoritesMedia.isEmpty) {
      return null;
    }

    return TagSection(
      id: 'favorites',
      name: 'Favorites',
      isFavorites: true,
      directories: const [],
      mediaIds: favoritesMedia.map((media) => media.id).toList(),
      itemCount: favoritesMedia.length,
    );
  }

  String? _findTopDirectoryIdForPath(String path) {
    final rootPath = findContainingRootPath(
      path,
      _rootIdByNormalizedPath.keys,
    );
    return rootPath == null ? null : _rootIdByNormalizedPath[rootPath];
  }

  Future<List<MediaEntity>> _loadMediaByIds(
    List<String> mediaIds, {
    Map<String, MediaEntity>? cachedMediaById,
  }) async {
    if (cachedMediaById != null) {
      return mediaIds
          .map((mediaId) => cachedMediaById[mediaId])
          .whereType<MediaEntity>()
          .toList();
    }

    final storedMedia = await _mediaDataSource.getMedia();
    final mediaMap = {for (final media in storedMedia) media.id: media};

    final entities = <MediaEntity>[];
    for (final mediaId in mediaIds) {
      final mediaModel = mediaMap[mediaId];
      if (mediaModel != null) {
        entities.add(_toEntity(mediaModel));
      }
    }
    return entities;
  }

  MediaEntity _toEntity(MediaModel model) {
    return MediaEntity(
      id: model.id,
      path: model.path,
      name: model.name,
      type: model.type,
      size: model.size,
      lastModified: model.lastModified,
      tagIds: model.tagIds,
      directoryId: model.directoryId,
      bookmarkData: model.bookmarkData,
    );
  }
}

final tagsViewModelProvider =
    StateNotifierProvider.autoDispose<TagsViewModel, TagsState>((ref) {
      final viewModel = TagsViewModel(
        ref.watch(getTagsUseCaseProvider),
        ref.watch(filterByTagsUseCaseProvider),
        ref.watch(favoritesRepositoryProvider),
        ref.watch(isarMediaDataSourceProvider),
        ref.watch(directoryRepositoryProvider),
        ref.watch(assignTagUseCaseProvider),
      );
      // Loads itself, like every other view model. `TagsScreen.initState` used to
      // be the only caller, which was fine while this was built once — but
      // switching profiles rebuilds it, and the screen is kept alive inside
      // `MainNavigation`'s IndexedStack, so `initState` never runs again and the
      // tab would sit on its loading spinner forever.
      unawaited(viewModel.loadTags());
      return viewModel;
    });
