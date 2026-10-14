import 'similar_media_issue.dart';
import 'similar_media_match.dart';
import 'similar_media_progress.dart';

/// Incremental state emitted after each candidate is considered.
class SimilarMediaUpdate {
  const SimilarMediaUpdate({
    required this.progress,
    required this.matches,
    required this.issues,
    this.match,
    this.issue,
  });

  final SimilarMediaProgress progress;
  final List<SimilarMediaMatch> matches;
  final List<SimilarMediaIssue> issues;
  final SimilarMediaMatch? match;
  final SimilarMediaIssue? issue;
}
