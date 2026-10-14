import 'package:flutter/material.dart';

import '../../../duplicates/presentation/widgets/duplicate_thumbnail.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../domain/entities/similar_media_match.dart';

/// One virtualized result card. It shows the evidence moment without exposing
/// a confidence percentage, because Vision distances are not calibrated odds.
class SimilarMediaResultCard extends StatelessWidget {
  const SimilarMediaResultCard({
    super.key,
    required this.match,
    required this.onCompare,
    this.onSearchSimilar,
  });

  final SimilarMediaMatch match;
  final VoidCallback onCompare;
  final VoidCallback? onSearchSimilar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = match.media;
    final evidence =
        media.type == MediaType.video &&
            match.candidateTimestampMs != null &&
            match.candidateDurationMs != null &&
            match.candidateDurationMs! > 0
        ? (match.candidateTimestampMs! / match.candidateDurationMs!)
              .clamp(0.0, 1.0)
              .toDouble()
        : null;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.55,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DuplicateThumbnail(
                  media: media,
                  videoPositionFraction: evidence,
                ),
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      media.type == MediaType.video
                          ? Icons.movie_outlined
                          : Icons.image_outlined,
                      size: 16,
                    ),
                    label: Text(media.type.label),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  media.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  _evidenceLabel(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (match.sharedSubjects.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    match.sharedSubjects.take(3).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
                const SizedBox(height: 9),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: onCompare,
                    icon: Icon(
                      media.type == MediaType.video
                          ? Icons.play_circle_outline
                          : Icons.compare_arrows,
                    ),
                    label: Text(
                      media.type == MediaType.video
                          ? 'Preview moment'
                          : 'Compare',
                    ),
                  ),
                ),
                if (onSearchSimilar != null) ...[
                  const SizedBox(height: 4),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed: onSearchSimilar,
                      icon: const Icon(Icons.search),
                      label: const Text('Search similar to this'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _evidenceLabel() {
    if (match.media.type == MediaType.video &&
        match.candidateTimestampMs != null) {
      return 'Matching moment ${_formatMilliseconds(match.candidateTimestampMs!)}';
    }
    if (match.score != null) {
      return 'Shared Vision categories';
    }
    return 'Closest visual distance';
  }

  String _formatMilliseconds(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    final minutes = seconds ~/ 60;
    return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
