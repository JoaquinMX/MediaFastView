import 'package:flutter/material.dart';

import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_cover_preview.dart';

/// A compact, keyboard-accessible card for one paged collection summary.
class CollectionSummaryCard extends StatelessWidget {
  const CollectionSummaryCard({
    super.key,
    required this.summary,
    required this.profileId,
    required this.onTap,
    this.margin = const EdgeInsets.all(4),
    this.onRetrySubjectBootstrap,
  });

  final CollectionSummary summary;
  final String profileId;
  final VoidCallback onTap;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onRetrySubjectBootstrap;

  @override
  Widget build(BuildContext context) {
    final collection = summary.collection;
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('collection-${collection.id}'),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: collection.coverAssetId == null
                  ? const _NoCollectionCover()
                  : CollectionCoverPreview(
                      profileId: profileId,
                      collectionId: collection.id,
                      assetId: collection.coverAssetId!,
                      faceAnchorId: collection.coverFaceAnchorId,
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    collection.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    children: <Widget>[
                      Text(
                        '${summary.memberCount} items',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (collection.isInitializingSubjectCandidates)
                        _CountLabel(
                          icon: Icons.hourglass_top,
                          label: 'Initializing review',
                          color: colors.tertiary,
                        ),
                      if (summary.pendingCount > 0)
                        _CountLabel(
                          icon: Icons.pending_outlined,
                          label: '${summary.pendingCount} pending',
                          color: colors.tertiary,
                        ),
                      if (summary.unavailableCount > 0)
                        _CountLabel(
                          icon: Icons.cloud_off_outlined,
                          label: '${summary.unavailableCount} unavailable',
                          color: colors.error,
                        ),
                    ],
                  ),
                  if (collection.subjectCandidateBootstrapError
                      case final error?) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      error,
                      key: ValueKey<String>(
                        'subject-bootstrap-error-${collection.id}',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall?.copyWith(color: colors.error),
                    ),
                    if (onRetrySubjectBootstrap != null)
                      TextButton.icon(
                        key: ValueKey<String>(
                          'retry-subject-bootstrap-${collection.id}',
                        ),
                        onPressed: onRetrySubjectBootstrap,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Retry initialization'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                      ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    _kindLabel(collection),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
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

  String _kindLabel(CollectionEntity collection) => switch (collection.kind) {
    CollectionKind.manual => 'Manual collection',
    CollectionKind.subject =>
      'Suggested category · ${collection.subjectRule?.visionLabel ?? 'subject'}',
    CollectionKind.person => 'Person',
  };
}

class _CountLabel extends StatelessWidget {
  const _CountLabel({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 3),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}

class _NoCollectionCover extends StatelessWidget {
  const _NoCollectionCover();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.collections_bookmark_outlined,
          size: 44,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
