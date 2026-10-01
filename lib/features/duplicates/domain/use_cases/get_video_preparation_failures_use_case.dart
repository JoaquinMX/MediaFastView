import '../entities/video_preparation_failure.dart';
import '../repositories/duplicate_repository.dart';

/// Loads actionable preparation diagnostics for the active profile.
class GetVideoPreparationFailuresUseCase {
  const GetVideoPreparationFailuresUseCase(this._repository);

  final DuplicateRepository _repository;

  Future<List<VideoPreparationFailure>> call({
    VideoPreparationPipeline? pipeline,
  }) {
    return _repository.getVideoPreparationFailures(pipeline: pipeline);
  }
}
