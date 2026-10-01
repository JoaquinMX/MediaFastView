import 'video_preparation_failure.dart';

/// Progress of the perceptual-hashing pass over the library.
///
/// Hashing decodes every image through the platform engine, so on a large
/// library it takes real time — the UI drives a determinate bar off this and
/// offers a cancel. Reused hashes (unchanged files) are counted separately so
/// an incremental rescan can show how little work it actually did.
class DuplicateScanProgress {
  const DuplicateScanProgress({
    required this.processed,
    required this.total,
    this.reused = 0,
    this.failed = 0,
    this.currentItemProcessed = 0,
    this.currentItemTotal = 0,
    this.isComplete = false,
    this.isCancelled = false,
    this.pipeline,
    this.currentVideoId,
    this.currentVideoName,
    this.currentVideoPath,
    this.stage,
    this.failures = const <VideoPreparationFailure>[],
    this.newFailureCount = 0,
    this.previousFailureCount = 0,
    this.excludedFailureCount = 0,
    this.storageWarning,
    this.outcome,
  });

  const DuplicateScanProgress.initial()
    : processed = 0,
      total = 0,
      reused = 0,
      failed = 0,
      currentItemProcessed = 0,
      currentItemTotal = 0,
      isComplete = false,
      isCancelled = false,
      pipeline = null,
      currentVideoId = null,
      currentVideoName = null,
      currentVideoPath = null,
      stage = null,
      failures = const <VideoPreparationFailure>[],
      newFailureCount = 0,
      previousFailureCount = 0,
      excludedFailureCount = 0,
      storageWarning = null,
      outcome = null;

  /// Images hashed or reused so far.
  final int processed;

  /// Total images to process.
  final int total;

  /// How many of [processed] came from the cache rather than a fresh decode.
  final int reused;

  /// Images that could not be decoded (unsupported/corrupt) and were skipped.
  final int failed;

  /// Work completed inside the currently decoded media item, when available.
  final int currentItemProcessed;

  /// Total work inside the current item, or zero when the native reader cannot
  /// know it without a second pass.
  final int currentItemTotal;

  final bool isComplete;
  final bool isCancelled;

  /// The preparation pipeline represented by this progress event.
  final VideoPreparationPipeline? pipeline;

  /// Identity of the video currently being prepared, if one is active.
  final String? currentVideoId;
  final String? currentVideoName;
  final String? currentVideoPath;

  /// The current preparation stage, when the pipeline can report it.
  final VideoPreparationStage? stage;

  /// Failures known by the end of this pass, including suppressed failures.
  final List<VideoPreparationFailure> failures;

  /// Failures recorded by this pass for the first time.
  final int newFailureCount;

  /// Previously recorded failures that were attempted again and failed.
  final int previousFailureCount;

  /// Recorded failures excluded without another decode attempt.
  final int excludedFailureCount;

  /// A warning when the file-backed diagnostic store could not be used.
  final String? storageWarning;

  /// Outcome of the current video when this is a per-video event.
  final VideoPreparationOutcome? outcome;

  double get fraction {
    if (total <= 0) return 1;
    return (processed / total).clamp(0, 1).toDouble();
  }

  DuplicateScanProgress copyWith({
    int? processed,
    int? total,
    int? reused,
    int? failed,
    int? currentItemProcessed,
    int? currentItemTotal,
    bool? isComplete,
    bool? isCancelled,
    VideoPreparationPipeline? pipeline,
    String? currentVideoId,
    String? currentVideoName,
    String? currentVideoPath,
    VideoPreparationStage? stage,
    List<VideoPreparationFailure>? failures,
    int? newFailureCount,
    int? previousFailureCount,
    int? excludedFailureCount,
    String? storageWarning,
    VideoPreparationOutcome? outcome,
  }) {
    return DuplicateScanProgress(
      processed: processed ?? this.processed,
      total: total ?? this.total,
      reused: reused ?? this.reused,
      failed: failed ?? this.failed,
      currentItemProcessed: currentItemProcessed ?? this.currentItemProcessed,
      currentItemTotal: currentItemTotal ?? this.currentItemTotal,
      isComplete: isComplete ?? this.isComplete,
      isCancelled: isCancelled ?? this.isCancelled,
      pipeline: pipeline ?? this.pipeline,
      currentVideoId: currentVideoId ?? this.currentVideoId,
      currentVideoName: currentVideoName ?? this.currentVideoName,
      currentVideoPath: currentVideoPath ?? this.currentVideoPath,
      stage: stage ?? this.stage,
      failures: failures ?? this.failures,
      newFailureCount: newFailureCount ?? this.newFailureCount,
      previousFailureCount: previousFailureCount ?? this.previousFailureCount,
      excludedFailureCount: excludedFailureCount ?? this.excludedFailureCount,
      storageWarning: storageWarning ?? this.storageWarning,
      outcome: outcome ?? this.outcome,
    );
  }
}

/// A cooperative cancel signal for a running scan. The hashing loop checks
/// [isCancelled] between images and stops early when it is set.
class DuplicateScanCancellation {
  bool _isCancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  bool get isCancelled => _isCancelled;

  void Function() addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) {
      return;
    }
    _isCancelled = true;
    final listeners = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}
