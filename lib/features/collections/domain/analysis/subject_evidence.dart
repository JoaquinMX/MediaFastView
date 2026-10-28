import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

/// One Vision label's strongest confidence for a source image or video.
class SubjectLabelEvidence {
  const SubjectLabelEvidence({
    required this.visionLabel,
    required this.confidence,
    this.bestVideoTimestampMs,
  });

  final String visionLabel;
  final double confidence;

  /// Timestamp of the strongest sampled video frame, when applicable.
  final int? bestVideoTimestampMs;
}

/// Indexed per-file evidence derived from one full classification projection.
class SubjectAssetEvidence {
  const SubjectAssetEvidence({
    required this.profileId,
    required this.assetId,
    required this.mediaId,
    required this.revision,
    required this.recipe,
    required this.rootScopeKey,
    required this.labels,
    required this.updatedAt,
  });

  final String profileId;
  final String assetId;
  final String mediaId;
  final String revision;
  final String recipe;

  /// Hash of the explicitly selected roots; the empty selection is `all`.
  final String rootScopeKey;
  final List<SubjectLabelEvidence> labels;
  final DateTime updatedAt;
}

/// Strong and possible distinct-file counts for one actual Vision label.
class SubjectLabelTally {
  const SubjectLabelTally({
    required this.strongFiles,
    required this.possibleFiles,
  });

  final int strongFiles;
  final int possibleFiles;
}

/// One bounded keyset page of matching per-file label evidence.
class SubjectEvidencePage {
  const SubjectEvidencePage({
    required this.evidence,
    required this.nextAssetId,
    required this.hasMore,
  });

  final List<SubjectAssetEvidence> evidence;
  final String? nextAssetId;
  final bool hasMore;
}

/// A user-selected, current-revision subject match to confirm atomically.
class SubjectEvidenceSelection {
  const SubjectEvidenceSelection({
    required this.assetId,
    required this.revision,
    required this.confidence,
    this.bestVideoTimestampMs,
  });

  final String assetId;
  final String revision;
  final double confidence;
  final int? bestVideoTimestampMs;
}

/// A persisted, reviewable actual-label category proposal.
class SubjectSuggestion {
  const SubjectSuggestion({
    required this.profileId,
    required this.visionLabel,
    required this.recipe,
    required this.rootScopeKey,
    required this.strongFileCount,
    required this.possibleFileCount,
    required this.updatedAt,
  });

  final String profileId;
  final String visionLabel;
  final String recipe;
  final String rootScopeKey;
  final int strongFileCount;
  final int possibleFileCount;
  final DateTime updatedAt;
}

/// Confidence band of one current candidate for a saved subject collection.
enum SubjectCandidateStrength { strong, possible }

/// One visible, current-revision image matching a saved or unsaved subject.
class SubjectCollectionCandidate {
  const SubjectCollectionCandidate({
    required this.assetId,
    required this.mediaId,
    required this.path,
    required this.revision,
    required this.type,
    required this.size,
    required this.lastModified,
    required this.directoryId,
    required this.bookmarkData,
    required this.visionLabel,
    required this.recipe,
    required this.confidence,
    required this.strength,
    required this.bestVideoTimestampMs,
  });

  final String assetId;
  final String mediaId;
  final String path;
  final String revision;
  final MediaType type;
  final int size;
  final DateTime lastModified;
  final String directoryId;
  final String? bookmarkData;
  final String visionLabel;
  final String recipe;
  final double confidence;
  final SubjectCandidateStrength strength;
  final int? bestVideoTimestampMs;
}

/// Stable keyset page of current, unconfirmed subject candidates.
///
/// A page may have no [evidence] and still have [hasMore] set when its raw
/// evidence batch contained only unavailable, stale, or out-of-filter
/// sources. [nextCursor] tracks raw indexed progress, including rows omitted
/// by a directory filter. Continue from [nextCursor] while [hasMore] is true.
class SubjectCollectionCandidatePage {
  const SubjectCollectionCandidatePage({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<SubjectCollectionCandidate> items;
  final String? nextCursor;
  final bool hasMore;
}

/// One bounded projection-page reconciliation result.
class SubjectReconciliationResult {
  const SubjectReconciliationResult({
    required this.processed,
    required this.failed,
    required this.nextProjectionId,
    required this.hasMore,
  });

  final int processed;
  final int failed;
  final String? nextProjectionId;
  final bool hasMore;
}
