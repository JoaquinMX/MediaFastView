import '../../domain/entities/collection_analysis_records.dart';
import '../../domain/entities/collection_asset.dart';
import '../../domain/entities/collection_entity.dart';
import '../../domain/entities/collection_transfer_journal_entry.dart';
import 'collection_records.dart';

extension CollectionRecordMapper on CollectionRecord {
  CollectionEntity toDomain() {
    final label = subjectLabel;
    return CollectionEntity(
      id: collectionId,
      profileId: profileId,
      kind: kind,
      name: name,
      coverAssetId: coverAssetId,
      coverFaceAnchorId: coverFaceAnchorId,
      isInitializingSubjectCandidates: isInitializingSubjectCandidates,
      subjectCandidateBootstrapRevision: subjectCandidateBootstrapRevision,
      subjectCandidateBootstrapError: subjectCandidateBootstrapError,
      subjectRule: label == null
          ? null
          : SubjectCollectionRule(
              visionLabel: label,
              strongConfidence: strongConfidence ?? 0.50,
              possibleConfidence: possibleConfidence ?? 0.20,
              minimumStrongFiles: minimumStrongFiles ?? 3,
              directoryPaths: List<String>.unmodifiable(subjectDirectoryPaths),
            ),
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

extension CollectionEntityRecordMapper on CollectionEntity {
  CollectionRecord toRecord() {
    return CollectionRecord(
      collectionId: id,
      profileId: profileId,
      kind: kind,
      name: name,
      coverAssetId: coverAssetId,
      coverFaceAnchorId: coverFaceAnchorId,
      isInitializingSubjectCandidates: isInitializingSubjectCandidates,
      subjectCandidateBootstrapRevision: subjectCandidateBootstrapRevision,
      subjectCandidateBootstrapError: subjectCandidateBootstrapError,
      subjectLabel: subjectRule?.visionLabel,
      subjectDirectoryPaths: List<String>.of(
        subjectRule?.directoryPaths ?? const <String>[],
      ),
      strongConfidence: subjectRule?.strongConfidence,
      possibleConfidence: subjectRule?.possibleConfidence,
      minimumStrongFiles: subjectRule?.minimumStrongFiles,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

extension CollectionAssetRecordMapper on CollectionAssetRecord {
  CollectionAssetRef toDomain() {
    return CollectionAssetRef(
      assetId: assetId,
      profileId: profileId,
      mediaId: mediaId,
      path: path,
      name: name,
      revision: revision,
      type: type,
      size: size,
      lastModified: lastModified,
      directoryId: directoryId,
      tagIds: List<String>.unmodifiable(tagIds),
      availability: availability,
      lastObservedAt: lastObservedAt,
      bookmarkData: bookmarkData,
    );
  }
}

extension CollectionAssetRecordEntityMapper on CollectionAssetRef {
  CollectionAssetRecord toRecord() {
    return CollectionAssetRecord(
      assetId: assetId,
      profileId: profileId,
      mediaId: mediaId,
      path: path,
      name: name,
      revision: revision,
      type: type,
      size: size,
      lastModified: lastModified,
      directoryId: directoryId,
      tagIds: List<String>.of(tagIds),
      availability: availability,
      lastObservedAt: lastObservedAt,
      bookmarkData: bookmarkData,
    );
  }
}

extension CollectionContributionRecordMapper on CollectionContributionRecord {
  CollectionMembershipContribution toDomain() {
    return CollectionMembershipContribution(
      id: contributionId,
      profileId: profileId,
      collectionId: collectionId,
      assetId: assetId,
      source: source,
      sourceId: sourceId,
      revision: revision,
      provenance: provenance,
      createdAt: createdAt,
    );
  }
}

extension FaceAnchorRecordMapper on FaceAnchorRecord {
  FaceAnchor toDomain() {
    return FaceAnchor(
      id: anchorId,
      profileId: profileId,
      assetId: assetId,
      mediaId: mediaId,
      path: path,
      revision: revision,
      modelVersion: modelVersion,
      left: left,
      top: top,
      width: width,
      height: height,
      createdAt: createdAt,
    );
  }
}

extension FaceAssignmentRecordMapper on FaceAssignmentRecord {
  FaceAssignment toDomain() {
    return FaceAssignment(
      anchorId: anchorId,
      profileId: profileId,
      personCollectionId: personCollectionId,
      assignedAt: assignedAt,
    );
  }
}

extension CollectionDecisionRecordMapper on CollectionDecisionRecord {
  CollectionDecision toDomain() {
    return CollectionDecision(
      id: decisionId,
      profileId: profileId,
      kind: kind,
      collectionId: collectionId,
      relatedCollectionId: relatedCollectionId,
      assetId: assetId,
      anchorId: anchorId,
      revision: revision,
      reason: reason,
      createdAt: createdAt,
    );
  }
}

extension CollectionProjectionRecordMapper on CollectionProjectionRecord {
  CollectionProjection toDomain() {
    return CollectionProjection(
      id: projectionId,
      profileId: profileId,
      kind: kind,
      key: key,
      recipe: recipe,
      payload: payload,
      assetId: assetId,
      mediaId: mediaId,
      collectionId: collectionId,
      revision: revision,
      updatedAt: updatedAt,
    );
  }
}

extension CollectionAnalysisJobRecordMapper on CollectionAnalysisJobRecord {
  CollectionAnalysisJob toDomain() {
    return CollectionAnalysisJob(
      id: jobId,
      profileId: profileId,
      kind: kind,
      status: status,
      rootDirectoryIds: List<String>.unmodifiable(rootDirectoryIds),
      cursor: cursor,
      completedCount: completedCount,
      scannedCount: scannedCount,
      reusedCount: reusedCount,
      failedCount: failedCount,
      excludedCount: excludedCount,
      noFaceCount: noFaceCount,
      lowQualityCount: lowQualityCount,
      retryFailed: retryFailed,
      errorStage: errorStage,
      errorMessage: errorMessage,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

extension CollectionTransferJournalRecordMapper
    on CollectionTransferJournalRecord {
  CollectionTransferJournalEntry toDomain() {
    return CollectionTransferJournalEntry(
      id: operationId,
      initiatingProfileId: initiatingProfileId,
      profileIds: List<String>.unmodifiable(profileIds),
      sourceMediaId: sourceMediaId,
      destinationMediaId: destinationMediaId,
      sourcePath: sourcePath,
      destinationPath: destinationPath,
      sourceRevision: sourceRevision,
      destinationRevision: destinationRevision,
      sourceMetadata: sourceMetadata,
      destinationMetadata: destinationMetadata,
      sourceBookmarkData: sourceBookmarkData,
      destinationBookmarkData: destinationBookmarkData,
      affectedAssetIds: List<String>.unmodifiable(affectedAssetIds),
      transferKind: transferKind,
      status: status,
      attemptCount: attemptCount,
      lastError: lastError,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}
