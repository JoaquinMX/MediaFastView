import 'video_preparation_failure.dart';

/// Counts and status for the library-index preparation portion of a lookup.
///
/// The summary is optional so snapshots written before preparation failures
/// were resumable remain readable. A failed preparation pass is distinct from
/// a user choosing to skip the remaining work.
final class ImageLookupPreparationSummary {
  const ImageLookupPreparationSummary({
    this.totalItemCount = 0,
    this.failedItemCount = 0,
    this.wasSkipped = false,
    this.failures = const <VideoPreparationFailureSummary>[],
    this.excludedFailureCount = 0,
    this.storageWarning,
  });

  /// Number of library items in the preparation pass, when known.
  final int totalItemCount;

  /// Number of library items that could not be prepared.
  final int failedItemCount;

  /// Whether the user chose Skip & Search before preparation finished.
  final bool wasSkipped;

  /// Lightweight snapshots of the videos excluded or failed by preparation.
  final List<VideoPreparationFailureSummary> failures;

  /// Number of unchanged recorded failures excluded without retrying.
  final int excludedFailureCount;

  /// Warning produced when diagnostic records could not be persisted.
  final String? storageWarning;

  bool get hasFailures => failedItemCount > 0;

  bool get hasPartialCoverage => wasSkipped || hasFailures;

  /// Number of failures newly attempted during the current pass.
  int get attemptedFailureCount => failedItemCount - excludedFailureCount;

  ImageLookupPreparationSummary copyWith({
    int? totalItemCount,
    int? failedItemCount,
    bool? wasSkipped,
    List<VideoPreparationFailureSummary>? failures,
    int? excludedFailureCount,
    String? storageWarning,
  }) {
    return ImageLookupPreparationSummary(
      totalItemCount: totalItemCount ?? this.totalItemCount,
      failedItemCount: failedItemCount ?? this.failedItemCount,
      wasSkipped: wasSkipped ?? this.wasSkipped,
      failures: failures ?? this.failures,
      excludedFailureCount: excludedFailureCount ?? this.excludedFailureCount,
      storageWarning: storageWarning ?? this.storageWarning,
    );
  }
}
