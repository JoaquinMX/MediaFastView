import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/features/collections/presentation/save_to_collection.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

import '../../../../core/constants/media_extensions.dart';
import '../../../../core/models/media_lookup_mode.dart';
import '../../../../core/models/video_frame_lookup_precision.dart';
import '../../../../core/services/bookmark_service.dart';
import '../../../../core/utils/file_size_formatter.dart';
import '../../../../shared/providers/active_profile_provider.dart';
import '../../../../shared/providers/image_lookup_link_providers.dart';
import '../../../../shared/widgets/app_bar.dart';
import '../../../../shared/widgets/finder_media_actions.dart';
import '../../../../shared/widgets/reveal_media_action.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../similar_media/presentation/similar_media_navigation.dart';
import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/image_lookup_match.dart';
import '../../domain/entities/image_lookup_progress.dart';
import '../../domain/entities/image_lookup_preparation_summary.dart';
import '../../domain/entities/duplicate_sensitivity.dart';
import '../../domain/entities/image_lookup_result.dart';
import '../../domain/entities/image_lookup_session.dart';
import '../../domain/entities/image_lookup_source.dart';
import '../../domain/entities/image_lookup_verification_summary.dart';
import '../../domain/entities/video_preparation_failure.dart';
import '../../data/services/image_lookup_asset_store.dart';
import '../models/preparation_issue_view_data.dart';
import '../view_models/image_lookup_view_model.dart';
import '../controllers/image_link_import_controller.dart';
import '../widgets/duplicate_thumbnail.dart';
import '../widgets/image_link_lookup_dialog.dart';
import '../widgets/preparation_issues_report.dart';
import '../widgets/sensitivity_selector.dart';

/// Read-only lookup of selected visual media against the active profile.
class ImageLookupScreen extends ConsumerStatefulWidget {
  const ImageLookupScreen({super.key});

  @override
  ConsumerState<ImageLookupScreen> createState() => _ImageLookupScreenState();
}

class _ImageLookupScreenState extends ConsumerState<ImageLookupScreen> {
  bool _isDragging = false;
  final Set<String> _expandedQueries = <String>{};
  final Map<String, CollectionSelectionItem> _collectionSelection =
      <String, CollectionSelectionItem>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(imageLookupViewModelProvider.notifier).markForeground();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(imageLookupViewModelProvider);
    final viewModel = ref.read(imageLookupViewModelProvider.notifier);
    final phase = state.phase;
    final results = switch (phase) {
      ImageLookupSearching(:final results) => results,
      ImageLookupResults(:final session) => session.results,
      _ => const <ImageLookupResult>[],
    };
    final currentIds = <String>{
      for (final result in results)
        for (final match in result.matches) match.candidate.media.id,
    };
    _collectionSelection.removeWhere((id, _) => !currentIds.contains(id));
    final saveItems = _collectionSelection.isNotEmpty
        ? _collectionSelection.values.toList(growable: false)
        : <CollectionSelectionItem>[
            for (final result in results)
              for (final match
                  in _expandedQueries.contains(result.source.path)
                      ? result.matches
                      : result.matches.take(
                          _LookupResultRow._initialMatchCount,
                        ))
                CollectionSelectionItem(
                  match.candidate.media,
                  timestampMs:
                      match.matchedVideoFrame?.timestamp.inMilliseconds,
                ),
          ];

    final scaffold = Scaffold(
      appBar: CustomAppBar(
        title: 'Find Media Matches',
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: _collectionSelection.isEmpty
                ? 'Save displayed results'
                : 'Save to collection',
            onPressed: saveItems.isEmpty
                ? null
                : () => unawaited(
                    saveToCollection(
                      context,
                      ref,
                      items: saveItems,
                      source: state.lookupMode.label,
                      displayedResults: _collectionSelection.isEmpty,
                      partialResults:
                          phase is ImageLookupSearching ||
                          (phase is ImageLookupResults &&
                              (phase.session.hasPartialCoverage ||
                                  phase.session.hasStoppedVerification)),
                    ),
                  ),
          ),
          IconButton(
            tooltip: 'Lookup history',
            onPressed: () => _showHistory(context, state, viewModel),
            icon: Badge(
              isLabelVisible: state.history.isNotEmpty,
              label: Text('${state.history.length}'),
              child: const Icon(Icons.history),
            ),
          ),
          IconButton(
            tooltip: 'Lookup options',
            onPressed: () => _showLookupOptions(context, state, viewModel),
            icon: const Icon(Icons.tune),
          ),
          IconButton(
            tooltip: 'Add image links',
            onPressed: state.isBusy || !viewModel.canAddImageLinks
                ? null
                : () => unawaited(_showImageLinks(context, viewModel)),
            icon: const Icon(Icons.link),
          ),
          IconButton(
            tooltip: state.lookupMode == MediaLookupMode.videoFromFrame
                ? 'Choose image frames'
                : 'Choose images or videos',
            onPressed: () => unawaited(viewModel.pickMedia()),
            icon: const Icon(Icons.perm_media_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: <Widget>[
          _LookupModeBar(
            mode: state.lookupMode,
            precision: state.lookupPrecision,
            enabled: !state.isBusy,
            onChanged: (mode) => unawaited(viewModel.setLookupMode(mode)),
          ),
          Expanded(
            child: DropTarget(
              onDragEntered: (_) => setState(() => _isDragging = true),
              onDragExited: (_) => setState(() => _isDragging = false),
              onDragDone: (details) {
                setState(() => _isDragging = false);
                final paths = details.files
                    .map((file) => file.path)
                    .toList(growable: false);
                if (state.lookupMode == MediaLookupMode.videoFromFrame) {
                  final ignored = paths
                      .where((path) => !isSupportedImagePath(path))
                      .length;
                  if (ignored > 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Ignored $ignored non-image '
                          '${ignored == 1 ? 'file' : 'files'}.',
                        ),
                      ),
                    );
                  }
                }
                unawaited(viewModel.startFromPaths(paths));
              },
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  switch (phase) {
                    ImageLookupIdle() => _IdleView(
                      mode: state.lookupMode,
                      onChoose: () => unawaited(viewModel.pickMedia()),
                      onAddLinks: viewModel.canAddImageLinks
                          ? () => unawaited(_showImageLinks(context, viewModel))
                          : null,
                    ),
                    ImageLookupPreparing() => _PreparingView(
                      phase: phase,
                      mode: state.lookupMode,
                      precision: state.lookupPrecision,
                      preparationIssues: PreparationIssuesViewData.fromProgress(
                        phase.progress,
                      ),
                      onSkip: state.canSkipPreparation
                          ? viewModel.skipPreparation
                          : null,
                      onCancel: () => unawaited(viewModel.cancel()),
                      onBackground: () => _runInBackground(context, viewModel),
                      onShowPreparationIssues: () => unawaited(
                        _showPreparationIssues(
                          context,
                          PreparationIssuesViewData.fromProgress(
                            phase.progress,
                          ),
                          live: true,
                        ),
                      ),
                    ),
                    ImageLookupSearching() => _SearchingView(
                      phase: phase,
                      mode: state.lookupMode,
                      onCancel: () => unawaited(viewModel.cancel()),
                      onStopAndKeepResults:
                          phase.progress.stage ==
                              ImageLookupProgressStage.verifyingVideoFrames
                          ? () => unawaited(viewModel.stopAndKeepResults())
                          : null,
                      onBackground: () => _runInBackground(context, viewModel),
                      expandedQueries: _expandedQueries,
                      onToggleExpanded: (path) {
                        setState(() {
                          if (!_expandedQueries.add(path)) {
                            _expandedQueries.remove(path);
                          }
                        });
                      },
                    ),
                    ImageLookupResults() => _ResultsView(
                      phase: phase,
                      state: state,
                      expandedQueries: _expandedQueries,
                      onSensitivityChanged: (value) =>
                          unawaited(viewModel.setSensitivity(value)),
                      onSearchAgain: viewModel.canSearchAgain
                          ? () => unawaited(viewModel.searchAgain())
                          : null,
                      onSearchVideosFromFrames:
                          viewModel.canSearchVideosFromFrames
                          ? () => unawaited(viewModel.searchVideosFromFrames())
                          : null,
                      onRetryPreparation: viewModel.canRetryPreparation
                          ? () => unawaited(viewModel.retryPreparation())
                          : null,
                      onShowPreparationIssues: () => unawaited(
                        _showPreparationIssues(
                          context,
                          _preparationIssuesForSession(
                            phase.session,
                            isHistorySnapshot: phase.isHistorySnapshot,
                          ),
                        ),
                      ),
                      onChoose: () => unawaited(viewModel.pickMedia()),
                      onToggleExpanded: (path) {
                        setState(() {
                          if (!_expandedQueries.add(path)) {
                            _expandedQueries.remove(path);
                          }
                        });
                      },
                    ),
                    ImageLookupFailure(:final message, :final sources) =>
                      _FailureView(
                        message: message,
                        onChoose: () => unawaited(viewModel.pickMedia()),
                        onRetry: sources.isEmpty
                            ? null
                            : () => unawaited(viewModel.retryPreparation()),
                      ),
                  },
                  if (_isDragging) _DropOverlay(mode: state.lookupMode),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return CollectionResultSelectionScope(
      selectedMediaIds: _collectionSelection.keys.toSet(),
      onChanged: (item, selected) => setState(() {
        if (selected) {
          _collectionSelection[item.media.id] = item;
        } else {
          _collectionSelection.remove(item.media.id);
        }
      }),
      child: scaffold,
    );
  }

  Future<void> _showPreparationIssues(
    BuildContext context,
    PreparationIssuesViewData data, {
    bool live = false,
  }) {
    final viewModel = ref.read(imageLookupViewModelProvider.notifier);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => _PreparationIssuesDialog(
        initialData: data,
        live: live,
        onGoToDirectory: (issue) async {
          // Close the report before the library route unwinds the lookup
          // screen. Keeping the dialog open while the directory load awaits
          // leaves a stale modal barrier over the destination grid.
          if (dialogContext.mounted) {
            Navigator.of(dialogContext).pop();
          }
          await _goToPreparationIssueDirectory(context, issue);
        },
        onRetry: viewModel.canRetryPreparation
            ? () {
                Navigator.of(dialogContext).pop();
                unawaited(viewModel.retryPreparation());
              }
            : null,
      ),
    );
  }

  Future<void> _goToPreparationIssueDirectory(
    BuildContext context,
    PreparationIssueViewData issue,
  ) {
    return revealMediaInLibrary(
      context,
      MediaEntity(
        id: issue.mediaId,
        path: issue.path,
        name: issue.name,
        type: MediaType.video,
        size: 0,
        lastModified: issue.attemptedAt,
        tagIds: const <String>[],
        directoryId: p.dirname(issue.path),
      ),
    );
  }

  void _runInBackground(BuildContext context, ImageLookupViewModel viewModel) {
    viewModel.runInBackground();
    Navigator.of(context).maybePop();
  }

  Future<void> _showImageLinks(
    BuildContext context,
    ImageLookupViewModel viewModel,
  ) async {
    ImageLinkImportController controller;
    try {
      controller = viewModel.createImageLinkImportController();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Image links are unavailable: $error')),
        );
      }
      return;
    }
    final capturedProfileId = viewModel.profileId;
    final profileSubscription = ref.listenManual<String>(
      activeProfileIdProvider,
      (_, nextProfileId) {
        if (nextProfileId == capturedProfileId) {
          return;
        }
        unawaited(controller.discard());
        if (context.mounted) {
          Navigator.of(context).maybePop();
        }
      },
    );
    try {
      await showImageLinkLookupDialog(
        context: context,
        controller: controller,
        onSearch: (sources) async {
          final leases = controller.takeTransferredLeases();
          final profileStillActive =
              context.mounted &&
              ref.read(activeProfileIdProvider) == capturedProfileId;
          if (!profileStillActive || !viewModel.mounted) {
            await viewModel.releaseManagedAssetLeases(leases);
            return;
          }
          unawaited(
            _startImageLinkLookup(
              context,
              viewModel,
              sources,
              leases,
              capturedProfileId,
            ),
          );
        },
      );
    } finally {
      profileSubscription.close();
      controller.dispose();
    }
  }

  Future<void> _startImageLinkLookup(
    BuildContext context,
    ImageLookupViewModel viewModel,
    List<ImageLookupSource> sources,
    List<ImageLookupAssetLease> leases,
    String capturedProfileId,
  ) async {
    try {
      await viewModel.startLookup(sources, managedAssetLeases: leases);
    } catch (error) {
      // startLookup owns these leases once called, but setup failures can
      // happen before the model reaches its normal failure phase. Make the
      // handoff idempotently recoverable before showing the error.
      await viewModel.releaseManagedAssetLeases(leases);
      // The dialog has already closed by the time lookup work starts. Keep
      // initialization failures visible without creating an unhandled future.
      if (context.mounted &&
          ref.read(activeProfileIdProvider) == capturedProfileId) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start image lookup: $error')),
        );
      }
    }
  }

  Future<void> _showHistory(
    BuildContext context,
    ImageLookupViewState state,
    ImageLookupViewModel viewModel,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _HistoryDialog(
        state: state,
        onOpen: (session) async {
          Navigator.of(dialogContext).pop();
          await viewModel.openHistory(session);
        },
        onDelete: viewModel.deleteHistory,
        onClear: viewModel.clearHistory,
      ),
    );
  }

  Future<void> _showLookupOptions(
    BuildContext context,
    ImageLookupViewState state,
    ImageLookupViewModel viewModel,
  ) async {
    var precision = state.lookupPrecision;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Lookup options'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Maximum precision video-frame search'),
                  subtitle: Text(
                    '${VideoFrameLookupPrecision.maximum.description} '
                    'The selected tier applies to the next Video from frame '
                    'lookup.',
                  ),
                  value: precision == VideoFrameLookupPrecision.maximum,
                  onChanged: state.isBusy
                      ? null
                      : (enabled) {
                          final next = enabled
                              ? VideoFrameLookupPrecision.maximum
                              : VideoFrameLookupPrecision.standard;
                          setDialogState(() => precision = next);
                          unawaited(viewModel.setLookupPrecision(next));
                        },
                ),
                const SizedBox(height: 8),
                Text(
                  'Maximum precision works offline on macOS and keeps a '
                  'separate frame cache. It can take considerably longer and '
                  'requires additional cache space.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rebuilds the report from the active preparation phase while it is open.
class _PreparationIssuesDialog extends ConsumerStatefulWidget {
  const _PreparationIssuesDialog({
    required this.initialData,
    required this.live,
    required this.onGoToDirectory,
    this.onRetry,
  });

  final PreparationIssuesViewData initialData;
  final bool live;
  final Future<void> Function(PreparationIssueViewData issue) onGoToDirectory;
  final VoidCallback? onRetry;

  @override
  ConsumerState<_PreparationIssuesDialog> createState() =>
      _PreparationIssuesDialogState();
}

class _PreparationIssuesDialogState
    extends ConsumerState<_PreparationIssuesDialog> {
  late PreparationIssuesViewData _latestData;

  @override
  void initState() {
    super.initState();
    _latestData = widget.initialData;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.live
        ? _livePreparationIssues(ref, _latestData)
        : widget.initialData;
    if (widget.live && !identical(data, _latestData)) {
      _latestData = data;
    }
    return Dialog(
      child: PreparationIssuesReport(
        data: data,
        onRetry: widget.onRetry,
        onGoToDirectory: widget.onGoToDirectory,
      ),
    );
  }
}

PreparationIssuesViewData _livePreparationIssues(
  WidgetRef ref,
  PreparationIssuesViewData fallback,
) {
  final phase = ref.watch(imageLookupViewModelProvider).phase;
  return switch (phase) {
    ImageLookupPreparing(:final progress) =>
      PreparationIssuesViewData.fromProgress(progress),
    ImageLookupSearching(:final preparationSummary)
        when preparationSummary != null =>
      PreparationIssuesViewData.fromSummary(preparationSummary),
    ImageLookupResults(:final session)
        when session.preparationSummary != null =>
      PreparationIssuesViewData.fromSummary(session.preparationSummary!),
    _ => fallback,
  };
}

class _LookupModeBar extends StatelessWidget {
  const _LookupModeBar({
    required this.mode,
    required this.precision,
    required this.enabled,
    required this.onChanged,
  });

  final MediaLookupMode mode;
  final VideoFrameLookupPrecision precision;
  final bool enabled;
  final ValueChanged<MediaLookupMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: <Widget>[
            Text('Lookup mode', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(width: 16),
            Expanded(
              child: Tooltip(
                message: 'Active lookup mode: ${mode.label}',
                child: SegmentedButton<MediaLookupMode>(
                  segments: const <ButtonSegment<MediaLookupMode>>[
                    ButtonSegment<MediaLookupMode>(
                      value: MediaLookupMode.mediaMatches,
                      icon: Icon(Icons.perm_media_outlined),
                      label: Text('Media matches'),
                    ),
                    ButtonSegment<MediaLookupMode>(
                      value: MediaLookupMode.videoFromFrame,
                      icon: Icon(Icons.video_file_outlined),
                      label: Text('Video from frame'),
                    ),
                  ],
                  selected: <MediaLookupMode>{mode},
                  onSelectionChanged: enabled
                      ? (selection) => onChanged(selection.single)
                      : null,
                ),
              ),
            ),
            if (mode == MediaLookupMode.videoFromFrame) ...[
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  '${mode.label} · ${precision.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IdleView extends StatelessWidget {
  const _IdleView({
    required this.mode,
    required this.onChoose,
    this.onAddLinks,
  });

  final MediaLookupMode mode;
  final VoidCallback onChoose;
  final VoidCallback? onAddLinks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.perm_media_outlined,
                size: 72,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 20),
              Text(
                mode == MediaLookupMode.videoFromFrame
                    ? 'Find a video from one of its frames'
                    : 'Check images or videos against your library',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                mode == MediaLookupMode.videoFromFrame
                    ? 'Choose one or more image frames. Standard compares '
                          'frames sampled at 10%, 30%, 50%, 70%, and 90% '
                          'of each indexed video. Maximum precision checks '
                          'several likely scenes in each indexed video.'
                    : 'Choose one or more images or videos, or drop them '
                          'anywhere in this window. Videos are compared using a '
                          'generated frame from each video. Results use '
                          'media already indexed for the active profile.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: onChoose,
                    icon: const Icon(Icons.perm_media_outlined),
                    label: Text(
                      mode == MediaLookupMode.videoFromFrame
                          ? 'Choose Image Frames'
                          : 'Choose Media',
                    ),
                  ),
                  if (onAddLinks != null)
                    OutlinedButton.icon(
                      onPressed: onAddLinks,
                      icon: const Icon(Icons.link),
                      label: const Text('Add Image Links'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreparingView extends StatelessWidget {
  const _PreparingView({
    required this.phase,
    required this.mode,
    required this.precision,
    required this.preparationIssues,
    required this.onSkip,
    required this.onCancel,
    required this.onBackground,
    required this.onShowPreparationIssues,
  });

  final ImageLookupPreparing phase;
  final MediaLookupMode mode;
  final VideoFrameLookupPrecision precision;
  final PreparationIssuesViewData preparationIssues;
  final VoidCallback? onSkip;
  final VoidCallback onCancel;
  final VoidCallback onBackground;
  final VoidCallback onShowPreparationIssues;

  @override
  Widget build(BuildContext context) {
    final progress = phase.progress;
    final inVideoFramePass =
        mode == MediaLookupMode.videoFromFrame &&
        precision == VideoFrameLookupPrecision.maximum &&
        (progress.currentItemProcessed > 0 || progress.currentItemTotal > 0);
    final currentVideo = _currentVideoText(progress);
    final stage = _preparationStageText(progress);
    final currentVideoDetails = _CurrentPreparationVideo(
      name: progress.currentVideoName,
      path: progress.currentVideoPath,
      stage: stage,
      pipeline: progress.pipeline == null
          ? null
          : _preparationPipelineText(progress.pipeline!),
    );
    return _OperationView(
      icon: Icons.photo_library_outlined,
      title: 'Preparing Library',
      detail: currentVideo == null && stage == null
          ? null
          : currentVideoDetails,
      description: progress.total == 0
          ? 'Checking indexed media…'
          : 'Processed ${progress.processed} of ${progress.total} '
                '${mode == MediaLookupMode.videoFromFrame ? 'videos' : 'media items'}'
                '${progress.reused > 0 ? ' · ${progress.reused} reused' : ''}'
                '${inVideoFramePass ? ' · ${progress.currentItemProcessed} frames in current video' : ''}'
                '${currentVideo == null ? '' : ' · $currentVideo'}'
                '${stage == null ? '' : ' · $stage'}',
      progress: progress.total == 0 ? null : progress.fraction,
      actions: <Widget>[
        if (preparationIssues.hasIssues)
          OutlinedButton.icon(
            onPressed: onShowPreparationIssues,
            icon: const Icon(Icons.report_problem_outlined),
            label: Text(
              preparationIssues.totalFailureCount > 0
                  ? 'Preparation issues (${preparationIssues.totalFailureCount})'
                  : 'Preparation diagnostics',
            ),
          ),
        TextButton(onPressed: onCancel, child: const Text('Cancel')),
        if (onSkip != null)
          OutlinedButton(onPressed: onSkip, child: const Text('Skip & Search')),
        FilledButton.icon(
          onPressed: onBackground,
          icon: const Icon(Icons.arrow_back),
          label: const Text('Run in Background'),
        ),
      ],
    );
  }
}

class _SearchingView extends StatefulWidget {
  const _SearchingView({
    required this.phase,
    required this.mode,
    required this.onCancel,
    required this.onStopAndKeepResults,
    required this.onBackground,
    required this.expandedQueries,
    required this.onToggleExpanded,
  });

  final ImageLookupSearching phase;
  final MediaLookupMode mode;
  final VoidCallback onCancel;
  final VoidCallback? onStopAndKeepResults;
  final VoidCallback onBackground;
  final Set<String> expandedQueries;
  final ValueChanged<String> onToggleExpanded;

  @override
  State<_SearchingView> createState() => _SearchingViewState();
}

class _SearchingViewState extends State<_SearchingView> {
  Timer? _elapsedTimer;

  @override
  void initState() {
    super.initState();
    _startElapsedTimer();
  }

  @override
  void didUpdateWidget(covariant _SearchingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase.startedAt != widget.phase.startedAt) {
      _startElapsedTimer();
    }
  }

  void _startElapsedTimer() {
    _elapsedTimer?.cancel();
    if (widget.phase.startedAt == null) {
      return;
    }
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phase = widget.phase;
    final title = phase.hasPartialCoverage
        ? widget.mode == MediaLookupMode.videoFromFrame
              ? 'Finding Matches in Indexed Videos'
              : 'Finding Matches in Indexed Media'
        : 'Finding Matches';
    return Column(
      children: <Widget>[
        _LiveSearchBanner(
          title: title,
          description: _description,
          progress: _indicatorValue,
          elapsed: _elapsed,
          summary: phase.verificationSummary,
          preparationSummary: phase.preparationSummary,
          matchCount: _accumulatedMatchCount(phase.results),
          actions: <Widget>[
            TextButton(onPressed: widget.onCancel, child: const Text('Cancel')),
            if (widget.onStopAndKeepResults != null)
              OutlinedButton.icon(
                onPressed: widget.onStopAndKeepResults,
                icon: const Icon(Icons.pause_circle_outline),
                label: const Text('Stop & Keep Results'),
              ),
            FilledButton.icon(
              onPressed: widget.onBackground,
              icon: const Icon(Icons.arrow_back),
              label: const Text('Run in Background'),
            ),
          ],
        ),
        Expanded(
          child: phase.results.isEmpty
              ? Center(
                  child: Text(
                    'Results will appear here as videos are checked.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: phase.results.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 18),
                  itemBuilder: (context, index) {
                    final result = phase.results[index];
                    return _LookupResultRow(
                      result: result,
                      isSearching: true,
                      isExpanded: widget.expandedQueries.contains(
                        result.source.path,
                      ),
                      onToggleExpanded: () =>
                          widget.onToggleExpanded(result.source.path),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Duration get _elapsed {
    final startedAt = widget.phase.startedAt;
    if (startedAt == null) {
      return Duration.zero;
    }
    final elapsed = DateTime.now().difference(startedAt);
    return elapsed.isNegative ? Duration.zero : elapsed;
  }

  String get _description {
    final progress = widget.phase.progress;
    return switch (progress.stage) {
      ImageLookupProgressStage.preparingQueries => _preparingQueriesDescription(
        progress,
      ),
      ImageLookupProgressStage.preparingDescriptors =>
        _preparingDescriptorsDescription(progress),
      ImageLookupProgressStage.searchingIndexedMedia =>
        _searchingMediaDescription(progress),
      ImageLookupProgressStage.scanningVideoFrames => _scanningVideoDescription(
        progress,
      ),
      ImageLookupProgressStage.verifyingVideoFrames =>
        _verifyingVideoDescription(progress),
    };
  }

  double? get _indicatorValue {
    final progress = widget.phase.progress;
    if (progress.total <= 0 ||
        progress.stage == ImageLookupProgressStage.verifyingVideoFrames) {
      return null;
    }
    if (progress.stage == ImageLookupProgressStage.scanningVideoFrames) {
      if (progress.currentItemProcessed <= 0 ||
          progress.currentItemTotal <= 0) {
        return null;
      }
      final currentFraction =
          progress.currentItemProcessed / progress.currentItemTotal;
      return ((progress.processed + currentFraction) / progress.total)
          .clamp(0, 1)
          .toDouble();
    }
    if (progress.processed <= 0 || progress.processed >= progress.total) {
      return null;
    }
    return progress.fraction;
  }

  String _preparingQueriesDescription(ImageLookupProgress progress) {
    if (progress.total <= 1) {
      return progress.processed == 0
          ? 'Preparing the query image before searching the index…'
          : 'Query image ready. Loading the indexed library…';
    }
    return 'Preparing query images · ${progress.processed} of '
        '${progress.total} ready';
  }

  String _preparingDescriptorsDescription(ImageLookupProgress progress) {
    if (progress.total <= 1) {
      return progress.processed == 0
          ? 'Preparing the query for maximum-precision matching…'
          : 'Query ready. Loading completed video indexes…';
    }
    return 'Preparing maximum-precision queries · ${progress.processed} of '
        '${progress.total} ready';
  }

  String _searchingMediaDescription(ImageLookupProgress progress) {
    if (progress.total <= 0) {
      return 'Searching indexed media for matches…';
    }
    if (progress.processed >= progress.total) {
      return 'Finalizing matches…';
    }
    return 'Comparing query ${progress.processed + 1} of ${progress.total} '
        'against indexed media…';
  }

  String _scanningVideoDescription(ImageLookupProgress progress) {
    if (progress.total <= 0) {
      return 'Checking for completed video indexes…';
    }
    final videoNumber = (progress.processed + 1).clamp(1, progress.total);
    if (progress.currentItemTotal > 0) {
      return 'Scanning video $videoNumber of ${progress.total} · '
          '${progress.currentItemProcessed} of '
          '${progress.currentItemTotal} frames';
    }
    return 'Scanning video $videoNumber of ${progress.total}…';
  }

  String _verifyingVideoDescription(ImageLookupProgress progress) {
    final passDescription = switch (progress.verificationPhase) {
      ImageLookupVerificationPhase.initial =>
        'Checking likely scenes in the '
            'highest-ranked videos',
      ImageLookupVerificationPhase.remaining =>
        'Checking likely scenes in '
            'the remaining videos',
      null => 'Checking likely scenes',
    };
    if (progress.total <= 0) {
      return '$passDescription…';
    }
    if (progress.processed >= progress.total) {
      return 'Finalizing verified matches…';
    }
    if (progress.currentItemTotal > 0) {
      return '$passDescription · ${progress.processed} of '
          '${progress.total} videos checked · '
          '${progress.currentItemProcessed} of ${progress.currentItemTotal} '
          'videos in this pass…';
    }
    return '$passDescription · ${progress.processed} of '
        '${progress.total} videos checked…';
  }
}

class _LiveSearchBanner extends StatelessWidget {
  const _LiveSearchBanner({
    required this.title,
    required this.description,
    required this.progress,
    required this.elapsed,
    required this.preparationSummary,
    required this.summary,
    required this.matchCount,
    required this.actions,
  });

  final String title;
  final String description;
  final double? progress;
  final Duration elapsed;
  final ImageLookupPreparationSummary? preparationSummary;
  final ImageLookupVerificationSummary? summary;
  final int matchCount;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summaryText = _liveProgressText(preparationSummary, summary);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.manage_search, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
              Text(
                'Elapsed ${_formatElapsed(elapsed)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(value: progress),
          const SizedBox(height: 8),
          Text(description, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(
            summaryText == null
                ? '$matchCount match${matchCount == 1 ? '' : 'es'} so far'
                : '$summaryText · $matchCount match${matchCount == 1 ? '' : 'es'} so far',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 10, children: actions),
        ],
      ),
    );
  }
}

class _OperationView extends StatelessWidget {
  const _OperationView({
    required this.icon,
    required this.title,
    required this.description,
    required this.progress,
    required this.actions,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String description;
  final double? progress;
  final List<Widget> actions;
  final Widget? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(title, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 16),
                LinearProgressIndicator(value: progress),
                const SizedBox(height: 12),
                if (detail != null) ...[detail!, const SizedBox(height: 12)],
                Text(description, textAlign: TextAlign.center),
                const SizedBox(height: 24),
                Wrap(spacing: 10, runSpacing: 10, children: actions),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CurrentPreparationVideo extends StatelessWidget {
  const _CurrentPreparationVideo({
    required this.name,
    required this.path,
    required this.stage,
    required this.pipeline,
  });

  final String? name;
  final String? path;
  final String? stage;
  final String? pipeline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (name case final name?)
            Text(
              'Current video: $name',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          if (path case final path?)
            SelectableText(
              path,
              maxLines: 2,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (stage case final stage?)
            Text('Stage: $stage', style: theme.textTheme.bodySmall),
          if (pipeline case final pipeline?)
            Text('Pipeline: $pipeline', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _FailureView extends StatelessWidget {
  const _FailureView({
    required this.message,
    required this.onChoose,
    this.onRetry,
  });

  final String message;
  final VoidCallback onChoose;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline, size: 56, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: <Widget>[
                if (onRetry != null)
                  OutlinedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry preparation'),
                  ),
                FilledButton.icon(
                  onPressed: onChoose,
                  icon: const Icon(Icons.perm_media_outlined),
                  label: const Text('Choose Media'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultsView extends StatelessWidget {
  const _ResultsView({
    required this.phase,
    required this.state,
    required this.expandedQueries,
    required this.onSensitivityChanged,
    required this.onSearchAgain,
    required this.onSearchVideosFromFrames,
    required this.onRetryPreparation,
    required this.onShowPreparationIssues,
    required this.onChoose,
    required this.onToggleExpanded,
  });

  final ImageLookupResults phase;
  final ImageLookupViewState state;
  final Set<String> expandedQueries;
  final ValueChanged<DuplicateSensitivity> onSensitivityChanged;
  final VoidCallback? onSearchAgain;
  final VoidCallback? onSearchVideosFromFrames;
  final VoidCallback? onRetryPreparation;
  final VoidCallback onShowPreparationIssues;
  final VoidCallback onChoose;
  final ValueChanged<String> onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final session = phase.session;
    final theme = Theme.of(context);
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final actions = <Widget>[
                FilledButton.icon(
                  onPressed: onChoose,
                  icon: const Icon(Icons.perm_media_outlined),
                  label: const Text('New Lookup'),
                ),
                if (onSearchAgain != null)
                  OutlinedButton.icon(
                    onPressed: onSearchAgain,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Search again'),
                  ),
                if (onSearchVideosFromFrames != null)
                  Tooltip(
                    message: 'Search videos from these original query images',
                    child: OutlinedButton.icon(
                      onPressed: onSearchVideosFromFrames,
                      icon: const Icon(Icons.video_library_outlined),
                      label: const Text('Search videos from frames'),
                    ),
                  ),
                if (onRetryPreparation != null)
                  OutlinedButton.icon(
                    onPressed: onRetryPreparation,
                    icon: const Icon(Icons.build_circle_outlined),
                    label: const Text('Retry preparation'),
                  ),
                if (_preparationIssuesForSession(
                  session,
                  isHistorySnapshot: phase.isHistorySnapshot,
                ).hasIssues)
                  OutlinedButton.icon(
                    onPressed: onShowPreparationIssues,
                    icon: const Icon(Icons.report_problem_outlined),
                    label: const Text('Preparation issues'),
                  ),
              ];
              final sensitivity = SensitivitySelector(
                value: state.sensitivity,
                enabled: !phase.isHistorySnapshot,
                onChanged: onSensitivityChanged,
              );
              if (constraints.maxWidth < 1200) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    sensitivity,
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: actions),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(child: sensitivity),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: actions,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        _LookupScopeSummary(session: session),
        if (session.hasPartialCoverage ||
            (session.preparationSummary?.failedItemCount ?? 0) > 0)
          Container(
            width: double.infinity,
            color: theme.colorScheme.tertiaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Text(
              _preparationCoverageText(session),
              style: TextStyle(color: theme.colorScheme.onTertiaryContainer),
            ),
          ),
        if (session.hasStoppedVerification)
          _ResultNotice(
            color: theme.colorScheme.tertiaryContainer,
            foregroundColor: theme.colorScheme.onTertiaryContainer,
            icon: Icons.pause_circle_outline,
            message: _stoppedVerificationText(session),
          ),
        if ((session.verificationSummary?.failedVideoCount ?? 0) > 0)
          _ResultNotice(
            color: theme.colorScheme.errorContainer,
            foregroundColor: theme.colorScheme.onErrorContainer,
            icon: Icons.warning_amber_outlined,
            message: _failedVerificationText(session),
          ),
        if ((session.verificationSummary?.invalidIndexVideoCount ?? 0) > 0)
          _ResultNotice(
            color: theme.colorScheme.errorContainer,
            foregroundColor: theme.colorScheme.onErrorContainer,
            icon: Icons.rule_folder_outlined,
            message: _invalidIndexText(session),
          ),
        if (session.searchedLibraryImages == 0 &&
            !session.hasStoppedVerification)
          _ResultNotice(
            color: theme.colorScheme.errorContainer,
            foregroundColor: theme.colorScheme.onErrorContainer,
            icon: Icons.search_off,
            message:
                'No indexed '
                '${_lookupCandidateNoun(session.lookupMode, count: 0)} '
                'were searched for this lookup.',
          ),
        if (phase.isHistorySnapshot)
          Container(
            width: double.infinity,
            color: theme.colorScheme.secondaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Text(
              'Saved result snapshot from ${_formatDateTime(session.createdAt)}.',
              style: TextStyle(color: theme.colorScheme.onSecondaryContainer),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(20),
            itemCount: session.results.length,
            separatorBuilder: (_, __) => const SizedBox(height: 18),
            itemBuilder: (context, index) {
              final result = session.results[index];
              return _LookupResultRow(
                result: result,
                isExpanded: expandedQueries.contains(result.source.path),
                onToggleExpanded: () => onToggleExpanded(result.source.path),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ResultNotice extends StatelessWidget {
  const _ResultNotice({
    required this.color,
    required this.foregroundColor,
    required this.icon,
    required this.message,
  });

  final Color color;
  final Color foregroundColor;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Row(
        children: <Widget>[
          Icon(icon, color: foregroundColor, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: TextStyle(color: foregroundColor)),
          ),
        ],
      ),
    );
  }
}

class _LookupScopeSummary extends StatelessWidget {
  const _LookupScopeSummary({required this.session});

  final ImageLookupSession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mode = session.lookupMode;
    final icon = mode == MediaLookupMode.videoFromFrame
        ? Icons.video_file_outlined
        : Icons.perm_media_outlined;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Lookup scope: ${mode.label}',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  _searchedCandidateText(session),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (mode == MediaLookupMode.videoFromFrame)
                  Text(
                    '${session.lookupPrecision.label} · '
                    '${session.lookupPrecision == VideoFrameLookupPrecision.maximum ? 'Several likely scenes checked per video' : 'Five representative frames per video'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LookupResultRow extends StatelessWidget {
  const _LookupResultRow({
    required this.result,
    required this.isExpanded,
    required this.onToggleExpanded,
    this.isSearching = false,
  });

  static const int _initialMatchCount = 10;

  final ImageLookupResult result;
  final bool isSearching;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final shownMatches = isExpanded
        ? result.matches
        : result.matches.take(_initialMatchCount).toList(growable: false);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final query = SizedBox(
              width: constraints.maxWidth < 780 ? double.infinity : 260,
              child: _QueryCard(result: result),
            );
            final matches = Expanded(
              child: _MatchArea(
                result: result,
                shownMatches: shownMatches,
                isSearching: isSearching,
                isExpanded: isExpanded,
                onToggleExpanded: onToggleExpanded,
              ),
            );
            if (constraints.maxWidth < 780) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  query,
                  const SizedBox(height: 16),
                  _MatchArea(
                    result: result,
                    shownMatches: shownMatches,
                    isSearching: isSearching,
                    isExpanded: isExpanded,
                    onToggleExpanded: onToggleExpanded,
                  ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[query, const SizedBox(width: 18), matches],
            );
          },
        ),
      ),
    );
  }
}

class _QueryCard extends ConsumerWidget {
  const _QueryCard({required this.result});

  final ImageLookupResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = result.source;
    final media = _mediaFromSource(source);
    final linkedAssetStore = source.cachedAssetId == null
        ? null
        : ref.read(imageLookupAssetStoreProvider.future);
    final profileId = source.cachedAssetId == null
        ? null
        : ref.read(activeProfileIdProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text('Query', style: Theme.of(context).textTheme.titleMedium),
            const Spacer(),
            _SourceActions(
              source: source,
              assetStore: linkedAssetStore,
              profileId: profileId,
            ),
          ],
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => _showPreview(
            context,
            media,
            source: source,
            assetStore: linkedAssetStore,
            profileId: profileId,
          ),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  _LookupSourceThumbnail(source: source, media: media),
                  if (media.type == MediaType.video)
                    const _VideoThumbnailBadge(),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          source.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 3),
        Text(
          result.query == null
              ? '${_mediaTypeName(source.mediaType)} · '
                    '${formatFileSize(source.size)} · '
                    'unavailable dimensions'
              : source.mediaType == MediaType.video
              ? 'Video miniature · ${result.query!.width} × '
                    '${result.query!.height} · ${formatFileSize(source.size)} '
                    '· ${_extension(source.path)}'
              : 'Image · ${result.query!.width} × ${result.query!.height} · '
                    '${formatFileSize(source.size)} · ${_extension(source.path)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (source.originalUrl case final originalUrl?)
          Text(
            _maskedSourceWebsite(originalUrl),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          )
        else
          Text(
            p.dirname(source.path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class _LookupSourceThumbnail extends StatelessWidget {
  const _LookupSourceThumbnail({required this.source, required this.media});

  final ImageLookupSource source;
  final MediaEntity media;

  @override
  Widget build(BuildContext context) {
    if (source.cachedAssetId != null || source.originalUrl != null) {
      return Image.file(
        File(source.path),
        fit: BoxFit.cover,
        cacheWidth: 640,
        errorBuilder: (_, __, ___) => const _UnavailableImage(),
      );
    }
    return DuplicateThumbnail(media: media);
  }
}

class _MatchArea extends StatelessWidget {
  const _MatchArea({
    required this.result,
    required this.shownMatches,
    required this.isSearching,
    required this.isExpanded,
    required this.onToggleExpanded,
  });

  final ImageLookupResult result;
  final List<ImageLookupMatch> shownMatches;
  final bool isSearching;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (result.hasError) {
      return _InlineMessage(
        icon: Icons.broken_image_outlined,
        message: result.errorMessage!,
      );
    }
    if (result.matches.isEmpty) {
      return _InlineMessage(
        icon: Icons.search_off,
        message: isSearching
            ? 'Still checking this query against the indexed library…'
            : 'No matches found in the currently indexed library.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '${result.matches.length} match${result.matches.length == 1 ? '' : 'es'}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: <Widget>[
            for (final match in shownMatches)
              SizedBox(width: 220, child: _MatchCard(match: match)),
          ],
        ),
        if (result.matches.length > _LookupResultRow._initialMatchCount) ...[
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: onToggleExpanded,
            icon: Icon(isExpanded ? Icons.expand_less : Icons.expand_more),
            label: Text(
              isExpanded
                  ? 'Show closest 10'
                  : 'Show all ${result.matches.length} matches',
            ),
          ),
        ],
      ],
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.match});

  final ImageLookupMatch match;

  @override
  Widget build(BuildContext context) {
    final candidate = match.candidate;
    final media = candidate.media;
    final theme = Theme.of(context);
    final collectionSelection = CollectionResultSelectionScope.maybeOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            GestureDetector(
              onTap: () => _showPreview(
                context,
                media,
                startAt: match.matchedVideoFrame?.timestamp,
              ),
              child: SizedBox(
                height: 170,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    DuplicateThumbnail(
                      media: media,
                      videoPositionFraction:
                          match.matchedVideoFrame?.positionPercent == null
                          ? null
                          : match.matchedVideoFrame!.positionPercent / 100,
                    ),
                    if (media.type == MediaType.video)
                      const _VideoThumbnailBadge(),
                    if (collectionSelection != null)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Tooltip(
                          message: 'Select for collection',
                          child: Checkbox(
                            semanticLabel:
                                'Select ${media.name} for collection',
                            value: collectionSelection.selectedMediaIds
                                .contains(media.id),
                            onChanged: (selected) =>
                                collectionSelection.onChanged(
                                  CollectionSelectionItem(
                                    media,
                                    timestampMs: match
                                        .matchedVideoFrame
                                        ?.timestamp
                                        .inMilliseconds,
                                  ),
                                  selected == true,
                                ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          media.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        Text(
                          media.type == MediaType.video
                              ? 'Video miniature · ${candidate.width} × '
                                    '${candidate.height} · '
                                    '${formatFileSize(media.size)}'
                              : 'Image · ${candidate.width} × '
                                    '${candidate.height} · '
                                    '${formatFileSize(media.size)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        if (match.matchedVideoFrame case final frame?)
                          Text(
                            match.visionDistance == null
                                ? 'Matched around ${_formatDuration(frame.timestamp)} '
                                      '· ${frame.positionPercent}%'
                                : 'Matched at ${_formatDuration(frame.timestamp, includeMilliseconds: true)} '
                                      '· Vision ${match.visionDistance!.toStringAsFixed(3)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        Text(
                          _formatDate(media.lastModified),
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          p.dirname(media.path),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _MediaActions(
                    media: media,
                    startAt: match.matchedVideoFrame?.timestamp,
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

class _MediaActions extends StatelessWidget {
  const _MediaActions({required this.media, this.startAt});

  final MediaEntity media;
  final Duration? startAt;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Read-only actions',
      onSelected: (value) {
        switch (value) {
          case 'preview':
            _showPreview(context, media, startAt: startAt);
          case 'directory':
            unawaited(revealMediaInLibrary(context, media));
          case 'reveal':
            unawaited(revealMediaInFinder(context, media));
          case 'copy':
            unawaited(copyMediaPath(context, media));
          case 'similar':
            unawaited(openSimilarMediaSearch(context, media: media));
        }
      },
      itemBuilder: (context) => <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(value: 'preview', child: Text('Preview')),
        if (Platform.isMacOS)
          const PopupMenuItem<String>(
            value: 'similar',
            child: Text('Search for Similar Media'),
          ),
        const PopupMenuItem<String>(
          value: 'directory',
          child: Text('Go to directory'),
        ),
        const PopupMenuItem<String>(
          value: 'reveal',
          child: Text('Reveal in Finder'),
        ),
        const PopupMenuItem<String>(value: 'copy', child: Text('Copy Path')),
      ],
    );
  }
}

class _SourceActions extends StatelessWidget {
  const _SourceActions({required this.source, this.assetStore, this.profileId});

  final ImageLookupSource source;
  final Future<ImageLookupAssetStore>? assetStore;
  final String? profileId;

  @override
  Widget build(BuildContext context) {
    final isLinked = source.originalUrl != null;
    return PopupMenuButton<String>(
      tooltip: 'Read-only actions',
      onSelected: (value) async {
        switch (value) {
          case 'preview':
            _showPreview(
              context,
              _mediaFromSource(source),
              source: source,
              assetStore: assetStore,
              profileId: profileId,
            );
          case 'copy':
            await Clipboard.setData(
              ClipboardData(text: source.originalUrl ?? source.path),
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(isLinked ? 'Image link copied' : 'Path copied'),
                ),
              );
            }
          case 'directory':
            await revealMediaInLibrary(context, _mediaFromSource(source));
          case 'reveal':
            try {
              await BookmarkService.instance.revealInFinder(
                source.path,
                bookmarkData: source.bookmarkData,
              );
            } catch (error) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Could not reveal image: $error')),
                );
              }
            }
        }
      },
      itemBuilder: (context) => isLinked
          ? const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'preview', child: Text('Preview')),
              PopupMenuItem<String>(
                value: 'copy',
                child: Text('Copy image link'),
              ),
            ]
          : const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'preview', child: Text('Preview')),
              PopupMenuItem<String>(
                value: 'directory',
                child: Text('Go to directory'),
              ),
              PopupMenuItem<String>(
                value: 'reveal',
                child: Text('Reveal in Finder'),
              ),
              PopupMenuItem<String>(value: 'copy', child: Text('Copy Path')),
            ],
    );
  }
}

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 220),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 42, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _UnavailableImage extends StatelessWidget {
  const _UnavailableImage();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.broken_image_outlined, size: 42),
            SizedBox(height: 8),
            Text('Unavailable'),
          ],
        ),
      ),
    );
  }
}

class _VideoThumbnailBadge extends StatelessWidget {
  const _VideoThumbnailBadge();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.videocam_outlined, size: 16, color: Colors.white),
            SizedBox(width: 4),
            Text('Video', style: TextStyle(color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay({required this.mode});

  final MediaLookupMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.primary.withValues(alpha: 0.18),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 28),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.colorScheme.primary, width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.add_photo_alternate_outlined, size: 56),
              const SizedBox(height: 12),
              Text(
                mode == MediaLookupMode.videoFromFrame
                    ? 'Drop image frames to search indexed videos'
                    : 'Drop images or videos to start a new lookup',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryDialog extends StatefulWidget {
  const _HistoryDialog({
    required this.state,
    required this.onOpen,
    required this.onDelete,
    required this.onClear,
  });

  final ImageLookupViewState state;
  final ValueChanged<ImageLookupSession> onOpen;
  final Future<void> Function(String sessionId) onDelete;
  final Future<void> Function() onClear;

  @override
  State<_HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<_HistoryDialog> {
  late final List<ImageLookupSession> _history = List<ImageLookupSession>.from(
    widget.state.history,
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Lookup History'),
      content: SizedBox(
        width: 560,
        height: 440,
        child: widget.state.isHistoryLoading
            ? const Center(child: CircularProgressIndicator())
            : _history.isEmpty
            ? const Center(child: Text('No saved lookup sessions.'))
            : ListView.separated(
                itemCount: _history.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final session = _history[index];
                  return ListTile(
                    leading: const Icon(Icons.perm_media_outlined),
                    title: Text(
                      '${session.queryCount} quer${session.queryCount == 1 ? 'y' : 'ies'} · '
                      '${session.matchCount} match${session.matchCount == 1 ? '' : 'es'}',
                    ),
                    subtitle: Text(
                      '${_formatDateTime(session.createdAt)} · '
                      '${session.lookupMode.label} · '
                      '${session.lookupMode == MediaLookupMode.videoFromFrame ? '${session.lookupPrecision.label} · ' : ''}'
                      '${_searchedCandidateText(session)} · '
                      '${session.sensitivity.label}'
                      '${session.preparationFailureCount > 0 ? ' · ${session.preparationFailureCount} preparation ${session.preparationFailureCount == 1 ? 'failure' : 'failures'}' : ''}'
                      '${session.hasPartialCoverage ? ' · partial index coverage' : ''}'
                      '${session.hasStoppedVerification ? ' · stopped early' : ''}',
                    ),
                    onTap: () => widget.onOpen(session),
                    trailing: IconButton(
                      tooltip: 'Delete history entry',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await widget.onDelete(session.id);
                        if (mounted) {
                          setState(() => _history.removeAt(index));
                        }
                      },
                    ),
                  );
                },
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _history.isEmpty
              ? null
              : () async {
                  await widget.onClear();
                  if (mounted) {
                    setState(_history.clear);
                  }
                },
          child: const Text('Clear All'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _VideoPreviewDialog extends StatefulWidget {
  const _VideoPreviewDialog({required this.media, this.startAt});

  final MediaEntity media;
  final Duration? startAt;

  @override
  State<_VideoPreviewDialog> createState() => _VideoPreviewDialogState();
}

class _VideoPreviewDialogState extends State<_VideoPreviewDialog> {
  late final VideoPlayerController _controller;
  late final Future<void> _initialization;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.media.path));
    _initialization = _initialize();
  }

  Future<void> _initialize() async {
    await _controller.initialize();
    final startAt = widget.startAt;
    if (startAt == null) {
      return;
    }
    final duration = _controller.value.duration;
    final target = startAt > duration ? duration : startAt;
    await _controller.seekTo(target);
    await _controller.play();
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: Colors.black,
      child: Stack(
        children: <Widget>[
          Center(
            child: FutureBuilder<void>(
              future: _initialization,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const CircularProgressIndicator();
                }
                if (snapshot.hasError || !_controller.value.isInitialized) {
                  return const _UnavailableImage();
                }
                return AspectRatio(
                  aspectRatio: _controller.value.aspectRatio,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      VideoPlayer(_controller),
                      IconButton.filled(
                        iconSize: 42,
                        tooltip: _controller.value.isPlaying ? 'Pause' : 'Play',
                        onPressed: () async {
                          if (_controller.value.isPlaying) {
                            await _controller.pause();
                          } else {
                            await _controller.play();
                          }
                          if (mounted) {
                            setState(() {});
                          }
                        },
                        icon: Icon(
                          _controller.value.isPlaying
                              ? Icons.pause
                              : Icons.play_arrow,
                        ),
                      ),
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: VideoProgressIndicator(
                          _controller,
                          allowScrubbing: true,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filled(
              tooltip: 'Close preview',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    );
  }
}

MediaEntity _mediaFromSource(ImageLookupSource source) {
  return MediaEntity(
    id: source.path,
    path: source.path,
    name: source.name,
    type: source.mediaType,
    size: source.size,
    lastModified: source.lastModified,
    tagIds: const <String>[],
    directoryId: p.dirname(source.path),
    bookmarkData: source.bookmarkData,
  );
}

void _showPreview(
  BuildContext context,
  MediaEntity media, {
  Duration? startAt,
  ImageLookupSource? source,
  Future<ImageLookupAssetStore>? assetStore,
  String? profileId,
}) {
  if (media.type == MediaType.video) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (context) => _VideoPreviewDialog(media: media, startAt: startAt),
    );
    return;
  }
  if (source?.cachedAssetId != null &&
      assetStore != null &&
      profileId != null) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (context) => _LinkedImagePreviewDialog(
        media: media,
        source: source!,
        assetStore: assetStore,
        profileId: profileId,
      ),
    );
    return;
  }
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.88),
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: Colors.transparent,
      child: Stack(
        children: <Widget>[
          InteractiveViewer(
            minScale: 0.5,
            maxScale: 8,
            child: Center(
              child: Image.file(
                File(media.path),
                errorBuilder: (_, __, ___) => const _UnavailableImage(),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filled(
              tooltip: 'Close preview',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Keeps a linked image pinned while its preview route is outliving its query.
class _LinkedImagePreviewDialog extends StatefulWidget {
  const _LinkedImagePreviewDialog({
    required this.media,
    required this.source,
    required this.assetStore,
    required this.profileId,
  });

  final MediaEntity media;
  final ImageLookupSource source;
  final Future<ImageLookupAssetStore> assetStore;
  final String profileId;

  @override
  State<_LinkedImagePreviewDialog> createState() =>
      _LinkedImagePreviewDialogState();
}

class _LinkedImagePreviewDialogState extends State<_LinkedImagePreviewDialog> {
  late final Future<ImageLookupAssetLease?> _leaseFuture;
  ImageLookupAssetStore? _resolvedStore;
  ImageLookupAssetLease? _lease;
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    _leaseFuture = _acquireLease();
  }

  Future<ImageLookupAssetLease?> _acquireLease() async {
    try {
      final assetId = widget.source.cachedAssetId;
      if (assetId == null) {
        return null;
      }
      final store = await widget.assetStore;
      if (!mounted || _isDisposed) {
        return null;
      }
      final lease = await store.acquire(
        profileId: widget.profileId,
        assetId: assetId,
        ownerId: 'image-preview:${identityHashCode(this)}',
      );
      if (!mounted || _isDisposed) {
        try {
          await store.release(lease);
        } catch (_) {
          // The asset store treats release as best effort during route close.
        }
        return null;
      }
      _resolvedStore = store;
      _lease = lease;
      return lease;
    } catch (_) {
      // The query may have been deleted or its managed copy may be missing.
      // The preview still renders the bounded local file error state.
      return null;
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    final store = _resolvedStore;
    final lease = _lease;
    if (store != null && lease != null) {
      unawaited(_releaseLease(store, lease));
    }
    super.dispose();
  }

  Future<void> _releaseLease(
    ImageLookupAssetStore store,
    ImageLookupAssetLease lease,
  ) async {
    try {
      await store.release(lease);
    } catch (_) {
      // Preview cleanup must not surface an unhandled route-close error.
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ImageLookupAssetLease?>(
      future: _leaseFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return Dialog(
          insetPadding: const EdgeInsets.all(24),
          backgroundColor: Colors.transparent,
          child: Stack(
            children: <Widget>[
              InteractiveViewer(
                minScale: 0.5,
                maxScale: 8,
                child: Center(
                  child: Image.file(
                    File(widget.media.path),
                    errorBuilder: (_, __, ___) => const _UnavailableImage(),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filled(
                  tooltip: 'Close preview',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

String _extension(String path) {
  final extension = p.extension(path);
  return extension.isEmpty ? 'FILE' : extension.substring(1).toUpperCase();
}

String _maskedSourceWebsite(String originalUrl) {
  final uri = Uri.tryParse(originalUrl);
  if (uri == null || uri.host.isEmpty) {
    return 'Linked image';
  }
  final query = uri.queryParameters.keys.map((key) => '$key=•••').join('&');
  final path = uri.path.isEmpty ? '/' : uri.path;
  return '${uri.scheme}://${uri.host}$path${query.isEmpty ? '' : '?$query'}';
}

String _mediaTypeName(MediaType mediaType) {
  return mediaType == MediaType.video ? 'Video' : 'Image';
}

String _lookupCandidateNoun(MediaLookupMode mode, {required int count}) {
  if (mode == MediaLookupMode.videoFromFrame) {
    return count == 1 ? 'video' : 'videos';
  }
  return count == 1 ? 'media item' : 'media items';
}

String _searchedCandidateText(ImageLookupSession session) {
  return 'Searched ${session.searchedLibraryImages} indexed '
      '${_lookupCandidateNoun(session.lookupMode, count: session.searchedLibraryImages)}';
}

PreparationIssuesViewData _preparationIssuesForSession(
  ImageLookupSession session, {
  required bool isHistorySnapshot,
}) {
  final summary = session.preparationSummary;
  if (summary == null) {
    return PreparationIssuesViewData(isHistorySnapshot: isHistorySnapshot);
  }
  return PreparationIssuesViewData.fromSummary(
    summary,
    isHistorySnapshot: isHistorySnapshot,
  );
}

String? _currentVideoText(DuplicateScanProgress progress) {
  final name = progress.currentVideoName;
  final path = progress.currentVideoPath;
  if (name == null && path == null) {
    return null;
  }
  if (name == null || name.isEmpty) {
    return path;
  }
  if (path == null || path.isEmpty || path == name) {
    return 'Video: $name';
  }
  return 'Video: $name ($path)';
}

String? _preparationStageText(DuplicateScanProgress progress) {
  final stage = progress.stage;
  if (stage == null) {
    return null;
  }
  return stage.label;
}

String _preparationPipelineText(VideoPreparationPipeline pipeline) {
  return switch (pipeline) {
    VideoPreparationPipeline.mediaMatches => 'Media matches',
    VideoPreparationPipeline.standard => 'Standard precision',
    VideoPreparationPipeline.maximum => 'Maximum precision',
  };
}

String _preparationCoverageText(ImageLookupSession session) {
  final summary = session.preparationSummary;
  final count = summary?.failedItemCount ?? 0;
  final noun = _lookupCandidateNoun(
    session.lookupMode,
    count: session.searchedLibraryImages,
  );
  final coverage =
      'These results cover ${session.searchedLibraryImages} '
      'currently indexed $noun and may be incomplete.';
  if (count > 0) {
    final itemNoun = count == 1 ? 'library item could' : 'library items could';
    final skipped = summary?.wasSkipped == true
        ? 'Library preparation was skipped after '
              '$count $itemNoun not be prepared. '
        : '$count $itemNoun not be prepared. ';
    return skipped + coverage;
  }
  if (summary?.wasSkipped == true || summary == null) {
    return 'Library preparation was skipped. $coverage';
  }
  return 'Library preparation is incomplete. $coverage';
}

int _accumulatedMatchCount(List<ImageLookupResult> results) {
  return results.fold<int>(0, (total, result) => total + result.matches.length);
}

String _formatDate(DateTime date) {
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

String _formatDateTime(DateTime date) {
  final local = date.toLocal();
  return '${_formatDate(local)} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

String _formatDuration(Duration duration, {bool includeMilliseconds = false}) {
  final totalSeconds = duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    final value =
        '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
    return includeMilliseconds ? '$value.${_milliseconds(duration)}' : value;
  }
  final value =
      '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
  return includeMilliseconds ? '$value.${_milliseconds(duration)}' : value;
}

String _milliseconds(Duration duration) {
  return duration.inMilliseconds.remainder(1000).toString().padLeft(3, '0');
}

String _formatElapsed(Duration duration) {
  final totalSeconds = duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}'
        ':${minutes.toString().padLeft(2, '0')}'
        ':${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}'
      ':${seconds.toString().padLeft(2, '0')}';
}

String? _verificationProgressText(ImageLookupVerificationSummary? summary) {
  if (summary == null || summary.eligibleVideoCount <= 0) {
    return null;
  }
  final completedVideoCount =
      (summary.verifiedVideoCount +
              summary.failedVideoCount +
              summary.invalidIndexVideoCount)
          .clamp(0, summary.eligibleVideoCount);
  final parts = <String>[
    'Checked $completedVideoCount of '
        '${summary.eligibleVideoCount} videos',
  ];
  if (summary.verifiedVideoCount > 0) {
    parts.add('${summary.verifiedVideoCount} verified');
  }
  if (summary.failedVideoCount > 0) {
    parts.add('${summary.failedVideoCount} unavailable');
  }
  if (summary.invalidIndexVideoCount > 0) {
    parts.add('${summary.invalidIndexVideoCount} skipped');
  }
  return parts.join(' · ');
}

String? _liveProgressText(
  ImageLookupPreparationSummary? preparationSummary,
  ImageLookupVerificationSummary? verificationSummary,
) {
  final parts = <String>[];
  final preparation = preparationSummary;
  if (preparation != null) {
    if (preparation.failedItemCount > 0) {
      final noun = preparation.failedItemCount == 1
          ? 'library item could not be prepared'
          : 'library items could not be prepared';
      parts.add('${preparation.failedItemCount} $noun');
    }
    if (preparation.wasSkipped) {
      parts.add('preparation skipped');
    }
  }
  final verification = _verificationProgressText(verificationSummary);
  if (verification != null) {
    parts.add(verification);
  }
  return parts.isEmpty ? null : parts.join(' · ');
}

String _stoppedVerificationText(ImageLookupSession session) {
  final summary = session.verificationSummary;
  if (summary == null || summary.eligibleVideoCount <= 0) {
    return 'Verification was stopped. The results below are partial.';
  }
  final completedVideoCount =
      (summary.verifiedVideoCount +
              summary.failedVideoCount +
              summary.invalidIndexVideoCount)
          .clamp(0, summary.eligibleVideoCount);
  return 'Verification was stopped after checking '
      '$completedVideoCount of ${summary.eligibleVideoCount} '
      'eligible videos. The results below are partial.';
}

String _failedVerificationText(ImageLookupSession session) {
  final count = session.verificationSummary?.failedVideoCount ?? 0;
  return '$count ${count == 1 ? 'video could not' : 'videos could not'} '
      'be checked. Other results remain available.';
}

String _invalidIndexText(ImageLookupSession session) {
  final count = session.verificationSummary?.invalidIndexVideoCount ?? 0;
  return '$count ${count == 1 ? 'video index was' : 'video indexes were'} '
      'not valid and ${count == 1 ? 'was' : 'were'} skipped.';
}
