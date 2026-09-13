import '../../../media_library/domain/entities/media_entity.dart';

/// A user-selected image or video used as a visual lookup query.
class ImageLookupSource {
  const ImageLookupSource({
    required this.path,
    required this.name,
    required this.size,
    required this.lastModified,
    this.mediaType = MediaType.image,
    this.bookmarkData,
    this.originalUrl,
    this.cachedAssetId,
  });

  final String path;
  final String name;
  final int size;
  final DateTime lastModified;
  final MediaType mediaType;

  /// A macOS security-scoped bookmark used to reopen saved-history queries.
  final String? bookmarkData;

  /// The URL this source was imported from, when it was created by the link
  /// importer. This is metadata only; matching always reads [path].
  final String? originalUrl;

  /// The profile-scoped managed asset containing the original URL bytes.
  final String? cachedAssetId;

  ImageLookupSource copyWith({
    String? path,
    String? name,
    int? size,
    DateTime? lastModified,
    MediaType? mediaType,
    String? bookmarkData,
    String? originalUrl,
    String? cachedAssetId,
  }) {
    return ImageLookupSource(
      path: path ?? this.path,
      name: name ?? this.name,
      size: size ?? this.size,
      lastModified: lastModified ?? this.lastModified,
      mediaType: mediaType ?? this.mediaType,
      bookmarkData: bookmarkData ?? this.bookmarkData,
      originalUrl: originalUrl ?? this.originalUrl,
      cachedAssetId: cachedAssetId ?? this.cachedAssetId,
    );
  }
}
