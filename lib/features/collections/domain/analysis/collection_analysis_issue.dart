import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';

/// A retryable per-file problem found during one analysis stage.
class CollectionAnalysisIssue {
  const CollectionAnalysisIssue({
    required this.id,
    required this.profileId,
    required this.jobKind,
    required this.stage,
    required this.message,
    required this.retryable,
    required this.updatedAt,
    this.assetId,
    this.mediaId,
    this.revision,
    this.path,
  });

  final String id;
  final String profileId;
  final CollectionAnalysisJobKind jobKind;
  final String stage;
  final String message;
  final bool retryable;
  final String? assetId;
  final String? mediaId;
  final String? revision;
  final String? path;
  final DateTime updatedAt;
}

/// One keyset page of persisted file issues.
class CollectionAnalysisIssuePage {
  const CollectionAnalysisIssuePage({
    required this.issues,
    required this.nextIssueId,
    required this.hasMore,
  });

  final List<CollectionAnalysisIssue> issues;
  final String? nextIssueId;
  final bool hasMore;
}
