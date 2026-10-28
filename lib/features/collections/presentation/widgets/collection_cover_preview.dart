import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';
import 'package:media_fast_view/shared/providers/collection_analysis_providers.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

typedef CollectionCoverQuery = ({
  String profileId,
  String collectionId,
  String assetId,
  String? faceAnchorId,
});

typedef CollectionCoverContent = ({
  MediaEntity media,
  PeopleGroupSuggestionFace? face,
});

final collectionCoverMediaProvider = FutureProvider.autoDispose
    .family<CollectionCoverContent?, CollectionCoverQuery>((ref, query) async {
      final collections = ref.watch(collectionsRepositoryProvider);
      final catalog = ref.watch(libraryMediaCatalogProvider);
      final member = await collections.getMember(
        profileId: query.profileId,
        collectionId: query.collectionId,
        assetId: query.assetId,
      );
      if (member == null) {
        return null;
      }
      final reference = member.asset;
      if (reference.availability != CollectionAssetAvailability.available) {
        return null;
      }
      final visible = await catalog.resolvePaths(
        profileId: query.profileId,
        paths: <String>[reference.path],
      );
      final current = visible[reference.path];
      if (current == null) {
        return null;
      }
      final media = MediaEntity(
        id: current.mediaId,
        path: current.path,
        name: current.name,
        type: current.type,
        size: current.size,
        lastModified: current.lastModified,
        directoryId: current.directoryId,
        tagIds: current.tagIds,
        bookmarkData: current.bookmarkData,
      );
      final anchorId = query.faceAnchorId;
      if (anchorId == null ||
          anchorId.isEmpty ||
          current.revision != reference.revision) {
        return (media: media, face: null);
      }

      final assignment = await ref
          .watch(peopleOrganizationRepositoryProvider)
          .getFaceAssignment(profileId: query.profileId, anchorId: anchorId);
      if (assignment == null ||
          assignment.profileId != query.profileId ||
          assignment.personCollectionId != query.collectionId) {
        return (media: media, face: null);
      }
      final face = await ref
          .watch(peopleGroupingServiceProvider)
          .getFaceDetails(
            profileId: query.profileId,
            anchorId: anchorId,
            rootDirectoryIds: const <String>[],
          );
      if (face == null ||
          face.anchorId != anchorId ||
          face.assetId != query.assetId ||
          face.path != reference.path ||
          face.revision != current.revision) {
        return (media: media, face: null);
      }
      return (media: media, face: face);
    });

/// Shows a current profile-visible cover, cropped around its assigned face.
class CollectionCoverPreview extends ConsumerWidget {
  const CollectionCoverPreview({
    super.key,
    required this.profileId,
    required this.collectionId,
    required this.assetId,
    this.faceAnchorId,
    this.height = 132,
  });

  final String profileId;
  final String collectionId;
  final String assetId;
  final String? faceAnchorId;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = ref.watch(
      collectionCoverMediaProvider((
        profileId: profileId,
        collectionId: collectionId,
        assetId: assetId,
        faceAnchorId: faceAnchorId,
      )),
    );
    return SizedBox(
      height: height,
      width: double.infinity,
      child: cover.when(
        data: (content) {
          if (content == null) {
            return const _CoverFallback();
          }
          final face = content.face;
          if (face == null) {
            return _coverPhoto(content.media);
          }
          return _FaceFocusedCover(
            media: content.media,
            face: face,
            height: height,
          );
        },
        loading: () => const _CoverFallback(),
        error: (_, __) => const _CoverFallback(),
      ),
    );
  }
}

Widget _coverPhoto(MediaEntity media) => MediaThumbnail(
  key: const Key('collection-cover-media'),
  media: media,
  fit: BoxFit.cover,
  placeholderBuilder: (_) => const _CoverFallback(),
  errorBuilder: (_) => const _CoverFallback(),
);

class _FaceFocusedCover extends StatelessWidget {
  const _FaceFocusedCover({
    required this.media,
    required this.face,
    required this.height,
  });

  final MediaEntity media;
  final PeopleGroupSuggestionFace face;
  final double height;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = Size(
        constraints.maxWidth,
        constraints.maxHeight.isFinite ? constraints.maxHeight : height,
      );
      final crop = _faceCoverCropRect(face, viewport);
      if (crop == null) {
        return _coverPhoto(media);
      }
      final imageWidth = viewport.width / crop.width;
      final imageHeight = viewport.height / crop.height;
      return ClipRect(
        key: const Key('collection-face-cover-crop'),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const _CoverFallback(),
            Positioned(
              left: -crop.left * imageWidth,
              top: -crop.top * imageHeight,
              width: imageWidth,
              height: imageHeight,
              child: MediaThumbnail(
                key: const Key('collection-cover-media'),
                media: media,
                fit: BoxFit.fill,
                bookmarkData: media.bookmarkData,
                placeholderBuilder: (_) => const _CoverFallback(),
                errorBuilder: (_) => const _CoverFallback(),
              ),
            ),
          ],
        ),
      );
    },
  );
}

Rect? _faceCoverCropRect(PeopleGroupSuggestionFace face, Size viewport) {
  if (viewport.isEmpty ||
      face.sourceWidth <= 0 ||
      face.sourceHeight <= 0 ||
      face.width <= 0 ||
      face.height <= 0 ||
      face.left < 0 ||
      face.top < 0 ||
      face.left + face.width > 1 ||
      face.top + face.height > 1) {
    return null;
  }
  final sourceAspect = face.sourceWidth / face.sourceHeight;
  final normalizedCropAspect = viewport.aspectRatio / sourceAspect;
  if (!normalizedCropAspect.isFinite || normalizedCropAspect <= 0) {
    return null;
  }
  var cropWidth = face.width;
  var cropHeight = face.height;
  if (cropWidth / cropHeight < normalizedCropAspect) {
    cropWidth = cropHeight * normalizedCropAspect;
  } else {
    cropHeight = cropWidth / normalizedCropAspect;
  }
  if (cropWidth > 1 || cropHeight > 1) {
    return null;
  }
  final centerX = face.left + face.width / 2;
  final centerY = face.top + face.height / 2;
  final left = (centerX - cropWidth / 2).clamp(0.0, 1.0 - cropWidth);
  final top = (centerY - cropHeight / 2).clamp(0.0, 1.0 - cropHeight);
  return Rect.fromLTWH(left, top, cropWidth, cropHeight);
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.collections_bookmark_outlined,
          size: 44,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
