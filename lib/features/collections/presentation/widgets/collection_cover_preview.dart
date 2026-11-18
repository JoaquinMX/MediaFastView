import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/presentation/providers/collection_cover_asset_provider.dart';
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

typedef _CollectionCoverMembershipQuery = ({
  String profileId,
  String collectionId,
  String assetId,
});

/// Generation-independent cover membership for one card.
///
/// Membership and availability never change on catalog generation refreshes,
/// so they are resolved once per card and held separately from the
/// generation-sensitive shared media resolution below. Keeping this provider
/// free of the shared media future means generation refreshes never re-run
/// [CollectionsRepository.getMember].
final _collectionCoverMembershipProvider = FutureProvider.autoDispose
    .family<CollectionAssetRef?, _CollectionCoverMembershipQuery>((
      ref,
      query,
    ) async {
      final collections = ref.watch(collectionsRepositoryProvider);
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
      return reference;
    });

final collectionCoverMediaProvider = FutureProvider.autoDispose
    .family<CollectionCoverContent?, CollectionCoverQuery>((ref, query) async {
      // Watch every dependency synchronously before the first await.
      // Riverpod prunes a rebuild's previous dependencies when its
      // synchronous prefix finishes, so watching after an await would leave
      // the shared resolution without listeners while this provider is
      // suspended: both cards rebuild together on a generation refresh, the
      // shared provider would be disposed and recreated, and the generation
      // subscription would be lost and re-established (missing the broadcast
      // event). Membership and face services are keyed from the query; the
      // shared catalog scope reuses the cached membership path, so on
      // refreshes it is re-watched in the same synchronous prefix and the
      // shared resolution survives.
      final membership = ref.watch(
        _collectionCoverMembershipProvider((
          profileId: query.profileId,
          collectionId: query.collectionId,
          assetId: query.assetId,
        )),
      );
      final organization = ref.watch(peopleOrganizationRepositoryProvider);
      final grouping = ref.watch(peopleGroupingServiceProvider);
      // Riverpod 2.x `Ref` exposes no `mounted` getter, so track disposal
      // explicitly: face-service bodies are not auto-cancelled, and without
      // this guard a post-dispose continuation would still launch the second
      // face read and complete with stale data.
      var disposed = false;
      ref.onDispose(() {
        disposed = true;
      });
      // Pure watch + early-return: the AsyncValue watch alone retriggers on
      // change, so never also await `.future` here (that double-executes the
      // body: the resumed await and the watch invalidation each drive one
      // execution). All watches stay in the synchronous prefix (no awaits
      // before them) so generation refreshes never suspend mid-flight.
      final reference = membership.valueOrNull;
      if (reference == null) {
        return null;
      }
      // Shared catalog resolution: cards from different collections that
      // point at the same photo reuse one in-flight or mounted read.
      // Membership (above) and face assignment (below) stay per card.
      // The scope is intentionally profile-plus-path only:
      // [CollectionCoverQuery] carries no root-directory ids, so the shared
      // family key must never gain a root dimension silently. Any future
      // root-scoped cover MUST extend the family key. The runtime throw below
      // is an edit-time tripwire (it compares against the '' literal assigned
      // above): it fails loud in release builds, where asserts are disabled,
      // if someone wires a root dimension into this scope.
      final sharedScope = (
        profileId: query.profileId,
        path: reference.path,
        rootDirectoryIdsKey: '',
      );
      if (sharedScope.rootDirectoryIdsKey.isNotEmpty) {
        throw StateError(
          'Shared cover scope is profile-plus-path only; extend the family '
          'key before adding root scoping.',
        );
      }
      final shared = ref.watch(collectionCoverAssetProvider(sharedScope));
      // Consume the shared resolution only when it completed for the current
      // generation. `valueOrNull` also returns retained data while reloading
      // or on error; persisting that stale cover on error is wrong. A brief
      // fallback flash during reload is acceptable.
      final current = switch (shared) {
        AsyncData(:final value) => value,
        _ => null,
      };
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

      final assignment = await organization.getFaceAssignment(
        profileId: query.profileId,
        anchorId: anchorId,
      );
      if (disposed) {
        return null;
      }
      if (assignment == null ||
          assignment.profileId != query.profileId ||
          assignment.personCollectionId != query.collectionId) {
        return (media: media, face: null);
      }
      final face = await grouping.getFaceDetails(
        profileId: query.profileId,
        anchorId: anchorId,
        rootDirectoryIds: const <String>[],
      );
      if (disposed) {
        return null;
      }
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
