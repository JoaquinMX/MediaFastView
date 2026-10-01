import 'video_preparation_progress_channel.dart';

/// A native thumbnail stage update for one request.
enum ThumbnailPreparationStage { opening, decoding }

class ThumbnailPreparationProgress {
  const ThumbnailPreparationProgress({
    required this.requestId,
    required this.stage,
  });

  final String requestId;
  final ThumbnailPreparationStage stage;

  static ThumbnailPreparationProgress? fromNative(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final requestId = raw['requestId'];
    final stage = switch (raw['stage']) {
      'opening' => ThumbnailPreparationStage.opening,
      'decoding' => ThumbnailPreparationStage.decoding,
      _ => null,
    };
    if (requestId is! String || requestId.isEmpty || stage == null) {
      return null;
    }
    return ThumbnailPreparationProgress(requestId: requestId, stage: stage);
  }
}

typedef ThumbnailPreparationProgressCallback =
    void Function(ThumbnailPreparationProgress progress);

VideoPreparationProgressSubscription listenForThumbnailPreparationProgress({
  required String requestId,
  required ThumbnailPreparationProgressCallback onProgress,
}) {
  return VideoPreparationProgressChannel.instance.listen((raw) {
    final progress = ThumbnailPreparationProgress.fromNative(raw);
    if (progress?.requestId == requestId) {
      onProgress(progress!);
    }
  });
}
