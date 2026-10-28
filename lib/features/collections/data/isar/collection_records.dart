import 'package:isar/isar.dart';

import '../../../../core/services/isar_id.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../domain/entities/collection_types.dart';

part 'collection_records.g.dart';

/// Isar storage for collection metadata and optional subject rules.
@collection
class CollectionRecord {
  CollectionRecord({
    required this.collectionId,
    required this.profileId,
    required this.kind,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.coverAssetId,
    this.coverFaceAnchorId,
    this.isInitializingSubjectCandidates = false,
    this.subjectCandidateBootstrapRevision = 0,
    this.subjectCandidateBootstrapError,
    this.subjectLabel,
    this.subjectDirectoryPaths = const <String>[],
    this.strongConfidence,
    this.possibleConfidence,
    this.minimumStrongFiles,
  });

  Id get id => isarIdFromKey('collection:$collectionId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String collectionId;

  @Index(
    type: IndexType.hash,
    composite: <CompositeIndex>[
      CompositeIndex('kind'),
      CompositeIndex('subjectLabel'),
    ],
  )
  String profileId;

  @Enumerated(EnumType.name)
  CollectionKind kind;

  String name;
  String? coverAssetId;
  String? coverFaceAnchorId;
  bool isInitializingSubjectCandidates;
  int subjectCandidateBootstrapRevision;
  String? subjectCandidateBootstrapError;
  String? subjectLabel;
  List<String> subjectDirectoryPaths;
  double? strongConfidence;
  double? possibleConfidence;
  int? minimumStrongFiles;
  DateTime createdAt;
  DateTime updatedAt;
}

/// Durable cursor for bounded subject-candidate bootstrap work.
@collection
class SubjectCandidateBootstrapRecord {
  SubjectCandidateBootstrapRecord({
    required this.collectionId,
    required this.profileId,
    required this.recipe,
    required this.rootScopeKey,
    this.afterAssetId,
  });

  Id get id => isarIdFromKey('subject-candidate-bootstrap:$collectionId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String collectionId;

  @Index(type: IndexType.hash)
  String profileId;

  String recipe;
  String rootScopeKey;
  String? afterAssetId;
}

/// Isar storage for a profile-owned stable reference to one media file.
@collection
class CollectionAssetRecord {
  CollectionAssetRecord({
    required this.assetId,
    required this.profileId,
    required this.mediaId,
    required this.path,
    required this.name,
    required this.revision,
    required this.type,
    required this.size,
    required this.lastModified,
    required this.directoryId,
    required this.tagIds,
    required this.availability,
    required this.lastObservedAt,
    this.bookmarkData,
  });

  Id get id => isarIdFromKey('collection-asset:$assetId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String assetId;

  @Index(type: IndexType.hash)
  String profileId;

  @Index(type: IndexType.hash)
  String mediaId;

  @Index(type: IndexType.value, caseSensitive: false)
  String path;

  String name;

  String directoryId;

  @Index(type: IndexType.hashElements)
  List<String> tagIds;

  String revision;

  @Enumerated(EnumType.name)
  MediaType type;

  int size;
  DateTime lastModified;

  @Enumerated(EnumType.name)
  CollectionAssetAvailability availability;

  DateTime lastObservedAt;
  String? bookmarkData;
}

/// Isar storage for independent explicit, subject, and face membership sources.
@collection
class CollectionContributionRecord {
  CollectionContributionRecord({
    required this.contributionId,
    required this.profileId,
    required this.collectionId,
    required this.assetId,
    required this.source,
    required this.sourceId,
    required this.revision,
    required this.createdAt,
    this.provenance,
  });

  Id get id => isarIdFromKey('collection-contribution:$contributionId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String contributionId;

  @Index(type: IndexType.hash)
  String profileId;

  @Index(type: IndexType.hash)
  String collectionId;

  @Index(type: IndexType.hash)
  String assetId;

  @Enumerated(EnumType.name)
  CollectionContributionSource source;

  String sourceId;
  String revision;
  String? provenance;
  DateTime createdAt;
}

/// Isar membership projection that provides unique, bounded member paging.
///
/// Contributions remain the source of truth; this row exists so several
/// independent sources for one asset do not duplicate it in collection pages.
@collection
class CollectionMemberRecord {
  CollectionMemberRecord({
    required this.memberId,
    required this.profileId,
    required this.collectionId,
    required this.assetId,
    required this.contributionCount,
    required this.availability,
  });

  Id get id => isarIdFromKey('collection-member:$memberId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String memberId;

  @Index(type: IndexType.hash)
  String profileId;

  @Index(
    composite: <CompositeIndex>[
      CompositeIndex('profileId'),
      CompositeIndex('assetId'),
    ],
  )
  String collectionId;

  @Index(type: IndexType.value)
  String assetId;
  int contributionCount;

  @Enumerated(EnumType.name)
  CollectionAssetAvailability availability;
}

/// Isar storage for durable face anchors and one-person face assignments.
@collection
class FaceAnchorRecord {
  FaceAnchorRecord({
    required this.anchorId,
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

  Id get id => isarIdFromKey('face-anchor:$anchorId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String anchorId;

  @Index(type: IndexType.hash)
  String profileId;

  @Index(type: IndexType.hash)
  String assetId;

  @Index(type: IndexType.hash)
  String mediaId;

  String path;
  String revision;
  String modelVersion;
  double left;
  double top;
  double width;
  double height;
  DateTime createdAt;
}

/// Isar storage for a face's unique person assignment.
@collection
class FaceAssignmentRecord {
  FaceAssignmentRecord({
    required this.anchorId,
    required this.profileId,
    required this.personCollectionId,
    required this.assignedAt,
  });

  Id get id => isarIdFromKey('face-assignment:$anchorId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String anchorId;

  @Index(type: IndexType.hash)
  String profileId;

  @Index(type: IndexType.hash)
  String personCollectionId;

  DateTime assignedAt;
}

/// Isar storage for explicit decisions, revision exclusions, and constraints.
@collection
class CollectionDecisionRecord {
  CollectionDecisionRecord({
    required this.decisionId,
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

  Id get id => isarIdFromKey('collection-decision:$decisionId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String decisionId;

  @Index(type: IndexType.hash)
  String profileId;

  @Enumerated(EnumType.name)
  CollectionDecisionKind kind;

  @Index(type: IndexType.hash)
  String? collectionId;

  @Index(type: IndexType.hash)
  String? relatedCollectionId;

  @Index(type: IndexType.hash)
  String? assetId;

  @Index(type: IndexType.hash)
  String? anchorId;

  String? revision;
  String? reason;
  DateTime createdAt;
}

/// Isar storage for recomputable descriptions, suggestions, and summaries.
@collection
class CollectionProjectionRecord {
  CollectionProjectionRecord({
    required this.projectionId,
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

  Id get id => isarIdFromKey('collection-projection:$projectionId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String projectionId;

  @Index(type: IndexType.hash)
  String profileId;

  @Enumerated(EnumType.name)
  CollectionProjectionKind kind;

  @Index(type: IndexType.hash)
  String key;

  String recipe;
  String payload;

  @Index(type: IndexType.hash)
  String? assetId;

  String? mediaId;

  @Index(type: IndexType.hash)
  String? collectionId;

  String? revision;
  DateTime updatedAt;
}

/// Isar storage for resumable analysis jobs and checkpoints.
@collection
class CollectionAnalysisJobRecord {
  CollectionAnalysisJobRecord({
    required this.jobId,
    required this.profileId,
    required this.kind,
    required this.status,
    required this.rootDirectoryIds,
    required this.completedCount,
    required this.scannedCount,
    required this.reusedCount,
    required this.failedCount,
    required this.excludedCount,
    required this.noFaceCount,
    required this.lowQualityCount,
    required this.retryFailed,
    required this.createdAt,
    required this.updatedAt,
    this.cursor,
    this.errorStage,
    this.errorMessage,
  });

  Id get id => isarIdFromKey('collection-analysis-job:$jobId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String jobId;

  @Index(type: IndexType.hash)
  String profileId;

  @Enumerated(EnumType.name)
  CollectionAnalysisJobKind kind;

  @Enumerated(EnumType.name)
  CollectionAnalysisJobStatus status;

  @Index(type: IndexType.hashElements)
  List<String> rootDirectoryIds;

  String? cursor;
  int completedCount;
  int scannedCount;
  int reusedCount;
  int failedCount;
  int excludedCount;
  int noFaceCount;
  int lowQualityCount;
  bool retryFailed;
  String? errorStage;
  String? errorMessage;
  DateTime createdAt;
  DateTime updatedAt;
}

/// Isar storage for file-transfer intent used by crash recovery.
@collection
class CollectionTransferJournalRecord {
  CollectionTransferJournalRecord({
    required this.operationId,
    required this.initiatingProfileId,
    required this.profileIds,
    required this.sourcePath,
    required this.destinationPath,
    required this.transferKind,
    required this.status,
    required this.attemptCount,
    required this.createdAt,
    required this.updatedAt,
    this.sourceMediaId,
    this.destinationMediaId,
    this.sourceRevision,
    this.destinationRevision,
    this.sourceMetadata,
    this.destinationMetadata,
    this.sourceBookmarkData,
    this.destinationBookmarkData,
    this.affectedAssetIds = const <String>[],
    this.lastError,
  });

  Id get id => isarIdFromKey('collection-transfer:$operationId');
  set id(Id value) {}

  @Index(unique: true, replace: true)
  String operationId;

  @Index(type: IndexType.hash)
  String initiatingProfileId;

  @Index(type: IndexType.hashElements)
  List<String> profileIds;

  String? sourceMediaId;
  String? destinationMediaId;
  String sourcePath;
  String destinationPath;
  @Enumerated(EnumType.name)
  CollectionTransferKind transferKind;
  String? sourceRevision;
  String? destinationRevision;
  String? sourceMetadata;
  String? destinationMetadata;
  String? sourceBookmarkData;
  String? destinationBookmarkData;

  @Index(type: IndexType.hashElements)
  List<String> affectedAssetIds;

  @Enumerated(EnumType.name)
  CollectionTransferStatus status;

  int attemptCount;
  String? lastError;
  DateTime createdAt;
  DateTime updatedAt;
}
