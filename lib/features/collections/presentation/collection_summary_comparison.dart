import 'package:flutter/foundation.dart';

import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';

/// Presentation-local equivalence for ordered collection-summary pages.
///
/// Background refreshes ([CollectionsScreen._refreshVisibleCollectionsPage]
/// and [PeopleReviewScreen._refreshVisibleNamedPeoplePage]) re-read the
/// visible page to discover committed changes. The repository returns fresh
/// objects on every read, so identity comparison would replace the settled
/// grid on every notification. These helpers compare only display-relevant
/// content in order plus pagination metadata, so equivalent refreshes skip
/// the grid replacement while real updates still propagate.
///
/// Compared per summary: id, profile, kind, name, member/availability counts,
/// cover asset/face-anchor ids, subject-candidate bootstrap state and error,
/// and the saved subject rule. Mutable bookkeeping that never reaches the
/// grid ([CollectionEntity.createdAt]/[updatedAt]) is intentionally ignored.
///
/// Both refresh paths subscribe to the same providers as before
/// (`collectionsRevisionProvider`, `peopleReviewRefreshProvider`,
/// `peopleNamedSummaryRefreshProvider`); this helper is pure and adds no
/// subscriptions, so it cannot go stale with respect to those triggers.
bool collectionSummaryPagesEquivalent({
  required List<CollectionSummary> current,
  required List<CollectionSummary> next,
  required String? currentCursor,
  required String? nextCursor,
  required bool currentHasMore,
  required bool nextHasMore,
}) {
  if (currentCursor != nextCursor || currentHasMore != nextHasMore) {
    return false;
  }
  if (current.length != next.length) {
    return false;
  }
  for (var index = 0; index < current.length; index++) {
    if (!collectionSummariesEquivalent(current[index], next[index])) {
      return false;
    }
  }
  return true;
}

/// Display-relevant equivalence for one summary row (order-sensitive callers
/// compare positionally, so reordering propagates as a change).
bool collectionSummariesEquivalent(
  CollectionSummary current,
  CollectionSummary next,
) {
  final currentCollection = current.collection;
  final nextCollection = next.collection;
  return currentCollection.id == nextCollection.id &&
      currentCollection.profileId == nextCollection.profileId &&
      currentCollection.kind == nextCollection.kind &&
      currentCollection.name == nextCollection.name &&
      currentCollection.coverAssetId == nextCollection.coverAssetId &&
      currentCollection.coverFaceAnchorId == nextCollection.coverFaceAnchorId &&
      currentCollection.isInitializingSubjectCandidates ==
          nextCollection.isInitializingSubjectCandidates &&
      currentCollection.subjectCandidateBootstrapRevision ==
          nextCollection.subjectCandidateBootstrapRevision &&
      currentCollection.subjectCandidateBootstrapError ==
          nextCollection.subjectCandidateBootstrapError &&
      subjectCollectionRulesEquivalent(
        currentCollection.subjectRule,
        nextCollection.subjectRule,
      ) &&
      current.memberCount == next.memberCount &&
      current.availableCount == next.availableCount &&
      current.pendingCount == next.pendingCount &&
      current.unavailableCount == next.unavailableCount;
}

/// Equivalence for the saved subject rule that gates suggestion rows.
bool subjectCollectionRulesEquivalent(
  SubjectCollectionRule? current,
  SubjectCollectionRule? next,
) {
  if (identical(current, next)) {
    return true;
  }
  if (current == null || next == null) {
    return false;
  }
  return current.visionLabel == next.visionLabel &&
      current.strongConfidence == next.strongConfidence &&
      current.possibleConfidence == next.possibleConfidence &&
      current.minimumStrongFiles == next.minimumStrongFiles &&
      listEquals(current.directoryPaths, next.directoryPaths);
}
