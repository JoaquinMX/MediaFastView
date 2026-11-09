import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';

import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/data/isar/collection_records.dart';
import 'package:media_fast_view/features/collections/presentation/collection_summary_comparison.dart';
import 'package:media_fast_view/features/collections/presentation/screens/person_detail_screen.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/responsive_review_grid.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/people_face_preview.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_summary_card.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/directory_thumbnail.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

enum _PeopleSection { suggestions, named }

enum _SuggestionConfidenceFilter { all, strong, possible }

/// Bounded review surface for unnamed face groups and confirmed people.
class PeopleReviewScreen extends ConsumerStatefulWidget {
  const PeopleReviewScreen({
    super.key,
    this.directoryPaths = const <String>[],
    this.preferredColumns = 1,
  });

  final List<String> directoryPaths;
  final int preferredColumns;

  @override
  ConsumerState<PeopleReviewScreen> createState() => _PeopleReviewScreenState();
}

class _PeopleReviewScreenState extends ConsumerState<PeopleReviewScreen> {
  static const int _pageSize = 50;

  final TextEditingController _searchController = TextEditingController();
  final List<PeopleGroupSuggestion> _suggestions = <PeopleGroupSuggestion>[];
  final List<CollectionSummary> _people = <CollectionSummary>[];
  final List<String?> _suggestionPageStarts = <String?>[null];
  final List<String?> _peoplePageStarts = <String?>[null];
  Timer? _searchDebounce;
  _PeopleSection _section = _PeopleSection.suggestions;
  _SuggestionConfidenceFilter _confidenceFilter =
      _SuggestionConfidenceFilter.all;
  List<String> _rootDirectoryIds = const <String>[];
  String? _suggestionCursor;
  String? _peopleCursor;
  bool _suggestionHasMore = false;
  bool _peopleHasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _namedSummaryRefreshInFlight = false;
  bool _namedSummaryRefreshPending = false;
  String? _error;
  int _requestGeneration = 0;
  String? _projectionProfileId;
  int? _lastProjectionGeneration;
  String? _namedProjectionProfileId;
  int? _lastNamedProjectionGeneration;
  bool _newSuggestionsAvailable = false;
  bool _newNamedMatchesAvailable = false;

  @override
  void didUpdateWidget(covariant PeopleReviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.directoryPaths, widget.directoryPaths)) {
      _invalidateAndReload();
    }
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    Future<void>.microtask(_reloadCurrent);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    final generationProvider = peopleSuggestionGenerationProvider(profileId);
    ref.listen<AsyncValue<int>>(generationProvider, (previous, next) {
      final generation = next.valueOrNull;
      if (generation == null) {
        return;
      }
      _recordGroupSuggestionGeneration(profileId, generation);
    });
    final namedGenerationProvider = peopleNamedSuggestionGenerationProvider(
      profileId,
    );
    ref.listen<AsyncValue<int>>(namedGenerationProvider, (previous, next) {
      final generation = next.valueOrNull;
      if (generation == null) {
        return;
      }
      _recordNamedSuggestionGeneration(profileId, generation);
    });
    ref.listen<String>(activeProfileIdProvider, (previous, next) {
      if (previous != next) {
        _invalidateAndReload();
      }
    });
    ref.listen<int>(peopleReviewRefreshProvider, (previous, next) {
      if (previous != next) {
        _invalidateAndReload();
      }
    });
    ref.listen<int>(peopleNamedSummaryRefreshProvider, (previous, next) {
      if (previous != next && _section == _PeopleSection.named) {
        unawaited(_refreshVisibleNamedPeoplePage());
      }
    });

    final capabilities = ref.watch(peopleAnalysisCapabilitiesProvider);
    final supported = capabilities.valueOrNull?.supported ?? false;
    return Column(
      children: <Widget>[
        if (capabilities.hasError)
          _PeopleNotice(
            icon: Icons.error_outline,
            message: 'Could not check offline face-analysis support.',
            isError: true,
          )
        else if (capabilities.hasValue && !supported)
          _PeopleNotice(
            icon: Icons.info_outline,
            message:
                capabilities.valueOrNull?.unsupportedReason ??
                'Offline face analysis is unavailable on this build. Existing named people are still editable.',
          ),
        _buildSectionPicker(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            key: const Key('people-search'),
            controller: _searchController,
            decoration: InputDecoration(
              labelText: _section == _PeopleSection.suggestions
                  ? 'Search face suggestions'
                  : 'Search people',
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
        if (_section == _PeopleSection.suggestions) ...<Widget>[
          _buildScopeLabel(),
          if (widget.directoryPaths.isNotEmpty) _buildDirectoryFilterNotice(),
          _buildConfidenceFilter(),
          if (_newSuggestionsAvailable)
            _buildNewDataRefreshButton(
              key: const Key('new-people-suggestions-refresh'),
              label: 'New suggestions available · Refresh',
            ),
        ] else ...<Widget>[
          if (widget.directoryPaths.isNotEmpty) _buildDirectoryFilterNotice(),
          if (_newNamedMatchesAvailable)
            _buildNewDataRefreshButton(
              key: const Key('new-named-person-matches-refresh'),
              label: 'New person matches available · Refresh',
            ),
        ],
        Expanded(
          child: _error != null
              ? _PeopleError(message: _error!, onRetry: _reloadCurrent)
              : _loading &&
                    (_section == _PeopleSection.suggestions
                        ? _suggestions.isEmpty
                        : _people.isEmpty)
              ? const Center(child: CircularProgressIndicator())
              : _section == _PeopleSection.suggestions
              ? _buildSuggestions(supported)
              : _buildNamedPeople(profileId),
        ),
      ],
    );
  }

  Widget _buildNewDataRefreshButton({
    required Key key,
    required String label,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        key: key,
        onPressed: _reloadCurrent,
        icon: const Icon(Icons.new_releases_outlined),
        label: Text(label),
      ),
    ),
  );

  Widget _buildSectionPicker() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: SegmentedButton<_PeopleSection>(
      showSelectedIcon: false,
      segments: const <ButtonSegment<_PeopleSection>>[
        ButtonSegment<_PeopleSection>(
          value: _PeopleSection.suggestions,
          icon: Icon(Icons.face_retouching_natural_outlined),
          label: Text('Review groups'),
        ),
        ButtonSegment<_PeopleSection>(
          value: _PeopleSection.named,
          icon: Icon(Icons.people_outline),
          label: Text('Named people'),
        ),
      ],
      selected: <_PeopleSection>{_section},
      onSelectionChanged: (selection) {
        final next = selection.single;
        if (next == _section) {
          return;
        }
        setState(() {
          _section = next;
          _error = null;
        });
        _reloadCurrent();
      },
    ),
  );

  Widget _buildScopeLabel() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 3, 16, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        _rootDirectoryIds.isEmpty
            ? 'Review scope: all media currently visible in this profile.'
            : 'Review scope: ${_rootDirectoryIds.length} selected folder${_rootDirectoryIds.length == 1 ? '' : 's'}; file access and revisions are rechecked before each action.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  );

  Widget _buildDirectoryFilterNotice() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        'Folder filter active. People and face matches show only photos in the selected folders and their subfolders.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  );

  Widget _buildConfidenceFilter() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
    child: SegmentedButton<_SuggestionConfidenceFilter>(
      showSelectedIcon: false,
      segments: const <ButtonSegment<_SuggestionConfidenceFilter>>[
        ButtonSegment<_SuggestionConfidenceFilter>(
          value: _SuggestionConfidenceFilter.all,
          label: Text('All groups'),
        ),
        ButtonSegment<_SuggestionConfidenceFilter>(
          value: _SuggestionConfidenceFilter.strong,
          label: Text('Strong'),
        ),
        ButtonSegment<_SuggestionConfidenceFilter>(
          value: _SuggestionConfidenceFilter.possible,
          label: Text('Possible'),
        ),
      ],
      selected: <_SuggestionConfidenceFilter>{_confidenceFilter},
      onSelectionChanged: (selection) {
        setState(() => _confidenceFilter = selection.single);
      },
    ),
  );

  Widget _buildSuggestions(bool supported) {
    final query = _searchController.text.trim().toLowerCase();
    final visible = _suggestions
        .map((suggestion) {
          final faces = suggestion.faces
              .where(
                (face) => isPathInSubjectDirectoryFilter(
                  face.path,
                  widget.directoryPaths,
                ),
              )
              .where(
                (face) =>
                    query.isEmpty || face.path.toLowerCase().contains(query),
              )
              .toList(growable: false);
          final matchesConfidence = switch (_confidenceFilter) {
            _SuggestionConfidenceFilter.all => true,
            _SuggestionConfidenceFilter.strong =>
              suggestion.confidence == PeopleGroupSuggestionConfidence.strong,
            _SuggestionConfidenceFilter.possible =>
              suggestion.confidence == PeopleGroupSuggestionConfidence.possible,
          };
          return (
            suggestion: suggestion,
            faces: faces,
            matchesConfidence: matchesConfidence,
          );
        })
        .where((entry) => entry.matchesConfidence && entry.faces.isNotEmpty)
        .toList(growable: false);
    if (visible.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.face_outlined,
                size: 48,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                query.isEmpty
                    ? widget.directoryPaths.isEmpty
                          ? 'No face groups are ready for review.'
                          : 'No face groups match the selected folders.'
                    : 'No groups match this path.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              const Text(
                'Analysis is opt-in. A group becomes a person only after you select faces and confirm a name.',
                textAlign: TextAlign.center,
              ),
              if (_suggestionHasMore)
                TextButton.icon(
                  onPressed: _loadingMore ? null : _loadNextSuggestions,
                  icon: const Icon(Icons.expand_more),
                  label: Text(_loadingMore ? 'Loading…' : 'Load next page'),
                ),
              if (!supported)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Offline face analysis is not supported here.'),
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: <Widget>[
        _buildPageControls(
          starts: _suggestionPageStarts,
          hasMore: _suggestionHasMore,
          loading: _loadingMore,
          onPrevious: _loadPreviousSuggestions,
          onNext: _loadNextSuggestions,
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => GridView.builder(
              key: ValueKey<String>(
                'people-suggestion-page-${_suggestionPageStarts.length}',
              ),
              padding: const EdgeInsets.all(16),
              itemCount: visible.length,
              gridDelegate: responsiveReviewGridDelegate(
                context: context,
                availableWidth: constraints.maxWidth,
                preferredColumns: widget.preferredColumns,
              ),
              itemBuilder: (context, index) {
                final entry = visible[index];
                return _PeopleSuggestionCard(
                  key: ValueKey<String>(entry.suggestion.projectionId),
                  profileId: ref.read(activeProfileIdProvider),
                  rootDirectoryIds: _rootDirectoryIds,
                  suggestion: entry.suggestion,
                  faces: entry.faces,
                  canReview: supported,
                  onReview: () => _reviewSuggestion(
                    entry.suggestion,
                    visibleFaces: entry.faces,
                  ),
                  onDismiss: () => _dismissSuggestion(entry.suggestion),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNamedPeople(String profileId) {
    final query = _searchController.text.trim().toLowerCase();
    final visible = _people
        .where((person) => person.collection.name.toLowerCase().contains(query))
        .toList(growable: false);
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              key: const Key('create-person-without-exemplar'),
              onPressed: _createPersonWithoutExemplar,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('Add person manually'),
            ),
          ),
        ),
        if (visible.isEmpty && !_peopleHasMore)
          const Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No named people yet. Add a person manually without a reference photo, or review a face group.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else ...<Widget>[
          _buildPageControls(
            starts: _peoplePageStarts,
            hasMore: _peopleHasMore,
            loading: _loadingMore,
            onPrevious: _loadPreviousPeople,
            onNext: _loadNextPeople,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => GridView.builder(
                key: ValueKey<String>(
                  'people-grid-${_peoplePageStarts.length}',
                ),
                padding: const EdgeInsets.all(16),
                itemCount: visible.length,
                // Child-index mapping: insertions/removals move the mounted
                // keyed card (keeping its cover subscription) instead of
                // remounting every shifted card positionally.
                findChildIndexCallback: (key) {
                  final id = (key as ValueKey<String>?)?.value;
                  if (id == null) {
                    return null;
                  }
                  final index = visible.indexWhere(
                    (summary) => summary.collection.id == id,
                  );
                  return index < 0 ? null : index;
                },
                gridDelegate: responsiveReviewGridDelegate(
                  context: context,
                  availableWidth: constraints.maxWidth,
                  preferredColumns: widget.preferredColumns,
                ),
                itemBuilder: (context, index) {
                  final summary = visible[index];
                  return CollectionSummaryCard(
                    key: ValueKey<String>(summary.collection.id),
                    summary: summary,
                    profileId: profileId,
                    margin: EdgeInsets.zero,
                    onTap: () => _openPerson(summary.collection),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPageControls({
    required List<String?> starts,
    required bool hasMore,
    required bool loading,
    required VoidCallback onPrevious,
    required VoidCallback onNext,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 5, 12, 0),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 2,
      children: <Widget>[
        TextButton.icon(
          onPressed: starts.length > 1 && !loading ? onPrevious : null,
          icon: const Icon(Icons.chevron_left),
          label: const Text('Previous'),
        ),
        Text(
          'Page ${starts.length} · up to $_pageSize ${_section == _PeopleSection.suggestions ? 'groups' : 'people'}',
        ),
        TextButton.icon(
          onPressed: hasMore && !loading ? onNext : null,
          icon: const Icon(Icons.chevron_right),
          label: const Text('Next'),
        ),
        if (loading)
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
      ],
    ),
  );

  Future<void> _reloadCurrent() async {
    if (_section == _PeopleSection.suggestions) {
      await _loadSuggestions(afterProjectionId: null, starts: <String?>[null]);
    } else {
      await _loadPeople(afterCollectionId: null, starts: <String?>[null]);
    }
  }

  void _recordGroupSuggestionGeneration(String profileId, int generation) {
    if (_projectionProfileId != profileId ||
        _lastProjectionGeneration == null) {
      _projectionProfileId = profileId;
      _lastProjectionGeneration = generation;
      return;
    }
    if (generation > _lastProjectionGeneration!) {
      setState(() {
        _lastProjectionGeneration = generation;
        _newSuggestionsAvailable = true;
      });
    }
  }

  void _recordNamedSuggestionGeneration(String profileId, int generation) {
    if (_namedProjectionProfileId != profileId ||
        _lastNamedProjectionGeneration == null) {
      _namedProjectionProfileId = profileId;
      _lastNamedProjectionGeneration = generation;
      return;
    }
    if (generation > _lastNamedProjectionGeneration!) {
      setState(() {
        _lastNamedProjectionGeneration = generation;
        _newNamedMatchesAvailable = true;
      });
    }
  }

  void _invalidateAndReload() {
    _requestGeneration++;
    _namedSummaryRefreshPending = false;
    _searchDebounce?.cancel();
    setState(() {
      _suggestions.clear();
      _people.clear();
      _suggestionCursor = null;
      _peopleCursor = null;
      _suggestionHasMore = false;
      _peopleHasMore = false;
      _suggestionPageStarts
        ..clear()
        ..add(null);
      _peoplePageStarts
        ..clear()
        ..add(null);
      _loading = true;
      _loadingMore = false;
      _error = null;
      _newSuggestionsAvailable = false;
      _newNamedMatchesAvailable = false;
    });
    unawaited(_reloadCurrent());
  }

  Future<void> _loadSuggestions({
    required String? afterProjectionId,
    required List<String?> starts,
  }) async {
    final generation = ++_requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    setState(() {
      _loading = true;
      _loadingMore = afterProjectionId != null;
      _error = null;
      if (afterProjectionId == null) {
        _suggestions.clear();
        _suggestionCursor = null;
        _suggestionHasMore = false;
        _suggestionPageStarts
          ..clear()
          ..add(null);
      }
    });
    try {
      final selection = await ref
          .read(collectionAnalysisCoordinatorProvider)
          .getSelection(profileId: profileId);
      final roots = selection?.rootDirectoryIds ?? const <String>[];
      final page = await ref
          .read(peopleGroupingServiceProvider)
          .pageSuggestions(
            profileId: profileId,
            rootDirectoryIds: roots,
            afterProjectionId: afterProjectionId,
            limit: _pageSize,
            directoryPaths: widget.directoryPaths,
          );
      final projectionGeneration = ref
          .read(peopleSuggestionGenerationProvider(profileId))
          .valueOrNull;
      if (!mounted ||
          generation != _requestGeneration ||
          ref.read(activeProfileIdProvider) != profileId) {
        return;
      }
      setState(() {
        _rootDirectoryIds = List<String>.unmodifiable(roots);
        _suggestions
          ..clear()
          ..addAll(page.items);
        _suggestionPageStarts
          ..clear()
          ..addAll(starts);
        _suggestionCursor = page.nextCursor;
        _suggestionHasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
        _newSuggestionsAvailable = false;
        _lastProjectionGeneration =
            projectionGeneration ?? _lastProjectionGeneration;
        _projectionProfileId = profileId;
      });
    } catch (error) {
      if (mounted && generation == _requestGeneration) {
        setState(() => _error = 'Could not load face groups: $error');
      }
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadPeople({
    required String? afterCollectionId,
    required List<String?> starts,
  }) async {
    final generation = ++_requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    final namedGenerationAtStart = ref
        .read(peopleNamedSuggestionGenerationProvider(profileId))
        .valueOrNull;
    setState(() {
      _loading = true;
      _loadingMore = afterCollectionId != null;
      _error = null;
      if (afterCollectionId == null) {
        _people.clear();
        _peopleCursor = null;
        _peopleHasMore = false;
        _peoplePageStarts
          ..clear()
          ..add(null);
      }
    });
    try {
      final page = await ref
          .read(collectionsRepositoryProvider)
          .pagePeopleCollections(
            profileId: profileId,
            afterCollectionId: afterCollectionId,
            nameQuery: _searchController.text.trim().isEmpty
                ? null
                : _searchController.text.trim(),
            limit: _pageSize,
            directoryPaths: widget.directoryPaths,
          );
      final namedGenerationAfterRead = ref
          .read(peopleNamedSuggestionGenerationProvider(profileId))
          .valueOrNull;
      if (!mounted ||
          generation != _requestGeneration ||
          ref.read(activeProfileIdProvider) != profileId) {
        return;
      }
      setState(() {
        _people
          ..clear()
          ..addAll(page.collections);
        _peoplePageStarts
          ..clear()
          ..addAll(starts);
        _peopleCursor = page.nextCursor;
        _peopleHasMore = page.hasMore;
        if (afterCollectionId == null && namedGenerationAfterRead != null) {
          _namedProjectionProfileId = profileId;
          _lastNamedProjectionGeneration = namedGenerationAfterRead;
          _newNamedMatchesAvailable =
              namedGenerationAtStart != null &&
              namedGenerationAfterRead > namedGenerationAtStart;
        }
      });
    } catch (error) {
      if (mounted && generation == _requestGeneration) {
        setState(() => _error = 'Could not load named people: $error');
      }
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
        _resumePendingNamedSummaryRefresh();
      }
    }
  }

  Future<void> _refreshVisibleNamedPeoplePage() async {
    if (!mounted || _section != _PeopleSection.named) {
      _namedSummaryRefreshPending = false;
      return;
    }
    if (_namedSummaryRefreshInFlight ||
        _loading ||
        _loadingMore ||
        _searchDebounce?.isActive == true) {
      _namedSummaryRefreshPending = true;
      return;
    }

    _namedSummaryRefreshInFlight = true;
    final requestGeneration = _requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    final pageStarts = List<String?>.of(_peoplePageStarts);
    final query = _searchController.text.trim();
    final directoryPaths = List<String>.unmodifiable(widget.directoryPaths);
    try {
      final page = await ref
          .read(collectionsRepositoryProvider)
          .pagePeopleCollections(
            profileId: profileId,
            afterCollectionId: pageStarts.last,
            nameQuery: query.isEmpty ? null : query,
            limit: _pageSize,
            directoryPaths: directoryPaths,
          );
      if (!_isCurrentNamedSummaryRefresh(
        requestGeneration: requestGeneration,
        profileId: profileId,
        pageStarts: pageStarts,
        query: query,
        directoryPaths: directoryPaths,
      )) {
        return;
      }
      // Equivalent fresh objects skip the grid replacement so settled named
      // cards (and their cover subscriptions) are untouched. Any
      // display-relevant change — names, counts, covers/anchors, bootstrap
      // state or errors, rules, ordering, or pagination — still propagates.
      if (collectionSummaryPagesEquivalent(
        current: _people,
        next: page.collections,
        currentCursor: _peopleCursor,
        nextCursor: page.nextCursor,
        currentHasMore: _peopleHasMore,
        nextHasMore: page.hasMore,
      )) {
        return;
      }
      setState(() {
        _people
          ..clear()
          ..addAll(page.collections);
        _peoplePageStarts
          ..clear()
          ..addAll(pageStarts);
        _peopleCursor = page.nextCursor;
        _peopleHasMore = page.hasMore;
      });
    } on Object {
      // Keep the settled named-people page visible if the refresh fails.
    } finally {
      _namedSummaryRefreshInFlight = false;
      _resumePendingNamedSummaryRefresh();
    }
  }

  bool _isCurrentNamedSummaryRefresh({
    required int requestGeneration,
    required String profileId,
    required List<String?> pageStarts,
    required String query,
    required List<String> directoryPaths,
  }) =>
      mounted &&
      _section == _PeopleSection.named &&
      requestGeneration == _requestGeneration &&
      ref.read(activeProfileIdProvider) == profileId &&
      listEquals(_peoplePageStarts, pageStarts) &&
      _searchController.text.trim() == query &&
      listEquals(widget.directoryPaths, directoryPaths);

  void _resumePendingNamedSummaryRefresh() {
    if (!_namedSummaryRefreshPending) {
      return;
    }
    if (!mounted || _section != _PeopleSection.named) {
      _namedSummaryRefreshPending = false;
      return;
    }
    if (_namedSummaryRefreshInFlight ||
        _loading ||
        _loadingMore ||
        _searchDebounce?.isActive == true) {
      return;
    }
    _namedSummaryRefreshPending = false;
    scheduleMicrotask(() {
      if (mounted && _section == _PeopleSection.named) {
        unawaited(_refreshVisibleNamedPeoplePage());
      }
    });
  }

  Future<void> _loadNextSuggestions() async {
    final cursor = _suggestionCursor;
    if (cursor == null || !_suggestionHasMore || _loadingMore) {
      return;
    }
    await _loadSuggestions(
      afterProjectionId: cursor,
      starts: <String?>[..._suggestionPageStarts, cursor],
    );
  }

  Future<void> _loadPreviousSuggestions() async {
    if (_suggestionPageStarts.length <= 1 || _loadingMore) {
      return;
    }
    final starts = List<String?>.of(_suggestionPageStarts)..removeLast();
    await _loadSuggestions(afterProjectionId: starts.last, starts: starts);
  }

  Future<void> _loadNextPeople() async {
    final cursor = _peopleCursor;
    if (cursor == null || !_peopleHasMore || _loadingMore) {
      return;
    }
    await _loadPeople(
      afterCollectionId: cursor,
      starts: <String?>[..._peoplePageStarts, cursor],
    );
  }

  Future<void> _loadPreviousPeople() async {
    if (_peoplePageStarts.length <= 1 || _loadingMore) {
      return;
    }
    final starts = List<String?>.of(_peoplePageStarts)..removeLast();
    await _loadPeople(afterCollectionId: starts.last, starts: starts);
  }

  Future<void> _refreshSuggestions() async =>
      _loadSuggestions(afterProjectionId: null, starts: <String?>[null]);

  Future<void> _reviewSuggestion(
    PeopleGroupSuggestion suggestion, {
    required List<PeopleGroupSuggestionFace> visibleFaces,
  }) async {
    final profileId = ref.read(activeProfileIdProvider);
    final rootDirectoryIds = List<String>.unmodifiable(_rootDirectoryIds);
    final directoryPaths = List<String>.unmodifiable(widget.directoryPaths);
    final selected = await showDialog<List<String>>(
      context: context,
      builder: (_) => _PeopleSuggestionSelectionDialog(
        profileId: profileId,
        rootDirectoryIds: rootDirectoryIds,
        suggestion: suggestion,
        faces: visibleFaces,
      ),
    );
    if (selected == null ||
        selected.isEmpty ||
        !mounted ||
        ref.read(activeProfileIdProvider) != profileId ||
        !listEquals(directoryPaths, widget.directoryPaths)) {
      return;
    }
    final action = await showModalBottomSheet<_SuggestionAction>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '${selected.length} face${selected.length == 1 ? '' : 's'} selected',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(_SuggestionAction.create),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('Create a person'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(_SuggestionAction.add),
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Add to an existing person'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == null ||
        !mounted ||
        ref.read(activeProfileIdProvider) != profileId ||
        !listEquals(directoryPaths, widget.directoryPaths)) {
      return;
    }
    if (!await _lifecycleReady(profileId: profileId) ||
        !mounted ||
        ref.read(activeProfileIdProvider) != profileId ||
        !listEquals(directoryPaths, widget.directoryPaths)) {
      return;
    }
    try {
      if (action == _SuggestionAction.create) {
        final name = await _askForName(
          title: 'Name this person',
          actionLabel: 'Create person',
          unnamedLabel: 'Unnamed person',
        );
        if (name == null ||
            !mounted ||
            ref.read(activeProfileIdProvider) != profileId ||
            !listEquals(directoryPaths, widget.directoryPaths)) {
          return;
        }
        final collectionId = await ref
            .read(peopleGroupingServiceProvider)
            .confirmSuggestion(
              profileId: profileId,
              suggestionId: suggestion.projectionId,
              name: name,
              rootDirectoryIds: rootDirectoryIds,
              selectedAnchorIds: selected,
              directoryPaths: directoryPaths,
            );
        final selectedFace = visibleFaces.firstWhere(
          (face) => selected.contains(face.anchorId),
        );
        await ref
            .read(collectionsRepositoryProvider)
            .setCoverAsset(
              profileId: profileId,
              collectionId: collectionId,
              assetId: selectedFace.assetId,
              faceAnchorId: selectedFace.anchorId,
            );
      } else {
        final destination = await _choosePerson(profileId: profileId);
        if (destination == null ||
            !mounted ||
            ref.read(activeProfileIdProvider) != profileId ||
            !listEquals(directoryPaths, widget.directoryPaths)) {
          return;
        }
        await ref
            .read(peopleGroupingServiceProvider)
            .addSuggestionToPerson(
              profileId: profileId,
              suggestionId: suggestion.projectionId,
              collectionId: destination,
              rootDirectoryIds: rootDirectoryIds,
              selectedAnchorIds: selected,
              directoryPaths: directoryPaths,
            );
      }
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _refreshSuggestions();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == _SuggestionAction.create
                  ? 'Person created from the selected faces.'
                  : 'Selected faces added to the person.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not apply face review: $error')),
        );
      }
    }
  }

  Future<void> _dismissSuggestion(PeopleGroupSuggestion suggestion) async {
    final profileId = ref.read(activeProfileIdProvider);
    final directoryPaths = List<String>.unmodifiable(widget.directoryPaths);
    if (!await _lifecycleReady(profileId: profileId) ||
        !mounted ||
        ref.read(activeProfileIdProvider) != profileId ||
        !listEquals(directoryPaths, widget.directoryPaths)) {
      return;
    }
    try {
      final service = ref.read(peopleGroupingServiceProvider);
      await service.dismissSuggestion(
        profileId: profileId,
        suggestionId: suggestion.projectionId,
        directoryPaths: directoryPaths,
      );
      await _refreshSuggestions();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Face group dismissed.'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                try {
                  if (!mounted ||
                      ref.read(activeProfileIdProvider) != profileId) {
                    return;
                  }
                  await service.restoreSuggestion(
                    profileId: profileId,
                    suggestionId: suggestion.projectionId,
                    directoryPaths: directoryPaths,
                  );
                  if (mounted) {
                    await _refreshSuggestions();
                  }
                } catch (error) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Could not restore group: $error'),
                      ),
                    );
                  }
                }
              },
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not dismiss group: $error')),
        );
      }
    }
  }

  Future<void> _createPersonWithoutExemplar() async {
    final name = await _askForName(
      title: 'Add person manually',
      actionLabel: 'Create person',
    );
    if (name == null || !mounted) {
      return;
    }
    try {
      final person = await ref
          .read(collectionsRepositoryProvider)
          .createCollection(
            profileId: ref.read(activeProfileIdProvider),
            name: name,
            kind: CollectionKind.person,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _openPerson(person);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create person: $error')),
        );
      }
    }
  }

  Future<void> _openPerson(CollectionEntity person) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PersonDetailScreen(
          collectionId: person.id,
          directoryPaths: List<String>.unmodifiable(widget.directoryPaths),
        ),
      ),
    );
    if (mounted) {
      await _loadPeople(afterCollectionId: null, starts: <String?>[null]);
    }
  }

  Future<String?> _choosePerson({required String profileId}) async {
    final page = await ref
        .read(collectionsRepositoryProvider)
        .pageCollections(
          profileId: profileId,
          kind: CollectionKind.person,
          limit: 100,
        );
    if (!mounted ||
        ref.read(activeProfileIdProvider) != profileId ||
        page.collections.isEmpty) {
      return null;
    }
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Add selected faces to…'),
        children: <Widget>[
          for (final person in page.collections)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(person.collection.id),
              child: Text(
                person.collection.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (page.hasMore)
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                'Only the first 100 people are shown. Search the named-people list to find others.',
              ),
            ),
        ],
      ),
    );
  }

  Future<String?> _askForName({
    required String title,
    required String actionLabel,
    String? unnamedLabel,
  }) async {
    return showDialog<String>(
      context: context,
      builder: (_) => _PeopleNameDialog(
        title: title,
        actionLabel: actionLabel,
        unnamedLabel: unnamedLabel,
      ),
    );
  }

  Future<bool> _lifecycleReady({String? profileId}) async {
    final expectedProfileId = profileId ?? ref.read(activeProfileIdProvider);
    try {
      final state = await ref.read(collectionLifecycleStatusProvider.future);
      if (state.profileId == expectedProfileId &&
          state.ready &&
          ref.read(activeProfileIdProvider) == expectedProfileId) {
        return true;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              state.issues.isEmpty
                  ? 'Wait for collection recovery before applying face review.'
                  : state.issues.join(' · '),
            ),
          ),
        );
      }
      return false;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Collection recovery status is unavailable: $error'),
          ),
        );
      }
      return false;
    }
  }

  void _onSearchChanged() {
    if (_section == _PeopleSection.named) {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 250), () {
        if (mounted) {
          _loadPeople(afterCollectionId: null, starts: <String?>[null]);
        }
      });
    } else {
      setState(() {});
    }
  }
}

enum _SuggestionAction { create, add }

class _PeopleSuggestionCard extends StatelessWidget {
  const _PeopleSuggestionCard({
    super.key,
    required this.profileId,
    required this.rootDirectoryIds,
    required this.suggestion,
    required this.faces,
    required this.canReview,
    required this.onReview,
    required this.onDismiss,
  });

  final String profileId;
  final List<String> rootDirectoryIds;
  final PeopleGroupSuggestion suggestion;
  final List<PeopleGroupSuggestionFace> faces;
  final bool canReview;
  final VoidCallback onReview;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final confidenceLabel =
        suggestion.confidence == PeopleGroupSuggestionConfidence.strong
        ? 'Strong match'
        : 'Possible match';
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      '$confidenceLabel · ${faces.length} face${faces.length == 1 ? '' : 's'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
                if (faces.length >= 2)
                  PopupMenuButton<String>(
                    key: ValueKey<String>(
                      'people-suggestion-actions-${suggestion.projectionId}',
                    ),
                    tooltip: 'Actions for $confidenceLabel group',
                    onSelected: (action) {
                      if (action == 'dismiss') {
                        onDismiss();
                      }
                    },
                    itemBuilder: (context) => const <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(
                        value: 'dismiss',
                        child: Text('Not the same person'),
                      ),
                    ],
                  ),
              ],
            ),
            Text(
              'Nothing selected automatically.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: _PeopleFaceCollage(
                  profileId: profileId,
                  rootDirectoryIds: rootDirectoryIds,
                  faces: faces,
                  fallbackColor: colors.surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed: canReview ? onReview : null,
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text(
                'Review faces',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeopleFaceCollage extends StatelessWidget {
  const _PeopleFaceCollage({
    required this.profileId,
    required this.rootDirectoryIds,
    required this.faces,
    required this.fallbackColor,
  });

  final String profileId;
  final List<String> rootDirectoryIds;
  final List<PeopleGroupSuggestionFace> faces;
  final Color fallbackColor;

  List<PeopleGroupSuggestionFace> get _uniquePhotoFaces {
    final seenMediaIds = <String>{};
    return faces
        .where((face) => seenMediaIds.add(face.mediaId))
        .take(4)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final previews = _uniquePhotoFaces;
    if (previews.isEmpty) {
      return ColoredBox(
        color: fallbackColor,
        child: const Center(child: Icon(Icons.photo_outlined)),
      );
    }
    return ColoredBox(
      key: const Key('people-face-collage'),
      color: fallbackColor,
      child: FourTileCollageLayout(
        children: <Widget>[
          for (var index = 0; index < previews.length; index++)
            SizedBox.expand(
              key: ValueKey<String>('people-face-collage-tile-$index'),
              child: PeopleFaceCropPreview(
                key: ValueKey<String>(
                  'people-face-crop-${previews[index].anchorId}',
                ),
                profileId: profileId,
                rootDirectoryIds: rootDirectoryIds,
                face: previews[index],
              ),
            ),
        ],
      ),
    );
  }
}

class _PeopleSuggestionSelectionDialog extends StatefulWidget {
  const _PeopleSuggestionSelectionDialog({
    required this.profileId,
    required this.rootDirectoryIds,
    required this.suggestion,
    required this.faces,
  });

  final String profileId;
  final List<String> rootDirectoryIds;
  final PeopleGroupSuggestion suggestion;
  final List<PeopleGroupSuggestionFace> faces;

  @override
  State<_PeopleSuggestionSelectionDialog> createState() =>
      _PeopleSuggestionSelectionDialogState();
}

class _PeopleSuggestionSelectionDialogState
    extends State<_PeopleSuggestionSelectionDialog> {
  static const double _strongSimilarityThreshold = 0.55;

  final Set<String> _selectedAnchorIds = <String>{};

  List<PeopleGroupSuggestionFace> get _strongFaces => widget.faces
      .where((face) => face.similarity >= _strongSimilarityThreshold)
      .toList(growable: false);

  void _selectStrongMatches() {
    setState(() {
      _selectedAnchorIds
        ..clear()
        ..addAll(_strongFaces.map((face) => face.anchorId));
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return AlertDialog(
      title: Text(
        widget.suggestion.confidence == PeopleGroupSuggestionConfidence.strong
            ? 'Review strong face group'
            : 'Review possible face group',
      ),
      content: SizedBox(
        width: (size.width - 48).clamp(280.0, 760.0).toDouble(),
        height: (size.height - 190).clamp(260.0, 600.0).toDouble(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Select only faces you have reviewed. Nothing is approved by default.',
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: const Key('select-strong-matches'),
                onPressed: _strongFaces.isEmpty ? null : _selectStrongMatches,
                icon: const Icon(Icons.done_all),
                label: const Text('Select strong matches'),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: widget.faces.length,
                itemBuilder: (context, index) {
                  final face = widget.faces[index];
                  final selected = _selectedAnchorIds.contains(face.anchorId);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: CheckboxListTile(
                      key: ValueKey<String>('review-face-${face.anchorId}'),
                      value: selected,
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          _selectedAnchorIds.add(face.anchorId);
                        } else {
                          _selectedAnchorIds.remove(face.anchorId);
                        }
                      }),
                      title: PeopleFacePreview(
                        profileId: widget.profileId,
                        rootDirectoryIds: widget.rootDirectoryIds,
                        face: face,
                        cropExtent: 76,
                        fullImageExtent: 106,
                        showPath: true,
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('continue-with-selected-faces'),
          onPressed: _selectedAnchorIds.isEmpty
              ? null
              : () => Navigator.of(
                  context,
                ).pop(List<String>.unmodifiable(_selectedAnchorIds)),
          child: Text('Continue (${_selectedAnchorIds.length})'),
        ),
      ],
    );
  }
}

class _PeopleNotice extends StatelessWidget {
  const _PeopleNotice({
    required this.icon,
    required this.message,
    this.isError = false,
  });

  final IconData icon;
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
    child: MaterialBanner(
      content: Text(message),
      leading: Icon(icon),
      backgroundColor: isError
          ? Theme.of(context).colorScheme.errorContainer
          : Theme.of(context).colorScheme.surfaceContainerLow,
      actions: const <Widget>[SizedBox.shrink()],
    ),
  );
}

class _PeopleNameDialog extends StatefulWidget {
  const _PeopleNameDialog({
    required this.title,
    required this.actionLabel,
    this.unnamedLabel,
  });

  final String title;
  final String actionLabel;
  final String? unnamedLabel;

  @override
  State<_PeopleNameDialog> createState() => _PeopleNameDialogState();
}

class _PeopleNameDialogState extends State<_PeopleNameDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) {
      Navigator.of(context).pop(name);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 100,
      decoration: InputDecoration(
        labelText: widget.unnamedLabel == null ? 'Name' : 'Name (optional)',
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      if (widget.unnamedLabel case final unnamedLabel?)
        TextButton(
          key: const Key('keep-person-unnamed'),
          onPressed: () => Navigator.of(context).pop(unnamedLabel),
          child: const Text('Keep unnamed'),
        ),
      FilledButton(onPressed: _submit, child: Text(widget.actionLabel)),
    ],
  );
}

class _PeopleError extends StatelessWidget {
  const _PeopleError({required this.message, required this.onRetry});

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
          const SizedBox(height: 10),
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

final peopleSuggestionGenerationProvider = StreamProvider.autoDispose
    .family<int, String>(
      (ref, profileId) => _watchPeopleProjectionGeneration(
        ref,
        profileId: profileId,
        kind: CollectionProjectionKind.faceGroupSummary,
      ),
    );

/// Emits changes that can update the pending count of named people.
final peopleNamedSuggestionGenerationProvider = StreamProvider.autoDispose
    .family<int, String>(
      (ref, profileId) => _watchPeopleProjectionGeneration(
        ref,
        profileId: profileId,
        kind: CollectionProjectionKind.personSuggestion,
      ),
    );

Stream<int> _watchPeopleProjectionGeneration(
  Ref ref, {
  required String profileId,
  required CollectionProjectionKind kind,
}) async* {
  final isar = await ref.watch(isarDatabaseProvider).open();
  final changes = StreamController<void>();
  final subscriptions = <StreamSubscription<void>>[];
  try {
    subscriptions.add(
      isar
          .collection<CollectionProjectionRecord>()
          .filter()
          .profileIdEqualTo(profileId)
          .and()
          .kindEqualTo(kind)
          .watchLazy()
          .listen((_) => changes.add(null)),
    );
    var generation = 0;
    yield generation;
    await for (final _ in changes.stream) {
      yield ++generation;
    }
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    await changes.close();
  }
}

/// Lets the enclosing Collections route request an explicit People refresh.
final peopleReviewRefreshProvider = StateProvider<int>((ref) => 0);

/// Requests a settled named-people summary refresh after repository changes.
final peopleNamedSummaryRefreshProvider = StateProvider<int>((ref) => 0);
