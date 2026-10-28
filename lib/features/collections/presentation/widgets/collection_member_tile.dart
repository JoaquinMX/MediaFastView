import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

typedef CollectionMemberMediaQuery = ({
  String profileId,
  String path,
  String assetId,
  String revision,
});

final collectionMemberVisibleMediaProvider = FutureProvider.autoDispose
    .family<MediaEntity?, CollectionMemberMediaQuery>((ref, query) async {
      final catalog = ref.watch(libraryMediaCatalogProvider);
      final current = await catalog.resolvePaths(
        profileId: query.profileId,
        paths: <String>[query.path],
      );
      final asset = current[query.path];
      if (asset == null) {
        return null;
      }
      return MediaEntity(
        id: asset.mediaId,
        path: asset.path,
        name: asset.name,
        type: asset.type,
        size: asset.size,
        lastModified: asset.lastModified,
        directoryId: asset.directoryId,
        tagIds: asset.tagIds,
        bookmarkData: asset.bookmarkData,
      );
    });

/// A paged collection member tile with explicit organization-only actions.
class CollectionMemberTile extends ConsumerWidget {
  const CollectionMemberTile({
    super.key,
    required this.profileId,
    required this.member,
    required this.coverSelected,
    required this.selectionMode,
    required this.selected,
    required this.allowOrganizationChanges,
    required this.onTap,
    required this.onSetCover,
    required this.onRemove,
    this.onLongPress,
    this.onLocate,
  });

  final String profileId;
  final CollectionMember member;
  final bool coverSelected;
  final bool selectionMode;
  final bool selected;
  final bool allowOrganizationChanges;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback onSetCover;
  final VoidCallback onRemove;
  final VoidCallback? onLocate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asset = member.asset;
    final visibleMedia = ref.watch(
      collectionMemberVisibleMediaProvider((
        profileId: profileId,
        path: asset.path,
        assetId: asset.assetId,
        revision: asset.revision,
      )),
    );
    final currentMedia = visibleMedia.valueOrNull;
    final available =
        asset.availability == CollectionAssetAvailability.available &&
        currentMedia != null;
    final colors = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: 3,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (available)
                    MediaThumbnail(
                      media: currentMedia,
                      bookmarkData: currentMedia.bookmarkData,
                      placeholderBuilder: (_) => const _MemberPlaceholder(),
                      errorBuilder: (_) => const _MemberPlaceholder(),
                    )
                  else
                    const _MemberPlaceholder(icon: Icons.cloud_off_outlined),
                  if (!available)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: ColoredBox(
                        color: colors.scrim.withValues(alpha: 0.68),
                        child: SizedBox(
                          width: double.infinity,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            child: Text(
                              asset.availability ==
                                      CollectionAssetAvailability.accessDenied
                                  ? 'Access unavailable'
                                  : visibleMedia.isLoading
                                  ? 'Checking visibility'
                                  : 'File unavailable in this profile',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.onSurface),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (member.hasStaleDerivedEvidence)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Tooltip(
                        message: 'Generated membership needs review',
                        child: CircleAvatar(
                          radius: 13,
                          backgroundColor: colors.tertiaryContainer,
                          child: Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                            color: colors.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ),
                  if (selectionMode)
                    Positioned(
                      top: 2,
                      left: 2,
                      child: Checkbox(
                        value: selected,
                        onChanged: (_) => onTap(),
                      ),
                    ),
                  if (coverSelected)
                    Positioned(
                      top: 8,
                      left: selectionMode ? 42 : 8,
                      child: Tooltip(
                        message: 'Collection cover',
                        child: CircleAvatar(
                          radius: 13,
                          backgroundColor: colors.primaryContainer,
                          child: Icon(
                            Icons.image_outlined,
                            size: 16,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 6, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          asset.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          asset.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  if ((allowOrganizationChanges ||
                          (!available && onLocate != null)) &&
                      !selectionMode)
                    PopupMenuButton<String>(
                      tooltip: 'Member actions',
                      onSelected: (value) {
                        switch (value) {
                          case 'cover':
                            onSetCover();
                          case 'remove':
                            onRemove();
                          case 'locate':
                            onLocate?.call();
                        }
                      },
                      itemBuilder: (context) => <PopupMenuEntry<String>>[
                        if (available && allowOrganizationChanges)
                          const PopupMenuItem<String>(
                            value: 'cover',
                            child: Text('Set as collection cover'),
                          ),
                        if (allowOrganizationChanges)
                          const PopupMenuItem<String>(
                            value: 'remove',
                            child: Text('Remove from collection'),
                          ),
                        if (!available && onLocate != null)
                          const PopupMenuItem<String>(
                            value: 'locate',
                            child: Text('Locate indexed file…'),
                          ),
                      ],
                      icon: const Icon(Icons.more_vert),
                    )
                  else if (selectionMode)
                    const SizedBox(width: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberPlaceholder extends StatelessWidget {
  const _MemberPlaceholder({this.icon = Icons.image_outlined});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(child: Icon(icon, size: 38)),
  );
}
