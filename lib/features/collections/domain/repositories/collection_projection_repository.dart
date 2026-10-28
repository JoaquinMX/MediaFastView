/// A complete cached Vision classification used for subject projections.
class SubjectClassificationProjection {
  const SubjectClassificationProjection({
    required this.profileId,
    required this.assetId,
    required this.mediaId,
    required this.revision,
    required this.recipe,
    required this.payload,
    required this.updatedAt,
  });

  final String profileId;
  final String assetId;
  final String mediaId;
  final String revision;
  final String recipe;

  /// Serialized full labels, confidences and any frame timestamps.
  final String payload;
  final DateTime updatedAt;
}

/// Persists and pages cached subject-classification projections.
abstract interface class CollectionProjectionRepository {
  Future<void> upsertSubjectProjection(
    SubjectClassificationProjection projection,
  );

  Future<List<SubjectClassificationProjection>> pageSubjectProjections({
    required String profileId,
    String? afterProjectionId,
    int limit = 256,
  });
}
