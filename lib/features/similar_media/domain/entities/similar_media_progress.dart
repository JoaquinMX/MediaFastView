/// Progress for a similar-media operation.
///
/// The `currentMedia*` fields identify upcoming/in-flight work: the candidate
/// whose description or comparison is about to start (or is underway). They
/// do not identify the candidate that just completed; the completed outcome
/// is carried by the [SimilarMediaUpdate.match]/`issue` deltas instead. The
/// terminal progress clears the `currentMedia*` fields.
class SimilarMediaProgress {
  const SimilarMediaProgress({
    required this.processed,
    required this.total,
    this.currentMediaId,
    this.currentMediaName,
    this.currentMediaPath,
    this.isComplete = false,
    this.isCancelled = false,
    this.storageWarning,
  });

  const SimilarMediaProgress.initial()
    : processed = 0,
      total = 0,
      currentMediaId = null,
      currentMediaName = null,
      currentMediaPath = null,
      isComplete = false,
      isCancelled = false,
      storageWarning = null;

  final int processed;
  final int total;
  final String? currentMediaId;
  final String? currentMediaName;
  final String? currentMediaPath;
  final bool isComplete;
  final bool isCancelled;
  final String? storageWarning;

  double get fraction =>
      total <= 0 ? 0 : (processed / total).clamp(0, 1).toDouble();

  SimilarMediaProgress copyWith({
    int? processed,
    int? total,
    String? currentMediaId,
    String? currentMediaName,
    String? currentMediaPath,
    bool? isComplete,
    bool? isCancelled,
    String? storageWarning,
    bool clearStorageWarning = false,
    bool clearCurrentMedia = false,
  }) {
    return SimilarMediaProgress(
      processed: processed ?? this.processed,
      total: total ?? this.total,
      currentMediaId: clearCurrentMedia
          ? null
          : currentMediaId ?? this.currentMediaId,
      currentMediaName: clearCurrentMedia
          ? null
          : currentMediaName ?? this.currentMediaName,
      currentMediaPath: clearCurrentMedia
          ? null
          : currentMediaPath ?? this.currentMediaPath,
      isComplete: isComplete ?? this.isComplete,
      isCancelled: isCancelled ?? this.isCancelled,
      storageWarning: clearStorageWarning
          ? null
          : storageWarning ?? this.storageWarning,
    );
  }
}
