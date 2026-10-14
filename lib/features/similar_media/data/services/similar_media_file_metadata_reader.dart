import 'dart:io';

import '../../../../core/services/bookmark_service.dart';

/// The current filesystem identity of one media file.
class SimilarMediaFileMetadata {
  const SimilarMediaFileMetadata({
    required this.size,
    required this.lastModified,
  });

  final int size;
  final DateTime lastModified;
}

/// Reads current media metadata while holding any required security scope.
abstract interface class SimilarMediaFileMetadataReader {
  /// Returns null when [path] no longer exists.
  Future<SimilarMediaFileMetadata?> read({
    required String path,
    String? bookmarkData,
  });
}

/// Production metadata reader for local and security-scoped files.
class LocalSimilarMediaFileMetadataReader
    implements SimilarMediaFileMetadataReader {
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
