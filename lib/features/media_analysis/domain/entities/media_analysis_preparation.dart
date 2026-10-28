import 'media_analysis_description.dart';
import 'media_analysis_request.dart';
import 'media_analysis_cache_entry.dart';

/// Current file metadata used to validate a cached Vision result.
class MediaAnalysisFileMetadata {
  const MediaAnalysisFileMetadata({
    required this.size,
    required this.lastModified,
  });

  final int size;
  final DateTime lastModified;
}

/// A complete description and the file identity it was prepared from.
class MediaAnalysisPreparation {
  const MediaAnalysisPreparation({
    required this.request,
    required this.description,
    required this.metadata,
    required this.fingerprint,
    required this.wasCached,
  });

  final MediaAnalysisRequest request;
  final MediaAnalysisDescription description;
  final MediaAnalysisFileMetadata metadata;
  final String fingerprint;
  final bool wasCached;
}

/// Durable subject evidence delivered to the collections projection boundary.
class MediaAnalysisProjection {
  const MediaAnalysisProjection({
    required this.profileId,
    required this.assetId,
    required this.mediaId,
    required this.revision,
    required this.path,
    required this.fingerprint,
    required this.recipe,
    required this.description,
  });

  final String profileId;
  final String assetId;
  final String mediaId;
  final String revision;
  final String path;
  final String fingerprint;
  final String recipe;
  final MediaAnalysisDescription description;

  /// Stable key for idempotent projection upserts.
  String get idempotencyKey =>
      '$profileId\u0000$assetId\u0000$revision\u0000$recipe';
}

/// Current Collections identity for a profile-visible indexed media file.
class MediaAnalysisProjectionIdentity {
  const MediaAnalysisProjectionIdentity({
    required this.assetId,
    required this.mediaId,
    required this.revision,
    required this.path,
    this.isStillCurrent,
  });

  final String assetId;
  final String mediaId;
  final String revision;
  final String path;

  /// Rechecks catalog visibility and revision immediately before upsert.
  final bool Function()? isStillCurrent;
}

/// Summarizes one bounded page of background cache reconciliation.
class MediaAnalysisReconciliationResult {
  const MediaAnalysisReconciliationResult({
    required this.processed,
    required this.failures,
    this.isCancelled = false,
  });

  final int processed;
  final List<Object> failures;
  final bool isCancelled;
}

/// Thrown when the requested file cannot be read or has disappeared.
class MediaAnalysisFileUnavailableException implements Exception {
  const MediaAnalysisFileUnavailableException(this.path, this.message);

  final String path;
  final String message;

  @override
  String toString() => message;
}

/// Thrown when an indexed caller cannot durably publish a Vision projection.
class MediaAnalysisProjectionPersistenceException implements Exception {
  const MediaAnalysisProjectionPersistenceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when a previous failure is suppressed until an explicit retry.
class MediaAnalysisSuppressedFailureException implements Exception {
  const MediaAnalysisSuppressedFailureException(this.failure);

  final MediaAnalysisCachedFailure failure;
}

/// Marker for native bridge errors with optional structured diagnostics.
abstract interface class MediaAnalysisNativeFailure {
  String? get stage;
  String? get nativeErrorDomain;
  int? get nativeErrorCode;
  String? get diagnosticDetails;
}

/// Marker for native cancellation, which is never cached as a failure.
abstract interface class MediaAnalysisNativeCancelled implements Exception {}

/// Raised when a caller's own subscription is canceled.
class MediaAnalysisCancelledException implements Exception {
  const MediaAnalysisCancelledException();
}
