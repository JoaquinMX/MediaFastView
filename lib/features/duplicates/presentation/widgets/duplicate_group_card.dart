import 'package:flutter/material.dart';

import '../../../../core/utils/file_size_formatter.dart';
import '../../domain/entities/duplicate_candidate.dart';
import '../../domain/entities/duplicate_group.dart';
import 'duplicate_thumbnail.dart';

/// A results-list card summarising one duplicate group: a thumbnail strip
/// (keeper first) and how much trashing the rest would reclaim. Tapping opens
/// the comparison view.
class DuplicateGroupCard extends StatelessWidget {
  const DuplicateGroupCard({
    super.key,
    required this.group,
    required this.selectedForDeletion,
    required this.onTap,
    this.isProvisional = false,
  });

  final DuplicateGroup group;
  final Set<String> selectedForDeletion;
  final VoidCallback? onTap;
  final bool isProvisional;

  static const int _maxThumbnails = 5;

  /// Visible thumbnail cap (keeper-first, remainder in [+N]).
  static const int maxVisibleThumbnails = _maxThumbnails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final gap = 8.0;
                  var visibleCount = ((constraints.maxWidth + gap) / 48)
                      .floor()
                      .clamp(1, _maxThumbnails);
                  while (visibleCount > 1) {
                    final hasOverflow = group.copyCount > visibleCount;
                    final overflowWidth = hasOverflow ? 56.0 + gap : 0.0;
                    final totalWidth =
                        visibleCount * 40.0 +
                        (visibleCount - 1) * gap +
                        overflowWidth;
                    if (totalWidth <= constraints.maxWidth) {
                      break;
                    }
                    visibleCount--;
                  }
                  // Bounded prefix: keeper first, then the first
                  // (visibleCount - 1) non-keeper candidates in group order.
                  // Never copies the full member list, so a 10k-member group
                  // still builds at most [_maxThumbnails] thumbs.
                  final shown = _visiblePrefix(visibleCount);
                  final overflow = group.copyCount - shown.length;
                  final overflowWidth = overflow > 0 ? 56.0 + gap : 0.0;
                  final width =
                      ((constraints.maxWidth -
                                  (shown.length - 1) * gap -
                                  overflowWidth) /
                              shown.length)
                          .clamp(40.0, 88.0)
                          .toDouble();
                  return SizedBox(
                    height: 88,
                    child: Row(
                      children: [
                        for (var index = 0; index < shown.length; index++) ...[
                          if (index > 0) SizedBox(width: gap),
                          SizedBox(
                            width: width,
                            child: _Thumb(
                              candidate: shown[index],
                              isKeeper: shown[index].id == group.keeperId,
                              isMarkedForDeletion: selectedForDeletion.contains(
                                shown[index].id,
                              ),
                            ),
                          ),
                        ],
                        if (overflow > 0) ...[
                          SizedBox(width: gap),
                          _OverflowChip(count: overflow),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${group.copyCount} similar images'
                          '${isProvisional ? ' · updating' : ''}',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Reclaim ${formatFileSize(group.reclaimableBytes)} · '
                          '${selectedForDeletion.length} marked to delete',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onTap != null) const Icon(Icons.chevron_right),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Keeper first, then the first non-keeper candidates needed to fill the
  /// visible prefix. Bounded to [count] entries (at most [_maxThumbnails]).
  List<DuplicateCandidate> _visiblePrefix(int count) {
    if (count <= 0) return const <DuplicateCandidate>[];
    final keeper = group.keeper;
    if (count == 1) return <DuplicateCandidate>[keeper];
    final shown = <DuplicateCandidate>[keeper];
    for (final candidate in group.candidates) {
      if (shown.length >= count) break;
      if (candidate.id == keeper.id) continue;
      shown.add(candidate);
    }
    return shown;
  }

  /// Full keeper-first ordering, for callers that genuinely need every member
  /// (tests, non-UI logic). The card build itself uses [_visiblePrefix].
  List<DuplicateCandidate> orderedCandidatesForTest() {
    return _visiblePrefix(group.copyCount);
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.candidate,
    required this.isKeeper,
    required this.isMarkedForDeletion,
  });

  final DuplicateCandidate candidate;
  final bool isKeeper;
  final bool isMarkedForDeletion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 88,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: DuplicateThumbnail(media: candidate.media),
          ),
          if (isMarkedForDeletion)
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: theme.colorScheme.error.withValues(alpha: 0.28),
                border: Border.all(color: theme.colorScheme.error, width: 2),
              ),
            ),
          if (isKeeper)
            Positioned(
              top: 4,
              left: 4,
              child: _Badge(
                icon: Icons.star,
                color: Colors.amber,
                tooltip: 'Keeper',
              ),
            ),
        ],
      ),
    );
  }
}

class _OverflowChip extends StatelessWidget {
  const _OverflowChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 56,
      height: 88,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: theme.colorScheme.surfaceContainerHighest,
      ),
      child: Text('+$count', style: theme.textTheme.titleMedium),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.icon,
    required this.color,
    required this.tooltip,
  });

  final IconData icon;
  final Color color;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 16, color: color),
      ),
    );
  }
}
