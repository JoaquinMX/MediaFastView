import '../../domain/entities/duplicate_scan_progress.dart';
import '../../domain/entities/image_lookup_preparation_summary.dart';
import '../../domain/entities/video_preparation_failure.dart';

/// The fields needed to render one preparation failure in the lookup UI.
final class PreparationIssueViewData {
  const PreparationIssueViewData({
    required this.mediaId,
    required this.name,
    required this.path,
    required this.mode,
    required this.stage,
    required this.explanation,
    required this.attemptedAt,
    required this.availableFrameCount,
    required this.lastTimestamp,
    required this.diagnosticDetails,
    required this.isNew,
  });

  factory PreparationIssueViewData.fromFailure(
    VideoPreparationFailure failure, {
    bool? isNew,
  }) {
    return PreparationIssueViewData(
      mediaId: failure.mediaId,
      name: failure.name,
      path: failure.path,
      mode: _pipelineLabel(failure.pipeline),
      stage: failure.stageLabel,
      explanation: failure.explanation,
      attemptedAt: failure.attemptedAt,
      availableFrameCount: failure.frameCount,
      lastTimestamp: failure.lastTimestamp,
      diagnosticDetails: failure.diagnosticDetails,
      isNew: isNew ?? !failure.previouslyFailed,
    );
  }

  factory PreparationIssueViewData.fromSummary(
    VideoPreparationFailureSummary failure, {
    bool? isNew,
  }) {
    final details = <String>[
      'Video: ${failure.name}',
      'Path: ${failure.path}',
      'Pipeline: ${_pipelineLabel(failure.pipeline)}',
      'Stage: ${failure.stage.label}',
      'Attempted: ${failure.attemptedAt.toIso8601String()}',
      'Fingerprint: ${failure.sourceFingerprint}',
      'Frames available: ${failure.frameCount}',
      if (failure.lastTimestamp != null)
        'Last timestamp: ${failure.lastTimestamp!.inMilliseconds} ms',
      if (failure.nativeErrorDomain != null || failure.nativeErrorCode != null)
        'Native error: ${failure.nativeErrorDomain ?? 'unknown'} '
            '${failure.nativeErrorCode == null ? '' : '(${failure.nativeErrorCode})'}',
      if (failure.underlyingErrorDomain != null ||
          failure.underlyingErrorCode != null)
        'Underlying error: ${failure.underlyingErrorDomain ?? 'unknown'} '
            '${failure.underlyingErrorCode == null ? '' : '(${failure.underlyingErrorCode})'}',
      if (failure.underlyingErrorMessage != null)
        'Underlying message: ${failure.underlyingErrorMessage}',
      'Explanation: ${failure.explanation}',
      if (failure.details != null) 'Details: ${failure.details}',
    ];
    return PreparationIssueViewData(
      mediaId: failure.mediaId,
      name: failure.name,
      path: failure.path,
      mode: _pipelineLabel(failure.pipeline),
      stage: failure.stage.label,
      explanation: failure.explanation,
      attemptedAt: failure.attemptedAt,
      availableFrameCount: failure.frameCount,
      lastTimestamp: failure.lastTimestamp,
      diagnosticDetails: details.join('\n'),
      isNew: isNew ?? !failure.previouslyFailed,
    );
  }

  final String mediaId;
  final String name;
  final String path;
  final String mode;
  final String stage;
  final String explanation;
  final DateTime attemptedAt;
  final int availableFrameCount;
  final Duration? lastTimestamp;
  final String diagnosticDetails;
  final bool isNew;

  String get freshnessLabel => isNew ? 'New failure' : 'Previously failed';

  String get frameCoverageText {
    final count = availableFrameCount;
    final timestamp = lastTimestamp;
    final parts = <String>[
      '$count frame${count == 1 ? '' : 's'} available',
      if (timestamp != null) 'last timestamp ${_formatDuration(timestamp)}',
    ];
    return parts.join(' · ');
  }

  static String _pipelineLabel(VideoPreparationPipeline pipeline) {
    return switch (pipeline) {
      VideoPreparationPipeline.mediaMatches => 'Media matches',
      VideoPreparationPipeline.standard => 'Standard precision',
      VideoPreparationPipeline.maximum => 'Maximum precision',
    };
  }

  static String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final base = hours > 0
        ? '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}'
        : '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    return duration.inMilliseconds.remainder(1000) == 0
        ? base
        : '$base.${duration.inMilliseconds.remainder(1000).toString().padLeft(3, '0')}';
  }
}

/// All preparation issues visible for one lookup operation or saved snapshot.
final class PreparationIssuesViewData {
  const PreparationIssuesViewData({
    this.issues = const <PreparationIssueViewData>[],
    this.previouslyExcludedCount = 0,
    this.reportedFailureCount = 0,
    this.storageWarning,
    this.isHistorySnapshot = false,
  });

  final List<PreparationIssueViewData> issues;
  final int previouslyExcludedCount;
  final int reportedFailureCount;
  final String? storageWarning;
  final bool isHistorySnapshot;

  int get newFailureCount => issues.isNotEmpty
      ? issues.where((issue) => issue.isNew).length
      : (reportedFailureCount - previouslyExcludedCount)
            .clamp(0, reportedFailureCount)
            .toInt();

  int get previousFailureCount => issues.isNotEmpty
      ? issues.where((issue) => !issue.isNew).length
      : previouslyExcludedCount;

  /// Number of old failures that were attempted again and failed.
  int get retriedPreviousFailureCount =>
      (previousFailureCount - previouslyExcludedCount)
          .clamp(0, previousFailureCount)
          .toInt();

  bool get hasIssues =>
      issues.isNotEmpty ||
      previouslyExcludedCount > 0 ||
      reportedFailureCount > 0 ||
      storageWarning != null;

  int get totalFailureCount => issues.isNotEmpty
      ? issues.length
      : (reportedFailureCount > previouslyExcludedCount
            ? reportedFailureCount
            : previouslyExcludedCount);

  /// Converts the live progress event into data suitable for the report.
  factory PreparationIssuesViewData.fromProgress(
    DuplicateScanProgress progress,
  ) {
    return PreparationIssuesViewData(
      issues: progress.failures
          .map(PreparationIssueViewData.fromFailure)
          .toList(growable: false),
      previouslyExcludedCount: progress.excludedFailureCount,
      reportedFailureCount: progress.failed,
      storageWarning: progress.storageWarning,
    );
  }

  /// Converts the lightweight metadata retained in a history snapshot.
  factory PreparationIssuesViewData.fromSummary(
    ImageLookupPreparationSummary summary, {
    bool isHistorySnapshot = false,
  }) {
    return PreparationIssuesViewData(
      issues: summary.failures
          .map(PreparationIssueViewData.fromSummary)
          .toList(growable: false),
      previouslyExcludedCount: summary.excludedFailureCount,
      reportedFailureCount: summary.failedItemCount,
      storageWarning: summary.storageWarning,
      isHistorySnapshot: isHistorySnapshot,
    );
  }
}
