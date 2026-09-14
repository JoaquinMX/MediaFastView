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
  });

  /// Number of library items in the preparation pass, when known.
  final int totalItemCount;

  /// Number of library items that could not be prepared.
  final int failedItemCount;

  /// Whether the user chose Skip & Search before preparation finished.
  final bool wasSkipped;

  bool get hasFailures => failedItemCount > 0;

  bool get hasPartialCoverage => wasSkipped || hasFailures;

  ImageLookupPreparationSummary copyWith({
    int? totalItemCount,
    int? failedItemCount,
    bool? wasSkipped,
  }) {
    return ImageLookupPreparationSummary(
      totalItemCount: totalItemCount ?? this.totalItemCount,
      failedItemCount: failedItemCount ?? this.failedItemCount,
      wasSkipped: wasSkipped ?? this.wasSkipped,
    );
  }
}
