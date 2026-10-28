import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/application/subject_suggestion_preview_viewer_source.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/presentation/providers/subject_suggestion_preview_providers.dart';
import 'package:media_fast_view/features/collections/presentation/subject_suggestion_preview_media.dart';
import 'package:media_fast_view/features/full_screen/presentation/screens/full_screen_viewer_screen.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_preview.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/directory_thumbnail.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

/// Browses current matches for one unsaved subject suggestion.
class SubjectSuggestionPreviewScreen extends ConsumerStatefulWidget {
  SubjectSuggestionPreviewScreen({
    super.key,
    required this.profileId,
    required this.visionLabel,
    required this.recipe,
    required this.rootScopeKey,
    required List<String> directoryPaths,
    required this.onCreateRequested,
  }) : directoryPaths = canonicalSubjectDirectoryPaths(directoryPaths);

  final String profileId;
  final String visionLabel;
  final String recipe;
  final String rootScopeKey;
  final List<String> directoryPaths;
  final Future<CollectionEntity?> Function(BuildContext context)
  onCreateRequested;

  @override
  ConsumerState<SubjectSuggestionPreviewScreen> createState() =>
      _SubjectSuggestionPreviewScreenState();
}

class _SubjectSuggestionPreviewScreenState
    extends ConsumerState<SubjectSuggestionPreviewScreen> {
  static const int _gridPageSize = 50;

  final List<String?> _pageCursors = <String?>[null];
  int _pageIndex = 0;
  bool _creating = false;

  SubjectSuggestionCandidatePageRequest _request({
    required int limit,
    String? afterAssetId,
  }) => SubjectSuggestionCandidatePageRequest(
    profileId: widget.profileId,
    visionLabel: widget.visionLabel,
    recipe: widget.recipe,
    rootScopeKey: widget.rootScopeKey,
    directoryPaths: widget.directoryPaths,
    afterAssetId: afterAssetId,
    limit: limit,
  );

  SubjectSuggestionCandidatePageRequest get _gridRequest =>
      _request(limit: _gridPageSize, afterAssetId: _pageCursors[_pageIndex]);

  @override
  Widget build(BuildContext context) {
    final activeProfileId = ref.watch(activeProfileIdProvider);
    if (activeProfileId != widget.profileId) {
      return Scaffold(
        appBar: AppBar(title: const Text('Suggestion preview')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'The active profile changed. This preview is closed to protect its files.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Close preview'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final collagePage = ref.watch(
      subjectSuggestionCandidatePageProvider(_request(limit: 4)),
    );
    final gridPage = ref.watch(
      subjectSuggestionCandidatePageProvider(_gridRequest),
    );
    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.visionLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: CustomScrollView(
          key: const Key('subject-suggestion-preview-scroll-view'),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.visionLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Review current matches before creating this collection.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (widget.directoryPaths.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        'Limited to ${widget.directoryPaths.join(' · ')} and '
                        'their subfolders. This scope is saved with the '
                        'collection; matches still need your confirmation.',
                        key: const Key('subject-preview-directory-scope'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 180,
                      width: double.infinity,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: collagePage.when(
                          data: (page) {
                            final previews = subjectCandidatePreviews(
                              page.items,
                            );
                            if (previews.isEmpty) {
                              return _previewPlaceholder(context);
                            }
                            return DirectoryPreviewCollage(
                              previews: previews,
                              fit: BoxFit.cover,
                            );
                          },
                          loading: () =>
                              _previewPlaceholder(context, loading: true),
                          error: (_, __) =>
                              _previewPlaceholder(context, error: true),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Current matches',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        Text('Page ${_pageIndex + 1}'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ..._buildCandidateGrid(context, gridPage),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                child: _buildPagination(gridPage),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            key: const Key('subject-suggestion-create-collection'),
            onPressed: _creating ? null : _requestCreate,
            icon: const Icon(Icons.create_new_folder_outlined),
            label: const Text('Create collection'),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildCandidateGrid(
    BuildContext context,
    AsyncValue<SubjectCollectionCandidatePage> page,
  ) {
    return page.when(
      loading: () => <Widget>[
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
      error: (_, __) => <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(Icons.error_outline),
                  const SizedBox(height: 8),
                  const Text('Could not load this page of current matches.'),
                  TextButton(
                    onPressed: () => ref.invalidate(
                      subjectSuggestionCandidatePageProvider(_gridRequest),
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
      data: (value) {
        final candidates = _uniquePageItems(value.items);
        if (candidates.isEmpty) {
          final message = value.hasMore
              ? 'No current matches on this page. More indexed results are being checked.'
              : 'No current matches for this suggestion.';
          return <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(message, textAlign: TextAlign.center),
                      if (value.hasMore &&
                          value.nextCursor != null) ...<Widget>[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const Key(
                            'subject-suggestion-preview-empty-next-page',
                          ),
                          onPressed: _showNextPage,
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Continue searching'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ];
        }
        return <Widget>[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid.builder(
              key: ValueKey<String>(
                'subject-suggestion-preview-grid-page-$_pageIndex',
              ),
              itemCount: candidates.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisExtent: 218,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemBuilder: (context, index) => _CandidateTile(
                candidate: candidates[index],
                onTap: () => _openViewer(candidates, candidates[index]),
              ),
            ),
          ),
        ];
      },
    );
  }

  Widget _buildPagination(AsyncValue<SubjectCollectionCandidatePage> page) {
    final currentPage = page.valueOrNull;
    final canGoBack = _pageIndex > 0;
    final canGoForward =
        _pageIndex < _pageCursors.length - 1 || (currentPage?.hasMore ?? false);
    if (!canGoBack && !canGoForward) {
      return const SizedBox.shrink();
    }
    final isLoading = page.isLoading;
    final canFetchNext =
        _pageIndex < _pageCursors.length - 1 ||
        (currentPage?.hasMore == true && currentPage?.nextCursor != null);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: <Widget>[
        OutlinedButton.icon(
          key: const Key('subject-suggestion-preview-previous-page'),
          onPressed: canGoBack && !isLoading ? _showPreviousPage : null,
          icon: const Icon(Icons.chevron_left),
          label: const Text('Previous'),
        ),
        OutlinedButton.icon(
          key: const Key('subject-suggestion-preview-next-page'),
          onPressed: canGoForward && canFetchNext && !isLoading
              ? _showNextPage
              : null,
          icon: const Icon(Icons.chevron_right),
          label: Text(
            isLoading && _pageIndex > 0 ? 'Loading…' : 'Next results',
          ),
        ),
      ],
    );
  }

  List<SubjectCollectionCandidate> _uniquePageItems(
    Iterable<SubjectCollectionCandidate> candidates,
  ) {
    final values = <SubjectCollectionCandidate>[];
    final assetIds = <String>{};
    final mediaIds = <String>{};
    for (final candidate in candidates) {
      if (assetIds.contains(candidate.assetId) ||
          mediaIds.contains(candidate.mediaId)) {
        continue;
      }
      assetIds.add(candidate.assetId);
      mediaIds.add(candidate.mediaId);
      values.add(candidate);
    }
    return List<SubjectCollectionCandidate>.unmodifiable(values);
  }

  void _showPreviousPage() {
    if (_pageIndex == 0) {
      return;
    }
    setState(() => _pageIndex--);
  }

  void _showNextPage() {
    if (_pageIndex < _pageCursors.length - 1) {
      setState(() => _pageIndex++);
      return;
    }
    final nextCursor = ref
        .read(subjectSuggestionCandidatePageProvider(_gridRequest))
        .valueOrNull
        ?.nextCursor;
    if (nextCursor == null) {
      return;
    }
    setState(() {
      _pageCursors.add(nextCursor);
      _pageIndex++;
    });
  }

  Future<void> _openViewer(
    List<SubjectCollectionCandidate> pageCandidates,
    SubjectCollectionCandidate candidate,
  ) async {
    if (!mounted || ref.read(activeProfileIdProvider) != widget.profileId) {
      return;
    }
    final source = SubjectSuggestionPreviewViewerSource(
      profileId: widget.profileId,
      candidates: pageCandidates,
      catalog: ref.read(libraryMediaCatalogProvider),
      activeProfileId: () => ref.read(activeProfileIdProvider),
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _ProfileAwareSuggestionViewer(
          profileId: widget.profileId,
          source: source,
          assetId: candidate.assetId,
        ),
      ),
    );
  }

  Future<void> _requestCreate() async {
    if (_creating || ref.read(activeProfileIdProvider) != widget.profileId) {
      return;
    }
    setState(() => _creating = true);
    try {
      final collection = await widget.onCreateRequested(context);
      if (collection != null && mounted) {
        Navigator.of(context).pop(collection);
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      unawaited(Navigator.of(context).maybePop());
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      unawaited(_requestCreate());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _previewPlaceholder(
    BuildContext context, {
    bool loading = false,
    bool error = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: loading
            ? const CircularProgressIndicator()
            : Icon(
                error ? Icons.broken_image_outlined : Icons.photo_outlined,
                size: 36,
                color: colorScheme.onSurfaceVariant,
              ),
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({required this.candidate, required this.onTap});

  final SubjectCollectionCandidate candidate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final preview = DirectoryCustomPreview(
      media: subjectCandidateMedia(candidate),
      bookmarkData: candidate.bookmarkData,
    );
    final videoTimestamp = candidate.type == MediaType.video
        ? candidate.bestVideoTimestampMs
        : null;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>(
          'subject-suggestion-candidate-${candidate.assetId}',
        ),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: DirectoryPreviewTile(
                preview: preview,
                fit: BoxFit.cover,
                placeholderBuilder: (_) => ColoredBox(
                  color: colorScheme.surfaceContainerHighest,
                  child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                errorBuilder: (_) => ColoredBox(
                  color: colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    candidate.path.split('/').last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    videoTimestamp == null
                        ? '${candidate.strength.name} match'
                        : 'Video · ${formatSubjectEvidenceTimestamp(videoTimestamp)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileAwareSuggestionViewer extends ConsumerWidget {
  const _ProfileAwareSuggestionViewer({
    required this.profileId,
    required this.source,
    required this.assetId,
  });

  final String profileId;
  final SubjectSuggestionPreviewViewerSource source;
  final String assetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(activeProfileIdProvider) != profileId) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Profile changed. Close suggestion viewer.'),
          ),
        ),
      );
    }
    return FullScreenViewerScreen.collection(source: source, assetId: assetId);
  }
}
