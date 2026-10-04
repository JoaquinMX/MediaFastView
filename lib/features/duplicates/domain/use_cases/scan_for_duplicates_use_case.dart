import '../../../media_library/domain/entities/media_entity.dart';
import '../entities/duplicate_scan_progress.dart';
import '../repositories/duplicate_repository.dart';

/// Runs the perceptual-hashing pass over the library, emitting progress.
class ScanForDuplicatesUseCase {
  const ScanForDuplicatesUseCase(this._repository);

  final DuplicateRepository _repository;

  /// Runs preparation and optionally records per-video diagnostics.
  Stream<DuplicateScanProgress> call({
    DuplicateScanCancellation? cancellation,
    Set<MediaType> mediaTypes = const <MediaType>{MediaType.image},
    bool retryFailed = false,
    bool trackVideoPreparation = false,
    bool incremental = false,
  }) {
    final incrementalRepository = _repository is IncrementalDuplicateRepository
        ? _repository as IncrementalDuplicateRepository
        : null;
    final stream = incremental && incrementalRepository != null
        ? incrementalRepository.hashLibraryIncremental
        : _repository.hashLibrary;
    return stream(
      cancellation: cancellation,
      mediaTypes: mediaTypes,
      retryFailed: retryFailed,
      trackVideoPreparation: trackVideoPreparation,
    );
  }
}
