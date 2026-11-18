import 'dart:io';

import '../../../../core/services/bookmark_service.dart';
import '../../../media_analysis/domain/entities/media_analysis_preparation.dart';
import '../../../media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';

/// The current filesystem identity of one media file.
typedef SimilarMediaFileMetadata = MediaAnalysisFileMetadata;

/// Reads current media metadata while holding any required security scope.
typedef SimilarMediaFileMetadataReader = MediaAnalysisFileMetadataReader;

/// Production metadata reader for local and security-scoped files.
class LocalSimilarMediaFileMetadataReader
    implements MediaAnalysisFileMetadataReader {
  const LocalSimilarMediaFileMetadataReader({BookmarkService? bookmarkService})
    : _bookmarkService = bookmarkService;

  final BookmarkService? _bookmarkService;

  BookmarkService get _bookmarks =>
      _bookmarkService ?? BookmarkService.instance;

  @override
  Future<SimilarMediaFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    if (bookmarkData == null || bookmarkData.isEmpty || !Platform.isMacOS) {
      return _stat(path);
    }

    var isAccessingBookmark = false;
    try {
      await _bookmarks.startAccessingBookmark(bookmarkData);
      isAccessingBookmark = true;
      return await _stat(path);
    } finally {
      if (isAccessingBookmark) {
        await _bookmarks.stopAccessingBookmark(bookmarkData);
      }
    }
  }

  Future<SimilarMediaFileMetadata?> _stat(String path) async {
    // Single stat: FileStat reports missing targets (including broken
    // symlinks) as [FileSystemEntityType.notFound] instead of throwing, so
    // one call both probes existence and validates the file type. Valid
    // symlinks resolve to their target's type and are accepted when the
    // target is a regular file.
    final FileStat stat;
    try {
      stat = await File(path).stat();
    } on FileSystemException catch (error) {
      // A throw here is a genuine IO or permission failure (missing and
      // broken-link targets report notFound without throwing): surface it
      // with the path context instead of treating the file as absent.
      throw FileSystemException(
        'Could not access "$path" to verify its current contents: ${error.message}',
        path,
        error.osError,
      );
    }
    if (stat.type != FileSystemEntityType.file) {
      return null;
    }
    return SimilarMediaFileMetadata(
      size: stat.size,
      lastModified: stat.modified,
    );
  }
}
