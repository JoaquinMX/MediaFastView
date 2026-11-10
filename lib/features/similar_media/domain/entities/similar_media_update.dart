import 'similar_media_issue.dart';
import 'similar_media_match.dart';
import 'similar_media_progress.dart';

/// Incremental state emitted after each candidate is considered.
///
/// Publication contract: [progress]`currentMedia*` fields identify
/// upcoming/in-flight work (the next candidate before its work begins, or
/// the retained failed item when a fatal comparison stops the search), while
/// [match]/[issue] deltas identify the completed outcome for the candidate
/// that just finished. A completed [match] is reported immediately even when
/// it falls outside the retained top-K [matches] snapshot.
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
