import '../entities/video_preparation_failure.dart';
import '../repositories/duplicate_repository.dart';

/// Clears diagnostics after the corresponding derived index is cleared.
class ClearVideoPreparationFailuresUseCase {
  const ClearVideoPreparationFailuresUseCase(this._repository);

  final DuplicateRepository _repository;

  Future<void> call({VideoPreparationPipeline? pipeline}) {
    return _repository.clearVideoPreparationFailures(pipeline: pipeline);
  }
}
