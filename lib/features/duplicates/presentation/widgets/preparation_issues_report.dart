import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../../../core/services/bookmark_service.dart';
import '../models/preparation_issue_view_data.dart';

/// Displays the preparation failures excluded from one lookup.
///
/// The list is deliberately built with [ListView.builder]. A large library can
/// have many unavailable videos, and opening diagnostics must not create a
/// widget for every record at once.
class PreparationIssuesReport extends StatelessWidget {
  const PreparationIssuesReport({
    required this.data,
    this.onRetry,
    this.onGoToDirectory,
    super.key,
  });

  final PreparationIssuesViewData data;
  final VoidCallback? onRetry;
  final Future<void> Function(PreparationIssueViewData issue)? onGoToDirectory;

  /// Opens the report in a bounded dialog.
  static Future<void> show(
    BuildContext context, {
    required PreparationIssuesViewData data,
    VoidCallback? onRetry,
    Future<void> Function(PreparationIssueViewData issue)? onGoToDirectory,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: PreparationIssuesReport(
          data: data,
          onRetry: onRetry,
          onGoToDirectory: onGoToDirectory,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.report_problem_outlined,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Preparation issues',
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _summaryText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (data.storageWarning case final warning?) ...[
              const SizedBox(height: 12),
              _WarningBanner(message: warning),
            ],
            const SizedBox(height: 14),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: data.issues.length + 1,
                itemBuilder: (context, index) {
                  if (index < data.issues.length) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PreparationIssueCard(
                        issue: data.issues[index],
                        onGoToDirectory: onGoToDirectory,
                      ),
                    );
                  }
                  return _ReportFooter(
                    hasIssues: data.hasIssues,
                    onRetry: onRetry,
                    isHistorySnapshot: data.isHistorySnapshot,
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _summaryText {
    final newCount = data.newFailureCount;
    final retriedPreviousCount = data.retriedPreviousFailureCount;
    final excludedCount = data.previouslyExcludedCount;
    if (newCount == 0 && retriedPreviousCount == 0 && excludedCount == 0) {
      if (data.storageWarning != null) {
        return 'Preparation completed, but diagnostic details could not be '
            'fully saved.';
      }
      return 'Every video in this preparation pass was available.';
    }
    final parts = <String>[];
    if (newCount > 0) {
      parts.add('$newCount new ${_failureNoun(newCount)}');
    }
    if (retriedPreviousCount > 0) {
      parts.add('$retriedPreviousCount previously failed and failed again');
    }
    if (excludedCount > 0) {
      parts.add('$excludedCount previously failed and not retried');
    }
    return '${parts.join(' · ')}. These videos were excluded from matching.';
  }
}

class _ReportFooter extends StatelessWidget {
  const _ReportFooter({
    required this.hasIssues,
    required this.onRetry,
    required this.isHistorySnapshot,
  });

  final bool hasIssues;
  final VoidCallback? onRetry;
  final bool isHistorySnapshot;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!hasIssues)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text('No preparation issues have been recorded.'),
              ),
            ),
          const _RecoveryGuidance(),
          const SizedBox(height: 10),
          if (onRetry != null && !isHistorySnapshot)
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry failed'),
              ),
            ),
        ],
      ),
    );
  }
}

class _PreparationIssueCard extends StatelessWidget {
  const _PreparationIssueCard({required this.issue, this.onGoToDirectory});

  final PreparationIssueViewData issue;
  final Future<void> Function(PreparationIssueViewData issue)? onGoToDirectory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(
                    issue.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                Chip(
                  avatar: Icon(
                    issue.isNew ? Icons.error_outline : Icons.history,
                    size: 16,
                  ),
                  label: Text(issue.freshnessLabel),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 4),
            SelectableText(
              issue.path,
              maxLines: 3,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                _MetadataChip(label: 'Mode: ${issue.mode}'),
                _MetadataChip(label: 'Stage: ${issue.stage}'),
                _MetadataChip(label: issue.frameCoverageText),
                _MetadataChip(
                  label: 'Attempted ${_formatDateTime(issue.attemptedAt)}',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(issue.explanation),
            const SizedBox(height: 6),
            Text(
              issue.diagnosticDetails,
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () => unawaited(_goToDirectory(context)),
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('Go to directory'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      unawaited(_copy(context, issue.path, 'Path copied')),
                  icon: const Icon(Icons.content_copy),
                  label: const Text('Copy path'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(
                    _copy(
                      context,
                      issue.diagnosticDetails,
                      'Diagnostic details copied',
                    ),
                  ),
                  icon: const Icon(Icons.notes_outlined),
                  label: const Text('Copy diagnostic details'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _goToDirectory(BuildContext context) async {
    final callback = onGoToDirectory;
    if (callback != null) {
      try {
        await callback(issue);
      } catch (error) {
        if (context.mounted) {
          _showMessage(context, 'Could not open the directory: $error');
        }
      }
      return;
    }
    try {
      await BookmarkService.instance.revealInFinder(p.dirname(issue.path));
    } catch (error) {
      if (context.mounted) {
        _showMessage(context, 'Could not open the directory: $error');
      }
    }
  }

  Future<void> _copy(BuildContext context, String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) {
      _showMessage(context, message);
    }
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _MetadataChip extends StatelessWidget {
  const _MetadataChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _WarningBanner extends StatelessWidget {
  const _WarningBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.warning_amber_outlined, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(message, style: TextStyle(color: scheme.onErrorContainer)),
                const SizedBox(height: 4),
                Text(
                  'Retry suppression may not survive an app restart until '
                  'diagnostic storage is available again.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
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

class _RecoveryGuidance extends StatelessWidget {
  const _RecoveryGuidance();

  @override
  Widget build(BuildContext context) {
    return Text(
      'Recovery: check that the file is accessible and supported by the '
      'system reader. If the container and extension disagree, create a '
      'compatible copy with a media converter; changing the extension alone '
      'does not convert the file.',
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

String _failureNoun(int count) => count == 1 ? 'failure' : 'failures';

String _formatDateTime(DateTime date) {
  final local = date.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}
