import '../entities/media_analysis_cache_entry.dart';

/// Persistent cache boundary for descriptions and retry-suppressed failures.
abstract interface class MediaAnalysisCache {
  String? get storageWarning;

  Future<MediaAnalysisCachedDescription?> readDescription({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  });

  Future<MediaAnalysisCachedFailure?> readFailure({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  });

  Future<void> writeDescription({
    required String profileId,
    required MediaAnalysisCachedDescription description,
    int? expectedGeneration,
    bool Function()? isStillValid,
  });

  Future<void> writeFailure({
    required String profileId,
    required MediaAnalysisCachedFailure failure,
    int? expectedGeneration,
    bool Function()? isStillValid,
  });
}
