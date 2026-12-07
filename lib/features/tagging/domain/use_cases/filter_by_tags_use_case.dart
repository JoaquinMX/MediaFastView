import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../media_library/domain/repositories/media_repository.dart';

/// Use case for filtering directories and media by tags.
/// Provides unified filtering logic for both directories and media items.
class FilterByTagsUseCase {
  const FilterByTagsUseCase({
    required this.directoryRepository,
    required this.mediaRepository,
  });

  final DirectoryRepository directoryRepository;
  final MediaRepository mediaRepository;

  /// Filters directories by the given tag IDs.
  Future<List<DirectoryEntity>> filterDirectories(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      return directoryRepository.getDirectories();
    }
    return directoryRepository.filterDirectoriesByTags(tagIds);
  }

  /// Filters media by the given tag IDs.
  ///
  /// With no tags selected there is nothing to match, so this returns an
  /// empty list (unlike [filterDirectories], which returns everything).
  Future<List<MediaEntity>> filterMedia(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      return [];
    }
    return mediaRepository.filterMediaByTags(tagIds);
  }

  /// Filters media within a specific directory by tag IDs.
  Future<List<MediaEntity>> filterMediaInDirectory(
    DirectoryEntity directory,
    List<String> tagIds,
  ) async {
    List<MediaEntity> filtered = const [];
    try {
      filtered = await mediaRepository.filterMediaByTagsForDirectory(
        tagIds,
        directory.path,
        bookmarkData: directory.bookmarkData,
      );
    } catch (_) {
      filtered = const [];
    }

    // A remote hit wins; otherwise fall back to the cached rows for this
    // directory and keep only the ones carrying one of the tags. When no
    // tags are given the remote result (possibly empty) is returned as-is.
    if (filtered.isNotEmpty || tagIds.isEmpty) {
      return filtered;
    }

    final cachedMedia = await mediaRepository.getMediaForDirectory(
      directory.id,
    );

    final tagIdSet = tagIds.toSet();
    return cachedMedia
        .where((media) => media.tagIds.any(tagIdSet.contains))
        .toList();
  }

  /// Gets combined results for directories and media filtered by tags.
  ///
  /// Both reads are independent, so they run in one concurrent group.
  /// An empty [tagIds] still fans out to both branches: directories return
  /// everything while media returns an empty list.
  Future<FilteredResults> getFilteredResults(List<String> tagIds) async {
    final results = await Future.wait([
      filterDirectories(tagIds),
      filterMedia(tagIds),
    ]);

    return FilteredResults(
      directories: results[0] as List<DirectoryEntity>,
      media: results[1] as List<MediaEntity>,
    );
  }
}

/// Result class containing filtered directories and media.
class FilteredResults {
  const FilteredResults({required this.directories, required this.media});

  final List<DirectoryEntity> directories;
  final List<MediaEntity> media;

  bool get isEmpty => directories.isEmpty && media.isEmpty;
  int get totalCount => directories.length + media.length;
}
