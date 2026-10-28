import 'collection_analysis_issue.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';

/// Persists stage-scoped issues independently of transient job progress.
abstract interface class CollectionAnalysisIssueRepository {
  Future<void> upsertIssue(CollectionAnalysisIssue issue);

  Future<void> resolveIssue({
    required String profileId,
    required CollectionAnalysisJobKind jobKind,
    required String? assetId,
    required String? revision,
    required String stage,
  });

  Future<CollectionAnalysisIssuePage> pageIssues({
    required String profileId,
    CollectionAnalysisJobKind? jobKind,
    String? afterIssueId,
    int limit = 100,
  });

  Future<void> deleteProfileIssues({required String profileId});
}
