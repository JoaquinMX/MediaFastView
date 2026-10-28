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
    final file = File(path);
    if (!await file.exists()) {
      return null;
    }
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      return null;
    }
    return SimilarMediaFileMetadata(
      size: stat.size,
      lastModified: stat.modified,
    );
  }
}
