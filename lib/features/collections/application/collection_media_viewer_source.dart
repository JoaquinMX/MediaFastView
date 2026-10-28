import 'package:media_fast_view/features/full_screen/domain/paged_media_viewer_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';

/// Adapts a collection to three bounded pages with per-file bookmark resolution.
final class CollectionMediaViewerSource
    implements OrganizationalPagedMediaViewerSource {
  const CollectionMediaViewerSource({
    required this.profileId,
    required this.collectionId,
    required CollectionsRepository collections,
    required LibraryMediaCatalog catalog,
  }) : _collections = collections,
       _catalog = catalog;

  @override
  final String profileId;
  final String collectionId;
  final CollectionsRepository _collections;
  final LibraryMediaCatalog _catalog;

  @override
  Future<void> removeMember(String assetId) async {
    final member = await _collections.getMember(
      profileId: profileId,
      collectionId: collectionId,
      assetId: assetId,
    );
    if (member != null) {
      await _collections.removeMember(
        profileId: profileId,
        collectionId: collectionId,
        assetId: assetId,
        revision: member.asset.revision,
      );
    }
  }

  @override
  Future<PagedMediaViewerWindow> loadWindow(String anchorAssetId) async {
    final window = await _collections.getMemberWindow(
      profileId: profileId,
      collectionId: collectionId,
      anchorAssetId: anchorAssetId,
      before: 100,
      after: 100,
    );
    final resolved = <String, LibraryCatalogAsset>{};
    for (var start = 0; start < window.members.length; start += 256) {
      final end = (start + 256).clamp(0, window.members.length);
      resolved.addAll(
        await _catalog.resolvePaths(
          profileId: profileId,
          paths: window.members
              .sublist(start, end)
              .map((member) => member.asset.path),
        ),
      );
    }
    return PagedMediaViewerWindow(
      items: window.members.map((member) {
        final reference = member.asset;
        final current = resolved[reference.path];
        return PagedMediaViewerItem(
          assetId: reference.assetId,
          available:
              current != null &&
              reference.availability != CollectionAssetAvailability.missing,
          media: MediaEntity(
            id: current?.mediaId ?? reference.mediaId,
            path: reference.path,
            name: current?.name ?? reference.name,
            type: current?.type ?? reference.type,
            size: current?.size ?? reference.size,
            lastModified: current?.lastModified ?? reference.lastModified,
            tagIds: current?.tagIds ?? reference.tagIds,
            directoryId: current?.directoryId ?? reference.directoryId,
            bookmarkData: current?.bookmarkData,
          ),
        );
      }),
      currentIndex: window.anchorIndex,
      hasEarlier: window.hasEarlier,
      hasLater: window.hasLater,
    );
  }
}
