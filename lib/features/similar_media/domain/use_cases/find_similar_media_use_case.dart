import '../../../duplicates/domain/entities/duplicate_scan_progress.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../entities/similar_media_query.dart';
import '../entities/similar_media_search_result.dart';
import '../entities/similar_media_update.dart';
import '../repositories/similar_media_repository.dart';

/// Runs one explicit, profile-scoped similar-media query.
class FindSimilarMediaUseCase {
  const FindSimilarMediaUseCase(this._repository);

  final SimilarMediaRepository _repository;

  Future<SimilarMediaSearchResult> call(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  }) {
    return _repository.search(
      query,
      candidates: candidates,
      retryFailed: retryFailed,
      cancellation: cancellation,
      onUpdate: onUpdate,
    );
  }
}
