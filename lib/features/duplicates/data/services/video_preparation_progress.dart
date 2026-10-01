import '../../domain/entities/video_preparation_failure.dart';

/// A native video preparation stage update scoped to one request.
class VideoPreparationProgress {
  const VideoPreparationProgress({
    required this.requestId,
    required this.stage,
    this.currentItemProcessed = 0,
    this.currentItemTotal = 0,
  });

  final String requestId;
  final VideoPreparationStage stage;
  final int currentItemProcessed;
  final int currentItemTotal;

  /// Decodes a method-channel event, returning null for an unrelated payload.
  static VideoPreparationProgress? fromNative(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final requestId = raw['requestId'];
    final stage = _stage(raw['stage']);
    if (requestId is! String || requestId.isEmpty || stage == null) {
      return null;
    }
    return VideoPreparationProgress(
      requestId: requestId,
      stage: stage,
      currentItemProcessed: _nonNegativeInt(raw['currentItemProcessed']),
      currentItemTotal: _nonNegativeInt(raw['currentItemTotal']),
    );
  }

  static VideoPreparationStage? _stage(Object? raw) {
    if (raw is! String) {
      return null;
    }
    for (final stage in VideoPreparationStage.values) {
      if (stage.name == raw) {
        return stage;
      }
    }
    return null;
  }

  static int _nonNegativeInt(Object? raw) {
    final value = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    return value == null || value < 0 ? 0 : value;
  }
}

typedef VideoPreparationProgressCallback =
    void Function(VideoPreparationProgress progress);
