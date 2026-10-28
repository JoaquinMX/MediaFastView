import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

typedef PeopleFaceMediaQuery = ({
  String profileId,
  String path,
  String revision,
  String rootDirectoryIdsKey,
});

/// Emits changes that can alter the current media visibility or revision.
final peopleFaceCatalogGenerationProvider = StreamProvider.autoDispose<int>((
  ref,
) {
  final database = ref.watch(isarDatabaseProvider);
  final changes = StreamController<int>();
  final subscriptions = <StreamSubscription<void>>[];
  var generation = 0;
  var disposed = false;

  void publishChange(void _) {
    if (!disposed) {
      changes.add(++generation);
    }
  }

  unawaited(() async {
    try {
      final isar = await database.open();
      if (disposed) {
        return;
      }
      subscriptions.add(
        isar.collection<MediaCollection>().watchLazy().listen(publishChange),
      );
      subscriptions.add(
        isar.collection<DirectoryCollection>().watchLazy().listen(
          publishChange,
        ),
      );
      subscriptions.add(
        isar.collection<TagCollection>().watchLazy().listen(publishChange),
      );
      changes.add(generation);
    } catch (error, stackTrace) {
      if (!disposed) {
        changes.addError(error, stackTrace);
      }
    }
  }());

  ref.onDispose(() {
    disposed = true;
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(changes.close());
  });
  return changes.stream;
});

/// Resolves face imagery only from the current profile's visible catalog.
final peopleFaceVisibleMediaProvider = FutureProvider.autoDispose
    .family<MediaEntity?, PeopleFaceMediaQuery>((ref, query) async {
      final activeProfileId = ref.watch(activeProfileIdProvider);
      final catalogGeneration = ref.watch(peopleFaceCatalogGenerationProvider);
      final catalog = ref.watch(libraryMediaCatalogProvider);
      if (activeProfileId != query.profileId) {
        return null;
      }
      if (catalogGeneration.hasError) {
        return null;
      }
      if (!catalogGeneration.hasValue) {
        await ref.watch(peopleFaceCatalogGenerationProvider.future);
      }
      if (ref.read(activeProfileIdProvider) != query.profileId) {
        return null;
      }
      final roots = query.rootDirectoryIdsKey.isEmpty
          ? const <String>[]
          : query.rootDirectoryIdsKey.split('\u0001');
      final observedCatalogGeneration = catalog.generation;
      final visible = await catalog.resolvePaths(
        profileId: query.profileId,
        paths: <String>[query.path],
        rootDirectoryIds: roots,
      );
      if (catalog.generation != observedCatalogGeneration ||
          ref.read(activeProfileIdProvider) != query.profileId) {
        return null;
      }
      final asset = visible[query.path];
      if (asset == null || asset.revision != query.revision) {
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

/// Shows a current face crop alongside its outlined full-image location.
class PeopleFaceCropPreview extends ConsumerWidget {
  const PeopleFaceCropPreview({
    super.key,
    required this.profileId,
    required this.rootDirectoryIds,
    required this.face,
  });

  final String profileId;
  final List<String> rootDirectoryIds;
  final PeopleGroupSuggestionFace face;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfileId = ref.watch(activeProfileIdProvider);
    if (activeProfileId != profileId) {
      return const _FaceImageFallback(icon: Icons.visibility_off_outlined);
    }
    final rootsKey = (List<String>.of(rootDirectoryIds)..sort()).join('\u0001');
    final mediaValue = ref.watch(
      peopleFaceVisibleMediaProvider((
        profileId: profileId,
        path: face.path,
        revision: face.revision,
        rootDirectoryIdsKey: rootsKey,
      )),
    );
    final media = mediaValue.valueOrNull;
    if (media == null) {
      return _FaceImageFallback(
        icon: mediaValue.isLoading
            ? Icons.hourglass_empty
            : Icons.visibility_off_outlined,
      );
    }

    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final imageWidth = constraints.maxWidth / face.width;
          final imageHeight = constraints.maxHeight / face.height;
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const _FaceImageFallback(),
              Positioned(
                left: -face.left * imageWidth,
                top: -face.top * imageHeight,
                width: imageWidth,
                height: imageHeight,
                child: MediaThumbnail(
                  media: media,
                  bookmarkData: media.bookmarkData,
                  fit: BoxFit.fill,
                  placeholderBuilder: (_) => const _FaceImageFallback(),
                  errorBuilder: (_) => const _FaceImageFallback(
                    icon: Icons.broken_image_outlined,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Shows a current face crop alongside its outlined full-image location.
class PeopleFacePreview extends ConsumerWidget {
  const PeopleFacePreview({
    super.key,
    required this.profileId,
    required this.rootDirectoryIds,
    required this.face,
    this.cropExtent = 88,
    this.fullImageExtent = 132,
    this.showPath = false,
  });

  final String profileId;
  final List<String> rootDirectoryIds;
  final PeopleGroupSuggestionFace face;
  final double cropExtent;
  final double fullImageExtent;
  final bool showPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfileId = ref.watch(activeProfileIdProvider);
    if (activeProfileId != profileId) {
      return _UnavailableFacePreview(
        path: '',
        showPath: false,
        checking: false,
      );
    }
    final rootsKey = (List<String>.of(rootDirectoryIds)..sort()).join('\u0001');
    final mediaValue = ref.watch(
      peopleFaceVisibleMediaProvider((
        profileId: profileId,
        path: face.path,
        revision: face.revision,
        rootDirectoryIdsKey: rootsKey,
      )),
    );
    final media = mediaValue.valueOrNull;
    if (media == null) {
      return _UnavailableFacePreview(
        path: face.path,
        showPath: showPath,
        checking: mediaValue.isLoading,
      );
    }

    final aspectRatio = face.sourceWidth > 0 && face.sourceHeight > 0
        ? face.sourceWidth / face.sourceHeight
        : 1.0;
    final cropAspectRatio = (aspectRatio * face.width / face.height)
        .clamp(0.55, 2.2)
        .toDouble();
    final cropWidth = (cropExtent * cropAspectRatio).clamp(60.0, 150.0);
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : cropWidth + fullImageExtent + 8;
        final responsiveCropWidth = math.min(
          cropWidth,
          math.max(48.0, (availableWidth - 8) * 0.45),
        );
        final responsiveFullWidth = math.min(
          fullImageExtent,
          math.max(48.0, availableWidth - responsiveCropWidth - 8),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: responsiveCropWidth,
                  height: cropExtent,
                  child: ClipRect(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final imageWidth = constraints.maxWidth / face.width;
                        final imageHeight = constraints.maxHeight / face.height;
                        return Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            const _FaceImageFallback(),
                            Positioned(
                              left: -face.left * imageWidth,
                              top: -face.top * imageHeight,
                              width: imageWidth,
                              height: imageHeight,
                              child: MediaThumbnail(
                                media: media,
                                bookmarkData: media.bookmarkData,
                                fit: BoxFit.fill,
                                placeholderBuilder: (_) =>
                                    const _FaceImageFallback(),
                                errorBuilder: (_) => const _FaceImageFallback(),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: responsiveFullWidth,
                  height: cropExtent,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      const _FaceImageFallback(),
                      MediaThumbnail(
                        media: media,
                        bookmarkData: media.bookmarkData,
                        fit: BoxFit.fill,
                        placeholderBuilder: (_) => const _FaceImageFallback(),
                        errorBuilder: (_) => const _FaceImageFallback(),
                      ),
                      CustomPaint(
                        painter: _FaceBoundsPainter(
                          face: face,
                          color: colors.tertiary,
                          sourceSize: Size(
                            face.sourceWidth.toDouble(),
                            face.sourceHeight.toDouble(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: Key('view-full-photo-${face.anchorId}'),
                onPressed: () => _showFullPhoto(context),
                icon: const Icon(Icons.open_in_full, size: 18),
                label: const Text('View full photo'),
              ),
            ),
            if (showPath) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                face.path,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _showFullPhoto(BuildContext context) => showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _PeopleFullPhotoDialog(
      profileId: profileId,
      rootDirectoryIds: rootDirectoryIds,
      face: face,
    ),
  );
}

class _FaceBoundsPainter extends CustomPainter {
  const _FaceBoundsPainter({
    required this.face,
    required this.color,
    this.fit = BoxFit.fill,
    this.sourceSize,
  });

  final PeopleGroupSuggestionFace face;
  final Color color;
  final BoxFit fit;
  final Size? sourceSize;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = faceBoundsRectForFit(
      face: face,
      viewportSize: size,
      fit: fit,
      sourceSize: sourceSize,
    );
    if (rect.isEmpty) {
      return;
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_FaceBoundsPainter oldDelegate) =>
      oldDelegate.face.anchorId != face.anchorId ||
      oldDelegate.face.revision != face.revision ||
      oldDelegate.fit != fit ||
      oldDelegate.sourceSize != sourceSize ||
      oldDelegate.color != color;
}

/// Returns the face rectangle inside an image fitted into [viewportSize].
///
/// The face bounds are normalized to the oriented source image, so the fitted
/// image's letterboxing must be accounted for before painting the outline.
Rect faceBoundsRectForFit({
  required PeopleGroupSuggestionFace face,
  required Size viewportSize,
  required BoxFit fit,
  Size? sourceSize,
}) {
  final imageSize =
      sourceSize ??
      Size(face.sourceWidth.toDouble(), face.sourceHeight.toDouble());
  if (viewportSize.isEmpty || imageSize.isEmpty) {
    return Rect.zero;
  }
  final fittedSizes = applyBoxFit(fit, imageSize, viewportSize);
  final imageRect = Alignment.center.inscribe(
    fittedSizes.destination,
    Offset.zero & viewportSize,
  );
  return Rect.fromLTWH(
    imageRect.left + face.left * imageRect.width,
    imageRect.top + face.top * imageRect.height,
    face.width * imageRect.width,
    face.height * imageRect.height,
  );
}

class _PeopleFullPhotoDialog extends ConsumerWidget {
  const _PeopleFullPhotoDialog({
    required this.profileId,
    required this.rootDirectoryIds,
    required this.face,
  });

  final String profileId;
  final List<String> rootDirectoryIds;
  final PeopleGroupSuggestionFace face;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfileId = ref.watch(activeProfileIdProvider);
    final rootsKey = (List<String>.of(rootDirectoryIds)..sort()).join('\u0001');
    final mediaState = ref.watch(
      peopleFaceVisibleMediaProvider((
        profileId: profileId,
        path: face.path,
        revision: face.revision,
        rootDirectoryIdsKey: rootsKey,
      )),
    );
    final isCurrentProfile = activeProfileId == profileId;
    final media = isCurrentProfile && !mediaState.isLoading
        ? mediaState.valueOrNull
        : null;
    final screenSize = MediaQuery.sizeOf(context);
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      key: const Key('people-full-photo-dialog'),
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: (screenSize.width - 48).clamp(240.0, 960.0).toDouble(),
        height: (screenSize.height - 64).clamp(280.0, 760.0).toDouble(),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      media?.name ?? 'Photo preview',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    key: const Key('close-full-photo'),
                    tooltip: 'Close full photo',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, _) {
                    if (media == null) {
                      return ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: Center(
                          child: Text(
                            !isCurrentProfile
                                ? 'Photo is not available in the active profile.'
                                : mediaState.isLoading
                                ? 'Checking current photo access…'
                                : 'File changed or unavailable.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      );
                    }
                    return Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        ColoredBox(color: colors.surfaceContainerHighest),
                        MediaThumbnail(
                          key: const Key('people-full-photo-image'),
                          media: media,
                          bookmarkData: media.bookmarkData,
                          fit: BoxFit.contain,
                          placeholderBuilder: (_) => const _FaceImageFallback(
                            icon: Icons.image_outlined,
                          ),
                          errorBuilder: (_) => const _FaceImageFallback(
                            icon: Icons.image_outlined,
                          ),
                        ),
                        CustomPaint(
                          key: const Key('people-full-photo-face-outline'),
                          painter: _FaceBoundsPainter(
                            face: face,
                            color: colors.tertiary,
                            fit: BoxFit.contain,
                            sourceSize: Size(
                              face.sourceWidth.toDouble(),
                              face.sourceHeight.toDouble(),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              if (media != null)
                Text(
                  'Face anchor · ${face.anchorId}',
                  key: const Key('people-full-photo-anchor'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnavailableFacePreview extends StatelessWidget {
  const _UnavailableFacePreview({
    required this.path,
    required this.showPath,
    required this.checking,
  });

  final String path;
  final bool showPath;
  final bool checking;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      const SizedBox(
        height: 88,
        child: _FaceImageFallback(icon: Icons.visibility_off_outlined),
      ),
      const SizedBox(height: 4),
      Text(
        checking ? 'Checking profile access' : 'File changed or unavailable',
        style: Theme.of(context).textTheme.labelSmall,
      ),
      if (showPath)
        Text(
          path,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall,
        ),
    ],
  );
}

class _FaceImageFallback extends StatelessWidget {
  const _FaceImageFallback({this.icon = Icons.face_outlined});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(child: Icon(icon)),
  );
}
