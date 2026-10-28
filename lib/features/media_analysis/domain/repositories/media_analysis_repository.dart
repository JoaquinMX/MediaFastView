import '../entities/media_analysis_preparation.dart';
import '../entities/media_analysis_request.dart';

/// Resolves a completed preparation to its current indexed asset identity.
typedef MediaAnalysisProjectionIdentityResolver =
    Future<MediaAnalysisProjectionIdentity?> Function(
      MediaAnalysisRequest request,
      MediaAnalysisPreparation preparation,
    );

/// Prepares Vision data once and publishes recoverable subject projections.
abstract interface class MediaAnalysisRepository {
  String? get storageWarning;

  Future<MediaAnalysisPreparation> prepare(
    MediaAnalysisRequest request, {
    MediaAnalysisCancellation? cancellation,
    MediaAnalysisPriority priority = MediaAnalysisPriority.foreground,
  });

  /// Reconciles one catalog page. Callers page [LibraryMediaCatalog] and pass
  /// only current, profile-visible assets as requests.
  Future<MediaAnalysisReconciliationResult> reconcilePage(
    Iterable<MediaAnalysisRequest> requests, {
    MediaAnalysisCancellation? cancellation,
  });

  /// Retries projection sink calls retained after transient in-process errors.
  Future<void> retryPendingProjections();
}

/// Idempotently persists subject evidence without coupling analysis to Isar.
abstract interface class MediaAnalysisProjectionSink {
  Future<void> upsert(MediaAnalysisProjection projection);
}
