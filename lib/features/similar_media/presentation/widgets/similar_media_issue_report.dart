import 'package:flutter/material.dart';

import '../../domain/entities/similar_media_issue.dart';

/// Bounded virtual issue report for native preparation and cache failures.
class SimilarMediaIssueReport extends StatelessWidget {
  const SimilarMediaIssueReport({
    super.key,
    required this.issues,
    this.onRetry,
    required this.onInspect,
    this.allowRetry = true,
  });

  final List<SimilarMediaIssue> issues;
  final VoidCallback? onRetry;
  final ValueChanged<SimilarMediaIssue> onInspect;
  final bool allowRetry;

  @override
  Widget build(BuildContext context) {
    if (issues.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.errorContainer.withValues(alpha: 0.55),
      child: ExpansionTile(
        leading: Icon(
          Icons.report_problem_outlined,
          color: theme.colorScheme.onErrorContainer,
        ),
        title: Text(
          '${issues.length} preparation issue${issues.length == 1 ? '' : 's'}',
        ),
        subtitle: const Text(
          'Items with issues are excluded from reusable results.',
        ),
        children: [
          SizedBox(
            height: (issues.length.clamp(1, 5) * 74).toDouble(),
            child: ListView.builder(
              itemCount: issues.length,
              itemBuilder: (context, index) {
                final issue = issues[index];
                return ListTile(
                  dense: true,
                  title: Text(
                    issue.mediaId == null
                        ? 'Search'
                        : (issue.mediaPath ?? 'Media item'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${_statusLabel(issue)} · ${issue.message}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      IconButton(
                        tooltip: 'Copy diagnostics and inspect path',
                        onPressed: () => onInspect(issue),
                        icon: const Icon(Icons.info_outline),
                      ),
                      if (allowRetry && issue.retryable && onRetry != null)
                        IconButton(
                          tooltip: 'Retry failed items',
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(SimilarMediaIssue issue) {
    if (issue.isNew) {
      return 'New';
    }
    if (issue.wasPreviouslySuppressed) {
      return 'Previously suppressed';
    }
    return 'Previously reported';
  }
}
