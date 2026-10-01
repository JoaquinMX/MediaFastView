import 'package:flutter/services.dart';

import '../../../media_library/domain/entities/media_entity.dart';

/// The library preparation pipeline that encountered a video failure.
enum VideoPreparationPipeline { mediaMatches, standard, maximum }

/// The point at which video preparation stopped.
///
/// Some stages are aliases in spirit (for example, decoding is the work done
/// while analyzing frames), but they remain separate so a report can explain
/// what the native reader was doing when it failed.
enum VideoPreparationStage {
  opening,
  decoding,
  descriptorGeneration,
  chunkPersistence,
  finalValidation,
  unknown,
}

extension VideoPreparationStageX on VideoPreparationStage {
  /// Text used by progress indicators and diagnostic reports.
  String get label => switch (this) {
    VideoPreparationStage.opening => 'opening',
    VideoPreparationStage.decoding => 'analyzing frames',
    VideoPreparationStage.descriptorGeneration => 'generating descriptor',
    VideoPreparationStage.chunkPersistence => 'saving index',
    VideoPreparationStage.finalValidation => 'validating index',
    VideoPreparationStage.unknown => 'preparing',
  };
}

/// Compatibility name for callers that use the failure-specific terminology.
typedef VideoPreparationFailureStage = VideoPreparationStage;

/// A native or Dart exception with the information needed in a diagnostic.
class VideoPreparationException implements Exception {
  const VideoPreparationException({
    required this.message,
    this.stage,
    this.frameCount,
    this.lastTimestamp,
    this.nativeErrorDomain,
    this.nativeErrorCode,
    this.underlyingErrorDomain,
    this.underlyingErrorCode,
    this.underlyingErrorMessage,
    this.details,
  });

  final String message;
  final VideoPreparationStage? stage;
  final int? frameCount;
  final Duration? lastTimestamp;
  final String? nativeErrorDomain;
  final int? nativeErrorCode;
  final String? underlyingErrorDomain;
  final int? underlyingErrorCode;
  final String? underlyingErrorMessage;
  final Object? details;

  @override
  String toString() => message;
}

/// A bounded, profile-local explanation for a failed video preparation.
///
/// Records are keyed by media id and pipeline in [PreparationFailureStore].
/// The source fingerprint makes an old failure eligible again when the library
/// metadata changes, while [previouslyFailed] lets the live report distinguish
/// a newly attempted failure from an excluded earlier one.
class VideoPreparationFailure {
  const VideoPreparationFailure({
    required this.mediaId,
    required this.path,
    required this.name,
    required this.pipeline,
    required this.stage,
    required this.sourceFingerprint,
    required this.attemptedAt,
    required this.explanation,
    this.frameCount = 0,
    this.lastTimestamp,
    this.nativeErrorDomain,
    this.nativeErrorCode,
    this.underlyingErrorDomain,
    this.underlyingErrorCode,
    this.underlyingErrorMessage,
    this.details,
    this.previouslyFailed = false,
  });

  static const int maxTextLength = 2000;
  static const int maxPathLength = 4096;

  final String mediaId;
  final String path;
  final String name;
  final VideoPreparationPipeline pipeline;
  final VideoPreparationStage stage;
  final String sourceFingerprint;
  final DateTime attemptedAt;
  final int frameCount;
  final Duration? lastTimestamp;
  final String? nativeErrorDomain;
  final int? nativeErrorCode;
  final String? underlyingErrorDomain;
  final int? underlyingErrorCode;
  final String? underlyingErrorMessage;
  final String? details;
  final String explanation;
  final bool previouslyFailed;

  /// The stable key used by the failure store.
  String get key => '$mediaId|${pipeline.name}';

  /// Human readable stage text suitable for a report.
  String get stageLabel => stage.label;

  /// The complete bounded diagnostic text copied by the report action.
  String get diagnosticDetails {
    final lines = <String>[
      'Video: $name',
      'Path: $path',
      'Pipeline: ${pipeline.name}',
      'Stage: $stageLabel',
      'Attempted: ${attemptedAt.toIso8601String()}',
      'Fingerprint: $sourceFingerprint',
      'Frames available: $frameCount',
      if (lastTimestamp != null)
        'Last timestamp: ${lastTimestamp!.inMilliseconds} ms',
      if (nativeErrorDomain != null || nativeErrorCode != null)
        'Native error: ${nativeErrorDomain ?? 'unknown'} '
            '${nativeErrorCode == null ? '' : '($nativeErrorCode)'}',
      if (underlyingErrorDomain != null || underlyingErrorCode != null)
        'Underlying error: ${underlyingErrorDomain ?? 'unknown'} '
            '${underlyingErrorCode == null ? '' : '($underlyingErrorCode)'}',
      if (underlyingErrorMessage != null)
        'Underlying message: $underlyingErrorMessage',
      'Explanation: $explanation',
      if (details != null) 'Details: $details',
    ];
    return lines.join('\n');
  }

  VideoPreparationFailure copyWith({
    String? path,
    String? name,
    VideoPreparationPipeline? pipeline,
    VideoPreparationStage? stage,
    String? sourceFingerprint,
    DateTime? attemptedAt,
    int? frameCount,
    Duration? lastTimestamp,
    String? nativeErrorDomain,
    int? nativeErrorCode,
    String? underlyingErrorDomain,
    int? underlyingErrorCode,
    String? underlyingErrorMessage,
    String? details,
    String? explanation,
    bool? previouslyFailed,
  }) {
    return VideoPreparationFailure(
      mediaId: mediaId,
      path: _bounded(path ?? this.path, maxPathLength),
      name: _bounded(name ?? this.name, maxTextLength),
      pipeline: pipeline ?? this.pipeline,
      stage: stage ?? this.stage,
      sourceFingerprint: _bounded(
        sourceFingerprint ?? this.sourceFingerprint,
        maxTextLength,
      ),
      attemptedAt: attemptedAt ?? this.attemptedAt,
      frameCount: frameCount ?? this.frameCount,
      lastTimestamp: lastTimestamp ?? this.lastTimestamp,
      nativeErrorDomain: _boundedNullable(
        nativeErrorDomain ?? this.nativeErrorDomain,
        maxTextLength,
      ),
      nativeErrorCode: nativeErrorCode ?? this.nativeErrorCode,
      underlyingErrorDomain: _boundedNullable(
        underlyingErrorDomain ?? this.underlyingErrorDomain,
        maxTextLength,
      ),
      underlyingErrorCode: underlyingErrorCode ?? this.underlyingErrorCode,
      underlyingErrorMessage: _boundedNullable(
        underlyingErrorMessage ?? this.underlyingErrorMessage,
        maxTextLength,
      ),
      details: _boundedNullable(details ?? this.details, maxTextLength),
      explanation: _bounded(explanation ?? this.explanation, maxTextLength),
      previouslyFailed: previouslyFailed ?? this.previouslyFailed,
    );
  }

  VideoPreparationFailureSummary toSummary() {
    return VideoPreparationFailureSummary(
      mediaId: mediaId,
      path: path,
      name: name,
      pipeline: pipeline,
      stage: stage,
      sourceFingerprint: sourceFingerprint,
      attemptedAt: attemptedAt,
      frameCount: frameCount,
      lastTimestamp: lastTimestamp,
      explanation: explanation,
      nativeErrorDomain: nativeErrorDomain,
      nativeErrorCode: nativeErrorCode,
      underlyingErrorDomain: underlyingErrorDomain,
      underlyingErrorCode: underlyingErrorCode,
      underlyingErrorMessage: underlyingErrorMessage,
      details: details,
      previouslyFailed: previouslyFailed,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'mediaId': _bounded(mediaId, maxTextLength),
    'path': _bounded(path, maxPathLength),
    'name': _bounded(name, maxTextLength),
    'pipeline': pipeline.name,
    'stage': stage.name,
    'sourceFingerprint': _bounded(sourceFingerprint, maxTextLength),
    'attemptedAt': attemptedAt.toIso8601String(),
    'frameCount': frameCount,
    if (lastTimestamp != null)
      'lastTimestampMilliseconds': lastTimestamp!.inMilliseconds,
    if (nativeErrorDomain != null)
      'nativeErrorDomain': _bounded(nativeErrorDomain!, maxTextLength),
    if (nativeErrorCode != null) 'nativeErrorCode': nativeErrorCode,
    if (underlyingErrorDomain != null)
      'underlyingErrorDomain': _bounded(underlyingErrorDomain!, maxTextLength),
    if (underlyingErrorCode != null) 'underlyingErrorCode': underlyingErrorCode,
    if (underlyingErrorMessage != null)
      'underlyingErrorMessage': _bounded(
        underlyingErrorMessage!,
        maxTextLength,
      ),
    if (details != null) 'details': _bounded(details!, maxTextLength),
    'explanation': _bounded(explanation, maxTextLength),
    'previouslyFailed': previouslyFailed,
  };

  static VideoPreparationFailure? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final mediaId = raw['mediaId'];
    final path = raw['path'];
    final name = raw['name'];
    final pipeline = _pipeline(raw['pipeline']);
    final stage = _stage(raw['stage']);
    final fingerprint = raw['sourceFingerprint'];
    final attemptedAt = DateTime.tryParse(raw['attemptedAt']?.toString() ?? '');
    final explanation = raw['explanation'];
    if (mediaId is! String ||
        path is! String ||
        name is! String ||
        pipeline == null ||
        stage == null ||
        fingerprint is! String ||
        attemptedAt == null ||
        explanation is! String) {
      return null;
    }
    final lastTimestampMilliseconds = raw['lastTimestampMilliseconds'];
    return VideoPreparationFailure(
      mediaId: _bounded(mediaId, maxTextLength),
      path: _bounded(path, maxPathLength),
      name: _bounded(name, maxTextLength),
      pipeline: pipeline,
      stage: stage,
      sourceFingerprint: _bounded(fingerprint, maxTextLength),
      attemptedAt: attemptedAt,
      frameCount: _boundedInt(raw['frameCount']),
      lastTimestamp: lastTimestampMilliseconds is int
          ? Duration(milliseconds: lastTimestampMilliseconds)
          : null,
      nativeErrorDomain: _string(raw['nativeErrorDomain']),
      nativeErrorCode: _nullableInt(raw['nativeErrorCode']),
      underlyingErrorDomain: _string(raw['underlyingErrorDomain']),
      underlyingErrorCode: _nullableInt(raw['underlyingErrorCode']),
      underlyingErrorMessage: _string(raw['underlyingErrorMessage']),
      details: _string(raw['details']),
      explanation: _bounded(explanation, maxTextLength),
      previouslyFailed: raw['previouslyFailed'] == true,
    );
  }

  /// Builds a failure while preserving native error fields where available.
  factory VideoPreparationFailure.fromError({
    required MediaEntity video,
    required VideoPreparationPipeline pipeline,
    required VideoPreparationStage stage,
    required String sourceFingerprint,
    required Object error,
    int frameCount = 0,
    Duration? lastTimestamp,
    bool previouslyFailed = false,
  }) {
    String? domain;
    int? code;
    String? underlyingDomain;
    int? underlyingCode;
    String? underlyingMessage;
    Object? details;
    String explanation = error.toString();
    if (error case VideoPreparationException typed) {
      domain = typed.nativeErrorDomain;
      code = typed.nativeErrorCode;
      stage = typed.stage ?? stage;
      frameCount = typed.frameCount ?? frameCount;
      lastTimestamp = typed.lastTimestamp ?? lastTimestamp;
      underlyingDomain = typed.underlyingErrorDomain;
      underlyingCode = typed.underlyingErrorCode;
      underlyingMessage = typed.underlyingErrorMessage;
      details = typed.details;
      explanation = typed.message;
    } else if (error case PlatformException native) {
      code = int.tryParse(native.code);
      details = native.details;
      explanation = native.message ?? native.toString();
      if (native.details case final Map<Object?, Object?> map) {
        domain = _string(map['nativeErrorDomain'] ?? map['domain']);
        code ??= _nullableInt(map['nativeErrorCode'] ?? map['code']);
        stage = _stage(map['stage']) ?? stage;
        frameCount =
            _nullableInt(map['availableFrameCount'] ?? map['frameCount']) ??
            frameCount;
        final timestampMilliseconds = _nullableInt(
          map['lastTimestampMilliseconds'],
        );
        if (timestampMilliseconds != null) {
          lastTimestamp = Duration(milliseconds: timestampMilliseconds);
        }
        underlyingDomain = _string(
          map['underlyingErrorDomain'] ?? map['underlyingDomain'],
        );
        underlyingCode = _nullableInt(
          map['underlyingErrorCode'] ?? map['underlyingCode'],
        );
        underlyingMessage = _string(
          map['underlyingError'] ?? map['underlyingMessage'],
        );
        final diagnosis = _string(map['diagnosis']);
        if (diagnosis != null && diagnosis.isNotEmpty) {
          explanation = diagnosis;
        }
      }
    }
    return VideoPreparationFailure(
      mediaId: video.id,
      path: _bounded(video.path, maxPathLength),
      name: _bounded(video.name, maxTextLength),
      pipeline: pipeline,
      stage: stage,
      sourceFingerprint: _bounded(sourceFingerprint, maxTextLength),
      attemptedAt: DateTime.now(),
      frameCount: frameCount,
      lastTimestamp: lastTimestamp,
      nativeErrorDomain: _boundedNullable(domain, maxTextLength),
      nativeErrorCode: code,
      underlyingErrorDomain: _boundedNullable(underlyingDomain, maxTextLength),
      underlyingErrorCode: underlyingCode,
      underlyingErrorMessage: _boundedNullable(
        underlyingMessage,
        maxTextLength,
      ),
      details: _boundedNullable(details?.toString(), maxTextLength),
      explanation: _bounded(explanation, maxTextLength),
      previouslyFailed: previouslyFailed,
    );
  }

  static VideoPreparationPipeline? _pipeline(Object? value) {
    if (value is! String) {
      return null;
    }
    for (final candidate in VideoPreparationPipeline.values) {
      if (candidate.name == value) {
        return candidate;
      }
    }
    return null;
  }

  static VideoPreparationStage? _stage(Object? value) {
    if (value is! String) {
      return null;
    }
    for (final candidate in VideoPreparationStage.values) {
      if (candidate.name == value) {
        return candidate;
      }
    }
    return null;
  }

  static String? _string(Object? value) =>
      value is String ? _bounded(value, maxTextLength) : null;

  static int? _nullableInt(Object? value) =>
      value is int ? value : int.tryParse(value?.toString() ?? '');

  static int _boundedInt(Object? value) {
    final parsed = _nullableInt(value) ?? 0;
    return parsed < 0 ? 0 : parsed;
  }

  static String _bounded(String value, int maxLength) {
    if (value.length <= maxLength) {
      return value;
    }
    return value.substring(0, maxLength);
  }

  static String? _boundedNullable(String? value, int maxLength) {
    return value == null ? null : _bounded(value, maxLength);
  }
}

/// Lightweight failure information retained in a saved lookup snapshot.
class VideoPreparationFailureSummary {
  const VideoPreparationFailureSummary({
    required this.mediaId,
    required this.path,
    required this.name,
    required this.pipeline,
    required this.stage,
    required this.sourceFingerprint,
    required this.attemptedAt,
    required this.explanation,
    this.frameCount = 0,
    this.lastTimestamp,
    this.nativeErrorDomain,
    this.nativeErrorCode,
    this.underlyingErrorDomain,
    this.underlyingErrorCode,
    this.underlyingErrorMessage,
    this.details,
    this.previouslyFailed = false,
  });

  final String mediaId;
  final String path;
  final String name;
  final VideoPreparationPipeline pipeline;
  final VideoPreparationStage stage;
  final String sourceFingerprint;
  final DateTime attemptedAt;
  final int frameCount;
  final Duration? lastTimestamp;
  final String explanation;
  final String? nativeErrorDomain;
  final int? nativeErrorCode;
  final String? underlyingErrorDomain;
  final int? underlyingErrorCode;
  final String? underlyingErrorMessage;
  final String? details;
  final bool previouslyFailed;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'mediaId': mediaId,
    'path': path,
    'name': name,
    'pipeline': pipeline.name,
    'stage': stage.name,
    'sourceFingerprint': sourceFingerprint,
    'attemptedAt': attemptedAt.toIso8601String(),
    'frameCount': frameCount,
    if (lastTimestamp != null)
      'lastTimestampMilliseconds': lastTimestamp!.inMilliseconds,
    'explanation': explanation,
    if (nativeErrorDomain != null) 'nativeErrorDomain': nativeErrorDomain,
    if (nativeErrorCode != null) 'nativeErrorCode': nativeErrorCode,
    if (underlyingErrorDomain != null)
      'underlyingErrorDomain': underlyingErrorDomain,
    if (underlyingErrorCode != null) 'underlyingErrorCode': underlyingErrorCode,
    if (underlyingErrorMessage != null)
      'underlyingErrorMessage': underlyingErrorMessage,
    if (details != null) 'details': details,
    'previouslyFailed': previouslyFailed,
  };

  /// Decodes a saved summary, including older snapshots without native detail
  /// fields.
  static VideoPreparationFailureSummary? fromJson(Object? raw) {
    return VideoPreparationFailure.fromJson(raw)?.toSummary();
  }
}

/// Result of one preparation attempt, useful to consumers that need a typed
/// completion signal in addition to [DuplicateScanProgress].
sealed class VideoPreparationOutcome {
  const VideoPreparationOutcome({required this.failure});

  final VideoPreparationFailure? failure;

  const factory VideoPreparationOutcome.success() = VideoPreparationSucceeded;

  const factory VideoPreparationOutcome.failed(
    VideoPreparationFailure failure,
  ) = VideoPreparationFailed;

  const factory VideoPreparationOutcome.cancelled() = VideoPreparationCancelled;

  const factory VideoPreparationOutcome.stale() = VideoPreparationStale;
}

final class VideoPreparationSucceeded extends VideoPreparationOutcome {
  const VideoPreparationSucceeded() : super(failure: null);
}

final class VideoPreparationFailed extends VideoPreparationOutcome {
  const VideoPreparationFailed(VideoPreparationFailure failure)
    : super(failure: failure);
}

final class VideoPreparationCancelled extends VideoPreparationOutcome {
  const VideoPreparationCancelled() : super(failure: null);
}

/// An older preparation operation whose result was superseded by a newer one.
final class VideoPreparationStale extends VideoPreparationOutcome {
  const VideoPreparationStale() : super(failure: null);
}
