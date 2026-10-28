import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_suggestion_collage.dart';

/// Presents one Vision-label suggestion as a browsable, portrait category card.
class SubjectSuggestionCard extends ConsumerWidget {
  const SubjectSuggestionCard({
    super.key,
    required this.profileId,
    required this.projection,
    required this.label,
    required this.rootScopeKey,
    this.directoryPaths = const <String>[],
    this.filteredTally,
    required this.onReview,
    required this.onDismiss,
  });

  final String profileId;
  final CollectionProjection projection;
  final String label;
  final String rootScopeKey;
  final List<String> directoryPaths;
  final SubjectLabelTally? filteredTally;
  final VoidCallback onReview;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var strongCount = 0;
    var possibleCount = 0;
    try {
      final payload = jsonDecode(projection.payload);
      if (payload is Map<String, dynamic>) {
        strongCount = (payload['strongFileCount'] as num?)?.toInt() ?? 0;
        possibleCount = (payload['possibleFileCount'] as num?)?.toInt() ?? 0;
      }
    } on FormatException {
      // A malformed count should not hide the durable, reviewable label.
    }
    final tally = filteredTally;
    if (tally != null) {
      strongCount = tally.strongFiles;
      possibleCount = tally.possibleFiles;
    }

    return Card(
      key: ValueKey<String>('subject-suggestion-card-${projection.id}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, left: 4),
                    child: Text(
                      label,
                      key: ValueKey<String>(
                        'subject-suggestion-label-${projection.id}',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  key: ValueKey<String>(
                    'subject-suggestion-actions-${projection.id}',
                  ),
                  tooltip: 'Suggestion actions for $label',
                  onSelected: (action) {
                    if (action == 'dismiss') {
                      onDismiss();
                    }
                  },
                  itemBuilder: (context) => <PopupMenuEntry<String>>[
                    const PopupMenuItem<String>(
                      value: 'dismiss',
                      child: Text('Dismiss'),
                    ),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Text(
                '$strongCount strong · $possibleCount possible',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Semantics(
                  button: true,
                  label: 'Preview $label matches',
                  child: InkWell(
                    onTap: onReview,
                    child: SubjectSuggestionCollage(
                      profileId: profileId,
                      visionLabel: label,
                      recipe: projection.recipe,
                      rootScopeKey: rootScopeKey,
                      directoryPaths: directoryPaths,
                      height: null,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: onReview,
              child: const Text(
                'Review and create',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
