import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collection_lifecycle_providers.dart';

/// Persistent progress, pause/resume, retry, and issue access for opted-in work.
class CollectionAnalysisProgressPanel extends ConsumerStatefulWidget {
  const CollectionAnalysisProgressPanel({super.key});

  @override
  ConsumerState<CollectionAnalysisProgressPanel> createState() =>
      _CollectionAnalysisProgressPanelState();
}

class _CollectionAnalysisProgressPanelState
    extends ConsumerState<CollectionAnalysisProgressPanel> {
  bool _showJobs = false;

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(collectionAnalysisProgressProvider);
    return progress.when(
      data: (snapshot) {
        if (snapshot.jobs.isEmpty) {
          return const SizedBox.shrink();
        }
        final countsByStatus = <CollectionAnalysisJobStatus, int>{
          for (final status in CollectionAnalysisJobStatus.values)
            status: snapshot.jobs.where((job) => job.status == status).length,
        };
        final currentJob = _primaryJob(snapshot.jobs);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.auto_awesome_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'On-device analysis',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      IconButton(
                        key: const Key('analysis-update-button'),
                        tooltip: 'Update analysis',
                        onPressed: () => _updateAnalysis(ref, context),
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: <Widget>[
                      Text('${snapshot.jobs.length} jobs'),
                      for (final status in CollectionAnalysisJobStatus.values)
                        if (countsByStatus[status]! > 0)
                          Text(
                            '${countsByStatus[status]} ${status.name}',
                            key: Key('analysis-status-count-${status.name}'),
                          ),
                    ],
                  ),
                  if (currentJob != null) _CurrentJobSummary(job: currentJob),
                  if (_showJobs)
                    SizedBox(
                      key: const Key('analysis-job-details-viewport'),
                      height: _detailsHeight(context),
                      child: ListView.builder(
                        key: const Key('analysis-job-details-scroll'),
                        padding: EdgeInsets.zero,
                        itemCount: snapshot.jobs.length,
                        itemBuilder: (context, index) {
                          final job = snapshot.jobs[index];
                          return _buildJobRow(context, ref, snapshot, job);
                        },
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      key: const Key('analysis-progress-details-toggle'),
                      onPressed: () => setState(() => _showJobs = !_showJobs),
                      icon: Icon(
                        _showJobs ? Icons.expand_less : Icons.expand_more,
                      ),
                      label: Text(
                        _showJobs
                            ? 'Hide jobs'
                            : 'Show all jobs (${snapshot.jobs.length})',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (error, _) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Card(
          child: ListTile(
            leading: Icon(
              Icons.error_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            title: const Text('Analysis status unavailable'),
            subtitle: Text(
              '$error',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: TextButton(
              onPressed: () async {
                try {
                  await ref
                      .read(collectionAnalysisLifecycleProvider)
                      .activate(ref.read(activeProfileIdProvider));
                } catch (retryError) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Could not retry collection recovery: $retryError',
                        ),
                      ),
                    );
                  }
                }
              },
              child: const Text('Retry'),
            ),
          ),
        ),
      ),
    );
  }

  double _detailsHeight(BuildContext context) =>
      (MediaQuery.sizeOf(context).height * 0.26).clamp(112, 192).toDouble();

  CollectionAnalysisJobProgress? _primaryJob(
    List<CollectionAnalysisJobProgress> jobs,
  ) {
    for (final status in <CollectionAnalysisJobStatus>[
      CollectionAnalysisJobStatus.running,
      CollectionAnalysisJobStatus.paused,
      CollectionAnalysisJobStatus.queued,
    ]) {
      for (final job in jobs.reversed) {
        if (job.status == status) {
          return job;
        }
      }
    }
    return jobs.isEmpty ? null : jobs.last;
  }

  Widget _buildJobRow(
    BuildContext context,
    WidgetRef ref,
    CollectionAnalysisProgress snapshot,
    CollectionAnalysisJobProgress job,
  ) => _AnalysisJobProgressRow(
    key: ValueKey<String>('analysis-job-row-${job.jobId}'),
    job: job,
    onPause: () => _runAction(
      context,
      () => ref
          .read(collectionAnalysisCoordinatorProvider)
          .pause(profileId: snapshot.profileId, jobId: job.jobId),
    ),
    onResume: () => _runAction(
      context,
      () => ref
          .read(collectionAnalysisCoordinatorProvider)
          .resume(profileId: snapshot.profileId, jobId: job.jobId),
    ),
    onRetry: () => _runAction(
      context,
      () => ref
          .read(collectionAnalysisCoordinatorProvider)
          .retryFailed(profileId: snapshot.profileId, jobId: job.jobId),
    ),
    onIssues: () => showDialog<void>(
      context: context,
      builder: (_) => CollectionAnalysisIssuesDialog(
        profileId: snapshot.profileId,
        jobKind: job.kind,
      ),
    ),
  );

  Future<void> _updateAnalysis(WidgetRef ref, BuildContext context) async {
    final profileId = ref.read(activeProfileIdProvider);
    try {
      if (!await _lifecycleIsReady(context, profileId)) {
        return;
      }
      final coordinator = ref.read(collectionAnalysisCoordinatorProvider);
      final selection = await coordinator.getSelection(profileId: profileId);
      if (selection == null || !selection.hasEnabledCapability) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Choose analysis options first.')),
          );
        }
        return;
      }
      await coordinator.start(profileId: profileId, selection: selection);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update analysis: $error')),
        );
      }
    }
  }

  Future<void> _runAction(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final profileId = container.read(activeProfileIdProvider);
      if (!await _lifecycleIsReadyFromContainer(
        container,
        context,
        profileId,
      )) {
        return;
      }
      await action();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update analysis: $error')),
        );
      }
    }
  }

  Future<bool> _lifecycleIsReady(BuildContext context, String profileId) =>
      _lifecycleIsReadyFromContainer(
        ProviderScope.containerOf(context, listen: false),
        context,
        profileId,
      );

  Future<bool> _lifecycleIsReadyFromContainer(
    ProviderContainer container,
    BuildContext context,
    String profileId,
  ) async {
    final state = await container.read(
      collectionLifecycleStatusProvider.future,
    );
    if (state.profileId == profileId && state.ready) {
      return true;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            state.issues.isNotEmpty
                ? state.issues.join(' · ')
                : 'Wait for collection recovery to finish before this action.',
          ),
        ),
      );
    }
    return false;
  }
}

class _CurrentJobSummary extends StatelessWidget {
  const _CurrentJobSummary({required this.job});

  final CollectionAnalysisJobProgress job;

  @override
  Widget build(BuildContext context) {
    final counters = job.counters;
    final currentFile = _currentFileName(job.currentPath);
    final kind = switch (job.kind) {
      CollectionAnalysisJobKind.subjects => 'Categories',
      CollectionAnalysisJobKind.people => 'People',
      CollectionAnalysisJobKind.reconciliation => 'Reconciliation',
    };
    final details = <String>[
      if (currentFile case final file?) file,
      if (job.currentStage case final stage?) stage,
    ].join(' · ');
    return Padding(
      key: const Key('analysis-current-job-summary'),
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$kind · ${job.status.name} · ${counters.scanned} scanned · '
            '${counters.reused} reused · ${counters.failed} failed',
            key: const Key('analysis-current-job-counters'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (details.isNotEmpty)
            Text(
              details,
              key: const Key('analysis-current-job-detail'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  String? _currentFileName(String? path) {
    if (path == null || path.isEmpty) {
      return null;
    }
    final segments = path
        .split(RegExp(r'[/\\]'))
        .where((segment) => segment.isNotEmpty);
    return segments.isEmpty ? null : segments.last;
  }
}

class _AnalysisJobProgressRow extends StatelessWidget {
  const _AnalysisJobProgressRow({
    super.key,
    required this.job,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onIssues,
  });

  final CollectionAnalysisJobProgress job;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRetry;
  final VoidCallback onIssues;

  @override
  Widget build(BuildContext context) {
    final status = job.status.name;
    final counters = job.counters;
    final active =
        job.status == CollectionAnalysisJobStatus.running ||
        job.status == CollectionAnalysisJobStatus.queued;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  Text(
                    job.kind == CollectionAnalysisJobKind.subjects
                        ? 'Suggested categories'
                        : job.kind == CollectionAnalysisJobKind.people
                        ? 'People'
                        : 'Reconciliation',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(status),
                  ),
                  Text('${counters.scanned} scanned'),
                  if (counters.reused > 0) Text('${counters.reused} reused'),
                  if (counters.failed > 0) Text('${counters.failed} failed'),
                  if (counters.excluded > 0)
                    Text('${counters.excluded} excluded'),
                  if (counters.noFace > 0) Text('${counters.noFace} no face'),
                  if (counters.lowQuality > 0)
                    Text('${counters.lowQuality} low quality'),
                ],
              ),
              if (job.currentPath != null || job.currentStage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    <String>[
                      if (job.currentStage case final stage?) stage,
                      if (job.currentPath case final path?) path,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (job.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    '${job.errorStage ?? 'Analysis'}: ${job.errorMessage}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Wrap(
                spacing: 4,
                runSpacing: 0,
                children: <Widget>[
                  if (active)
                    TextButton.icon(
                      key: Key('analysis-job-pause-${job.jobId}'),
                      onPressed: onPause,
                      icon: const Icon(Icons.pause, size: 18),
                      label: const Text('Pause'),
                    ),
                  if (job.status == CollectionAnalysisJobStatus.paused)
                    TextButton.icon(
                      key: Key('analysis-job-resume-${job.jobId}'),
                      onPressed: onResume,
                      icon: const Icon(Icons.play_arrow, size: 18),
                      label: const Text('Resume'),
                    ),
                  if (counters.failed > 0 && !active)
                    TextButton.icon(
                      key: Key('analysis-job-retry-${job.jobId}'),
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Retry failures'),
                    ),
                  TextButton.icon(
                    key: Key('analysis-job-issues-${job.jobId}'),
                    onPressed: onIssues,
                    icon: const Icon(Icons.report_outlined, size: 18),
                    label: const Text('Issues'),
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

/// Pages persisted issues by job kind without materializing every failure.
class CollectionAnalysisIssuesDialog extends StatefulWidget {
  const CollectionAnalysisIssuesDialog({
    super.key,
    required this.profileId,
    required this.jobKind,
  });

  final String profileId;
  final CollectionAnalysisJobKind jobKind;

  @override
  State<CollectionAnalysisIssuesDialog> createState() =>
      _CollectionAnalysisIssuesDialogState();
}

class _CollectionAnalysisIssuesDialogState
    extends State<CollectionAnalysisIssuesDialog> {
  static const int _pageSize = 100;

  final List<CollectionAnalysisIssue> _issues = <CollectionAnalysisIssue>[];
  String? _cursor;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadNext);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return AlertDialog(
      title: const Text('Analysis issues'),
      content: SizedBox(
        width: (size.width - 48).clamp(280.0, 680.0).toDouble(),
        height: (size.height - 180).clamp(280.0, 560.0).toDouble(),
        child: _buildIssueList(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildIssueList() {
    final error = _error;
    if (error != null) {
      return Center(child: Text(error, textAlign: TextAlign.center));
    }
    if (_issues.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_issues.isEmpty) {
      return const Center(child: Text('No issues recorded for this stage.'));
    }
    return ListView.builder(
      itemCount: _issues.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _issues.length) {
          return Center(
            child: TextButton(
              onPressed: _loading ? null : _loadNext,
              child: Text(_loading ? 'Loading…' : 'Load more issues'),
            ),
          );
        }
        final issue = _issues[index];
        return ListTile(
          leading: Icon(
            issue.retryable
                ? Icons.warning_amber_outlined
                : Icons.error_outline,
          ),
          title: Text(
            '${issue.stage} · ${issue.retryable ? 'retryable' : 'not retryable'}',
          ),
          subtitle: Text(
            <String>[
              if (issue.path != null) issue.path!,
              issue.message,
            ].join('\n'),
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
          ),
          isThreeLine: issue.path != null,
        );
      },
    );
  }

  Future<void> _loadNext() async {
    if (_loading || !_hasMore) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final repository = container.read(
        collectionAnalysisIssueRepositoryProvider,
      );
      final page = await repository.pageIssues(
        profileId: widget.profileId,
        jobKind: widget.jobKind,
        afterIssueId: _cursor,
        limit: _pageSize,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _issues.addAll(page.issues);
        _cursor = page.nextIssueId;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not load issues: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }
}
