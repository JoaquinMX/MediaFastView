import '../../../media_library/domain/entities/media_entity.dart';

/// Identifies one file and one Vision preparation recipe.
class MediaAnalysisRequest {
  const MediaAnalysisRequest({
    required this.profileId,
    required this.path,
    required this.mediaType,
    required this.recipe,
    this.bookmarkData,
    this.timestampMs,
    this.assetId,
    this.mediaId,
    this.revision,
    this.retryFailed = false,
    this.requireProjectionPersistence = false,
    this.cacheGeneration,
    this.isStillCurrent,
  });

  final String profileId;
  final String path;
  final MediaType mediaType;
  final String recipe;
  final String? bookmarkData;
  final int? timestampMs;

  /// Stable profile asset identity, when the caller is analyzing a catalog row.
  final String? assetId;

  /// Current indexed media ID associated with [assetId].
  final String? mediaId;

  /// The catalog revision that was current when the request was created.
  final String? revision;

  /// Whether an unchanged cached native failure should be attempted again.
  final bool retryFailed;

  /// Whether an indexed caller requires its durable projection before success.
  ///
  /// Foreground matching leaves this false so optional indexing cannot make a
  /// successful Vision result fail. Explicit background indexing opts in for
  /// untimestamped, full-asset analyses; timestamped frame queries are not
  /// eligible for durable subject projection.
  final bool requireProjectionPersistence;

  /// Optional cache generation used to reject writes after profile clearing.
  final int? cacheGeneration;

  /// Scope and source guard checked immediately before durable writes.
  final bool Function()? isStillCurrent;

  MediaAnalysisRequest copyWith({
    bool? retryFailed,
    bool Function()? isStillCurrent,
  }) => MediaAnalysisRequest(
    profileId: profileId,
    path: path,
    mediaType: mediaType,
    recipe: recipe,
    bookmarkData: bookmarkData,
    timestampMs: timestampMs,
    assetId: assetId,
    mediaId: mediaId,
    revision: revision,
    retryFailed: retryFailed ?? this.retryFailed,
    requireProjectionPersistence: requireProjectionPersistence,
    cacheGeneration: cacheGeneration,
    isStillCurrent: isStillCurrent ?? this.isStillCurrent,
  );
}

/// Selects when a file may enter the serialized native inference worker.
enum MediaAnalysisPriority { foreground, background }

/// A caller-owned cancellation signal. Shared work is canceled only after its
/// last live caller detaches.
abstract interface class MediaAnalysisCancellation {
  bool get isCancelled;

  void Function() addListener(void Function() listener);
}
