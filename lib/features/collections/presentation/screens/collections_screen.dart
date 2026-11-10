import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/core/constants/ui_constants.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/presentation/collection_summary_comparison.dart';
import 'package:media_fast_view/features/collections/presentation/screens/collection_detail_screen.dart';
import 'package:media_fast_view/features/collections/presentation/screens/people_review_screen.dart';
import 'package:media_fast_view/features/collections/presentation/screens/person_detail_screen.dart';
import 'package:media_fast_view/features/collections/presentation/screens/subject_suggestion_preview_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_analysis_progress_panel.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_analysis_setup_dialog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_name_dialog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_lifecycle_status_panel.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_summary_card.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/responsive_review_grid.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_card.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_directory_filter_dialog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/column_selector_popup.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/grid_columns_provider.dart';

enum _CollectionsSection { all, suggestions, people }

/// Main browsing and review surface for virtual collections.
class CollectionsScreen extends ConsumerStatefulWidget {
  const CollectionsScreen({
    super.key,
    this.onEnableSuggestions,
    this.peopleAnalysisAvailable = false,
  });

  /// Opens the profile-scoped analysis opt-in flow supplied by app wiring.
  final Future<void> Function(BuildContext context)? onEnableSuggestions;

  /// Set only after the native feasibility gate has passed for this build.
  final bool peopleAnalysisAvailable;

  @override
  ConsumerState<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends ConsumerState<CollectionsScreen> {
  static const int _pageSize = 100;
  static const EdgeInsets _suggestionGridPadding = UiSpacing.gridPadding;

  final TextEditingController _searchController = TextEditingController();
  final List<CollectionSummary> _collections = <CollectionSummary>[];
  final List<CollectionProjection> _suggestions = <CollectionProjection>[];
  final Map<String, SubjectLabelTally> _suggestionTallies =
      <String, SubjectLabelTally>{};
  List<String> _suggestionDirectoryPaths = const <String>[];
  final Set<String> _openingSuggestionIds = <String>{};
  final Set<String> _retryingSubjectBootstrapIds = <String>{};
  final List<String?> _collectionPageStarts = <String?>[null];
  final List<String?> _suggestionPageStarts = <String?>[null];
  Timer? _searchDebounce;
  Timer? _collectionChangeDebounce;
  bool _collectionSummaryRefreshInFlight = false;
  bool _collectionSummaryRefreshPending = false;
  StreamSubscription<void>? _collectionChangesSubscription;
  String? _collectionChangesProfileId;
  _CollectionsSection _section = _CollectionsSection.all;
  CollectionKind? _kindFilter;
  String? _collectionCursor;
  String? _suggestionCursor;
  bool _collectionHasMore = false;
  bool _suggestionHasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _requestGeneration = 0;
  String? _projectionGenerationProfileId;
  int? _lastProjectionGeneration;
  String? _suggestionLoadProfileId;
  bool _suggestionLoadIsReset = false;
  bool _reloadSuggestionsAfterCurrentLoad = false;
  bool _newSuggestionsAvailable = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _watchCollectionChanges(ref.read(activeProfileIdProvider));
    Future<void>.microtask(_reloadCurrentSection);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _collectionChangeDebounce?.cancel();
    _collectionSummaryRefreshPending = false;
    final changesSubscription = _collectionChangesSubscription;
    if (changesSubscription != null) {
      unawaited(changesSubscription.cancel());
    }
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    final reviewGridColumns =
        _section == _CollectionsSection.suggestions ||
            _section == _CollectionsSection.people
        ? ref.watch(gridColumnsProvider)
        : null;
    final savedSelection = ref.watch(
      collectionAnalysisSelectionProvider(profileId),
    );
    // The full progress stream is watched only by progress-displaying
    // consumers (CollectionAnalysisProgressPanel and the suggestions
    // empty-status below). Watching it here would rebuild the settled
    // grids on every progress-only event (counters + current-path).
    final projectionGeneration = subjectSuggestionGenerationProvider(profileId);
    ref.listen<AsyncValue<int>>(projectionGeneration, (previous, next) {
      final generation = next.valueOrNull;
      if (generation == null) {
        return;
      }
      if (_projectionGenerationProfileId != profileId ||
          _lastProjectionGeneration == null) {
        _projectionGenerationProfileId = profileId;
        _lastProjectionGeneration = generation;
        // Normally the first event is the watcher's immediate zero baseline.
        // If the first observed value is already nonzero, the baseline raced
        // the widget subscription; treat that as a real arrival instead of
        // silently adopting it and leaving an empty page stale.
        if (generation > 0) {
          setState(() => _newSuggestionsAvailable = true);
          if (_isSuggestionGenerationRacingInitialLoad(profileId)) {
            _reloadSuggestionsAfterCurrentLoad = true;
          }
        }
        return;
      }
      if (generation > _lastProjectionGeneration!) {
        setState(() {
          _lastProjectionGeneration = generation;
          _newSuggestionsAvailable = true;
        });
        if (_isSuggestionGenerationRacingInitialLoad(profileId)) {
          _reloadSuggestionsAfterCurrentLoad = true;
        }
      }
    });
    ref.listen<String>(activeProfileIdProvider, (previous, next) {
      if (previous != next) {
        _requestGeneration++;
        _loading = false;
        _loadingMore = false;
        _projectionGenerationProfileId = null;
        _lastProjectionGeneration = null;
        _suggestionLoadProfileId = null;
        _suggestionLoadIsReset = false;
        _reloadSuggestionsAfterCurrentLoad = false;
        _newSuggestionsAvailable = false;
        _suggestionDirectoryPaths = const <String>[];
        _suggestionTallies.clear();
        _watchCollectionChanges(next);
        _reloadCurrentSection();
      }
    });
    ref.listen<int>(collectionsRevisionProvider, (previous, next) {
      if (previous != next) {
        _reloadCurrentSection();
      }
    });
    ref.listen<AsyncValue<CollectionAnalysisProgress>>(
      collectionAnalysisProgressProvider,
      (previous, next) {
        final current = next.valueOrNull;
        if (current == null || current.profileId != profileId) {
          return;
        }
        if (_analysisStatusSignature(previous) !=
            _analysisStatusSignature(next)) {
          ref.invalidate(collectionAnalysisSelectionProvider(profileId));
        }
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Collections'),
        actions: <Widget>[
          if (reviewGridColumns case final columns?)
            IconButton(
              tooltip: 'Change grid columns',
              onPressed: () => _showSuggestionColumnSelector(context, columns),
              icon: const Icon(Icons.view_module),
            ),
          IconButton(
            tooltip: 'Create collection',
            onPressed: _createCollection,
            icon: const Icon(Icons.add),
          ),
          IconButton(
            tooltip: 'Enable or update analysis',
            onPressed: _enableSuggestions,
            icon: const Icon(Icons.auto_awesome_outlined),
          ),
          IconButton(
            tooltip: 'Refresh collections',
            onPressed: _reloadCurrentSection,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          const CollectionLifecycleStatusPanel(),
          const CollectionAnalysisProgressPanel(),
          _buildSectionPicker(context),
          if (_section == _CollectionsSection.suggestions &&
              _newSuggestionsAvailable)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('new-suggestions-refresh'),
                  onPressed: _refreshSuggestions,
                  icon: const Icon(Icons.new_releases_outlined),
                  label: const Text('New suggestions available · Refresh'),
                ),
              ),
            ),
          if (_section != _CollectionsSection.people) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                key: const Key('collections-search'),
                controller: _searchController,
                decoration: InputDecoration(
                  labelText: _section == _CollectionsSection.suggestions
                      ? 'Search suggestions'
                      : 'Search collections',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: 'Clear search',
                    onPressed: _searchController.clear,
                    icon: const Icon(Icons.clear),
                  ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            if (_section == _CollectionsSection.all) _buildTypeFilters(context),
          ],
          if (_section == _CollectionsSection.suggestions ||
              (_section == _CollectionsSection.people &&
                  widget.peopleAnalysisAvailable))
            _buildSuggestionDirectoryFilterControl(profileId),
          Expanded(
            child: switch (_section) {
              _CollectionsSection.all => _buildCollectionsList(
                context,
                profileId,
                savedSelection: savedSelection,
                kind: _kindFilter,
              ),
              _CollectionsSection.suggestions => _buildSuggestions(
                context,
                profileId,
                savedSelection,
                reviewGridColumns ?? 1,
              ),
              _CollectionsSection.people =>
                widget.peopleAnalysisAvailable
                    ? PeopleReviewScreen(
                        directoryPaths: List<String>.unmodifiable(
                          _suggestionDirectoryPaths,
                        ),
                        preferredColumns: reviewGridColumns ?? 1,
                      )
                    : _buildPeopleUnavailable(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSectionPicker(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: SegmentedButton<_CollectionsSection>(
      showSelectedIcon: false,
      segments: <ButtonSegment<_CollectionsSection>>[
        const ButtonSegment<_CollectionsSection>(
          value: _CollectionsSection.all,
          icon: Icon(Icons.collections_bookmark_outlined),
          label: Text('All'),
        ),
        const ButtonSegment<_CollectionsSection>(
          value: _CollectionsSection.suggestions,
          icon: Icon(Icons.auto_awesome_outlined),
          label: Text('Suggestions'),
        ),
        ButtonSegment<_CollectionsSection>(
          value: _CollectionsSection.people,
          icon: const Icon(Icons.people_outline),
          label: const Text('People'),
          enabled: widget.peopleAnalysisAvailable,
        ),
      ],
      selected: <_CollectionsSection>{_section},
      onSelectionChanged: (selection) {
        final next = selection.single;
        if (next == _section) {
          return;
        }
        setState(() {
          _section = next;
          _error = null;
          _requestGeneration++;
          _loading = false;
          _loadingMore = false;
        });
        _reloadCurrentSection();
      },
    ),
  );

  Widget _buildTypeFilters(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
    child: Row(
      children: <Widget>[
        _typeChip('All types', null),
        _typeChip('Manual', CollectionKind.manual),
        _typeChip('Suggested', CollectionKind.subject),
        if (widget.peopleAnalysisAvailable)
          _typeChip('People', CollectionKind.person),
      ],
    ),
  );

  Widget _typeChip(String label, CollectionKind? kind) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: FilterChip(
      label: Text(label),
      selected: _kindFilter == kind,
      onSelected: (_) {
        setState(() => _kindFilter = kind);
        _reloadCollections(reset: true);
      },
    ),
  );

  Widget _buildSuggestionDirectoryFilterControl(String profileId) {
    final paths = _suggestionDirectoryPaths;
    final active = paths.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 2,
        children: <Widget>[
          OutlinedButton.icon(
            key: const Key('subject-suggestion-directory-filter'),
            onPressed: () => _chooseSuggestionDirectories(profileId),
            icon: const Icon(Icons.folder_open_outlined),
            label: Text(active ? '${paths.length} folders' : 'All folders'),
          ),
          if (active) ...<Widget>[
            SizedBox(
              width: MediaQuery.sizeOf(context).width - 170,
              child: Text(
                paths.join(' · '),
                key: const Key('subject-suggestion-directory-filter-summary'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(
              key: const Key('subject-suggestion-directory-filter-clear'),
              onPressed: () => _setSuggestionDirectoryPaths(const <String>[]),
              child: const Text('Clear'),
            ),
          ] else
            Text(
              'Suggestions and People · includes subfolders',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Future<void> _chooseSuggestionDirectories(String profileId) async {
    final initialPaths = List<String>.unmodifiable(_suggestionDirectoryPaths);
    final selectedPaths = await SubjectSuggestionDirectoryFilterDialog.show(
      context,
      profileId: profileId,
      initialPaths: initialPaths,
    );
    if (!mounted ||
        selectedPaths == null ||
        ref.read(activeProfileIdProvider) != profileId) {
      return;
    }
    _setSuggestionDirectoryPaths(selectedPaths);
  }

  void _setSuggestionDirectoryPaths(Iterable<String> directoryPaths) {
    final canonicalPaths = canonicalSubjectDirectoryPaths(directoryPaths);
    if (listEquals(canonicalPaths, _suggestionDirectoryPaths)) {
      return;
    }
    setState(() {
      _suggestionDirectoryPaths = canonicalPaths;
    });
    if (_section == _CollectionsSection.suggestions) {
      unawaited(_reloadSuggestions(reset: true));
    }
  }

  Widget _buildCollectionsList(
    BuildContext context,
    String profileId, {
    required AsyncValue<CollectionAnalysisSelection?> savedSelection,
    required CollectionKind? kind,
  }) {
    if (_loading && _collections.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error case final error?) {
      return _ErrorState(message: error, onRetry: _reloadCurrentSection);
    }
    if (_collections.isEmpty) {
      if (_collectionPageStarts.length > 1) {
        return Column(
          children: <Widget>[
            _buildCollectionPageControls(),
            const Expanded(
              child: Center(child: Text('No collections on this page.')),
            ),
          ],
        );
      }
      final hasQuery = _searchController.text.trim().isNotEmpty || kind != null;
      final selection = savedSelection.valueOrNull;
      final configured = selection?.hasEnabledCapability ?? false;
      final description = hasQuery
          ? 'Try another name or type filter.'
          : savedSelection.hasError
          ? 'Create a collection for your existing library files. Saved analysis settings could not be loaded: ${savedSelection.error}'
          : savedSelection.isLoading
          ? 'Create a collection for your existing library files. Checking saved analysis settings…'
          : 'Create a collection for your existing library files, or choose analysis options for this profile.';
      return _EmptyCollectionsState(
        title: hasQuery ? 'No matching collections' : 'No collections yet',
        description: description,
        onCreate: _createCollection,
        onEnableSuggestions: !hasQuery && savedSelection.hasValue && !configured
            ? _enableSuggestions
            : null,
        onConfigureAnalysis: !hasQuery && configured
            ? _enableSuggestions
            : null,
        onReviewPeople:
            !hasQuery &&
                selection?.peopleEnabled == true &&
                widget.peopleAnalysisAvailable
            ? _showPeopleReview
            : null,
      );
    }

    return CustomScrollView(
      key: ValueKey<String>(
        'collections-grid-page-${_collectionPageStarts.length}',
      ),
      slivers: <Widget>[
        if (_collectionPageStarts.length > 1 ||
            _collectionHasMore ||
            _loadingMore)
          SliverToBoxAdapter(child: _buildCollectionPageControls()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          sliver: SliverGrid.builder(
            itemCount: _collections.length,
            // Child-index mapping: lets the sliver move keyed cards instead
            // of remounting every card positionally on insertions/removals.
            findChildIndexCallback: (key) => _collectionCardIndexForKey(key),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 360,
              mainAxisExtent: 246,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemBuilder: (context, index) {
              final summary = _collections[index];
              // Stable outer key: insertions/removals elsewhere on the page
              // keep the mounted card (and its cover subscription) in place
              // instead of shifting every card's subtree by position.
              return CollectionSummaryCard(
                key: ValueKey<String>(
                  '$_collectionCardKeyPrefix${summary.collection.id}',
                ),
                summary: summary,
                profileId: profileId,
                onTap: () => _openCollection(summary.collection),
                onRetrySubjectBootstrap:
                    summary.collection.subjectCandidateBootstrapError == null ||
                        _retryingSubjectBootstrapIds.contains(
                          summary.collection.id,
                        )
                    ? null
                    : () => _retrySubjectCandidateBootstrap(summary.collection),
              );
            },
          ),
        ),
      ],
    );
  }

  static const String _collectionCardKeyPrefix = 'collection-card-';

  /// Maps a stable card key back to its current index so insertions and
  /// removals elsewhere on the page move the mounted card (keeping its
  /// cover subscription) instead of remounting every shifted card.
  int? _collectionCardIndexForKey(Key? key) {
    final value = (key as ValueKey<String>?)?.value;
    if (value == null || !value.startsWith(_collectionCardKeyPrefix)) {
      return null;
    }
    final id = value.substring(_collectionCardKeyPrefix.length);
    final index = _collections.indexWhere(
      (summary) => summary.collection.id == id,
    );
    return index < 0 ? null : index;
  }

  Widget _buildCollectionPageControls() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: <Widget>[
        TextButton.icon(
          key: const Key('collections-previous-page'),
          onPressed: _collectionPageStarts.length > 1 && !_loadingMore
              ? _loadPreviousCollectionsPage
              : null,
          icon: const Icon(Icons.chevron_left),
          label: const Text('Previous'),
        ),
        Text('Page ${_collectionPageStarts.length}'),
        TextButton.icon(
          key: const Key('collections-next-page'),
          onPressed: _collectionHasMore && !_loadingMore
              ? _loadNextCollectionsPage
              : null,
          icon: const Icon(Icons.chevron_right),
          label: const Text('Next'),
        ),
        if (_loadingMore)
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
      ],
    ),
  );

  Widget _buildSuggestions(
    BuildContext context,
    String profileId,
    AsyncValue<CollectionAnalysisSelection?> savedSelection,
    int preferredColumns,
  ) {
    if ((_loading || savedSelection.isLoading) && _suggestions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error case final error?) {
      return _ErrorState(message: error, onRetry: _reloadCurrentSection);
    }
    final query = _searchController.text.trim().toLowerCase();
    final loadMore = _suggestionHasMore && !_loadingMore
        ? _loadNextSuggestionsPage
        : null;
    final visible = _suggestions
        .where((projection) {
          final label = _labelFrom(projection).toLowerCase();
          return query.isEmpty || label.contains(query);
        })
        .toList(growable: false);
    if (visible.isEmpty && _loadingMore) {
      return const Center(child: CircularProgressIndicator());
    }
    if (visible.isEmpty) {
      if (_suggestionDirectoryPaths.isNotEmpty) {
        return _EmptyCollectionsState(
          title: query.isEmpty
              ? 'No suggestions match this folder filter'
              : 'No matching suggestions in selected folders',
          description:
              'There are no matching categories on this page in the selected '
              'folders. Change the folders, clear the filter, or load more '
              'suggestions.',
          onCreate: null,
          onEnableSuggestions: null,
          onChangeDirectoryFilter: () =>
              _chooseSuggestionDirectories(profileId),
          onClearDirectoryFilter: () =>
              _setSuggestionDirectoryPaths(const <String>[]),
          onPreviousPage: _suggestionPageStarts.length > 1 && !_loadingMore
              ? _loadPreviousSuggestionsPage
              : null,
          onLoadMore: _suggestionHasMore && !_loadingMore
              ? _loadNextSuggestionsPage
              : null,
        );
      }
      if (query.isNotEmpty) {
        return _EmptyCollectionsState(
          title: 'No matching suggestions',
          description: 'Try a different label.',
          onCreate: null,
          onEnableSuggestions: null,
          onLoadMore: _suggestionHasMore && !_loadingMore
              ? _loadNextSuggestionsPage
              : null,
        );
      }
      if (savedSelection.hasError) {
        return _ErrorState(
          message:
              'Could not load saved analysis settings: ${savedSelection.error}',
          onRetry: () => _retrySuggestionStatus(profileId),
        );
      }
      if (!savedSelection.hasValue) {
        return const Center(child: CircularProgressIndicator());
      }
      final selection = savedSelection.valueOrNull;
      final subjectsEnabled = selection?.subjectsEnabled ?? false;
      final peopleEnabled = selection?.peopleEnabled ?? false;
      if (!subjectsEnabled && !peopleEnabled) {
        return _EmptyCollectionsState(
          title: 'No suggestions to review',
          description:
              'Enable on-device analysis for this profile to generate proposals. Every suggestion stays reviewable and requires your approval.',
          onCreate: null,
          onEnableSuggestions: _enableSuggestions,
          onLoadMore: loadMore,
        );
      }

      final reviewPeople = peopleEnabled && widget.peopleAnalysisAvailable
          ? _showPeopleReview
          : null;
      if (!subjectsEnabled) {
        final peopleDescription = widget.peopleAnalysisAvailable
            ? 'People analysis is enabled; its face group suggestions are reviewed separately in People. Subject suggestions are not enabled for this profile.'
            : 'People analysis is enabled, but its review is unavailable in this build. Subject suggestions are not enabled for this profile.';
        return _EmptyCollectionsState(
          title: 'No subject suggestions to review',
          description: peopleDescription,
          onCreate: null,
          onConfigureAnalysis: _enableSuggestions,
          onReviewPeople: reviewPeople,
          onLoadMore: loadMore,
        );
      }

      // Progress is watched by this leaf consumer only, so progress-only
      // events rebuild the status text without touching settled grids.
      return _SubjectSuggestionEmptyStatus(
        profileId: profileId,
        selection: selection!,
        onConfigureAnalysis: _enableSuggestions,
        onReviewPeople: reviewPeople,
        onLoadMore: loadMore,
      );
    }
    return Column(
      children: <Widget>[
        if (_suggestionPageStarts.length > 1 ||
            _suggestionHasMore ||
            _loadingMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                TextButton.icon(
                  key: const Key('suggestions-previous-page'),
                  onPressed: _suggestionPageStarts.length > 1 && !_loadingMore
                      ? _loadPreviousSuggestionsPage
                      : null,
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('Previous'),
                ),
                Text('Page ${_suggestionPageStarts.length}'),
                TextButton.icon(
                  key: const Key('suggestions-next-page'),
                  onPressed: _suggestionHasMore && !_loadingMore
                      ? _loadNextSuggestionsPage
                      : null,
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('Next'),
                ),
                if (_loadingMore)
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GridView.builder(
                key: ValueKey<String>(
                  'subject-suggestions-page-${_suggestionPageStarts.length}',
                ),
                padding: _suggestionGridPadding,
                itemCount: visible.length,
                gridDelegate: responsiveReviewGridDelegate(
                  context: context,
                  availableWidth: constraints.maxWidth,
                  preferredColumns: preferredColumns,
                ),
                itemBuilder: (context, index) {
                  final projection = visible[index];
                  return SubjectSuggestionCard(
                    profileId: projection.profileId,
                    projection: projection,
                    label: _labelFrom(projection),
                    rootScopeKey: _rootScopeFrom(projection),
                    directoryPaths: _suggestionDirectoryPaths,
                    filteredTally: _suggestionTallies[projection.id],
                    onReview: () => _confirmSuggestion(projection),
                    onDismiss: () => _dismissSuggestion(projection),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPeopleUnavailable(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.people_outline,
              size: 48,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'People analysis is unavailable on this build.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'No face analysis starts automatically. Your collections remain unchanged.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );

  String? _analysisStatusSignature(
    AsyncValue<CollectionAnalysisProgress>? progress,
  ) {
    final snapshot = progress?.valueOrNull;
    if (snapshot == null) {
      return null;
    }
    final jobs =
        snapshot.jobs
            .where(
              (job) => job.kind != CollectionAnalysisJobKind.reconciliation,
            )
            .toList(growable: false)
          ..sort((left, right) => left.jobId.compareTo(right.jobId));
    return jsonEncode(<Object?>[
      snapshot.profileId,
      for (final job in jobs)
        <String>[job.jobId, job.kind.name, job.status.name],
    ]);
  }

  void _showPeopleReview() {
    if (!widget.peopleAnalysisAvailable ||
        _section == _CollectionsSection.people) {
      return;
    }
    setState(() {
      _section = _CollectionsSection.people;
      _error = null;
      _requestGeneration++;
      _loading = false;
      _loadingMore = false;
    });
    _reloadCurrentSection();
  }

  void _showSuggestionColumnSelector(BuildContext context, int currentColumns) {
    showDialog<void>(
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

  void _retrySuggestionStatus(String profileId) {
    ref.invalidate(collectionAnalysisSelectionProvider(profileId));
    _reloadSuggestions(reset: true);
  }

  bool _isSuggestionGenerationRacingInitialLoad(String profileId) =>
      _suggestionLoadProfileId == profileId &&
      _suggestionLoadIsReset &&
      _suggestions.isEmpty;

  void _onSearchChanged() {
    if (_section == _CollectionsSection.suggestions) {
      setState(() {});
      return;
    }
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        _reloadCollections(reset: true);
      }
    });
  }

  Future<void> _reloadCurrentSection() async {
    if (_section == _CollectionsSection.suggestions) {
      await _reloadSuggestions(reset: true);
    } else if (_section == _CollectionsSection.all) {
      await _reloadCollections(reset: true);
    } else if (widget.peopleAnalysisAvailable) {
      ref.read(peopleReviewRefreshProvider.notifier).state++;
    }
  }

  void _watchCollectionChanges(String profileId) {
    if (_collectionChangesProfileId == profileId) {
      return;
    }
    _collectionChangesProfileId = profileId;
    _collectionChangeDebounce?.cancel();
    final previousSubscription = _collectionChangesSubscription;
    if (previousSubscription != null) {
      unawaited(previousSubscription.cancel());
    }

    try {
      _collectionChangesSubscription = ref
          .read(collectionsRepositoryProvider)
          .watchCollectionChanges(profileId: profileId)
          .listen((_) {
            if (profileId != _collectionChangesProfileId) {
              return;
            }
            _scheduleSavedSummaryRefresh();
          }, onError: (Object _, StackTrace __) {});
    } on Object {
      // Older test fakes may not implement the optional refresh stream.
    }
  }

  void _scheduleSavedSummaryRefresh() {
    // The repository stream also observes analysis projections and other
    // derived writes. Review groups use projection generations; named-person
    // summaries use a coalesced refresh that preserves their current page.
    if (_section == _CollectionsSection.suggestions) {
      return;
    }
    _collectionChangeDebounce?.cancel();
    _collectionChangeDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) {
        return;
      }
      if (_section == _CollectionsSection.all) {
        unawaited(_refreshVisibleCollectionsPage());
      } else if (_section == _CollectionsSection.people &&
          widget.peopleAnalysisAvailable) {
        ref.read(peopleNamedSummaryRefreshProvider.notifier).state++;
      }
    });
  }

  Future<void> _refreshVisibleCollectionsPage() async {
    if (!mounted || _section != _CollectionsSection.all) {
      _collectionSummaryRefreshPending = false;
      return;
    }
    if (_collectionSummaryRefreshInFlight ||
        _loading ||
        _loadingMore ||
        _searchDebounce?.isActive == true) {
      _collectionSummaryRefreshPending = true;
      return;
    }

    _collectionSummaryRefreshInFlight = true;
    final requestGeneration = _requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    final pageStarts = List<String?>.of(_collectionPageStarts);
    final kind = _kindFilter;
    final query = _searchController.text.trim();
    try {
      final page = await ref
          .read(collectionsRepositoryProvider)
          .pageCollections(
            profileId: profileId,
            afterCollectionId: pageStarts.last,
            kind: kind,
            nameQuery: query.isEmpty ? null : query,
            limit: _pageSize,
          );
      if (!_isCurrentBackgroundSummaryRefresh(
        requestGeneration: requestGeneration,
        profileId: profileId,
        kind: kind,
        query: query,
        pageStarts: pageStarts,
      )) {
        return;
      }
      // Equivalent fresh objects skip the grid replacement so settled cards
      // (and their cover subscriptions) are untouched. Any display-relevant
      // change — names, counts, covers/anchors, bootstrap state or errors,
      // rules, ordering, or pagination — still propagates below. A visible
      // load error still falls through so the refresh can clear it.
      if (_error == null &&
          collectionSummaryPagesEquivalent(
            current: _collections,
            next: page.collections,
            currentCursor: _collectionCursor,
            nextCursor: page.nextCursor,
            currentHasMore: _collectionHasMore,
            nextHasMore: page.hasMore,
          )) {
        return;
      }
      setState(() {
        _error = null;
        _collections
          ..clear()
          ..addAll(page.collections);
        _collectionPageStarts
          ..clear()
          ..addAll(pageStarts);
        _collectionCursor = page.nextCursor;
        _collectionHasMore = page.hasMore;
      });
    } on Object {
      // Keep the settled page visible if a best-effort refresh fails.
    } finally {
      _collectionSummaryRefreshInFlight = false;
      _resumePendingCollectionSummaryRefresh();
    }
  }

  bool _isCurrentBackgroundSummaryRefresh({
    required int requestGeneration,
    required String profileId,
    required CollectionKind? kind,
    required String query,
    required List<String?> pageStarts,
  }) =>
      mounted &&
      _section == _CollectionsSection.all &&
      requestGeneration == _requestGeneration &&
      _kindFilter == kind &&
      _searchController.text.trim() == query &&
      listEquals(_collectionPageStarts, pageStarts) &&
      ref.read(activeProfileIdProvider) == profileId;

  void _resumePendingCollectionSummaryRefresh() {
    if (!_collectionSummaryRefreshPending) {
      return;
    }
    if (!mounted || _section != _CollectionsSection.all) {
      _collectionSummaryRefreshPending = false;
      return;
    }
    if (_collectionSummaryRefreshInFlight ||
        _loading ||
        _loadingMore ||
        _searchDebounce?.isActive == true) {
      return;
    }
    _collectionSummaryRefreshPending = false;
    scheduleMicrotask(() {
      if (mounted && _section == _CollectionsSection.all) {
        unawaited(_refreshVisibleCollectionsPage());
      }
    });
  }

  Future<void> _reloadCollections({bool reset = false}) async {
    if (!reset) {
      return;
    }
    await _loadCollectionsPage(
      afterCollectionId: null,
      pageStarts: <String?>[null],
      reset: true,
    );
  }

  Future<void> _retrySubjectCandidateBootstrap(
    CollectionEntity collection,
  ) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (collection.profileId != profileId ||
        !_retryingSubjectBootstrapIds.add(collection.id)) {
      return;
    }
    setState(() {});
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .resumePendingSubjectCandidateBootstraps(profileId: profileId);
      if (!mounted || ref.read(activeProfileIdProvider) != profileId) {
        return;
      }
    } catch (error) {
      if (mounted && ref.read(activeProfileIdProvider) == profileId) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not retry review initialization: $error'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _retryingSubjectBootstrapIds.remove(collection.id));
      }
    }
  }

  Future<void> _loadNextCollectionsPage() async {
    final cursor = _collectionCursor;
    if (_loadingMore || !_collectionHasMore || cursor == null) {
      return;
    }
    await _loadCollectionsPage(
      afterCollectionId: cursor,
      pageStarts: <String?>[..._collectionPageStarts, cursor],
    );
  }

  Future<void> _loadPreviousCollectionsPage() async {
    if (_loadingMore || _collectionPageStarts.length <= 1) {
      return;
    }
    final previousStarts = List<String?>.of(_collectionPageStarts)
      ..removeLast();
    await _loadCollectionsPage(
      afterCollectionId: previousStarts.last,
      pageStarts: previousStarts,
    );
  }

  Future<void> _loadCollectionsPage({
    required String? afterCollectionId,
    required List<String?> pageStarts,
    bool reset = false,
  }) async {
    if (_loadingMore) {
      return;
    }
    final generation = ++_requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    setState(() {
      _loading = reset;
      _loadingMore = !reset;
      _error = null;
      if (reset) {
        _collections.clear();
        _collectionCursor = null;
        _collectionHasMore = false;
        _collectionPageStarts
          ..clear()
          ..add(null);
      }
    });
    try {
      final page = await ref
          .read(collectionsRepositoryProvider)
          .pageCollections(
            profileId: profileId,
            afterCollectionId: afterCollectionId,
            kind: _section == _CollectionsSection.people
                ? CollectionKind.person
                : _kindFilter,
            nameQuery: _searchController.text.trim().isEmpty
                ? null
                : _searchController.text.trim(),
            limit: _pageSize,
          );
      if (!mounted || generation != _requestGeneration) {
        return;
      }
      setState(() {
        _collections
          ..clear()
          ..addAll(page.collections);
        _collectionPageStarts
          ..clear()
          ..addAll(pageStarts);
        _collectionCursor = page.nextCursor;
        _collectionHasMore = page.hasMore;
      });
    } catch (error) {
      if (mounted && generation == _requestGeneration) {
        if (reset) {
          setState(() => _error = 'Could not load collections: $error');
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not load collections: $error')),
          );
        }
      }
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
        _resumePendingCollectionSummaryRefresh();
      }
    }
  }

  Future<void> _reloadSuggestions({bool reset = false}) async {
    if (!reset) {
      return;
    }
    await _loadSuggestionsPage(
      afterProjectionId: null,
      pageStarts: <String?>[null],
      reset: true,
    );
  }

  Future<void> _loadNextSuggestionsPage() async {
    final cursor = _suggestionCursor;
    if (_loadingMore || !_suggestionHasMore || cursor == null) {
      return;
    }
    await _loadSuggestionsPage(
      afterProjectionId: cursor,
      pageStarts: <String?>[..._suggestionPageStarts, cursor],
    );
  }

  Future<void> _loadPreviousSuggestionsPage() async {
    if (_loadingMore || _suggestionPageStarts.length <= 1) {
      return;
    }
    final previousStarts = List<String?>.of(_suggestionPageStarts)
      ..removeLast();
    await _loadSuggestionsPage(
      afterProjectionId: previousStarts.last,
      pageStarts: previousStarts,
    );
  }

  Future<void> _loadSuggestionsPage({
    required String? afterProjectionId,
    required List<String?> pageStarts,
    bool reset = false,
  }) async {
    if (_loadingMore && !reset) {
      return;
    }
    final generation = ++_requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    final directoryPaths = List<String>.unmodifiable(_suggestionDirectoryPaths);
    final projectionGenerationAtStart = ref
        .read(subjectSuggestionGenerationProvider(profileId))
        .valueOrNull;
    _suggestionLoadProfileId = profileId;
    _suggestionLoadIsReset = reset;
    if (reset) {
      _reloadSuggestionsAfterCurrentLoad = false;
    }
    setState(() {
      _loading = reset;
      _loadingMore = !reset;
      _error = null;
      if (reset) {
        _newSuggestionsAvailable = false;
        _suggestions.clear();
        _suggestionTallies.clear();
        _suggestionCursor = null;
        _suggestionHasMore = false;
        _suggestionPageStarts
          ..clear()
          ..add(null);
      }
    });
    try {
      final analysis = ref.read(isarCollectionsRepositoryProvider);
      final page = await analysis.getProjectionPage(
        profileId: profileId,
        kind: CollectionProjectionKind.subjectSuggestion,
        afterProjectionId: afterProjectionId,
        limit: _pageSize,
      );
      if (!_isSuggestionRequestCurrent(generation, profileId, directoryPaths)) {
        return;
      }
      final collectionsRepository = ref.read(collectionsRepositoryProvider);
      final decisions = await collectionsRepository.getDecisions(
        profileId: profileId,
        kind: CollectionDecisionKind.subjectDismissed,
      );
      if (!_isSuggestionRequestCurrent(generation, profileId, directoryPaths)) {
        return;
      }
      final dismissed = decisions
          .map((decision) => _dismissedLabel(decision.reason ?? ''))
          .toSet();
      final savedLabelRules = <String, bool>{};
      final tallies = <String, SubjectLabelTally>{};
      for (final projection in page) {
        final label = _labelFrom(projection);
        if (dismissed.contains(label)) {
          continue;
        }
        if (directoryPaths.isNotEmpty) {
          final tally = await ref
              .read(subjectSuggestionEngineProvider)
              .countSuggestionCandidates(
                profileId: profileId,
                visionLabel: label,
                recipe: projection.recipe,
                rootScopeKey: _rootScopeFrom(projection),
                directoryPaths: directoryPaths,
              );
          if (!_isSuggestionRequestCurrent(
            generation,
            profileId,
            directoryPaths,
          )) {
            return;
          }
          tallies[projection.id] = tally;
          if (tally.strongFiles + tally.possibleFiles == 0) {
            continue;
          }
        }
        if (!savedLabelRules.containsKey(label)) {
          savedLabelRules[label] = await collectionsRepository
              .hasSavedSubjectRule(
                profileId: profileId,
                visionLabel: label,
                directoryPaths: directoryPaths,
              );
        }
        if (!_isSuggestionRequestCurrent(
          generation,
          profileId,
          directoryPaths,
        )) {
          return;
        }
      }
      final suggestions = page
          .where(
            (projection) =>
                !dismissed.contains(_labelFrom(projection)) &&
                savedLabelRules[_labelFrom(projection)] != true &&
                (directoryPaths.isEmpty ||
                    ((tallies[projection.id]?.strongFiles ?? 0) +
                            (tallies[projection.id]?.possibleFiles ?? 0) >
                        0)),
          )
          .toList(growable: false);
      final projectionGenerationAfterRead = ref
          .read(subjectSuggestionGenerationProvider(profileId))
          .valueOrNull;
      if (!_isSuggestionRequestCurrent(generation, profileId, directoryPaths)) {
        return;
      }
      setState(() {
        _suggestions
          ..clear()
          ..addAll(suggestions);
        _suggestionTallies
          ..clear()
          ..addAll(tallies);
        _suggestionPageStarts
          ..clear()
          ..addAll(pageStarts);
        _suggestionCursor = page.isEmpty ? afterProjectionId : page.last.id;
        _suggestionHasMore = page.length == _pageSize;
        if (reset &&
            projectionGenerationAtStart != null &&
            projectionGenerationAfterRead != null &&
            projectionGenerationAfterRead > projectionGenerationAtStart) {
          _newSuggestionsAvailable = true;
        }
        _lastProjectionGeneration ??=
            projectionGenerationAtStart ??
            (projectionGenerationAfterRead == null
                ? null
                : (projectionGenerationAfterRead - 1).clamp(0, 0x7fffffff));
      });
    } catch (error) {
      if (mounted &&
          generation == _requestGeneration &&
          ref.read(activeProfileIdProvider) == profileId) {
        setState(() => _error = 'Could not load subject suggestions: $error');
      }
    } finally {
      if (mounted &&
          generation == _requestGeneration &&
          ref.read(activeProfileIdProvider) == profileId) {
        final shouldReloadEmptyPage =
            reset &&
            _reloadSuggestionsAfterCurrentLoad &&
            _suggestions.isEmpty &&
            _error == null;
        _suggestionLoadProfileId = null;
        _suggestionLoadIsReset = false;
        _reloadSuggestionsAfterCurrentLoad = false;
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
        if (shouldReloadEmptyPage) {
          scheduleMicrotask(() {
            if (mounted &&
                ref.read(activeProfileIdProvider) == profileId &&
                _section == _CollectionsSection.suggestions) {
              _refreshSuggestions();
            }
          });
        }
      }
    }
  }

  bool _isSuggestionRequestCurrent(
    int generation,
    String profileId,
    List<String> directoryPaths,
  ) =>
      mounted &&
      generation == _requestGeneration &&
      ref.read(activeProfileIdProvider) == profileId &&
      listEquals(directoryPaths, _suggestionDirectoryPaths);

  Future<void> _refreshSuggestions() => _reloadSuggestions(reset: true);

  String _labelFrom(CollectionProjection projection) {
    try {
      final payload = jsonDecode(projection.payload);
      if (payload is Map<String, dynamic> && payload['visionLabel'] is String) {
        return payload['visionLabel'] as String;
      }
    } on FormatException {
      return projection.key;
    }
    return projection.key;
  }

  String _rootScopeFrom(CollectionProjection projection) {
    try {
      final payload = jsonDecode(projection.payload);
      if (payload is Map<String, dynamic> &&
          payload['rootScopeKey'] is String) {
        return payload['rootScopeKey'] as String;
      }
    } on FormatException {
      return '';
    }
    return '';
  }

  String _dismissedLabel(String reason) {
    final separator = reason.lastIndexOf('\u001f');
    return separator < 0 ? reason : reason.substring(separator + 1);
  }

  Future<void> _confirmSuggestion(CollectionProjection projection) async {
    final profileId = ref.read(activeProfileIdProvider);
    if (projection.profileId != profileId) {
      _showSuggestionMessage(
        'This suggestion belongs to another profile. Refresh suggestions before opening it.',
      );
      unawaited(_reloadSuggestions(reset: true));
      return;
    }
    if (!_openingSuggestionIds.add(projection.id)) {
      return;
    }
    final label = _labelFrom(projection);
    final directoryPaths = List<String>.unmodifiable(_suggestionDirectoryPaths);
    try {
      final collection = await Navigator.of(context).push<CollectionEntity>(
        MaterialPageRoute<CollectionEntity>(
          builder: (_) => SubjectSuggestionPreviewScreen(
            profileId: profileId,
            visionLabel: label,
            recipe: projection.recipe,
            rootScopeKey: _rootScopeFrom(projection),
            directoryPaths: directoryPaths,
            onCreateRequested: (previewContext) => _createSuggestionFromPreview(
              previewContext,
              profileId: profileId,
              projection: projection,
              directoryPaths: directoryPaths,
            ),
          ),
        ),
      );
      if (!mounted || collection == null) {
        return;
      }
      if (ref.read(activeProfileIdProvider) == profileId) {
        if (directoryPaths.isEmpty) {
          setState(() {
            _suggestions.removeWhere((item) => _labelFrom(item) == label);
          });
        } else {
          await _reloadSuggestions(reset: true);
        }
      }
      ref.read(collectionsRevisionProvider.notifier).state++;
      if (ref.read(activeProfileIdProvider) != profileId) {
        _showSuggestionMessage(
          'Created “${collection.name}” in the previous profile. Switch back to review it.',
        );
        return;
      }
      await _openCollection(collection, initialNeedsReview: true);
    } finally {
      _openingSuggestionIds.remove(projection.id);
    }
  }

  Future<CollectionEntity?> _createSuggestionFromPreview(
    BuildContext previewContext, {
    required String profileId,
    required CollectionProjection projection,
    required List<String> directoryPaths,
  }) async {
    if (!mounted || ref.read(activeProfileIdProvider) != profileId) {
      return null;
    }
    final label = _labelFrom(projection);
    final name = await showDialog<String>(
      context: previewContext,
      builder: (_) => CollectionNameDialog(
        title: 'Create collection for “$label”',
        initialValue: label,
        actionLabel: 'Create',
        fieldLabel: 'Collection name',
      ),
    );
    if (name == null || !mounted) {
      return null;
    }
    if (ref.read(activeProfileIdProvider) != profileId) {
      _showSuggestionMessage(
        'The active profile changed. No collection was created.',
      );
      return null;
    }
    try {
      final lifecycle = await ref.read(
        collectionLifecycleStatusProvider.future,
      );
      if (!mounted) {
        return null;
      }
      if (ref.read(activeProfileIdProvider) != profileId ||
          lifecycle.profileId != profileId ||
          !lifecycle.ready) {
        _showSuggestionMessage(
          lifecycle.issues.isEmpty
              ? 'Wait for collection recovery to finish before reviewing this suggestion.'
              : lifecycle.issues.join(' · '),
        );
        return null;
      }
      final collection = await ref
          .read(isarCollectionsRepositoryProvider)
          .createCollection(
            profileId: profileId,
            name: name,
            kind: CollectionKind.subject,
            subjectRule: SubjectCollectionRule(
              visionLabel: label,
              directoryPaths: List<String>.unmodifiable(directoryPaths),
            ),
            subjectRecipe: projection.recipe,
            subjectRootScopeKey: _rootScopeFrom(projection),
          );
      if (!mounted || ref.read(activeProfileIdProvider) != profileId) {
        return collection;
      }
      return collection;
    } catch (error) {
      _showSuggestionMessage('Could not create collection for review: $error');
      return null;
    }
  }

  void _showSuggestionMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _dismissSuggestion(CollectionProjection projection) async {
    final label = _labelFrom(projection);
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .dismissSubjectSuggestion(
            profileId: ref.read(activeProfileIdProvider),
            visionLabel: label,
            recipe: projection.recipe,
          );
      setState(() {
        _suggestions.removeWhere((item) => _labelFrom(item) == label);
      });
      ref.read(collectionsRevisionProvider.notifier).state++;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not dismiss suggestion: $error')),
        );
      }
    }
  }

  Future<String?> _askForName({
    required String title,
    required String initialValue,
    required String actionLabel,
  }) async {
    return showDialog<String>(
      context: context,
      builder: (_) => CollectionNameDialog(
        title: title,
        initialValue: initialValue,
        actionLabel: actionLabel,
        fieldLabel: 'Collection name',
      ),
    );
  }

  Future<void> _createCollection() async {
    final name = await _askForName(
      title: 'New collection',
      initialValue: '',
      actionLabel: 'Create',
    );
    if (name == null || !mounted) {
      return;
    }
    try {
      final profileId = ref.read(activeProfileIdProvider);
      final collection = await ref
          .read(collectionsRepositoryProvider)
          .createCollection(
            profileId: profileId,
            name: name,
            kind: CollectionKind.manual,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _openCollection(collection);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create collection: $error')),
        );
      }
    }
  }

  Future<void> _openCollection(
    CollectionEntity collection, {
    bool initialNeedsReview = false,
  }) async {
    if (collection.kind == CollectionKind.person &&
        !widget.peopleAnalysisAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'People organization is not enabled until native support passes validation.',
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => collection.kind == CollectionKind.person
            ? PersonDetailScreen(collectionId: collection.id)
            : CollectionDetailScreen(
                collectionId: collection.id,
                initialNeedsReview: initialNeedsReview,
              ),
      ),
    );
    if (mounted) {
      await _reloadCollections(reset: true);
    }
  }

  Future<void> _enableSuggestions() async {
    final callback = widget.onEnableSuggestions;
    final profileId = ref.read(activeProfileIdProvider);
    try {
      var setupCompleted = false;
      if (callback != null) {
        await callback(context);
        setupCompleted = true;
      } else {
        setupCompleted = await showCollectionAnalysisSetup(
          context,
          ref,
          allowPeopleAnalysis: widget.peopleAnalysisAvailable,
        );
      }
      if (!setupCompleted ||
          !mounted ||
          ref.read(activeProfileIdProvider) != profileId) {
        return;
      }
      ref.invalidate(collectionAnalysisSelectionProvider(profileId));
      if (_section == _CollectionsSection.suggestions) {
        await _refreshSuggestions();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not enable suggestions: $error')),
        );
      }
    }
  }
}

String _subjectSuggestionStatusText({
  required CollectionAnalysisSelection selection,
  required List<CollectionAnalysisJobProgress> jobs,
  required AsyncValue<CollectionAnalysisProgress> progress,
}) {
  final analysisStatus = switch (true) {
    _ when progress.hasError =>
      'Subject analysis is enabled, but run status is unavailable: ${progress.error}.',
    _ when progress.isLoading =>
      'Subject analysis is enabled for this profile. Checking its run status.',
    _
        when jobs.any(
          (job) => job.status == CollectionAnalysisJobStatus.running,
        ) =>
      'Subject analysis is running. New proposals can appear as files are analyzed.',
    _
        when jobs.any(
          (job) => job.status == CollectionAnalysisJobStatus.queued,
        ) =>
      'Subject analysis is queued for this profile.',
    _
        when selection.subjectsPaused ||
            jobs.any(
              (job) => job.status == CollectionAnalysisJobStatus.paused,
            ) =>
      'Subject analysis is paused. Resume it from the analysis controls above when you want it to continue.',
    _
        when jobs.any(
          (job) => job.status == CollectionAnalysisJobStatus.failed,
        ) =>
      'The latest subject analysis job failed. See its status above and retry if appropriate.',
    _
        when jobs.any(
          (job) => job.status == CollectionAnalysisJobStatus.completed,
        ) =>
      'Subject analysis has completed.',
    _ =>
      'Subject suggestions are enabled for this profile, but no subject job is queued or running.',
  };
  return '$analysisStatus No subject proposals are currently waiting for review. A completed run may produce no proposals.';
}

/// Empty-state for the suggestions section that owns the only
/// progress subscription outside the analysis progress panel.
///
/// Confining the [collectionAnalysisProgressProvider] watch to this leaf
/// keeps progress-only events (counter and current-path updates) from
/// rebuilding the settled suggestion and collection grids above it.
class _SubjectSuggestionEmptyStatus extends ConsumerWidget {
  const _SubjectSuggestionEmptyStatus({
    required this.profileId,
    required this.selection,
    required this.onConfigureAnalysis,
    required this.onReviewPeople,
    required this.onLoadMore,
  });

  final String profileId;
  final CollectionAnalysisSelection selection;
  final VoidCallback onConfigureAnalysis;
  final VoidCallback? onReviewPeople;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(collectionAnalysisProgressProvider);
    final subjectJobs = progress.valueOrNull?.profileId == profileId
        ? progress.valueOrNull!.jobs
              .where((job) => job.kind == CollectionAnalysisJobKind.subjects)
              .toList(growable: false)
        : const <CollectionAnalysisJobProgress>[];
    return _EmptyCollectionsState(
      title: 'No subject suggestions to review',
      description: _subjectSuggestionStatusText(
        selection: selection,
        jobs: subjectJobs,
        progress: progress,
      ),
      onCreate: null,
      onConfigureAnalysis: onConfigureAnalysis,
      onReviewPeople: onReviewPeople,
      onLoadMore: onLoadMore,
    );
  }
}

class _EmptyCollectionsState extends StatelessWidget {
  const _EmptyCollectionsState({
    required this.title,
    required this.description,
    required this.onCreate,
    this.onEnableSuggestions,
    this.onConfigureAnalysis,
    this.onReviewPeople,
    this.onChangeDirectoryFilter,
    this.onClearDirectoryFilter,
    this.onPreviousPage,
    this.onLoadMore,
  });

  final String title;
  final String description;
  final VoidCallback? onCreate;
  final VoidCallback? onEnableSuggestions;
  final VoidCallback? onConfigureAnalysis;
  final VoidCallback? onReviewPeople;
  final VoidCallback? onChangeDirectoryFilter;
  final VoidCallback? onClearDirectoryFilter;
  final VoidCallback? onPreviousPage;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.collections_bookmark_outlined,
              size: 52,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(description, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: <Widget>[
                if (onCreate != null)
                  FilledButton.icon(
                    key: const Key('create-collection-button'),
                    onPressed: onCreate,
                    icon: const Icon(Icons.add),
                    label: const Text('Create collection'),
                  ),
                if (onEnableSuggestions != null)
                  OutlinedButton.icon(
                    key: const Key('enable-suggestions-button'),
                    onPressed: onEnableSuggestions,
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: const Text('Enable suggestions'),
                  ),
                if (onConfigureAnalysis != null)
                  OutlinedButton.icon(
                    key: const Key('configure-analysis-button'),
                    onPressed: onConfigureAnalysis,
                    icon: const Icon(Icons.tune),
                    label: const Text('Configure analysis'),
                  ),
                if (onReviewPeople != null)
                  OutlinedButton.icon(
                    key: const Key('review-people-suggestions-button'),
                    onPressed: onReviewPeople,
                    icon: const Icon(Icons.people_outline),
                    label: const Text('Review People'),
                  ),
                if (onChangeDirectoryFilter != null)
                  OutlinedButton.icon(
                    key: const Key('suggestions-change-folder-filter'),
                    onPressed: onChangeDirectoryFilter,
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('Change folders'),
                  ),
                if (onClearDirectoryFilter != null)
                  TextButton(
                    key: const Key('suggestions-clear-folder-filter'),
                    onPressed: onClearDirectoryFilter,
                    child: const Text('Clear folder filter'),
                  ),
                if (onPreviousPage != null)
                  OutlinedButton.icon(
                    key: const Key('suggestions-previous-page-empty'),
                    onPressed: onPreviousPage,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Previous page'),
                  ),
                if (onLoadMore != null)
                  OutlinedButton.icon(
                    key: const Key('suggestions-load-more'),
                    onPressed: onLoadMore,
                    icon: const Icon(Icons.expand_more),
                    label: const Text('Load more suggestions'),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}
