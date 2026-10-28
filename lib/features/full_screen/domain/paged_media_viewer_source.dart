import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

/// A viewer item with a stable organizational identity and its own access grant.
final class PagedMediaViewerItem {
  const PagedMediaViewerItem({
    required this.assetId,
    required this.media,
    required this.available,
  });

  final String assetId;
  final MediaEntity media;
  final bool available;
}

/// A bounded viewer window centered on the current stable asset.
final class PagedMediaViewerWindow {
  PagedMediaViewerWindow({
    required Iterable<PagedMediaViewerItem> items,
    required this.currentIndex,
    required this.hasEarlier,
    required this.hasLater,
  }) : items = List<PagedMediaViewerItem>.unmodifiable(items) {
    if (this.items.length > 300) {
      throw ArgumentError('A viewer window may contain at most 300 members');
    }
  }

  final List<PagedMediaViewerItem> items;
  final int currentIndex;
  final bool hasEarlier;
  final bool hasLater;
}

/// Supplies collection windows without asking the viewer to scan a directory.
abstract interface class PagedMediaViewerSource {
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId);
}

/// A profile-scoped organizational source with no destructive file operation.
abstract interface class OrganizationalPagedMediaViewerSource
    implements PagedMediaViewerSource {
  String get profileId;

  /// Removes only this source's membership after the durable write commits.
  Future<void> removeMember(String assetId);
}
