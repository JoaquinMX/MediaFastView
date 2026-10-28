import 'media_analysis_description.dart';

/// A cached successful Vision description.
class MediaAnalysisCachedDescription {
  const MediaAnalysisCachedDescription({
    required this.path,
    required this.fingerprint,
    required this.recipe,
    required this.descriptor,
    this.timestampMs,
  });

  final String path;
  final String fingerprint;
  final String recipe;
  final int? timestampMs;
  final MediaAnalysisDescription descriptor;
}

/// A cached native failure suppressed until the caller explicitly retries.
class MediaAnalysisCachedFailure {
  const MediaAnalysisCachedFailure({
    required this.path,
    required this.fingerprint,
    required this.message,
    required this.attemptedAt,
    this.recipe,
    this.timestampMs,
    this.stage,
    this.nativeErrorDomain,
    this.nativeErrorCode,
    this.diagnosticDetails,
  });

  final String path;
  final String fingerprint;
  final String? recipe;
  final int? timestampMs;
  final String message;
  final DateTime attemptedAt;
  final String? stage;
  final String? nativeErrorDomain;
  final int? nativeErrorCode;
  final String? diagnosticDetails;
}
