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
  final ValueNotifier<Set<String>> _selection =
      ValueNotifier<Set<String>>(<String>{});
  (String?, SimilarMediaMode, int?)? _selectionQueryKey;

  List<SimilarMediaMatch>? _cachedMatches;
  List<String>? _cachedStableIds;
  bool? _cachedSort;
  MediaType? _cachedFilter;
  bool _cachedFilterSet = false;
  SimilarMediaMode? _cachedMode;
  String? _cachedSourcePath;
  int? _cachedRunId;
  List<SimilarMediaMatch> _cachedDisplayed =
      const <SimilarMediaMatch>[];
  Map<String, int>? _cachedIndexById;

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

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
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
          final isLoading = ref.watch(
            similarMediaViewModelProvider.select(
              (state) => state.isHistoryLoading,
            ),
          );
          final history = ref.watch(
            similarMediaViewModelProvider.select((state) => state.history),
          );
          return AlertDialog(
            title: const Text('Similarity history'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : history.isEmpty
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
                      itemCount: history.length,
                      itemBuilder: (context, index) {
                        final snapshot = history[index];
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

  List<SimilarMediaMatch> _displayedFor({
    required List<SimilarMediaMatch> matches,
    required List<String> stableIds,
    required bool sortClosestFirst,
    required MediaType? filter,
    required SimilarMediaMode mode,
    required String? sourcePath,
    required int runId,
  }) {
    if (identical(matches, _cachedMatches) &&
        identical(stableIds, _cachedStableIds) &&
        _cachedSort == sortClosestFirst &&
        _cachedFilterSet &&
        _cachedFilter == filter &&
        _cachedMode == mode &&
        _cachedSourcePath == sourcePath &&
        _cachedRunId == runId) {
      return _cachedDisplayed;
    }
    final current = <String, SimilarMediaMatch>{
      for (final match in matches) match.media.id: match,
    };
    final seen = <String>{};
    final ordered = <SimilarMediaMatch>[];
    for (final id in stableIds) {
      final replacement = current[id];
      if (replacement != null && seen.add(replacement.media.id)) {
        ordered.add(replacement);
      }
    }
    for (final match in matches) {
      if (seen.add(match.media.id)) {
        ordered.add(match);
      }
    }
    final List<SimilarMediaMatch> visible = filter == null
        ? ordered
        : ordered.where((match) => match.media.type == filter).toList();
    if (sortClosestFirst) {
      // Dart List.sort is not stable: pre-sort positions break equal-distance
      // ties so displayed order keeps earlier-discovered matches first,
      // matching the stable discovery order the ranking path preserves.
      final positions = <String, int>{};
      for (var index = 0; index < visible.length; index++) {
        positions.putIfAbsent(visible[index].media.id, () => index);
      }
      visible.sort((first, second) {
        final byDistance = first.distance.compareTo(second.distance);
        if (byDistance != 0) {
          return byDistance;
        }
        return positions[first.media.id]!.compareTo(
          positions[second.media.id]!,
        );
      });
    }
    final result = List<SimilarMediaMatch>.unmodifiable(visible);
    _cachedMatches = matches;
    _cachedStableIds = stableIds;
    _cachedSort = sortClosestFirst;
    _cachedFilter = filter;
    _cachedFilterSet = true;
    _cachedMode = mode;
    _cachedSourcePath = sourcePath;
    _cachedRunId = runId;
    _cachedDisplayed = result;
    _cachedIndexById = <String, int>{
      for (var index = 0; index < result.length; index++)
        result[index].media.id: index,
    };
    return result;
  }

  Map<String, int> _indexByIdFor(List<SimilarMediaMatch> displayed) {
    final cached = _cachedIndexById;
    if (identical(displayed, _cachedDisplayed) && cached != null) {
      return cached;
    }
    final fresh = <String, int>{
      for (var index = 0; index < displayed.length; index++)
        displayed[index].media.id: index,
    };
    if (identical(displayed, _cachedDisplayed)) {
      _cachedIndexById = fresh;
    }
    return fresh;
  }

  @override
  Widget build(BuildContext context) {
    final queryKey = ref.watch(
      similarMediaViewModelProvider.select(
        (state) =>
            (state.modes[state.selectedMode]?.query?.source.path,
            state.selectedMode,
            state.modes[state.selectedMode]?.runId),
      ),
    );
    if (_selectionQueryKey != queryKey) {
      _selectionQueryKey = queryKey;
      if (_selection.value.isNotEmpty) {
        _selection.value = <String>{};
      }
    }
    return Scaffold(
      appBar: AppBar(
        leading: Consumer(
          builder: (context, ref, _) {
            ref.watch(
              similarMediaViewModelProvider.select(
                (state) => (
                  state.source,
                  state.isShowingHistory,
                ),
              ),
            );
            final canGoBack = ref
                .read(similarMediaViewModelProvider.notifier)
                .canGoBack;
            if (!canGoBack) {
              return const SizedBox.shrink();
            }
            return IconButton(
              tooltip: 'Back to previous search',
              onPressed: ref.read(similarMediaViewModelProvider.notifier).back,
              icon: const Icon(Icons.arrow_back),
            );
          },
        ),
        title: const Text('Search for Similar Media'),
        actions: [
          Consumer(
            builder: (context, ref, _) {
              final selectedMode = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.selectedMode,
                ),
              );
              final displayFilter = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.displayFilter,
                ),
              );
              final matches = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.modes[state.selectedMode]?.matches,
                ),
              );
              final stableIds = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.modes[state.selectedMode]?.stableMatchIds,
                ),
              );
              final sortClosestFirst = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) =>
                      state.modes[state.selectedMode]?.sortClosestFirst ??
                      false,
                ),
              );
              final runId = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.modes[state.selectedMode]?.runId,
                ),
              );
              final sourcePath = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.source?.path,
                ),
              );
              final progressComplete = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) =>
                      state
                          .modes[state.selectedMode]
                          ?.progress
                          .isComplete ??
                      false,
                ),
              );
              final hasIssues = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) =>
                      (state.modes[state.selectedMode]?.issues.isNotEmpty ??
                      false),
                ),
              );
              final resultLimit = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.modes[state.selectedMode]?.query?.resultLimit,
                ),
              );
              final displayed = _displayedFor(
                matches: matches ?? const <SimilarMediaMatch>[],
                stableIds: stableIds ?? const <String>[],
                sortClosestFirst: sortClosestFirst,
                filter: displayFilter,
                mode: selectedMode,
                sourcePath: sourcePath,
                runId: runId ?? 0,
              );
              return ValueListenableBuilder<Set<String>>(
                valueListenable: _selection,
                builder: (context, selection, _) {
                  final saveMatches = selection.isEmpty
                      ? displayed
                      : displayed
                            .where(
                              (match) => selection.contains(match.media.id),
                            )
                            .toList(growable: false);
                  return IconButton(
                    tooltip: selection.isEmpty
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
                              displayedResults: selection.isEmpty,
                              partialResults:
                                  !progressComplete || hasIssues,
                              resultLimit: resultLimit ?? 100,
                            ),
                          ),
                  );
                },
              );
            },
          ),
          Consumer(
            builder: (context, ref, _) {
              final historyCount = ref.watch(
                similarMediaViewModelProvider.select(
                  (state) => state.history.length,
                ),
              );
              return IconButton(
                tooltip: 'Similarity history',
                onPressed: _showHistory,
                icon: Badge(
                  isLabelVisible: historyCount > 0,
                  label: Text('$historyCount'),
                  child: const Icon(Icons.history),
                ),
              );
            },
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
            _buildBody(),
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

  Widget _buildBody() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final padding = width < 400 ? 12.0 : 20.0;
        return CustomScrollView(
          slivers: [
            Consumer(
              builder: (context, ref, _) {
                final source = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source?.media,
                  ),
                );
                final selectedMode = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.selectedMode,
                  ),
                );
                final timestampMs = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source?.timestampMs,
                  ),
                );
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(padding, padding, padding, 0),
                  sliver: SliverToBoxAdapter(
                    child: SimilarMediaSourceHeader(
                      source: source,
                      mode: selectedMode,
                      onChoose: _chooseSource,
                      timestampMs: timestampMs,
                    ),
                  ),
                );
              },
            ),
            Consumer(
              builder: (context, ref, _) {
                final hasSource = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source != null,
                  ),
                );
                if (!hasSource) {
                  return const SliverPadding(padding: EdgeInsets.zero);
                }
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(padding, 14, padding, 0),
                  sliver: SliverToBoxAdapter(child: _buildControls()),
                );
              },
            ),
            Consumer(
              builder: (context, ref, _) {
                final hasSource = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source != null,
                  ),
                );
                if (!hasSource) {
                  return const SliverPadding(padding: EdgeInsets.zero);
                }
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(padding, 12, padding, 0),
                  sliver: SliverToBoxAdapter(child: _buildStatus()),
                );
              },
            ),
            Consumer(
              builder: (context, ref, _) {
                final hasSource = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source != null,
                  ),
                );
                if (!hasSource) {
                  return const SliverPadding(padding: EdgeInsets.zero);
                }
                final issues = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) =>
                        state.modes[state.selectedMode]?.issues ??
                        const <SimilarMediaIssue>[],
                  ),
                );
                if (issues.isEmpty) {
                  return const SliverPadding(padding: EdgeInsets.zero);
                }
                final isHistorySnapshot = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) =>
                        state
                            .modes[state.selectedMode]
                            ?.isHistorySnapshot ??
                        false,
                  ),
                );
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(padding, 10, padding, 0),
                  sliver: SliverToBoxAdapter(
                    child: SimilarMediaIssueReport(
                      issues: issues,
                      allowRetry: !isHistorySnapshot,
                      onRetry: isHistorySnapshot
                          ? null
                          : () => unawaited(_viewModel.retry()),
                      onInspect: _showIssue,
                    ),
                  ),
                );
              },
            ),
            Consumer(
              builder: (context, ref, _) {
                final hasSource = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source != null,
                  ),
                );
                if (!hasSource) {
                  return const SliverPadding(padding: EdgeInsets.zero);
                }
                final selectedMode = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.selectedMode,
                  ),
                );
                final displayFilter = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.displayFilter,
                  ),
                );
                final matches = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.modes[state.selectedMode]?.matches,
                  ),
                );
                final stableIds = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.modes[state.selectedMode]?.stableMatchIds,
                  ),
                );
                final sortClosestFirst = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) =>
                        state.modes[state.selectedMode]?.sortClosestFirst ??
                        false,
                  ),
                );
                final runId = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.modes[state.selectedMode]?.runId,
                  ),
                );
                final sourcePath = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source?.path,
                  ),
                );
                final source = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.source,
                  ),
                );
                final phase = ref.watch(
                  similarMediaViewModelProvider.select(
                    (state) => state.modes[state.selectedMode]?.phase,
                  ),
                );
                final displayed = _displayedFor(
                  matches: matches ?? const <SimilarMediaMatch>[],
                  stableIds: stableIds ?? const <String>[],
                  sortClosestFirst: sortClosestFirst,
                  filter: displayFilter,
                  mode: selectedMode,
                  sourcePath: sourcePath,
                  runId: runId ?? 0,
                );
                if (displayed.isNotEmpty) {
                  return _buildResults(displayed, source!, width, padding);
                }
                final isBusy = phase == SimilarMediaModePhase.running;
                if (!isBusy && phase != SimilarMediaModePhase.failed) {
                  return SliverPadding(
                    padding: EdgeInsets.all(padding),
                    sliver: SliverToBoxAdapter(
                      child: _buildEmptyResults(selectedMode),
                    ),
                  );
                }
                return const SliverPadding(padding: EdgeInsets.zero);
              },
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
          ],
        );
      },
    );
  }

  Widget _buildControls() {
    return Consumer(
      builder: (context, ref, _) {
        final mode = ref.watch(
          similarMediaViewModelProvider.select(
            (state) => state.selectedMode,
          ),
        );
        final filter = ref.watch(
          similarMediaViewModelProvider.select(
            (state) => state.displayFilter,
          ),
        );
        final isHistorySnapshot = ref.watch(
          similarMediaViewModelProvider.select(
            (state) =>
                state.modes[state.selectedMode]?.isHistorySnapshot ?? false,
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SimilarMediaModeBar(
              mode: mode,
              enabled: !isHistorySnapshot,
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
              filter: filter,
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
      },
    );
  }

  Widget _buildStatus() {
    return Consumer(
      builder: (context, ref, _) {
        final phase = ref.watch(
          similarMediaViewModelProvider.select(
            (state) => state.modes[state.selectedMode]?.phase,
          ),
        );
        final progress = ref.watch(
          similarMediaViewModelProvider.select(
            (state) =>
                state.modes[state.selectedMode]?.progress,
          ),
        );
        final query = ref.watch(
          similarMediaViewModelProvider.select(
            (state) => state.modes[state.selectedMode]?.query,
          ),
        );
        final isHistorySnapshot = ref.watch(
          similarMediaViewModelProvider.select(
            (state) =>
                state.modes[state.selectedMode]?.isHistorySnapshot ?? false,
          ),
        );
        final isBusy = ref.watch(
          similarMediaViewModelProvider.select(
            (state) =>
                state.modes[state.selectedMode]?.isBusy ?? false,
          ),
        );
        final matchCount = ref.watch(
          similarMediaViewModelProvider.select(
            (state) => state.modes[state.selectedMode]?.matches.length ?? 0,
          ),
        );
        final hasMultipleMatches = ref.watch(
          similarMediaViewModelProvider.select(
            (state) =>
                (state.modes[state.selectedMode]?.matches.length ?? 0) > 1,
          ),
        );
        final sortClosestFirst = ref.watch(
          similarMediaViewModelProvider.select(
            (state) =>
                state.modes[state.selectedMode]?.sortClosestFirst ?? false,
          ),
        );
        final effectivePhase = phase ?? SimilarMediaModePhase.idle;
        final status = switch (effectivePhase) {
          SimilarMediaModePhase.running => _modeStatus(
            query?.mode ?? SimilarMediaMode.visual,
          ),
          SimilarMediaModePhase.stopped => isHistorySnapshot
              ? 'History snapshot · Partial results'
              : 'Search stopped · Results kept',
          SimilarMediaModePhase.complete => isHistorySnapshot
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
                    if (isBusy) ...[
                      OutlinedButton.icon(
                        onPressed: _viewModel.stop,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('Stop and keep results'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.maybePop(context),
                        child: const Text('Run in background'),
                      ),
                    ] else if (effectivePhase == SimilarMediaModePhase.stopped &&
                        !isHistorySnapshot)
                      FilledButton.tonalIcon(
                        onPressed: () {
                          final source = ref
                              .read(similarMediaViewModelProvider)
                              .source;
                          if (source != null) {
                            unawaited(
                              _viewModel.start(
                                source,
                                preserveNavigation: true,
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Resume'),
                      ),
                    if (isHistorySnapshot && query != null)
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
                    if (effectivePhase == SimilarMediaModePhase.complete &&
                        hasMultipleMatches &&
                        !sortClosestFirst)
                      TextButton.icon(
                        onPressed: _viewModel.sortClosestFirst,
                        icon: const Icon(Icons.sort),
                        label: const Text('Sort closest first'),
                      ),
                  ],
                ),
                if ((progress?.total ?? 0) > 0) ...[
                  const SizedBox(height: 9),
                  LinearProgressIndicator(
                    value: (progress?.isComplete ?? false)
                        ? 1
                        : progress!.fraction,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${progress!.processed} of ${progress.total} media checked${matchCount == 0 ? '' : ' · $matchCount results'}',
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
                if (progress?.currentMediaPath != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Checking: ${progress?.currentMediaName ?? progress?.currentMediaPath}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    progress!.currentMediaPath!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
                if (progress?.storageWarning != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    progress!.storageWarning!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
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
    final indexById = _indexByIdFor(matches);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(padding, 14, padding, 0),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) => _SelectableResultTile(
            key: ValueKey<String>(matches[index].media.id),
            match: matches[index],
            source: source,
            selection: _selection,
            onCompare: (match) => unawaited(_showCompare(match, source)),
            onSearchSimilar: (match) => unawaited(_searchSimilarTo(match)),
          ),
          childCount: matches.length,
          findChildIndexCallback: (Key key) {
            if (key is! ValueKey<String>) {
              return null;
            }
            return indexById[key.value];
          },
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

class _SelectableResultTile extends StatefulWidget {
  const _SelectableResultTile({
    super.key,
    required this.match,
    required this.source,
    required this.selection,
    required this.onCompare,
    required this.onSearchSimilar,
  });

  final SimilarMediaMatch match;
  final SimilarMediaSource source;
  final ValueNotifier<Set<String>> selection;
  final void Function(SimilarMediaMatch match) onCompare;
  final void Function(SimilarMediaMatch match) onSearchSimilar;

  @override
  State<_SelectableResultTile> createState() => _SelectableResultTileState();
}

class _SelectableResultTileState extends State<_SelectableResultTile> {
  late bool _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.selection.value.contains(widget.match.media.id);
    widget.selection.addListener(_onSelectionChanged);
  }

  @override
  void didUpdateWidget(_SelectableResultTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.selection, widget.selection)) {
      oldWidget.selection.removeListener(_onSelectionChanged);
      widget.selection.addListener(_onSelectionChanged);
    }
    if (oldWidget.match.media.id != widget.match.media.id) {
      _selected = widget.selection.value.contains(widget.match.media.id);
    }
  }

  @override
  void dispose() {
    widget.selection.removeListener(_onSelectionChanged);
    super.dispose();
  }

  void _onSelectionChanged() {
    final now = widget.selection.value.contains(widget.match.media.id);
    if (now != _selected) {
      setState(() => _selected = now);
    }
  }

  @override
  Widget build(BuildContext context) {
    final match = widget.match;
    return Stack(
      children: <Widget>[
        SimilarMediaResultCard(
          match: match,
          onCompare: () => widget.onCompare(match),
          onSearchSimilar: () => widget.onSearchSimilar(match),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: Tooltip(
            message: 'Select for collection',
            child: Checkbox(
              semanticLabel: 'Select ${match.media.name} for collection',
              value: _selected,
              onChanged: (selected) {
                final next = Set<String>.of(widget.selection.value);
                if (selected == true) {
                  next.add(match.media.id);
                } else {
                  next.remove(match.media.id);
                }
                widget.selection.value = next;
              },
            ),
          ),
        ),
      ],
    );
  }
}
