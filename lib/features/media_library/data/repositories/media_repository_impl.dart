import '../../../../core/services/logging_service.dart';
import '../../../../core/utils/batch_update_result.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../domain/entities/directory_media_counts.dart';
import '../../domain/entities/media_entity.dart';
import '../../domain/entities/media_query.dart';
import '../../domain/repositories/media_repository.dart';
import '../../domain/repositories/paged_media_repository.dart';
import '../isar/isar_media_data_source.dart';
import '../models/media_model.dart';

/// Implementation of MediaRepository backed by Isar persistence.
class MediaRepositoryImpl implements MediaRepository, PagedMediaRepository {
  MediaRepositoryImpl(
    this._mediaDataSource,
  );

  final IsarMediaDataSource _mediaDataSource;

  MediaModel _entityToModel(MediaEntity entity) {
    return MediaModel(
      id: entity.id,
      path: entity.path,
      name: entity.name,
      type: entity.type,
      size: entity.size,
      lastModified: entity.lastModified,
      tagIds: entity.tagIds,
      directoryId: entity.directoryId,
      bookmarkData: entity.bookmarkData,
    );
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) async {
    final models = await _mediaDataSource.getMediaForDirectory(directoryId);
    return models.map(_modelToEntity).toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    final directoryId = generateDirectoryId(directoryPath);
    final models = await _mediaDataSource.getMediaForDirectory(directoryId);
    return models.map(_modelToEntity).toList();
  }

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    // Bounded primary-key lookup: never loads the whole profile library,
    // and rows invisible to this profile resolve to nothing.
    final model = await _mediaDataSource.getMediaById(id);
    if (model != null) {
      LoggingService.instance.debug('Found media for ID $id: ${model.name}');
    } else {
      LoggingService.instance.debug('No media found for ID $id');
    }
    return model != null ? _modelToEntity(model) : null;
  }

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) {
    return _mediaDataSource.queryMediaPage(query);
  }

  @override
  Future<int> countMedia(MediaQuery query) {
    return _mediaDataSource.countMedia(query);
  }

  @override
  Future<List<MediaEntity>> resolveMediaByIds(List<String> ids) async {
    final models = await _mediaDataSource.resolveMediaByIds(ids);
    return <MediaEntity>[for (final model in models) _modelToEntity(model)];
  }

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    final models = await _mediaDataSource.getMedia();
    return models.map(_modelToEntity).toList();
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async {
    // Streams the cache in bounded batches instead of double-materializing
    // the whole library; unverifiable rows are counted, not dropped.
    final countsByDirectory = <String, DirectoryMediaCounts>{};
    await for (final batch in _mediaDataSource.streamMediaBatches()) {
      for (final item in batch) {
        final previous = countsByDirectory[item.directoryId] ??
            const DirectoryMediaCounts();
        countsByDirectory[item.directoryId] = DirectoryMediaCounts(
          totalMediaCount: previous.totalMediaCount + 1,
          taggedMediaCount: previous.taggedMediaCount +
              (item.tagIds.isNotEmpty ? 1 : 0),
        );
      }
    }
    return countsByDirectory;
  }

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      final allMedia = await _mediaDataSource.getMedia();
      return allMedia.map(_modelToEntity).toList();
    }

    final allMedia = await _mediaDataSource.getMedia();
    final filtered = allMedia
        .where((media) => media.tagIds.any((tagId) => tagIds.contains(tagId)))
        .toList();
    return filtered.map(_modelToEntity).toList();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) async {
    final directoryId = generateDirectoryId(directoryPath);
    final allMedia = await _mediaDataSource.getMediaForDirectory(directoryId);

    if (tagIds.isEmpty) {
      return allMedia.map(_modelToEntity).toList();
    }

    final filtered = allMedia
        .where((media) => media.tagIds.any((tagId) => tagIds.contains(tagId)))
        .toList();
    return filtered.map(_modelToEntity).toList();
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {
    await _mediaDataSource.updateMediaTags(mediaId, tagIds);
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    return _mediaDataSource.updateMediaTagsBatch(mediaTags);
  }

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {
    await _mediaDataSource.removeMediaForDirectory(directoryId);
  }

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) {
    return _mediaDataSource.removeMediaNotInDirectories(directoryIds);
  }

  /// Prunes nothing: this repository is a pure Isar cache with no filesystem
  /// access, so it cannot confirm that a path is gone — and guessing would
  /// delete a live file's tags. The filesystem-backed repository does the real
  /// reconciliation.
  @override
  Future<int> pruneMissingMedia() async => 0;

  /// Rescans nothing: there is no filesystem behind this repository to re-read.
  @override
  Future<int> rescanLibrary({
    void Function(int done, int total)? onProgress,
  }) async =>
      0;

  /// Converts MediaModel to MediaEntity.
  MediaEntity _modelToEntity(MediaModel model) {
    return MediaEntity(
      id: model.id,
      path: model.path,
      name: model.name,
      type: model.type,
      size: model.size,
      lastModified: model.lastModified,
      tagIds: model.tagIds,
      directoryId: model.directoryId,
      bookmarkData: model.bookmarkData,
    );
  }

  @override
  Future<void> clearAllMedia() {
    return _mediaDataSource.clearMedia();
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {
    if (media.isEmpty) {
      return;
    }

    await _mediaDataSource.upsertMedia(
      media.map(_entityToModel).toList(growable: false),
    );
  }
}
