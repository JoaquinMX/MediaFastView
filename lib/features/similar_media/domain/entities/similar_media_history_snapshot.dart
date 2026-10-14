import 'similar_media_issue.dart';
import 'similar_media_match.dart';
import 'similar_media_query.dart';

/// A bounded, profile-scoped history item that can be explicitly retried.
class SimilarMediaHistorySnapshot {
  SimilarMediaHistorySnapshot({
    required this.id,
    required this.profileId,
    required this.createdAt,
    required this.query,
    required List<SimilarMediaMatch> matches,
    required List<SimilarMediaIssue> issues,
    this.processed = 0,
    this.total = 0,
    this.isComplete = true,
    this.isCancelled = false,
  }) : matches = List<SimilarMediaMatch>.unmodifiable(matches),
       issues = List<SimilarMediaIssue>.unmodifiable(issues);

  final String id;
  final String profileId;
  final DateTime createdAt;
  final SimilarMediaQuery query;
  final List<SimilarMediaMatch> matches;
  final List<SimilarMediaIssue> issues;
  final int processed;
  final int total;
  final bool isComplete;
  final bool isCancelled;
}
