import 'collection_types.dart';

/// A durable face location used to reconnect a reviewed face after reanalysis.
class FaceAnchor {
  const FaceAnchor({
    required this.id,
    required this.profileId,
    required this.assetId,
    required this.mediaId,
    required this.path,
    required this.revision,
    required this.modelVersion,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.createdAt,
  });

  final String id;
  final String profileId;
  final String assetId;
  final String mediaId;
  final String path;
  final String revision;
  final String modelVersion;

  /// Normalized face rectangle in the oriented source image.
  final double left;
  final double top;
  final double width;
  final double height;
  final DateTime createdAt;
}

/// The current one-person assignment of a durable face anchor.
class FaceAssignment {
  const FaceAssignment({
    required this.anchorId,
    required this.profileId,
    required this.personCollectionId,
    required this.assignedAt,
  });

  final String anchorId;
  final String profileId;
  final String personCollectionId;
  final DateTime assignedAt;
}

/// A bounded page of durable person-organization generation tokens.
///
/// Deleted people remain in this index as tombstones until derived data is
/// cleared, allowing consumers to remove stale person shards after restart.
class PeopleOrganizationGenerationPage {
  const PeopleOrganizationGenerationPage({
    required this.generations,
    required this.deletedPersonCollectionIds,
    required this.nextCursor,
    required this.hasMore,
  });

  /// Generation values keyed by person collection ID.
  final Map<String, int> generations;

  /// IDs whose collection has been deleted but whose tombstone is retained.
  final Set<String> deletedPersonCollectionIds;

  /// The last person collection ID in this page, if another page exists.
  final String? nextCursor;

  final bool hasMore;
}

/// A durable person decision or exclusion with its source revision.
class CollectionDecision {
  const CollectionDecision({
    required this.id,
    required this.profileId,
    required this.kind,
    required this.createdAt,
    this.collectionId,
    this.relatedCollectionId,
    this.assetId,
    this.anchorId,
    this.revision,
    this.reason,
  });

  final String id;
  final String profileId;
  final CollectionDecisionKind kind;
  final String? collectionId;
  final String? relatedCollectionId;
  final String? assetId;
  final String? anchorId;
  final String? revision;
  final String? reason;
  final DateTime createdAt;
}

/// A recomputable projection, proposal, or model-index summary.
class CollectionProjection {
  const CollectionProjection({
    required this.id,
    required this.profileId,
    required this.kind,
    required this.key,
    required this.recipe,
    required this.payload,
    required this.updatedAt,
    this.assetId,
    this.mediaId,
    this.collectionId,
    this.revision,
  });

  final String id;
  final String profileId;
  final CollectionProjectionKind kind;

  /// Stable idempotency key within [profileId] and [kind].
  final String key;
  final String recipe;
  final String payload;
  final String? assetId;
  final String? mediaId;
  final String? collectionId;
  final String? revision;
  final DateTime updatedAt;
}

/// Durable progress and checkpoints for resumable background analysis.
class CollectionAnalysisJob {
  const CollectionAnalysisJob({
    required this.id,
    required this.profileId,
    required this.kind,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.rootDirectoryIds = const <String>[],
    this.cursor,
    this.completedCount = 0,
    this.scannedCount = 0,
    this.reusedCount = 0,
    this.failedCount = 0,
    this.excludedCount = 0,
    this.noFaceCount = 0,
    this.lowQualityCount = 0,
    this.retryFailed = false,
    this.errorStage,
    this.errorMessage,
  });

  final String id;
  final String profileId;
  final CollectionAnalysisJobKind kind;
  final CollectionAnalysisJobStatus status;
  final List<String> rootDirectoryIds;
  final String? cursor;
  final int completedCount;
  final int scannedCount;
  final int reusedCount;
  final int failedCount;
  final int excludedCount;
  final int noFaceCount;
  final int lowQualityCount;
  final bool retryFailed;
  final String? errorStage;
  final String? errorMessage;
  final DateTime createdAt;
  final DateTime updatedAt;
}
