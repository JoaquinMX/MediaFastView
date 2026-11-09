import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../../media_library/domain/entities/media_entity.dart';

/// Shared decode-bound policy for full-screen images.
///
/// `Image.file` applies no decode bound, so a large photo can blow up the
/// raster cache. Display and precache must resolve to identical image keys, so
/// both go through [fullScreenImageProvider] with the same `cacheWidth`
/// derived from [fullScreenDecodeWidth].
///
/// Recompute the width whenever the constrained logical viewport width or the
/// device pixel ratio changes (see `FullScreenImageViewer`, which reads both
/// from `LayoutBuilder` + `MediaQuery`).
int? fullScreenDecodeWidth({
  required double viewportWidth,
  required double devicePixelRatio,
}) {
  if (viewportWidth <= 0 || devicePixelRatio <= 0) {
    return null;
  }
  final width = (viewportWidth * devicePixelRatio).round();
  return width > 0 ? width : null;
}

/// Display (and precache) image provider for a full-screen [media] item.
///
/// Returns a `ResizeImage` wrapping the same `FileImage` when [cacheWidth] is
/// a valid decode width, otherwise the plain `FileImage`. Because the wrapped
/// `FileImage` and the width are identical for display and precaching, both
/// paths share one image-cache key.
ImageProvider fullScreenImageProvider(MediaEntity media, {int? cacheWidth}) {
  final fileImage = FileImage(File(media.path));
  if (cacheWidth == null || cacheWidth <= 0) {
    return fileImage;
  }
  return ResizeImage(fileImage, width: cacheWidth);
}

/// Whether [media] is eligible for full-screen neighbor precaching.
bool isFullScreenImagePrecachable(MediaEntity media) {
  return media.type == MediaType.image;
}

/// P2 contract — neighbor getter (consumption side).
///
/// Returns the eligible image neighbor at [currentIndex] + [offset], or null
/// when out of range or not precachable. P2 may land a dedicated
/// `FullScreenViewModel.adjacentMedia(int offset)` getter; pass it as
/// [neighborGetter] and it is preferred, with a defensive fallback to the
/// plain [mediaList] read so this partition behaves sanely while that input
/// is deferred. Any throw from the injected getter also falls back instead of
/// breaking the viewer.
MediaEntity? resolveFullScreenNeighbor({
  required List<MediaEntity> mediaList,
  required int currentIndex,
  required int offset,
  MediaEntity? Function(int offset)? neighborGetter,
}) {
  if (neighborGetter != null) {
    try {
      final viaGetter = neighborGetter(offset);
      if (viaGetter != null) {
        return isFullScreenImagePrecachable(viaGetter) ? viaGetter : null;
      }
      // A landed getter returning null means "no eligible neighbor".
      return null;
    } catch (_) {
      // Fall through to the list-based fallback.
    }
  }
  final nextIndex = currentIndex + offset;
  if (nextIndex < 0 || nextIndex >= mediaList.length) {
    return null;
  }
  final candidate = mediaList[nextIndex];
  return isFullScreenImagePrecachable(candidate) ? candidate : null;
}

/// P3 contract — active-player input (consumption side).
///
/// P3 may land an `activeMediaId` (or similarly named) input identifying which
/// media the shared player should currently drive. `null` (the default while
/// that input is deferred) means "drive the on-screen media", which preserves
/// today's behavior. Returns false when a deferred input names a different
/// item, in which case callers should pause/not start playback for
/// [currentMediaId].
bool shouldDriveFullScreenPlayer({
  required String currentMediaId,
  String? activeMediaId,
}) {
  return activeMediaId == null || activeMediaId == currentMediaId;
}
