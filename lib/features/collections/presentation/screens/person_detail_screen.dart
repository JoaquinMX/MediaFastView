import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/people_face_preview.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/named_person_suggestion_generation.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

/// Review and correction actions for one named, profile-owned person.
class PersonDetailScreen extends ConsumerStatefulWidget {
  const PersonDetailScreen({
    super.key,
    required this.collectionId,
    this.directoryPaths = const <String>[],
  });

  final String collectionId;
  final List<String> directoryPaths;

  @override
  ConsumerState<PersonDetailScreen> createState() => _PersonDetailScreenState();
}

class _PersonDetailScreenState extends ConsumerState<PersonDetailScreen> {
  static const int _pageSize = 100;
  static const int _suggestionPageSize = 50;

  CollectionEntity? _person;
  List<String> _rootDirectoryIds = const <String>[];
  List<String> _directoryPaths = const <String>[];
  final List<PeopleGroupSuggestionFace> _faces = <PeopleGroupSuggestionFace>[];
  final Set<String> _selectedAnchorIds = <String>{};
  final List<String?> _pageStarts = <String?>[null];
  final List<String?> _suggestionPageStarts = <String?>[null];
  final List<PeopleNamedPersonSuggestion> _namedSuggestions =
      <PeopleNamedPersonSuggestion>[];
  final Set<String> _selectedSuggestionAnchors = <String>{};
  String? _cursor;
  String? _suggestionCursor;
  bool _hasMore = false;
  bool _suggestionsHaveMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _loadingSuggestions = false;
  bool _showNamedReview = false;
  bool _hasNewSuggestions = false;
  String? _error;
  int? _observedSuggestionGeneration;
  int _generation = 0;
  int _namedSuggestionGeneration = 0;

  @override
  void initState() {
    super.initState();
    _directoryPaths = List<String>.unmodifiable(widget.directoryPaths);
    Future<void>.microtask(_reload);
  }

  @override
  void didUpdateWidget(covariant PersonDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.directoryPaths, widget.directoryPaths)) {
      _directoryPaths = List<String>.unmodifiable(widget.directoryPaths);
      _generation++;
      _namedSuggestionGeneration++;
      setState(() {
        _faces.clear();
        _selectedAnchorIds.clear();
        _namedSuggestions.clear();
        _selectedSuggestionAnchors.clear();
        _cursor = null;
        _suggestionCursor = null;
        _hasMore = false;
        _suggestionsHaveMore = false;
        _pageStarts
          ..clear()
          ..add(null);
        _suggestionPageStarts
          ..clear()
          ..add(null);
      });
      unawaited(_reload());
      if (_showNamedReview) {
        unawaited(_loadNamedSuggestionsFirstPage());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    ref.listen<String>(activeProfileIdProvider, (previous, next) {
      if (previous != next) {
        _directoryPaths = const <String>[];
        _generation++;
        _namedSuggestionGeneration++;
        setState(() {
          _namedSuggestions.clear();
          _selectedSuggestionAnchors.clear();
          _selectedAnchorIds.clear();
          _suggestionCursor = null;
          _suggestionsHaveMore = false;
          _suggestionPageStarts
            ..clear()
            ..add(null);
        });
        unawaited(_reloadForProfile(next));
      }
    });
    ref.listen<int>(collectionsRevisionProvider, (previous, next) {
      if (previous != next) {
        _reload();
      }
    });
    final generationQuery = (
      profileId: profileId,
      collectionId: widget.collectionId,
    );
    final proposalGeneration = ref.watch(
      namedPersonSuggestionGenerationProvider(generationQuery),
    );
    final currentProposalGeneration = proposalGeneration.valueOrNull;
    if (_observedSuggestionGeneration == null &&
        currentProposalGeneration != null) {
      _observedSuggestionGeneration = currentProposalGeneration;
    }
    ref.listen<AsyncValue<int>>(
      namedPersonSuggestionGenerationProvider(generationQuery),
      (previous, next) {
        final value = next.valueOrNull;
        if (value == null) {
          return;
        }
        final observed = _observedSuggestionGeneration;
        if (observed == null) {
          _observedSuggestionGeneration = value;
        } else if (observed != value) {
          setState(() => _hasNewSuggestions = true);
        }
      },
    );
    final person = _person;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          person?.name ?? 'Person',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: person == null ? const <Widget>[] : _buildActions(person),
      ),
      body: _buildBody(context, profileId, person),
    );
  }

  Future<void> _reloadForProfile(String profileId) async {
    await _reload();
    if (mounted &&
        _showNamedReview &&
        ref.read(activeProfileIdProvider) == profileId) {
      await _loadNamedSuggestionsFirstPage();
    }
  }

  List<Widget> _buildActions(CollectionEntity person) {
    final selectedFaces = _faces
        .where((face) => _selectedAnchorIds.contains(face.anchorId))
        .toList(growable: false);
    return <Widget>[
      if (selectedFaces.isNotEmpty)
        IconButton(
          tooltip: 'Set cover from selected face',
          onPressed: () => _setCover(selectedFaces.first),
          icon: const Icon(Icons.image_outlined),
        ),
      PopupMenuButton<String>(
        tooltip: 'Person options',
        onSelected: (value) => switch (value) {
          'rename' => _renamePerson(person),
          'different' => _markDifferent(person),
          'merge' => _mergeInto(person),
          'delete' => _deletePerson(person),
          _ => null,
        },
        itemBuilder: (context) => <PopupMenuEntry<String>>[
          const PopupMenuItem<String>(
            value: 'rename',
            child: Text('Rename person'),
          ),
          const PopupMenuItem<String>(
            value: 'different',
            child: Text('Mark different from…'),
          ),
          const PopupMenuItem<String>(
            value: 'merge',
            child: Text('Merge into…'),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem<String>(
            value: 'delete',
            child: Text('Delete person organization'),
          ),
        ],
        icon: const Icon(Icons.more_vert),
      ),
    ];
  }

  Widget _buildBody(
    BuildContext context,
    String profileId,
    CollectionEntity? person,
  ) {
    if (_loading && person == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error case final error?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (person == null) {
      return const Center(
        child: Text('This person is unavailable in the active profile.'),
      );
    }
    if (person.kind != CollectionKind.person) {
      return const Center(
        child: Text('This collection is not a named person.'),
      );
    }
    return Column(
      children: <Widget>[
        if (_directoryPaths.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Folder filter active. Photos and review matches include only selected folders and their subfolders.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: SegmentedButton<bool>(
            segments: const <ButtonSegment<bool>>[
              ButtonSegment<bool>(
                value: false,
                label: Text('Confirmed'),
                icon: Icon(Icons.verified_outlined),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text('Needs review'),
                icon: Icon(Icons.fact_check_outlined),
              ),
            ],
            selected: <bool>{_showNamedReview},
            onSelectionChanged: (selection) {
              final showReview = selection.single;
              setState(() {
                _showNamedReview = showReview;
                _selectedSuggestionAnchors.clear();
              });
              if (showReview && _namedSuggestions.isEmpty) {
                Future<void>.microtask(_loadNamedSuggestionsFirstPage);
              }
            },
          ),
        ),
        if (_showNamedReview)
          Expanded(child: _buildNamedReview(context, profileId, person))
        else ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  _faces.isEmpty
                      ? 'No current reference photos. This person can stay empty until you add reviewed faces.'
                      : '${_faces.length} current face${_faces.length == 1 ? '' : 's'} on this page · selections are for this page only',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (_pageStarts.length > 1 || _hasMore || _loadingMore)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: <Widget>[
                      TextButton.icon(
                        key: const Key('person-previous-page'),
                        onPressed: _pageStarts.length > 1 && !_loadingMore
                            ? _loadPrevious
                            : null,
                        icon: const Icon(Icons.chevron_left),
                        label: const Text('Previous'),
                      ),
                      Text('Page ${_pageStarts.length}'),
                      TextButton.icon(
                        key: const Key('person-next-page'),
                        onPressed: _hasMore && !_loadingMore ? _loadNext : null,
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
                if (_selectedAnchorIds.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: <Widget>[
                      Chip(
                        label: Text('${_selectedAnchorIds.length} selected'),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('split-selected-person-faces'),
                        onPressed: _splitSelected,
                        icon: const Icon(Icons.call_split),
                        label: const Text('Split into new person'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('move-selected-existing-person'),
                        onPressed: _moveSelectedToExistingPerson,
                        icon: const Icon(Icons.drive_file_move_outline),
                        label: const Text('Move to existing person'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _removeSelectedPhotos,
                        icon: const Icon(Icons.person_off_outlined),
                        label: const Text('Remove from person'),
                      ),
                      TextButton.icon(
                        onPressed: _rejectSelectedFaces,
                        icon: const Icon(Icons.not_interested_outlined),
                        label: const Text('These are not this person'),
                      ),
                    ],
                  ),
                if (_loadingMore) const LinearProgressIndicator(minHeight: 2),
              ],
            ),
          ),
          Expanded(
            child: _faces.isEmpty && !_hasMore
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No profile-visible face references are assigned to this person. Add suggestions from Review groups, or keep this person as a manual name.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey<String>(
                      'person-face-page-${_pageStarts.length}',
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: _faces.length,
                    itemBuilder: (context, index) {
                      final face = _faces[index];
                      final selected = _selectedAnchorIds.contains(
                        face.anchorId,
                      );
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: CheckboxListTile(
                          key: ValueKey<String>('person-face-${face.anchorId}'),
                          value: selected,
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              _selectedAnchorIds.add(face.anchorId);
                            } else {
                              _selectedAnchorIds.remove(face.anchorId);
                            }
                          }),
                          title: PeopleFacePreview(
                            profileId: profileId,
                            rootDirectoryIds: _rootDirectoryIds,
                            face: face,
                            showPath: true,
                          ),
                          subtitle: Text(
                            'Similarity ${(face.similarity * 100).round()}%',
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: const EdgeInsets.fromLTRB(
                            10,
                            4,
                            10,
                            4,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ],
    );
  }

  Widget _buildNamedReview(
    BuildContext context,
    String profileId,
    CollectionEntity person,
  ) {
    final visibleSuggestions = _namedSuggestions
        .where(
          (suggestion) => isPathInSubjectDirectoryFilter(
            suggestion.face.path,
            _directoryPaths,
          ),
        )
        .toList(growable: false);
    final strong = visibleSuggestions
        .where(
          (suggestion) =>
              suggestion.confidence == PeopleNamedSuggestionConfidence.strong,
        )
        .toList(growable: false);
    final possible = visibleSuggestions
        .where(
          (suggestion) =>
              suggestion.confidence == PeopleNamedSuggestionConfidence.possible,
        )
        .toList(growable: false);
    final pageItems = <PeopleNamedPersonSuggestion>[];
    if (strong.isNotEmpty) {
      pageItems.addAll(strong);
    }
    if (possible.isNotEmpty) {
      pageItems.addAll(possible);
    }
    final childCount =
        pageItems.length +
        (strong.isEmpty ? 0 : 1) +
        (possible.isEmpty ? 0 : 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Review current face matches for “${person.name}”. Strong and possible proposals stay separate; nothing is assigned automatically.',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: const Key('named-person-new-suggestions'),
                    onPressed: _hasNewSuggestions && !_loadingSuggestions
                        ? _refreshNamedSuggestions
                        : null,
                    icon: const Icon(Icons.fiber_new_outlined),
                    label: const Text('New matches · Refresh'),
                  ),
                  TextButton.icon(
                    key: const Key('named-person-previous-page'),
                    onPressed:
                        _suggestionPageStarts.length > 1 && !_loadingSuggestions
                        ? _loadPreviousNamedSuggestions
                        : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Previous'),
                  ),
                  Text('Page ${_suggestionPageStarts.length}'),
                  TextButton.icon(
                    key: const Key('named-person-next-page'),
                    onPressed: _suggestionsHaveMore && !_loadingSuggestions
                        ? _loadNextNamedSuggestions
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Next'),
                  ),
                ],
              ),
              if (_selectedSuggestionAnchors.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Chip(
                      label: Text(
                        '${_selectedSuggestionAnchors.length} selected',
                      ),
                    ),
                    FilledButton.icon(
                      key: const Key('named-person-confirm-selected'),
                      onPressed: _loadingSuggestions
                          ? null
                          : _confirmNamedSuggestions,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Confirm selected'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('named-person-reject-selected'),
                      onPressed: _loadingSuggestions
                          ? null
                          : _rejectNamedSuggestions,
                      icon: const Icon(Icons.not_interested_outlined),
                      label: const Text('Reject selected'),
                    ),
                  ],
                ),
              if (_loadingSuggestions)
                const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
        Expanded(
          child: pageItems.isEmpty && !_loadingSuggestions
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No current face matches need review for this person.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  key: ValueKey<String>(
                    'named-person-review-page-${_suggestionPageStarts.length}',
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  itemCount: childCount,
                  itemBuilder: (context, index) {
                    if (strong.isNotEmpty && index == 0) {
                      return const _PersonReviewSectionHeader(
                        title: 'Strong matches',
                      );
                    }
                    final strongOffset = strong.isEmpty ? 0 : 1;
                    if (index < strongOffset + strong.length) {
                      final suggestion = strong[index - strongOffset];
                      return _NamedPersonSuggestionTile(
                        profileId: profileId,
                        rootDirectoryIds: _rootDirectoryIds,
                        suggestion: suggestion,
                        selected: _selectedSuggestionAnchors.contains(
                          suggestion.face.anchorId,
                        ),
                        onChanged: (selected) =>
                            _toggleNamedSuggestion(suggestion, selected),
                      );
                    }
                    final possibleHeaderIndex = strongOffset + strong.length;
                    if (possible.isNotEmpty && index == possibleHeaderIndex) {
                      return const _PersonReviewSectionHeader(
                        title: 'Possible matches · verify carefully',
                      );
                    }
                    final possibleOffset =
                        possibleHeaderIndex + (possible.isEmpty ? 0 : 1);
                    final suggestion = possible[index - possibleOffset];
                    return _NamedPersonSuggestionTile(
                      profileId: profileId,
                      rootDirectoryIds: _rootDirectoryIds,
                      suggestion: suggestion,
                      selected: _selectedSuggestionAnchors.contains(
                        suggestion.face.anchorId,
                      ),
                      onChanged: (selected) =>
                          _toggleNamedSuggestion(suggestion, selected),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _toggleNamedSuggestion(
    PeopleNamedPersonSuggestion suggestion,
    bool? selected,
  ) {
    setState(() {
      if (selected == true) {
        _selectedSuggestionAnchors.add(suggestion.face.anchorId);
      } else {
        _selectedSuggestionAnchors.remove(suggestion.face.anchorId);
      }
    });
  }

  Future<void> _loadNamedSuggestionsFirstPage() async {
    _suggestionPageStarts
      ..clear()
      ..add(null);
    await _loadNamedSuggestions(afterProjectionId: null);
  }

  Future<void> _loadNextNamedSuggestions() async {
    final cursor = _suggestionCursor;
    if (_loadingSuggestions || !_suggestionsHaveMore || cursor == null) {
      return;
    }
    await _loadNamedSuggestions(
      afterProjectionId: cursor,
      starts: <String?>[..._suggestionPageStarts, cursor],
    );
  }

  Future<void> _loadPreviousNamedSuggestions() async {
    if (_loadingSuggestions || _suggestionPageStarts.length <= 1) {
      return;
    }
    final starts = List<String?>.of(_suggestionPageStarts)..removeLast();
    await _loadNamedSuggestions(afterProjectionId: starts.last, starts: starts);
  }

  Future<void> _refreshNamedSuggestions() async {
    final query = (
      profileId: ref.read(activeProfileIdProvider),
      collectionId: widget.collectionId,
    );
    final generation = ref
        .read(namedPersonSuggestionGenerationProvider(query))
        .valueOrNull;
    setState(() {
      _hasNewSuggestions = false;
      _observedSuggestionGeneration =
          generation ?? _observedSuggestionGeneration;
      _selectedSuggestionAnchors.clear();
      _suggestionPageStarts
        ..clear()
        ..add(null);
    });
    await _loadNamedSuggestions(afterProjectionId: null);
  }

  Future<void> _loadNamedSuggestions({
    required String? afterProjectionId,
    List<String?>? starts,
  }) async {
    final generation = ++_namedSuggestionGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    final directoryPaths = List<String>.unmodifiable(_directoryPaths);
    setState(() {
      _loadingSuggestions = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(peopleGroupingServiceProvider)
          .pageNamedPersonSuggestions(
            profileId: profileId,
            personCollectionId: widget.collectionId,
            rootDirectoryIds: _rootDirectoryIds,
            afterProjectionId: afterProjectionId,
            limit: _suggestionPageSize,
            directoryPaths: directoryPaths,
          );
      if (!mounted ||
          generation != _namedSuggestionGeneration ||
          ref.read(activeProfileIdProvider) != profileId ||
          !listEquals(directoryPaths, _directoryPaths)) {
        return;
      }
      setState(() {
        _namedSuggestions
          ..clear()
          ..addAll(page.items);
        _suggestionPageStarts
          ..clear()
          ..addAll(starts ?? const <String?>[null]);
        _suggestionCursor = page.nextCursor;
        _suggestionsHaveMore = page.hasMore;
        _selectedSuggestionAnchors.clear();
      });
    } catch (error) {
      if (mounted && generation == _namedSuggestionGeneration) {
        setState(() => _error = 'Could not load person matches: $error');
      }
    } finally {
      if (mounted && generation == _namedSuggestionGeneration) {
        setState(() => _loadingSuggestions = false);
      }
    }
  }

  Future<void> _confirmNamedSuggestions() async {
    final anchorIds = List<String>.unmodifiable(_selectedSuggestionAnchors);
    final directoryPaths = List<String>.unmodifiable(_directoryPaths);
    if (anchorIds.isEmpty ||
        !await _lifecycleReady() ||
        !mounted ||
        !listEquals(directoryPaths, _directoryPaths)) {
      return;
    }
    setState(() => _loadingSuggestions = true);
    try {
      await ref
          .read(peopleGroupingServiceProvider)
          .confirmNamedPersonSuggestions(
            profileId: ref.read(activeProfileIdProvider),
            personCollectionId: widget.collectionId,
            anchorIds: anchorIds,
            rootDirectoryIds: _rootDirectoryIds,
            directoryPaths: directoryPaths,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      _showMessage('Confirmed ${anchorIds.length} face matches.');
      await _loadNamedSuggestionsFirstPage();
    } catch (error) {
      _showError('Could not confirm selected matches: $error');
    } finally {
      if (mounted) {
        setState(() => _loadingSuggestions = false);
      }
    }
  }

  Future<void> _rejectNamedSuggestions() async {
    final anchorIds = List<String>.unmodifiable(_selectedSuggestionAnchors);
    final directoryPaths = List<String>.unmodifiable(_directoryPaths);
    if (anchorIds.isEmpty ||
        !await _lifecycleReady() ||
        !mounted ||
        !listEquals(directoryPaths, _directoryPaths)) {
      return;
    }
    final reject = await _confirm(
      title: 'Reject selected face matches?',
      message:
          'These current face revisions will be rejected only for “${_person?.name ?? 'this person'}”.',
      action: 'Reject selected',
    );
    if (!reject || !mounted || !listEquals(directoryPaths, _directoryPaths)) {
      return;
    }
    setState(() => _loadingSuggestions = true);
    try {
      await ref
          .read(peopleGroupingServiceProvider)
          .rejectNamedPersonSuggestions(
            profileId: ref.read(activeProfileIdProvider),
            personCollectionId: widget.collectionId,
            anchorIds: anchorIds,
            rootDirectoryIds: _rootDirectoryIds,
            directoryPaths: directoryPaths,
          );
      _showMessage('Rejected ${anchorIds.length} selected matches.');
      await _loadNamedSuggestionsFirstPage();
    } catch (error) {
      _showError('Could not reject selected matches: $error');
    } finally {
      if (mounted) {
        setState(() => _loadingSuggestions = false);
      }
    }
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    final profileId = ref.read(activeProfileIdProvider);
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _faces.clear();
      _selectedAnchorIds.clear();
      _pageStarts
        ..clear()
        ..add(null);
      _cursor = null;
      _hasMore = false;
    });
    try {
      final repository = ref.read(collectionsRepositoryProvider);
      final person = await repository.getCollection(
        profileId: profileId,
        collectionId: widget.collectionId,
      );
      if (!mounted || generation != _generation) {
        return;
      }
      if (person == null) {
        setState(() {
          _person = null;
          _loading = false;
        });
        return;
      }
      final selection = await ref
          .read(collectionAnalysisCoordinatorProvider)
          .getSelection(profileId: profileId);
      final roots = selection?.rootDirectoryIds ?? const <String>[];
      final page = await _loadFacePage(
        profileId: profileId,
        afterAnchorId: null,
        rootDirectoryIds: roots,
      );
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _person = person;
        _rootDirectoryIds = List<String>.unmodifiable(roots);
        _faces.addAll(page.faces);
        _cursor = page.cursor;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'Could not load person: $error');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<_FacePage> _loadFacePage({
    required String profileId,
    required String? afterAnchorId,
    required List<String> rootDirectoryIds,
  }) async {
    final assignments = await ref
        .read(peopleOrganizationRepositoryProvider)
        .pageFaceAssignments(
          profileId: profileId,
          personCollectionId: widget.collectionId,
          afterAnchorId: afterAnchorId,
          limit: _pageSize,
          directoryPaths: _directoryPaths,
        );
    final grouping = ref.read(peopleGroupingServiceProvider);
    final faces = <PeopleGroupSuggestionFace>[];
    for (final assignment in assignments) {
      final face = await grouping.getFaceDetails(
        profileId: profileId,
        anchorId: assignment.anchorId,
        rootDirectoryIds: rootDirectoryIds,
        directoryPaths: _directoryPaths,
      );
      if (face != null &&
          isPathInSubjectDirectoryFilter(face.path, _directoryPaths)) {
        faces.add(face);
      }
    }
    return _FacePage(
      faces: List<PeopleGroupSuggestionFace>.unmodifiable(faces),
      cursor: assignments.isEmpty ? afterAnchorId : assignments.last.anchorId,
      hasMore: assignments.length == _pageSize,
    );
  }

  Future<void> _loadNext() async {
    final cursor = _cursor;
    if (_loadingMore || !_hasMore || cursor == null) {
      return;
    }
    final starts = <String?>[..._pageStarts, cursor];
    await _loadPage(cursor, starts);
  }

  Future<void> _loadPrevious() async {
    if (_loadingMore || _pageStarts.length <= 1) {
      return;
    }
    final starts = List<String?>.of(_pageStarts)..removeLast();
    await _loadPage(starts.last, starts);
  }

  Future<void> _loadPage(String? afterAnchorId, List<String?> starts) async {
    final generation = ++_generation;
    setState(() => _loadingMore = true);
    try {
      final page = await _loadFacePage(
        profileId: ref.read(activeProfileIdProvider),
        afterAnchorId: afterAnchorId,
        rootDirectoryIds: _rootDirectoryIds,
      );
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _faces
          ..clear()
          ..addAll(page.faces);
        _pageStarts
          ..clear()
          ..addAll(starts);
        _cursor = page.cursor;
        _hasMore = page.hasMore;
        _selectedAnchorIds.clear();
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load face page: $error')),
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _splitSelected() async {
    final anchorIds = List<String>.unmodifiable(_selectedAnchorIds);
    final directoryPaths = List<String>.unmodifiable(_directoryPaths);
    if (anchorIds.isEmpty) {
      return;
    }
    final name = await _askName('Split selected faces into a new person');
    if (name == null ||
        !mounted ||
        !listEquals(directoryPaths, _directoryPaths) ||
        !await _lifecycleReady()) {
      return;
    }
    try {
      await ref
          .read(peopleGroupingServiceProvider)
          .splitPerson(
            profileId: ref.read(activeProfileIdProvider),
            sourceCollectionId: widget.collectionId,
            newName: name,
            anchorIds: anchorIds,
            rootDirectoryIds: _rootDirectoryIds,
            directoryPaths: directoryPaths,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
    } catch (error) {
      _showError('Could not split person: $error');
    }
  }

  Future<void> _moveSelectedToExistingPerson() async {
    final selected = _faces
        .where((face) => _selectedAnchorIds.contains(face.anchorId))
        .toList(growable: false);
    if (selected.isEmpty || _person == null) {
      return;
    }
    final directoryPaths = List<String>.unmodifiable(_directoryPaths);
    final target = await _choosePerson(
      title: 'Move selected faces to an existing person',
      excludeId: widget.collectionId,
    );
    if (target == null ||
        !mounted ||
        !listEquals(directoryPaths, _directoryPaths)) {
      return;
    }
    final proceed = await _confirm(
      title: 'Move faces to “${target.name}”?',
      message:
          'Only the ${selected.length} selected face assignments will move. Both named people and their other organization data stay separate.',
      action: 'Move selected faces',
    );
    if (!proceed ||
        !mounted ||
        !listEquals(directoryPaths, _directoryPaths) ||
        !await _lifecycleReady()) {
      return;
    }
    final grouping = ref.read(peopleGroupingServiceProvider);
    final profileId = ref.read(activeProfileIdProvider);
    final anchorIds = selected.map((face) => face.anchorId).toList();
    try {
      await grouping.moveFacesToPerson(
        profileId: profileId,
        sourcePersonCollectionId: widget.collectionId,
        targetPersonCollectionId: target.id,
        anchorIds: anchorIds,
        rootDirectoryIds: _rootDirectoryIds,
        directoryPaths: directoryPaths,
      );
      _finishSelectedFaceMove(target.name, anchorIds.length);
    } on StateError catch (error) {
      final detail = error.message.toLowerCase();
      if (!detail.contains('different')) {
        _showError('Could not move selected faces: $error');
        return;
      }
      final override = await _confirm(
        title: 'Override different-person correction?',
        message:
            'These people were explicitly marked as different. Move only the selected face assignments into “${target.name}” anyway?',
        action: 'Override and move faces',
      );
      if (!override ||
          !mounted ||
          !listEquals(directoryPaths, _directoryPaths) ||
          !await _lifecycleReady()) {
        return;
      }
      try {
        await grouping.moveFacesToPerson(
          profileId: profileId,
          sourcePersonCollectionId: widget.collectionId,
          targetPersonCollectionId: target.id,
          anchorIds: anchorIds,
          rootDirectoryIds: _rootDirectoryIds,
          directoryPaths: directoryPaths,
          overrideDifferentPersonConflict: true,
        );
        _finishSelectedFaceMove(target.name, anchorIds.length);
      } catch (overrideError) {
        _showError('Could not move selected faces: $overrideError');
      }
    } catch (error) {
      _showError('Could not move selected faces: $error');
    }
  }

  void _finishSelectedFaceMove(String targetName, int count) {
    _selectedAnchorIds.clear();
    ref.read(collectionsRevisionProvider.notifier).state++;
    _showMessage('Moved $count selected faces to “$targetName”.');
  }

  Future<void> _removeSelectedPhotos() async {
    final profileId = ref.read(activeProfileIdProvider);
    final collectionId = widget.collectionId;
    final directoryPaths = canonicalSubjectDirectoryPaths(_directoryPaths);
    final selected = List<PeopleGroupSuggestionFace>.unmodifiable(
      _faces.where((face) => _selectedAnchorIds.contains(face.anchorId)),
    );
    if (selected.isEmpty) {
      return;
    }
    final revisionsByAssetId = Map<String, String>.unmodifiable(
      <String, String>{
        for (final face in selected) face.assetId: face.revision,
      },
    );
    final remove = await _confirm(
      title: 'Remove selected photos from this person?',
      message:
          'This removes their face assignments only. The original files remain untouched.',
      action: 'Remove photos',
    );
    if (!remove ||
        !_isCurrentActionScope(
          profileId: profileId,
          collectionId: collectionId,
          directoryPaths: directoryPaths,
        ) ||
        !await _lifecycleReady(profileId: profileId) ||
        !_isCurrentActionScope(
          profileId: profileId,
          collectionId: collectionId,
          directoryPaths: directoryPaths,
        )) {
      return;
    }
    try {
      await ref
          .read(peopleOrganizationRepositoryProvider)
          .removePersonPhotos(
            profileId: profileId,
            collectionId: collectionId,
            revisionsByAssetId: revisionsByAssetId,
            directoryPaths: directoryPaths,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
    } catch (error) {
      _showError('Could not remove photos from person: $error');
    }
  }

  Future<void> _rejectSelectedFaces() async {
    final profileId = ref.read(activeProfileIdProvider);
    final collectionId = widget.collectionId;
    final directoryPaths = canonicalSubjectDirectoryPaths(_directoryPaths);
    final selected = List<PeopleGroupSuggestionFace>.unmodifiable(
      _faces.where((face) => _selectedAnchorIds.contains(face.anchorId)),
    );
    if (selected.isEmpty) {
      return;
    }
    final revisionsByAnchorId = Map<String, String>.unmodifiable(
      <String, String>{
        for (final face in selected) face.anchorId: face.revision,
      },
    );
    final reject = await _confirm(
      title: 'Correct this person assignment?',
      message:
          'The selected faces will no longer be assigned to this person for their current file revision.',
      action: 'Correct assignments',
    );
    if (!reject ||
        !_isCurrentActionScope(
          profileId: profileId,
          collectionId: collectionId,
          directoryPaths: directoryPaths,
        ) ||
        !await _lifecycleReady(profileId: profileId) ||
        !_isCurrentActionScope(
          profileId: profileId,
          collectionId: collectionId,
          directoryPaths: directoryPaths,
        )) {
      return;
    }
    try {
      await ref
          .read(peopleOrganizationRepositoryProvider)
          .rejectFaces(
            profileId: profileId,
            collectionId: collectionId,
            revisionsByAnchorId: revisionsByAnchorId,
            directoryPaths: directoryPaths,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
    } catch (error) {
      _showError('Could not correct face assignments: $error');
    }
  }

  bool _isCurrentActionScope({
    required String profileId,
    required String collectionId,
    required List<String> directoryPaths,
  }) =>
      mounted &&
      ref.read(activeProfileIdProvider) == profileId &&
      widget.collectionId == collectionId &&
      listEquals(
        directoryPaths,
        canonicalSubjectDirectoryPaths(_directoryPaths),
      );

  Future<void> _setCover(PeopleGroupSuggestionFace face) async {
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .setCoverAsset(
            profileId: ref.read(activeProfileIdProvider),
            collectionId: widget.collectionId,
            assetId: face.assetId,
            faceAnchorId: face.anchorId,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      _showMessage('Person cover updated.');
    } catch (error) {
      _showError('Could not update person cover: $error');
    }
  }

  Future<void> _renamePerson(CollectionEntity person) async {
    final name = await _askName('Rename person', initialValue: person.name);
    if (name == null || !mounted) {
      return;
    }
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .renameCollection(
            profileId: ref.read(activeProfileIdProvider),
            collectionId: widget.collectionId,
            name: name,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
    } catch (error) {
      _showError('Could not rename person: $error');
    }
  }

  Future<void> _markDifferent(CollectionEntity person) async {
    final target = await _choosePerson(
      title: 'Mark as a different person',
      excludeId: person.id,
    );
    if (target == null || !mounted || !await _lifecycleReady()) {
      return;
    }
    try {
      await ref
          .read(peopleOrganizationRepositoryProvider)
          .markDifferentPeople(
            profileId: ref.read(activeProfileIdProvider),
            firstCollectionId: person.id,
            secondCollectionId: target.id,
          );
      _showMessage(
        'People marked as different. Future merge requires confirmation.',
      );
    } catch (error) {
      _showError('Could not save the different-person correction: $error');
    }
  }

  Future<void> _mergeInto(CollectionEntity person) async {
    final target = await _choosePerson(
      title: 'Merge this person into…',
      excludeId: person.id,
    );
    if (target == null || !mounted || !await _lifecycleReady()) {
      return;
    }
    final repository = ref.read(peopleOrganizationRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    try {
      await repository.mergePeople(
        profileId: profileId,
        sourceCollectionId: person.id,
        targetCollectionId: target.id,
        overrideDifferentPersonConflicts: false,
      );
      _finishMerge(target.name);
    } on StateError catch (error) {
      if (!error.message.contains('marked as different')) {
        _showError('Could not merge people: $error');
        return;
      }
      final override = await _confirm(
        title: 'Override different-person correction?',
        message:
            'These people were explicitly marked as different. Merge them into “${target.name}” anyway?',
        action: 'Override and merge',
      );
      if (!override || !mounted || !await _lifecycleReady()) {
        return;
      }
      try {
        await repository.mergePeople(
          profileId: profileId,
          sourceCollectionId: person.id,
          targetCollectionId: target.id,
          overrideDifferentPersonConflicts: true,
        );
        _finishMerge(target.name);
      } catch (overrideError) {
        _showError('Could not merge people: $overrideError');
      }
    } catch (error) {
      _showError('Could not merge people: $error');
    }
  }

  void _finishMerge(String targetName) {
    ref.read(collectionsRevisionProvider.notifier).state++;
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Merged into “$targetName”.')));
      Navigator.of(context).pop();
    }
  }

  Future<CollectionEntity?> _choosePerson({
    required String title,
    required String excludeId,
  }) async {
    final page = await ref
        .read(collectionsRepositoryProvider)
        .pageCollections(
          profileId: ref.read(activeProfileIdProvider),
          kind: CollectionKind.person,
          limit: 100,
        );
    if (!mounted) {
      return null;
    }
    final candidates = page.collections
        .map((summary) => summary.collection)
        .where((collection) => collection.id != excludeId)
        .toList(growable: false);
    if (candidates.isEmpty) {
      _showMessage('Create another named person first.');
      return null;
    }
    return showDialog<CollectionEntity>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(title),
        children: <Widget>[
          for (final candidate in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(candidate),
              child: Text(
                candidate.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (page.hasMore)
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                'Only the first 100 people are available in this picker.',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _deletePerson(CollectionEntity person) async {
    final remove = await _confirm(
      title: 'Delete “${person.name}” organization?',
      message:
          'This deletes only this person and their face assignments. Original photos remain untouched.',
      action: 'Delete person',
    );
    if (!remove || !mounted) {
      return;
    }
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .deleteCollection(
            profileId: ref.read(activeProfileIdProvider),
            collectionId: person.id,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      _showError('Could not delete person organization: $error');
    }
  }

  Future<String?> _askName(String title, {String initialValue = ''}) async {
    return showDialog<String>(
      context: context,
      builder: (_) =>
          _PersonNameDialog(title: title, initialValue: initialValue),
    );
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<bool> _lifecycleReady({String? profileId}) async {
    final expectedProfileId = profileId ?? ref.read(activeProfileIdProvider);
    if (!mounted || ref.read(activeProfileIdProvider) != expectedProfileId) {
      return false;
    }
    try {
      final state = await ref.read(collectionLifecycleStatusProvider.future);
      if (!mounted || ref.read(activeProfileIdProvider) != expectedProfileId) {
        return false;
      }
      if (state.profileId == expectedProfileId && state.ready) {
        return true;
      }
      _showMessage(
        state.issues.isEmpty
            ? 'Wait for collection recovery before applying this change.'
            : state.issues.join(' · '),
      );
      return false;
    } catch (error) {
      _showMessage('Collection recovery status is unavailable: $error');
      return false;
    }
  }

  void _showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _showError(String message) => _showMessage(message);
}

class _FacePage {
  const _FacePage({
    required this.faces,
    required this.cursor,
    required this.hasMore,
  });

  final List<PeopleGroupSuggestionFace> faces;
  final String? cursor;
  final bool hasMore;
}

class _PersonReviewSectionHeader extends StatelessWidget {
  const _PersonReviewSectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
    child: Text(title, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _NamedPersonSuggestionTile extends StatelessWidget {
  const _NamedPersonSuggestionTile({
    required this.profileId,
    required this.rootDirectoryIds,
    required this.suggestion,
    required this.selected,
    required this.onChanged,
  });

  final String profileId;
  final List<String> rootDirectoryIds;
  final PeopleNamedPersonSuggestion suggestion;
  final bool selected;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    final confidence =
        suggestion.confidence == PeopleNamedSuggestionConfidence.strong
        ? 'Strong'
        : 'Possible';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: CheckboxListTile(
        key: ValueKey<String>(
          'named-match-${suggestion.face.anchorId}-${suggestion.personCollectionId}',
        ),
        value: selected,
        onChanged: onChanged,
        controlAffinity: ListTileControlAffinity.leading,
        title: PeopleFacePreview(
          profileId: profileId,
          rootDirectoryIds: rootDirectoryIds,
          face: suggestion.face,
          showPath: true,
        ),
        subtitle: Text(
          '$confidence · ${(suggestion.similarity * 100).round()}% similarity · ${(suggestion.margin * 100).round()}% margin',
        ),
        contentPadding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      ),
    );
  }
}

class _PersonNameDialog extends StatefulWidget {
  const _PersonNameDialog({required this.title, required this.initialValue});

  final String title;
  final String initialValue;

  @override
  State<_PersonNameDialog> createState() => _PersonNameDialogState();
}

class _PersonNameDialogState extends State<_PersonNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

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
      decoration: const InputDecoration(labelText: 'Name'),
      onSubmitted: (_) => _submit(),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}
