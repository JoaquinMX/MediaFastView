import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_generation.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_mode.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

typedef _CandidateMediaQuery = ({
  String profileId,
  String path,
  String mediaId,
  String revision,
});

final _subjectCandidateMediaProvider = FutureProvider.autoDispose
    .family<MediaEntity?, _CandidateMediaQuery>((ref, query) async {
      final catalog = ref.watch(libraryMediaCatalogProvider);
      final visible = await catalog.resolvePaths(
        profileId: query.profileId,
        paths: <String>[query.path],
      );
      final current = visible[query.path];
      if (current == null ||
          current.mediaId != query.mediaId ||
          current.revision != query.revision) {
        return null;
      }
      return MediaEntity(
        id: current.mediaId,
        path: current.path,
        name: current.name,
        type: current.type,
        size: current.size,
        lastModified: current.lastModified,
        directoryId: current.directoryId,
        tagIds: current.tagIds,
        bookmarkData: current.bookmarkData,
      );
    });

/// Bounded, revision-checked review for candidates of one saved subject rule.
class SubjectCollectionReviewPanel extends ConsumerStatefulWidget {
  const SubjectCollectionReviewPanel({
    super.key,
    required this.profileId,
    required this.collection,
  });

  final String profileId;
  final CollectionEntity collection;

  @override
  ConsumerState<SubjectCollectionReviewPanel> createState() =>
      _SubjectCollectionReviewPanelState();
}

class _SubjectCollectionReviewPanelState
    extends ConsumerState<SubjectCollectionReviewPanel> {
  static const int _pageSize = 50;

  final List<String?> _pageStarts = <String?>[null];
  final Map<String, SubjectCollectionCandidate> _selected =
      <String, SubjectCollectionCandidate>{};
  SubjectCollectionCandidatePage? _page;
  List<String> _rootDirectoryIds = const <String>[];
  String? _error;
  String? _cursor;
  int? _observedGeneration;
  bool _hasNewCandidates = false;
  bool _hasMore = false;
  bool _loading = true;
  bool _acting = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadFirstPage);
  }

  @override
  Widget build(BuildContext context) {
    final generation = ref.watch(
      subjectSuggestionGenerationProvider(widget.profileId),
    );
    final nextGeneration = generation.valueOrNull;
    if (_observedGeneration == null && nextGeneration != null) {
      _observedGeneration = nextGeneration;
    }
    ref.listen<AsyncValue<int>>(
      subjectSuggestionGenerationProvider(widget.profileId),
      (previous, next) {
        final value = next.valueOrNull;
        if (value == null) {
          return;
        }
        final observed = _observedGeneration;
        if (observed == null) {
          _observedGeneration = value;
        } else if (observed != value) {
          setState(() => _hasNewCandidates = true);
        }
      },
    );

    final rule = widget.collection.subjectRule;
    if (rule == null) {
      return const Center(
        child: Text('This collection has no saved subject rule.'),
      );
    }
    final candidates = _page?.items ?? const <SubjectCollectionCandidate>[];
    final strong = candidates
        .where(
          (candidate) => candidate.strength == SubjectCandidateStrength.strong,
        )
        .toList(growable: false);
    final possible = candidates
        .where(
          (candidate) =>
              candidate.strength == SubjectCandidateStrength.possible,
        )
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Review current “${rule.visionLabel}” matches. Strong and possible evidence is separated; nothing is added automatically.',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (rule.directoryPaths.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'This review is limited to '
                    '${rule.directoryPaths.join(' · ')} and their subfolders.',
                    key: const Key('subject-review-directory-scope'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
                    key: const Key('subject-new-candidates'),
                    onPressed: _hasNewCandidates && !_loading
                        ? _refreshNewCandidates
                        : null,
                    icon: const Icon(Icons.fiber_new_outlined),
                    label: const Text('New candidates · Refresh'),
                  ),
                  TextButton.icon(
                    key: const Key('subject-review-previous'),
                    onPressed: _pageStarts.length > 1 && !_loading
                        ? _loadPreviousPage
                        : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Previous'),
                  ),
                  Text('Page ${_pageStarts.length}'),
                  TextButton.icon(
                    key: const Key('subject-review-next'),
                    onPressed: _hasMore && !_loading ? _loadNextPage : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Next'),
                  ),
                ],
              ),
              if (_selected.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Chip(label: Text('${_selected.length} selected')),
                    FilledButton.icon(
                      key: const Key('subject-confirm-selected'),
                      onPressed: _acting ? null : _confirmSelected,
                      icon: const Icon(Icons.check),
                      label: const Text('Add selected'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('subject-reject-selected'),
                      onPressed: _acting ? null : _rejectSelected,
                      icon: const Icon(Icons.not_interested_outlined),
                      label: const Text('Reject selected'),
                    ),
                  ],
                ),
              if (_loading) const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
        Expanded(
          child: candidates.isEmpty && !_loading
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _page?.hasMore == true
                          ? 'No candidates on this page. Continue to the next page.'
                          : 'No current profile-visible candidates need review.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  key: ValueKey<String>(
                    'subject-candidate-page-${_pageStarts.length}',
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  itemCount: candidates.isEmpty
                      ? 0
                      : candidates.length +
                            (strong.isEmpty ? 0 : 1) +
                            (possible.isEmpty ? 0 : 1),
                  itemBuilder: (context, index) {
                    if (strong.isNotEmpty && index == 0) {
                      return const _ReviewSectionHeader(
                        title: 'Strong matches',
                      );
                    }
                    final strongOffset = strong.isEmpty ? 0 : 1;
                    if (index < strongOffset + strong.length) {
                      final candidate = strong[index - strongOffset];
                      return _SubjectCandidateTile(
                        key: ValueKey<String>('subject-${candidate.assetId}'),
                        profileId: widget.profileId,
                        candidate: candidate,
                        selected: _selected.containsKey(candidate.assetId),
                        onChanged: (selected) => _toggle(candidate, selected),
                      );
                    }
                    final possibleHeaderIndex = strongOffset + strong.length;
                    if (possible.isNotEmpty && index == possibleHeaderIndex) {
                      return const _ReviewSectionHeader(
                        title: 'Possible matches · verify carefully',
                      );
                    }
                    final possibleOffset =
                        possibleHeaderIndex + (possible.isEmpty ? 0 : 1);
                    final candidate = possible[index - possibleOffset];
                    return _SubjectCandidateTile(
                      key: ValueKey<String>('subject-${candidate.assetId}'),
                      profileId: widget.profileId,
                      candidate: candidate,
                      selected: _selected.containsKey(candidate.assetId),
                      onChanged: (selected) => _toggle(candidate, selected),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _toggle(SubjectCollectionCandidate candidate, bool? selected) {
    setState(() {
      if (selected == true) {
        _selected[candidate.assetId] = candidate;
      } else {
        _selected.remove(candidate.assetId);
      }
    });
  }

  Future<void> _loadFirstPage() async {
    try {
      final selection = await ref
          .read(collectionAnalysisCoordinatorProvider)
          .getSelection(profileId: widget.profileId);
      _rootDirectoryIds = List<String>.unmodifiable(
        selection?.rootDirectoryIds ?? const <String>[],
      );
      await _loadPage(afterAssetId: null, starts: const <String?>[null]);
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load subject review: $error';
        });
      }
    }
  }

  Future<void> _loadNextPage() async {
    final cursor = _cursor;
    if (_loading || !_hasMore || cursor == null) {
      return;
    }
    await _loadPage(
      afterAssetId: cursor,
      starts: <String?>[..._pageStarts, cursor],
    );
  }

  Future<void> _loadPreviousPage() async {
    if (_loading || _pageStarts.length <= 1) {
      return;
    }
    final starts = List<String?>.of(_pageStarts)..removeLast();
    await _loadPage(afterAssetId: starts.last, starts: starts);
  }

  Future<void> _refreshNewCandidates() async {
    final latest = ref
        .read(subjectSuggestionGenerationProvider(widget.profileId))
        .valueOrNull;
    setState(() {
      _hasNewCandidates = false;
      _observedGeneration = latest ?? _observedGeneration;
      _selected.clear();
    });
    await _loadPage(afterAssetId: null, starts: const <String?>[null]);
  }

  Future<void> _loadPage({
    required String? afterAssetId,
    required List<String?> starts,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(subjectSuggestionEngineProvider)
          .pageCollectionCandidates(
            profileId: widget.profileId,
            collectionId: widget.collection.id,
            recipe: similarMediaVisionRecipe,
            rootDirectoryIds: _rootDirectoryIds,
            afterAssetId: afterAssetId,
            limit: _pageSize,
          );
      if (!mounted) {
        return;
      }
      setState(() {
        _page = page;
        _pageStarts
          ..clear()
          ..addAll(starts);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _selected.clear();
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not load candidate page: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _confirmSelected() async {
    final candidates = List<SubjectCollectionCandidate>.unmodifiable(
      _selected.values,
    );
    if (candidates.isEmpty || !await _lifecycleReady() || !mounted) {
      return;
    }
    setState(() => _acting = true);
    try {
      await ref
          .read(subjectSuggestionEngineProvider)
          .confirmSelectedCandidates(
            profileId: widget.profileId,
            collectionId: widget.collection.id,
            recipe: similarMediaVisionRecipe,
            rootDirectoryIds: _rootDirectoryIds,
            candidates: candidates,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      _showMessage('Added ${candidates.length} selected files.');
      await _loadPage(afterAssetId: null, starts: const <String?>[null]);
    } catch (error) {
      _showError('Could not add selected files: $error');
    } finally {
      if (mounted) {
        setState(() => _acting = false);
      }
    }
  }

  Future<void> _rejectSelected() async {
    final candidates = List<SubjectCollectionCandidate>.unmodifiable(
      _selected.values,
    );
    if (candidates.isEmpty || !await _lifecycleReady() || !mounted) {
      return;
    }
    final reject = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject selected subject matches?'),
        content: const Text(
          'These file revisions will be excluded from this subject collection. Other collections and original files are unchanged.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reject selected'),
          ),
        ],
      ),
    );
    if (reject != true || !mounted) {
      return;
    }
    setState(() => _acting = true);
    try {
      await ref
          .read(subjectSuggestionEngineProvider)
          .rejectSelectedCandidates(
            profileId: widget.profileId,
            collectionId: widget.collection.id,
            recipe: similarMediaVisionRecipe,
            rootDirectoryIds: _rootDirectoryIds,
            candidates: candidates,
          );
      _showMessage('Rejected ${candidates.length} selected matches.');
      await _loadPage(afterAssetId: null, starts: const <String?>[null]);
    } catch (error) {
      _showError('Could not reject selected matches: $error');
    } finally {
      if (mounted) {
        setState(() => _acting = false);
      }
    }
  }

  Future<bool> _lifecycleReady() async {
    try {
      final state = await ref.read(collectionLifecycleStatusProvider.future);
      if (state.profileId == widget.profileId && state.ready) {
        return true;
      }
      _showError(
        state.issues.isEmpty
            ? 'Wait for collection recovery before applying this change.'
            : state.issues.join(' · '),
      );
    } catch (error) {
      _showError('Collection recovery status is unavailable: $error');
    }
    return false;
  }

  void _showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

class _ReviewSectionHeader extends StatelessWidget {
  const _ReviewSectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
    child: Text(title, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _SubjectCandidateTile extends ConsumerWidget {
  const _SubjectCandidateTile({
    super.key,
    required this.profileId,
    required this.candidate,
    required this.selected,
    required this.onChanged,
  });

  final String profileId;
  final SubjectCollectionCandidate candidate;
  final bool selected;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(
      _subjectCandidateMediaProvider((
        profileId: profileId,
        path: candidate.path,
        mediaId: candidate.mediaId,
        revision: candidate.revision,
      )),
    );
    final confidence = '${(candidate.confidence * 100).round()}%';
    final time = candidate.bestVideoTimestampMs;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: CheckboxListTile(
        value: selected,
        onChanged: media.valueOrNull == null ? null : onChanged,
        controlAffinity: ListTileControlAffinity.leading,
        title: Row(
          children: <Widget>[
            SizedBox(
              width: 72,
              height: 64,
              child: media.valueOrNull == null
                  ? const ColoredBox(
                      color: Color(0xFFE7E7E7),
                      child: Icon(Icons.image_not_supported_outlined),
                    )
                  : MediaThumbnail(
                      media: media.valueOrNull!,
                      bookmarkData: media.valueOrNull!.bookmarkData,
                      placeholderBuilder: (_) =>
                          const _CandidateImageFallback(),
                      errorBuilder: (_) => const _CandidateImageFallback(),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    candidate.path,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${candidate.visionLabel} · $confidence${time == null ? '' : ' · ${_formatTimestamp(time)}'}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  if (media.valueOrNull == null && !media.isLoading)
                    Text(
                      'No longer visible at this revision',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTimestamp(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    final minutes = seconds ~/ 60;
    return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}

class _CandidateImageFallback extends StatelessWidget {
  const _CandidateImageFallback();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFFE7E7E7),
    child: Center(child: Icon(Icons.image_not_supported_outlined)),
  );
}
