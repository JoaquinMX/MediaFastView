import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:media_fast_view/features/collections/presentation/save_to_collection.dart';

import '../../../../shared/providers/duplicate_providers.dart';
import '../../../../shared/providers/similar_media_providers.dart';
import '../../../../shared/widgets/reveal_media_action.dart';
import '../../../duplicates/domain/entities/image_lookup_source.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../domain/entities/similar_media_history_snapshot.dart';
import '../../domain/entities/similar_media_issue.dart';
import '../../domain/entities/similar_media_match.dart';
import '../../domain/entities/similar_media_mode.dart';
import '../../domain/entities/similar_media_source.dart';
import '../view_models/similar_media_view_model.dart';
import '../widgets/similar_media_compare_dialog.dart';
import '../widgets/similar_media_filter_bar.dart';
import '../widgets/similar_media_issue_report.dart';
import '../widgets/similar_media_mode_bar.dart';
import '../widgets/similar_media_result_card.dart';
import '../widgets/similar_media_source_header.dart';

/// Search for Similar Media with route-independent state from the shared VM.
class SimilarMediaScreen extends ConsumerStatefulWidget {
  const SimilarMediaScreen({super.key, this.initialSource});

  final SimilarMediaSource? initialSource;

  @override
  ConsumerState<SimilarMediaScreen> createState() => _SimilarMediaScreenState();
}

class _SimilarMediaScreenState extends ConsumerState<SimilarMediaScreen> {
  bool _isDragging = false;
  bool _didStartInitialSource = false;
  final Set<String> _collectionSelection = <String>{};
  String? _selectionQueryKey;

  SimilarMediaViewModel get _viewModel =>
      ref.read(similarMediaViewModelProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _didStartInitialSource) {
        return;
      }
      _didStartInitialSource = true;
      final source = widget.initialSource;
      if (source != null) {
        unawaited(_viewModel.start(source));
      }
    });
  }

  Future<void> _chooseSource() async {
    try {
      await _viewModel.pick();
    } catch (error) {
      if (mounted) {
        _showMessage('Could not choose media: $error');
      }
    }
  }

  Future<void> _handleDrop(DropDoneDetails details) async {
    setState(() => _isDragging = false);
    final paths = details.files
        .map((file) => file.path)
        .toList(growable: false);
    if (paths.length != 1) {
      _showMessage('Drop exactly one image or video.');
      return;
    }
    try {
      final picker = ref.read(mediaLookupFilePickerProvider);
      final sources = await picker.sourcesFromPaths(paths);
      if (!mounted || sources.isEmpty) {
        _showMessage('The dropped file is not a supported image or video.');
        return;
      }
      await _viewModel.pick(SimilarMediaSource(media: sources.single));
    } catch (error) {
      if (mounted) {
        _showMessage('Could not use dropped media: $error');
      }
    }
  }

  Future<void> _selectMode(SimilarMediaMode mode) async {
    await _viewModel.selectMode(mode);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showHistory() async {
    await _viewModel.history();
    if (!mounted) {
      return;
    }
    final selected = await showDialog<SimilarMediaHistorySnapshot>(
      context: context,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final state = ref.watch(similarMediaViewModelProvider);
          return AlertDialog(
            title: const Text('Similarity history'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: state.isHistoryLoading
                  ? const Center(child: CircularProgressIndicator())
                  : state.history.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('No completed or interrupted searches yet.'),
                          SizedBox(height: 8),
                          Text(
                            'Interrupted searches are saved automatically when history is enabled.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: state.history.length,
                      itemBuilder: (context, index) {
                        final snapshot = state.history[index];
                        final completion = snapshot.isComplete
                            ? 'Complete'
                            : 'Partial';
                        return ListTile(
                          title: Text(snapshot.query.source.media.name),
                          subtitle: Text(
                            '${snapshot.query.mode.label} · $completion · '
                            '${snapshot.processed}/${snapshot.total} checked · '
                            '${snapshot.matches.length} results · '
                            '${_formatDate(snapshot.createdAt)}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.pop(context, snapshot),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted) {
      return;
    }
    if (selected != null) {
      await _viewModel.openHistory(selected);
    } else {
      await _viewModel.closeHistory();
    }
  }

  Future<void> _showIssue(SimilarMediaIssue issue) async {
    final path = issue.mediaPath;
    final diagnostic = _diagnosticText(issue);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Preparation diagnostic'),
        content: SingleChildScrollView(child: SelectableText(diagnostic)),
        actions: [
          if (path != null)
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: path));
                if (context.mounted) {
                  Navigator.pop(context);
                }
                _showMessage('Path copied');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy path'),
            ),
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: diagnostic));
              if (context.mounted) {
                Navigator.pop(context);
              }
              _showMessage('Diagnostics copied');
            },
            icon: const Icon(Icons.content_copy),
            label: const Text('Copy diagnostics'),
          ),
          if (path != null)
            TextButton.icon(
              onPressed: () async {
                try {
                  await revealMediaInLibrary(
                    context,
                    MediaEntity(
                      id: issue.mediaId ?? path,
                      path: path,
                      name: p.basename(path),
                      type: MediaType.image,
                      size: 0,
                      lastModified:
                          issue.createdAt ??
                          DateTime.fromMillisecondsSinceEpoch(0),
                      tagIds: const <String>[],
                      directoryId: p.dirname(path),
                    ),
                  );
                  if (context.mounted) {
                    Navigator.pop(context);
                  }
                } catch (error) {
                  if (context.mounted) {
                    _showMessage('Could not open the media directory: $error');
                  }
                }
              },
              icon: const Icon(Icons.folder_open),
              label: const Text('Go to directory'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _diagnosticText(SimilarMediaIssue issue) {
    return <String>[
      issue.message,
      if (issue.mediaPath != null) 'Path: ${issue.mediaPath}',
      if (issue.stage != null) 'Stage: ${issue.stage}',
      if (issue.nativeErrorDomain != null)
        'Native error domain: ${issue.nativeErrorDomain}',
      if (issue.nativeErrorCode != null)
        'Native error code: ${issue.nativeErrorCode}',
      if (issue.createdAt != null) 'Attempted: ${issue.createdAt!.toLocal()}',
      if (issue.diagnosticDetails != null)
        'Details: ${issue.diagnosticDetails}',
    ].join('\n');
  }

  Future<void> _searchSimilarTo(SimilarMediaMatch match) async {
    final media = match.media;
    await _viewModel.startFromResult(
      SimilarMediaSource(
        media: ImageLookupSource(
          path: media.path,
          name: media.name,
          size: media.size,
          lastModified: media.lastModified,
          mediaType: media.type,
          bookmarkData: media.bookmarkData,
        ),
        timestampMs: match.candidateTimestampMs,
      ),
    );
  }

  Future<void> _showCompare(
    SimilarMediaMatch match,
    SimilarMediaSource source,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => SimilarMediaCompareDialog(
        source: source.media,
        sourceTimestampMs: match.sourceTimestampMs ?? source.timestampMs,
        match: match,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(similarMediaViewModelProvider);
    final modeState = state.modeState(state.selectedMode);
    final source = state.source?.media;
    final selectionKey =
        '${modeState.query?.source.path}|${state.selectedMode.name}|${modeState.runId}';
    if (_selectionQueryKey != selectionKey) {
      _selectionQueryKey = selectionKey;
      _collectionSelection.clear();
    }
    final displayed = _displayMatches(modeState, state.displayFilter);
    final saveMatches = _collectionSelection.isEmpty
        ? displayed
        : modeState.matches
              .where((match) => _collectionSelection.contains(match.media.id))
              .toList();
    return Scaffold(
      appBar: AppBar(
        leading: _viewModel.canGoBack
            ? IconButton(
                tooltip: 'Back to previous search',
                onPressed: _viewModel.back,
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        title: const Text('Search for Similar Media'),
        actions: [
          IconButton(
            tooltip: _collectionSelection.isEmpty
                ? 'Save displayed results (${saveMatches.length})'
                : 'Save to collection (${saveMatches.length} selected)',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: saveMatches.isEmpty
                ? null
                : () => unawaited(
                    saveToCollection(
                      context,
                      ref,
                      items: saveMatches.map(
                        (match) => CollectionSelectionItem(
                          match.media,
                          timestampMs: match.candidateTimestampMs,
                        ),
                      ),
                      source: 'Similar Media',
                      displayedResults: _collectionSelection.isEmpty,
                      partialResults:
                          !modeState.progress.isComplete ||
                          modeState.issues.isNotEmpty,
                      resultLimit: modeState.query?.resultLimit ?? 100,
                    ),
                  ),
          ),
          IconButton(
            tooltip: 'Similarity history',
            onPressed: _showHistory,
            icon: Badge(
              isLabelVisible: state.history.isNotEmpty,
              label: Text('${state.history.length}'),
              child: const Icon(Icons.history),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: DropTarget(
        onDragEntered: (_) => setState(() => _isDragging = true),
        onDragExited: (_) => setState(() => _isDragging = false),
        onDragDone: _handleDrop,
        child: Stack(
          children: [
            _buildBody(state, modeState, source),
            if (_isDragging)
              Positioned.fill(
                child: ColoredBox(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.12),
                  child: const Center(
                    child: Text('Drop exactly one image or video'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    SimilarMediaViewState state,
    SimilarMediaModeState modeState,
    ImageLookupSource? source,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final padding = width < 400 ? 12.0 : 20.0;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(padding, padding, padding, 0),
              sliver: SliverToBoxAdapter(
                child: SimilarMediaSourceHeader(
                  source: source,
                  mode: state.selectedMode,
                  onChoose: _chooseSource,
                  timestampMs: state.source?.timestampMs,
                ),
              ),
            ),
            if (source != null) ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(padding, 14, padding, 0),
                sliver: SliverToBoxAdapter(
                  child: _buildControls(state, modeState),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(padding, 12, padding, 0),
                sliver: SliverToBoxAdapter(child: _buildStatus(modeState)),
              ),
              if (modeState.issues.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(padding, 10, padding, 0),
                  sliver: SliverToBoxAdapter(
                    child: SimilarMediaIssueReport(
                      issues: modeState.issues,
                      allowRetry: !modeState.isHistorySnapshot,
                      onRetry: modeState.isHistorySnapshot
                          ? null
                          : () => unawaited(_viewModel.retry()),
                      onInspect: _showIssue,
                    ),
                  ),
                ),
              if (_displayMatches(modeState, state.displayFilter).isNotEmpty)
                _buildResults(
                  _displayMatches(modeState, state.displayFilter),
                  state.source!,
                  width,
                  padding,
                )
              else if (!modeState.isBusy &&
                  modeState.phase != SimilarMediaModePhase.failed)
                SliverPadding(
                  padding: EdgeInsets.all(padding),
                  sliver: SliverToBoxAdapter(
                    child: _buildEmptyResults(state.selectedMode),
                  ),
                ),
            ],
            const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
          ],
        );
      },
    );
  }

  Widget _buildControls(
    SimilarMediaViewState state,
    SimilarMediaModeState modeState,
  ) {
    final mode = state.selectedMode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SimilarMediaModeBar(
          mode: mode,
          enabled: !modeState.isHistorySnapshot,
          onChanged: (value) => unawaited(_selectMode(value)),
        ),
        const SizedBox(height: 6),
        Text(
          similarMediaModeHelp(mode),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        SimilarMediaFilterBar(
          filter: state.displayFilter,
          onChanged: (value) => unawaited(_viewModel.setDisplayFilter(value)),
        ),
        const SizedBox(height: 6),
        Text(
          'Showing up to 100 closest files. The filter changes this display only.',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildStatus(SimilarMediaModeState modeState) {
    final progress = modeState.progress;
    final query = modeState.query;
    final status = switch (modeState.phase) {
      SimilarMediaModePhase.running => _modeStatus(
        modeState.query?.mode ?? SimilarMediaMode.visual,
      ),
      SimilarMediaModePhase.stopped =>
        modeState.isHistorySnapshot
            ? 'History snapshot · Partial results'
            : 'Search stopped · Results kept',
      SimilarMediaModePhase.complete =>
        modeState.isHistorySnapshot
            ? 'History snapshot · Search complete'
            : 'Search complete',
      SimilarMediaModePhase.failed => 'Search needs attention',
      SimilarMediaModePhase.idle => 'Ready to search',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(status, style: Theme.of(context).textTheme.titleSmall),
                if (modeState.isBusy) ...[
                  OutlinedButton.icon(
                    onPressed: _viewModel.stop,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Stop and keep results'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: const Text('Run in background'),
                  ),
                ] else if (modeState.phase == SimilarMediaModePhase.stopped &&
                    !modeState.isHistorySnapshot)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      final source = ref
                          .read(similarMediaViewModelProvider)
                          .source;
                      if (source != null) {
                        unawaited(
                          _viewModel.start(source, preserveNavigation: true),
                        );
                      }
                    },
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Resume'),
                  ),
                if (modeState.isHistorySnapshot && query != null)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      unawaited(
                        _viewModel.start(
                          query.source,
                          mode: query.mode,
                          retryFailed: true,
                          preserveNavigation: true,
                        ),
                      );
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Search again'),
                  ),
                if (modeState.phase == SimilarMediaModePhase.complete &&
                    modeState.matches.length > 1 &&
                    !modeState.sortClosestFirst)
                  TextButton.icon(
                    onPressed: _viewModel.sortClosestFirst,
                    icon: const Icon(Icons.sort),
                    label: const Text('Sort closest first'),
                  ),
              ],
            ),
            if (progress.total > 0) ...[
              const SizedBox(height: 9),
              LinearProgressIndicator(
                value: progress.isComplete ? 1 : progress.fraction,
              ),
              const SizedBox(height: 5),
              Text(
                '${progress.processed} of ${progress.total} media checked${modeState.matches.isEmpty ? '' : ' · ${modeState.matches.length} results'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (query != null) ...[
              const SizedBox(height: 4),
              Text(
                'Current result limit: ${query.resultLimit}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Source: ${query.source.path}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
            if (progress.currentMediaPath != null) ...[
              const SizedBox(height: 4),
              Text(
                'Checking: ${progress.currentMediaName ?? progress.currentMediaPath}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
              Text(
                progress.currentMediaPath!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
            if (progress.storageWarning != null) ...[
              const SizedBox(height: 6),
              Text(
                progress.storageWarning!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _modeStatus(SimilarMediaMode mode) => mode == SimilarMediaMode.visual
      ? 'Finding visually similar media…'
      : 'Finding related subjects and scenes…';

  Widget _buildResults(
    List<SimilarMediaMatch> matches,
    SimilarMediaSource source,
    double width,
    double padding,
  ) {
    final columns = (width / 240).floor().clamp(1, 4);
    final tileWidth = (width - (padding * 2) - (columns - 1) * 12) / columns;
    final tileHeight = tileWidth / 1.55 + 250;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(padding, 14, padding, 0),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) => Stack(
            children: <Widget>[
              SimilarMediaResultCard(
                match: matches[index],
                onCompare: () =>
                    unawaited(_showCompare(matches[index], source)),
                onSearchSimilar: () =>
                    unawaited(_searchSimilarTo(matches[index])),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: Tooltip(
                  message: 'Select for collection',
                  child: Checkbox(
                    semanticLabel:
                        'Select ${matches[index].media.name} for collection',
                    value: _collectionSelection.contains(
                      matches[index].media.id,
                    ),
                    onChanged: (selected) => setState(() {
                      if (selected == true) {
                        _collectionSelection.add(matches[index].media.id);
                      } else {
                        _collectionSelection.remove(matches[index].media.id);
                      }
                    }),
                  ),
                ),
              ),
            ],
          ),
          childCount: matches.length,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: tileHeight,
        ),
      ),
    );
  }

  List<SimilarMediaMatch> _displayMatches(
    SimilarMediaModeState modeState,
    MediaType? displayFilter,
  ) {
    final current = <String, SimilarMediaMatch>{
      for (final match in modeState.matches) match.media.id: match,
    };
    final seen = <String>{};
    final ordered = <SimilarMediaMatch>[];
    for (final id in modeState.stableMatchIds) {
      final replacement = current[id];
      if (replacement != null) {
        ordered.add(replacement);
        seen.add(replacement.media.id);
      }
    }
    for (final match in modeState.matches) {
      if (seen.add(match.media.id)) {
        ordered.add(match);
      }
    }
    final visible = displayFilter == null
        ? <SimilarMediaMatch>[...ordered]
        : ordered.where((match) => match.media.type == displayFilter).toList();
    if (modeState.sortClosestFirst) {
      visible.sort(
        (first, second) => first.distance.compareTo(second.distance),
      );
    }
    return visible;
  }

  Widget _buildEmptyResults(SimilarMediaMode mode) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Text(
            mode == SimilarMediaMode.subject
                ? 'No shared Vision subject or scene categories were found.'
                : 'No similar media was found in the selected library filter.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime value) =>
      '${value.month}/${value.day}/${value.year}';
}
