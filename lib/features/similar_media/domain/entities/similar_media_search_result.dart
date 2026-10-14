import 'similar_media_issue.dart';
import 'similar_media_match.dart';
import 'similar_media_progress.dart';
import 'similar_media_query.dart';

/// The immutable terminal result of a similar-media query.
class SimilarMediaSearchResult {
  SimilarMediaSearchResult({
    required this.query,
    required List<SimilarMediaMatch> matches,
    required List<SimilarMediaIssue> issues,
    required this.progress,
  }) : matches = List<SimilarMediaMatch>.unmodifiable(matches),
       issues = List<SimilarMediaIssue>.unmodifiable(issues);

  final SimilarMediaQuery query;
  final List<SimilarMediaMatch> matches;
  final List<SimilarMediaIssue> issues;
  final SimilarMediaProgress progress;

  bool get hasOperationError => issues.any((issue) => issue.isOperationIssue);
}
