import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

/// A visible, indexed file returned by the bounded library catalog.
class LibraryCatalogAsset {
  const LibraryCatalogAsset({
    required this.mediaId,
    required this.path,
    required this.name,
    required this.revision,
    required this.type,
    required this.size,
    required this.lastModified,
    this.cursor,
    this.directoryId = '',
    this.tagIds = const <String>[],
    this.bookmarkData,
  });

  final String mediaId;
  final String path;
  final String name;
  final String revision;
  final MediaType type;
  final int size;
  final DateTime lastModified;

  /// Keyset position immediately after this exact asset.
  ///
  /// Catalog-backed workers use this opaque row key to persist resumable
  /// progress after each file instead of replaying an entire page.
  final LibraryCatalogCursor? cursor;

  final String directoryId;
  final List<String> tagIds;
  final String? bookmarkData;
}

/// Opaque keyset position. The signed Isar key is intentionally preserved.
class LibraryCatalogCursor {
  const LibraryCatalogCursor(this.isarId);

  final int isarId;
}

/// One bounded page and the catalog generation observed during its read.
class LibraryMediaPage {
  const LibraryMediaPage({
    required this.assets,
    required this.nextCursor,
    required this.hasMore,
    required this.generation,
  });

  final List<LibraryCatalogAsset> assets;
  final LibraryCatalogCursor? nextCursor;
  final bool hasMore;
  final int generation;
}

/// A destination directory represented using a persisted profile root's path.
///
/// The catalog returns this only after the destination and root resolve to the
/// same physical path tree. Callers can derive the usual directory ID from
/// [path] without changing which profile owns the root.
class LibraryCatalogDirectoryResolution {
  const LibraryCatalogDirectoryResolution({
    required this.path,
    required this.rootPath,
  });

  /// The requested directory expressed with the persisted root's path spelling.
  final String path;

  /// The persisted root that proved the physical containment relationship.
  final String rootPath;
}

/// Provides profile-visible media without materializing the whole library.
abstract interface class LibraryMediaCatalog {
  /// Returns up to 256 unique indexed assets visible to [profileId].
  ///
  /// [rootDirectoryIds] optionally narrows the page to selected profile roots.
  /// Overlapping roots never duplicate a media row. Cursors retain the signed
  /// Isar id ordering used by the existing media collection.
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  });

  /// Resolves only currently indexed media visible to [profileId].
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  });

  /// Resolves only currently indexed paths visible to [profileId].
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  });

  /// Resolves a destination directory through an existing physical library
  /// root, preserving that root's stored path spelling.
  ///
  /// This never creates or grants a root to the requesting profile. If no
  /// persisted root physically contains [path], it returns `null`.
  Future<LibraryCatalogDirectoryResolution?> resolveDestinationDirectory({
    required String path,
    String? bookmarkData,
  });

  /// Current monotonically increasing local catalog mutation generation.
  int get generation;
}
