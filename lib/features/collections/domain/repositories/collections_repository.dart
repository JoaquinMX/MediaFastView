import 'package:media_fast_view/features/collections/domain/analysis/subject_evidence.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_analysis_records.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';

/// Persists profile-scoped organization and review decisions.
abstract interface class CollectionsRepository {
  Future<CollectionSummaryPage> pageCollections({
    required String profileId,
    String? afterCollectionId,
    CollectionKind? kind,
    String? nameQuery,
    int limit = 100,
  });

  /// Pages named people with summaries scoped to selected physical folders.
  ///
  /// When [directoryPaths] is empty, this returns the same summaries as
  /// [pageCollections] for [CollectionKind.person]. With a filter, counts,
  /// pending suggestions, and cover metadata include only current files under
  /// the selected directories. The cursor advances through raw collection
  /// rows, so an empty filtered page can still have a [nextCursor].
  Future<CollectionSummaryPage> pagePeopleCollections({
    required String profileId,
    String? afterCollectionId,
    String? nameQuery,
    int limit = 100,
    List<String> directoryPaths = const <String>[],
  });

  Future<CollectionEntity?> getCollection({
    required String profileId,
    required String collectionId,
  });

  /// Checks whether [profileId] has a saved subject rule for [visionLabel].
  ///
  /// An unrestricted rule suppresses every directory view. A scoped rule only
  /// suppresses the same canonical [directoryPaths] selection.
  Future<bool> hasSavedSubjectRule({
    required String profileId,
    required String visionLabel,
    List<String> directoryPaths = const <String>[],
  });

  Future<CollectionEntity> createCollection({
    required String profileId,
    required String name,
    required CollectionKind kind,
    SubjectCollectionRule? subjectRule,
    String? subjectRecipe,
    String? subjectRootScopeKey,
  });

  /// Observes committed collection summary and review-state changes for one
  /// profile.
  ///
  /// This includes collection metadata, member/asset availability, membership
  /// contributions, face assignments, projections, and subject-candidate
  /// bootstrap progress so mounted summaries and review panels can refresh.
  Stream<void> watchCollectionChanges({required String profileId});

  /// Schedules durable unfinished subject-candidate bootstraps for a profile.
  ///
  /// Implementations return after scheduling, not after scanning all evidence.
  /// This is called by the app lifecycle so recovery does not depend on route
  /// navigation, and by the review UI to retry a failed bootstrap. A retry
  /// clears the displayed error but retains the last committed cursor.
  Future<void> resumePendingSubjectCandidateBootstraps({
    required String profileId,
  });

  /// Saves a selection and its members in one transaction.
  ///
  /// Pass [collectionId] to add to an existing manual collection. Omit it to
  /// create a new collection, in which case [name] is required.
  Future<CollectionEntity> saveManualCollection({
    required String profileId,
    String? collectionId,
    String? name,
    required List<CollectionAsset> assets,
    required String provenance,
    Map<String, int> videoTimestampMillisecondsByPath = const <String, int>{},
  });

  /// Saves bounded unique pages as one atomic manual collection operation.
  ///
  /// Implementations must consume [pages] incrementally, verify that it yields
  /// [expectedAssetCount] assets, and roll back all collection changes if a
  /// later page fails. [isSnapshotCurrent] is checked before persistence and
  /// immediately before the transaction commits.
  Future<CollectionEntity> saveManualCollectionPages({
    required String profileId,
    String? collectionId,
    String? name,
    required Stream<ManualCollectionSavePage> pages,
    required int expectedAssetCount,
    required String provenance,
    required bool Function() isSnapshotCurrent,
  });

  Future<void> renameCollection({
    required String profileId,
    required String collectionId,
    required String name,
  });

  Future<void> setCoverAsset({
    required String profileId,
    required String collectionId,
    required String? assetId,
    String? faceAnchorId,
  });

  Future<CollectionMemberPage> getMembers({
    required String profileId,
    required String collectionId,
    String? afterAssetId,
    int limit = 100,
  });

  /// Loads one member and its active source contributions.
  Future<CollectionMember?> getMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  });

  /// Loads a bounded window around an asset for stable viewer navigation.
  Future<CollectionMemberWindow> getMemberWindow({
    required String profileId,
    required String collectionId,
    required String anchorAssetId,
    int before = 100,
    int after = 100,
  });

  /// Adds a user's membership contribution while preserving generated ones.
  Future<void> addExplicitMembers({
    required String profileId,
    required String collectionId,
    required List<CollectionAsset> assets,
    required String provenance,
  });

  /// Adds bounded pages of explicit members in one atomic transaction.
  ///
  /// Implementations consume [pages] incrementally, validate every asset
  /// against the current profile-visible catalog, verify [expectedAssetCount],
  /// and roll back all additions if a later page fails. [isSnapshotCurrent] is
  /// checked before persistence and immediately before the transaction commits.
  Future<void> addExplicitMemberPages({
    required String profileId,
    required String collectionId,
    required Stream<ManualCollectionSavePage> pages,
    required int expectedAssetCount,
    required String provenance,
    required bool Function() isSnapshotCurrent,
  });

  /// Removes only explicit membership, leaving face and subject contributions.
  Future<void> removeExplicitMember({
    required String profileId,
    required String collectionId,
    required String assetId,
  });

  /// Removes every contribution and records the relevant revision decision.
  Future<void> removeMember({
    required String profileId,
    required String collectionId,
    required String assetId,
    required String revision,
  });

  /// Removes every selected member and writes revision decisions atomically.
  Future<void> removeMembers({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
  });

  /// Creates a subject collection and its accepted members atomically.
  Future<void> confirmSubjectSuggestion({
    required String profileId,
    required String collectionId,
    required String name,
    required SubjectCollectionRule rule,
    required List<CollectionAsset> assets,
    required String recipe,
  });

  /// Confirms every current strong match from the bounded persisted evidence
  /// index in one transaction, without collecting the whole category in memory.
  Future<void> confirmSubjectSuggestionFromEvidence({
    required String profileId,
    required String collectionId,
    required String name,
    required SubjectCollectionRule rule,
    required String recipe,
    required String rootScopeKey,
  });

  /// Reconciles current per-file evidence with saved subject-review candidates.
  ///
  /// Implementations keep at most one candidate projection for each
  /// profile/collection/asset/revision and exclude unavailable, confirmed, or
  /// revision-rejected files.
  Future<void> reconcileSubjectCandidatesForAsset({
    required SubjectAssetEvidence evidence,
  });

  /// Removes every saved subject candidate for an asset that is no longer
  /// visible or has no current classification evidence.
  Future<void> removeSubjectCandidatesForAsset({
    required String profileId,
    required String assetId,
    String? recipe,
    String? rootScopeKey,
  });

  /// Confirms selected current evidence in an existing subject collection.
  Future<void> confirmSubjectCandidates({
    required String profileId,
    required String collectionId,
    required String recipe,
    required String rootScopeKey,
    required String visionLabel,
    required List<SubjectEvidenceSelection> candidates,
  });

  /// Rejects selected subject matches for these exact asset revisions.
  Future<void> rejectSubjectCandidates({
    required String profileId,
    required String collectionId,
    required String visionLabel,
    required Map<String, String> revisionsByAssetId,
  });

  /// Returns selected assets rejected for their exact current revisions.
  Future<Set<String>> getRejectedSubjectAssetIds({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
  });

  Future<void> dismissSubjectSuggestion({
    required String profileId,
    required String visionLabel,
    required String recipe,
  });

  /// Restores a dismissed label across recipes for one profile.
  Future<void> restoreSubjectSuggestion({
    required String profileId,
    required String visionLabel,
  });

  Future<void> deleteCollection({
    required String profileId,
    required String collectionId,
  });

  Future<List<CollectionDecision>> getDecisions({
    required String profileId,
    CollectionDecisionKind? kind,
  });

  /// Clears recomputable rows while preserving collections and user decisions.
  Future<void> clearDerivedData({required String profileId});

  /// Deletes only rows owned by this profile, including derived work state.
  Future<void> deleteProfile({required String profileId});

  /// Preserves or creates the stable profile-owned identity for one asset.
  Future<CollectionAssetRef> ensureAsset({
    required String profileId,
    required CollectionAsset asset,
  });

  /// Pages references across profiles for transfer and deletion reconciliation.
  Future<CollectionAssetRefPage> pageAssetRefs({
    CollectionAssetRefCursor? after,
    String? path,
    bool includeDescendants = false,
    int limit = 256,
  });

  /// Updates references owned by [profileId] atomically.
  Future<void> updateAssetRefs({
    required String profileId,
    required List<CollectionAssetRef> references,
    bool preserveEvidence = false,
  });

  /// Rebases saved subject-rule directory scopes after a verified directory move.
  ///
  /// This operation is cross-profile so empty categories and collections in
  /// other profiles retain their scope when a shared directory is moved.
  Future<void> remapSubjectDirectoryPaths({
    required String sourcePath,
    required String destinationPath,
  });

  /// Distinguishes confirmed deletion from a loss of directory access.
  Future<void> markAssetUnavailable({
    required String profileId,
    required String assetId,
    required CollectionAssetAvailability reason,
  });

  /// Reconnects one unavailable reference to a currently indexed visible file.
  ///
  /// The candidate must come from the profile's indexed catalog. Existing UUIDs
  /// at the candidate path are merged without dropping manual contributions.
  Future<String> locateAsset({
    required String profileId,
    required String assetId,
    required CollectionAsset currentAsset,
  });
}

/// Atomic durable operations for face review and person organization.
abstract interface class PeopleOrganizationRepository {
  /// Returns the profile-wide epoch used to cheaply detect organization edits.
  Future<int> getPeopleOrganizationGeneration({required String profileId});

  /// Pages durable person-organization generations, including deleted IDs.
  ///
  /// A token changes atomically whenever a person's exemplar assignments,
  /// identity, or source visibility changes.
  Future<PeopleOrganizationGenerationPage> pagePeopleOrganizationGenerations({
    required String profileId,
    String? afterPersonCollectionId,
    int limit = 256,
  });

  Future<void> confirmPerson({
    required String profileId,
    required String collectionId,
    required String name,
    required List<FaceAnchor> anchors,
    List<String> directoryPaths = const <String>[],
  });

  Future<void> rejectFace({
    required String profileId,
    required String collectionId,
    required String anchorId,
    required String revision,
    List<String> directoryPaths = const <String>[],
  });

  /// Rejects selected face assignments in one durable transaction.
  Future<void> rejectFaces({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAnchorId,
    List<String> directoryPaths = const <String>[],
  });

  /// Reconciles detections to durable anchors using unique IoU matches >= 0.70.
  ///
  /// Returns the detected rectangles with retained anchor IDs where a unique
  /// one-to-one match exists. Unmatched previous anchors remain as stale
  /// history so their assignments are available for review.
  Future<List<FaceAnchor>> reconcileFaceAnchors({
    required String profileId,
    required String assetId,
    required String mediaId,
    required String path,
    required String revision,
    required String modelVersion,
    required List<FaceAnchor> detectedAnchors,
  });

  Future<FaceAnchor?> getFaceAnchor({
    required String profileId,
    required String anchorId,
  });

  Future<FaceAssignment?> getFaceAssignment({
    required String profileId,
    required String anchorId,
  });

  Future<List<FaceAnchor>> pageFaceAnchors({
    required String profileId,
    String? afterAnchorId,
    String? mediaId,
    int limit = 256,
  });

  Future<List<FaceAssignment>> pageFaceAssignments({
    required String profileId,
    required String personCollectionId,
    String? afterAnchorId,
    int limit = 256,
    List<String> directoryPaths = const <String>[],
  });

  /// Moves selected current face assignments to another existing person.
  Future<void> moveFaceAnchorsToPerson({
    required String profileId,
    required String sourceCollectionId,
    required String targetCollectionId,
    required Map<String, String> revisionsByAnchorId,
    bool overrideDifferentPersonConflict = false,
    List<String> directoryPaths = const <String>[],
  });

  /// Suppresses face-derived membership only for the supplied file revision.
  Future<void> removePhotoFromPerson({
    required String profileId,
    required String collectionId,
    required String assetId,
    required String revision,
    List<String> directoryPaths = const <String>[],
  });

  /// Removes selected photos from one person's face assignments atomically.
  Future<void> removePersonPhotos({
    required String profileId,
    required String collectionId,
    required Map<String, String> revisionsByAssetId,
    List<String> directoryPaths = const <String>[],
  });

  Future<void> markDifferentPeople({
    required String profileId,
    required String firstCollectionId,
    required String secondCollectionId,
  });

  /// Merges both people and resolves known different-person conflicts atomically.
  Future<void> mergePeople({
    required String profileId,
    required String sourceCollectionId,
    required String targetCollectionId,
    required bool overrideDifferentPersonConflicts,
  });

  /// Moves selected anchors to a new person in one transaction.
  Future<void> splitPerson({
    required String profileId,
    required String sourceCollectionId,
    required String newCollectionId,
    required String newName,
    required List<String> anchorIds,
    List<String> directoryPaths = const <String>[],
  });
}

/// A bounded member range around the current asset.
class CollectionMemberWindow {
  const CollectionMemberWindow({
    required this.members,
    required this.anchorIndex,
    required this.hasEarlier,
    required this.hasLater,
  });

  final List<CollectionMember> members;
  final int anchorIndex;
  final bool hasEarlier;
  final bool hasLater;
}

/// Stores resumable jobs and disposable analysis projections.
abstract interface class CollectionAnalysisRepository {
  /// Deletes resumable jobs without changing organization or review decisions.
  Future<void> deleteAnalysisJobs({required String profileId});

  /// Deletes only the listed resumable jobs owned by [profileId].
  Future<void> deleteAnalysisJobsByIds({
    required String profileId,
    required List<String> jobIds,
  });

  Future<CollectionAnalysisJob?> getAnalysisJob({
    required String profileId,
    required String jobId,
  });

  Future<void> saveAnalysisJob(CollectionAnalysisJob job);

  Future<List<CollectionAnalysisJob>> getActiveAnalysisJobs({
    required String profileId,
  });

  Future<void> upsertProjection(CollectionProjection projection);

  Future<List<CollectionProjection>> getProjectionPage({
    required String profileId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 256,
  });

  /// Pages analysis proposals addressed to one saved collection.
  Future<List<CollectionProjection>> getCollectionProjectionPage({
    required String profileId,
    required String collectionId,
    required CollectionProjectionKind kind,
    String? afterProjectionId,
    int limit = 100,
  });

  Future<void> deleteProjection({
    required String profileId,
    required CollectionProjectionKind kind,
    required String projectionId,
  });
}
