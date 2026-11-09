import '../entities/media_entity.dart';
import '../entities/media_query.dart';
import '../repositories/media_repository.dart';
import '../repositories/paged_media_repository.dart';

/// Use case that retrieves media from the library through the repository
/// abstraction. It provides helpers for loading media scoped to a specific
/// directory as well as retrieving the entire media library.
class GetMediaUseCase {
  const GetMediaUseCase(this._mediaRepository);

  final MediaRepository _mediaRepository;

  /// Loads media for the directory located at [directoryPath].
  Future<List<MediaEntity>> forDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) {
    return _mediaRepository.getMediaForDirectoryPath(
      directoryPath,
      bookmarkData: bookmarkData,
    );
  }

  /// Loads media for the directory identified by [directoryId].
  Future<List<MediaEntity>> forDirectoryId(String directoryId) {
    return _mediaRepository.getMediaForDirectory(directoryId);
  }

  /// Loads media for the entire library.
  Future<List<MediaEntity>> entireLibrary() {
    return _mediaRepository.filterMediaByTags(const <String>[]);
  }

  /// Loads a single media entity by [id] if available.
  Future<MediaEntity?> byId(String id) {
    return _mediaRepository.getMediaById(id);
  }

  /// Filters media by [tagIds] for the directory at [directoryPath].
  Future<List<MediaEntity>> filterByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) {
    return _mediaRepository.filterMediaByTagsForDirectory(
      tagIds,
      directoryPath,
      bookmarkData: bookmarkData,
    );
  }

  /// Selects one page of [query] through the repository's paged capability.
  ///
  /// Throws [UnsupportedError] when the backing repository only implements
  /// the legacy list APIs.
  Future<MediaPage> page(MediaQuery query) {
    final repository = _mediaRepository;
    if (repository is PagedMediaRepository) {
      return (repository as PagedMediaRepository).queryMediaPage(query);
    }
    throw UnsupportedError(
      'The media repository does not support paged queries',
    );
  }

  /// Counts the rows matching [query] across all pages.
  Future<int> count(MediaQuery query) {
    final repository = _mediaRepository;
    if (repository is PagedMediaRepository) {
      return (repository as PagedMediaRepository).countMedia(query);
    }
    throw UnsupportedError(
      'The media repository does not support paged queries',
    );
  }

  /// Resolves [ids] through bounded primary-key lookups.
  Future<List<MediaEntity>> resolveIds(List<String> ids) {
    final repository = _mediaRepository;
    if (repository is PagedMediaRepository) {
      return (repository as PagedMediaRepository).resolveMediaByIds(ids);
    }
    throw UnsupportedError(
      'The media repository does not support bounded id resolution',
    );
  }
}
