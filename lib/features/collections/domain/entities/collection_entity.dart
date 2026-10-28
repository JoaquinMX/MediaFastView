import 'collection_types.dart';

/// A profile-owned virtual collection of existing library assets.
class CollectionEntity {
  const CollectionEntity({
    required this.id,
    required this.profileId,
    required this.kind,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.coverAssetId,
    this.coverFaceAnchorId,
    this.subjectRule,
    this.isInitializingSubjectCandidates = false,
    this.subjectCandidateBootstrapRevision = 0,
    this.subjectCandidateBootstrapError,
  });

  final String id;
  final String profileId;
  final CollectionKind kind;
  final String name;
  final String? coverAssetId;

  /// Durable face anchor used to crop [coverAssetId], when it is a person cover.
  final String? coverFaceAnchorId;

  /// Whether derived subject-review candidates are still being bootstrapped.
  ///
  /// Candidate seeding is resumable derived work; confirmed members are never
  /// created by this process.
  final bool isInitializingSubjectCandidates;

  /// Advances after each durable page of subject-candidate bootstrap work.
  final int subjectCandidateBootstrapRevision;

  /// Recoverable bootstrap error suitable for display and explicit retry.
  final String? subjectCandidateBootstrapError;

  final SubjectCollectionRule? subjectRule;
  final DateTime createdAt;
  final DateTime updatedAt;
}

/// The persisted Vision label and thresholds that define a subject collection.
class SubjectCollectionRule {
  const SubjectCollectionRule({
    required this.visionLabel,
    this.strongConfidence = 0.50,
    this.possibleConfidence = 0.20,
    this.minimumStrongFiles = 3,
    this.directoryPaths = const <String>[],
  });

  final String visionLabel;
  final double strongConfidence;
  final double possibleConfidence;
  final int minimumStrongFiles;

  /// Absolute directories whose files may contribute to this subject rule.
  ///
  /// An empty list leaves the rule unrestricted.
  final List<String> directoryPaths;
}

/// A collection row with distinct member and availability counts.
class CollectionSummary {
  const CollectionSummary({
    required this.collection,
    required this.memberCount,
    required this.availableCount,
    this.pendingCount = 0,
    this.unavailableCount = 0,
  });

  final CollectionEntity collection;
  final int memberCount;
  final int availableCount;
  final int pendingCount;
  final int unavailableCount;
}

/// A bounded page of profile-owned collection summaries.
class CollectionSummaryPage {
  const CollectionSummaryPage({
    required this.collections,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<CollectionSummary> collections;
  final String? nextCursor;
  final bool hasMore;
}
