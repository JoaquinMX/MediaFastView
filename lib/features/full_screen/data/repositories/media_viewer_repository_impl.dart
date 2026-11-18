import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/media_repository.dart';
import '../../domain/repositories/media_viewer_repository.dart';

/// Implementation of MediaViewerRepository
class MediaViewerRepositoryImpl implements MediaViewerRepository {
  const MediaViewerRepositoryImpl(this._mediaRepository);

  final MediaRepository _mediaRepository;

  @override
  Future<List<MediaEntity>> loadMediaForDirectory(String directoryId) async {
    return _mediaRepository.getMediaForDirectory(directoryId);
  }

  @override
  Future<MediaEntity?> getMediaById(String mediaId) async {
    return _mediaRepository.getMediaById(mediaId);
  }
}
