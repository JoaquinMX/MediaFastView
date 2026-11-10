import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:media_fast_view/shared/utils/bookmark_resolver.dart';

typedef ThumbnailFallbackBuilder = Widget Function(BuildContext context);

/// Logical edge used when the layout offers no finite dimension to size
/// against. Keeps bucket selection deterministic for unbounded tiles.
@visibleForTesting
const double unboundedThumbnailLogicalEdge = 512.0;

/// Longest finite layout edge in logical pixels.
///
/// Only edges the layout actually constrains participate; when neither edge
/// is finite the tile is unbounded and [unboundedThumbnailLogicalEdge] is
/// used instead of inventing a per-edge size.
@visibleForTesting
double longestFiniteLogicalEdge(BoxConstraints constraints) {
  final width = constraints.maxWidth.isFinite ? constraints.maxWidth : null;
  final height = constraints.maxHeight.isFinite ? constraints.maxHeight : null;
  if (width == null) {
    return height ?? unboundedThumbnailLogicalEdge;
  }
  if (height == null) {
    return width;
  }
  return max(width, height);
}

/// Quantized generation bucket for a logical edge at a device pixel ratio.
///
/// Bucket boundaries and [ThumbnailRequest] equality are unchanged: the same
/// layout and DPR always select the same 256/512/1024 bucket.
@visibleForTesting
ThumbnailSize thumbnailBucketFor(double logicalEdge, double devicePixelRatio) {
  return ThumbnailSize.forPhysicalPixels(logicalEdge * devicePixelRatio);
}

/// Decode bounds for [bucket] derived from the layout box.
///
/// Both dimensions are returned so GPU memory tracks the displayed bucket
/// instead of the full native resolution. Callers must decode with
/// [ResizeImagePolicy.fit] so the intrinsic aspect ratio survives the clamp;
/// the [Image.fit] then covers the box exactly as before, keeping existing
/// cover/contain/face-crop consumers compatible.
@visibleForTesting
({int width, int height}) thumbnailDecodeSize({
  required BoxConstraints constraints,
  required double devicePixelRatio,
  required ThumbnailSize bucket,
}) {
  final maxPixelSize = bucket.maxPixelSize;
  final widthPixels = constraints.maxWidth.isFinite
      ? constraints.maxWidth * devicePixelRatio
      : null;
  final heightPixels = constraints.maxHeight.isFinite
      ? constraints.maxHeight * devicePixelRatio
      : null;
  if (widthPixels == null || heightPixels == null) {
    // At least one axis is unbounded, so there is no box aspect to follow.
    // Bound the decode by the square bucket; the fit policy preserves the
    // source aspect ratio inside it.
    return (width: maxPixelSize, height: maxPixelSize);
  }
  final longest = max(widthPixels, heightPixels);
  if (longest <= 0) {
    return (width: 1, height: 1);
  }
  final scale = maxPixelSize / longest;
  return (
    width: max(1, (widthPixels * scale).round()),
    height: max(1, (heightPixels * scale).round()),
  );
}

/// Renders a lazily generated image or video thumbnail at a quantized size.
///
/// The request is sized from the available layout edges times the device
/// pixel ratio, decoded with a bucket-matched clamp, and subscribed in a
/// focused leaf so async image updates never rebuild the surrounding
/// bookmark and layout work.
class MediaThumbnail extends ConsumerWidget {
  const MediaThumbnail({
    super.key,
    required this.media,
    required this.placeholderBuilder,
    required this.errorBuilder,
    this.bookmarkData,
    this.fit = BoxFit.cover,
    this.videoPositionFraction,
  });

  final MediaEntity media;
  final String? bookmarkData;
  final BoxFit fit;
  final double? videoPositionFraction;
  final ThumbnailFallbackBuilder placeholderBuilder;
  final ThumbnailFallbackBuilder errorBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inheritedBookmark = bookmarkData ?? media.bookmarkData;
    if (Platform.isMacOS && inheritedBookmark == null) {
      return _MacOsBookmarkThumbnail(
        media: media,
        fit: fit,
        videoPositionFraction: videoPositionFraction,
        placeholderBuilder: placeholderBuilder,
        errorBuilder: errorBuilder,
      );
    }
    return _ConstrainedThumbnail(
      media: media,
      bookmarkData: inheritedBookmark,
      fit: fit,
      videoPositionFraction: videoPositionFraction,
      placeholderBuilder: placeholderBuilder,
      errorBuilder: errorBuilder,
    );
  }
}

/// Resolves the inherited bookmark on macOS before sizing the request, so
/// directory-list updates rebuild only this scope and never the image leaf.
class _MacOsBookmarkThumbnail extends ConsumerWidget {
  const _MacOsBookmarkThumbnail({
    required this.media,
    required this.fit,
    required this.videoPositionFraction,
    required this.placeholderBuilder,
    required this.errorBuilder,
  });

  final MediaEntity media;
  final BoxFit fit;
  final double? videoPositionFraction;
  final ThumbnailFallbackBuilder placeholderBuilder;
  final ThumbnailFallbackBuilder errorBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directories = ref.watch(thumbnailLibraryDirectoriesProvider);
    return directories.when(
      data: (roots) => _ConstrainedThumbnail(
        media: media,
        bookmarkData: resolveBookmarkForPath(media.path, roots),
        fit: fit,
        videoPositionFraction: videoPositionFraction,
        placeholderBuilder: placeholderBuilder,
        errorBuilder: errorBuilder,
      ),
      loading: () => placeholderBuilder(context),
      error: (_, __) => _ConstrainedThumbnail(
        media: media,
        bookmarkData: null,
        fit: fit,
        videoPositionFraction: videoPositionFraction,
        placeholderBuilder: placeholderBuilder,
        errorBuilder: errorBuilder,
      ),
    );
  }
}

/// Sizes the request from layout and DPR without subscribing to thumbnail
/// state, so async image updates rebuild only [_LiveThumbnail] below.
class _ConstrainedThumbnail extends StatelessWidget {
  const _ConstrainedThumbnail({
    required this.media,
    required this.bookmarkData,
    required this.fit,
    required this.videoPositionFraction,
    required this.placeholderBuilder,
    required this.errorBuilder,
  });

  final MediaEntity media;
  final String? bookmarkData;
  final BoxFit fit;
  final double? videoPositionFraction;
  final ThumbnailFallbackBuilder placeholderBuilder;
  final ThumbnailFallbackBuilder errorBuilder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final logicalEdge = longestFiniteLogicalEdge(constraints);
        final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
        final bucket = thumbnailBucketFor(logicalEdge, devicePixelRatio);
        final decodeSize = thumbnailDecodeSize(
          constraints: constraints,
          devicePixelRatio: devicePixelRatio,
          bucket: bucket,
        );
        return _LiveThumbnail(
          media: media,
          bookmarkData: bookmarkData,
          bucket: bucket,
          decodeWidth: decodeSize.width,
          decodeHeight: decodeSize.height,
          fit: fit,
          videoPositionFraction: videoPositionFraction,
          placeholderBuilder: placeholderBuilder,
          errorBuilder: errorBuilder,
        );
      },
    );
  }
}

/// The only subscriber to the thumbnail pipeline: image resolution, errors,
/// and disk-cache toggles rebuild this leaf, never the bookmark or layout
/// scopes above it.
class _LiveThumbnail extends ConsumerWidget {
  const _LiveThumbnail({
    required this.media,
    required this.bookmarkData,
    required this.bucket,
    required this.decodeWidth,
    required this.decodeHeight,
    required this.fit,
    required this.videoPositionFraction,
    required this.placeholderBuilder,
    required this.errorBuilder,
  });

  final MediaEntity media;
  final String? bookmarkData;
  final ThumbnailSize bucket;
  final int decodeWidth;
  final int decodeHeight;
  final BoxFit fit;
  final double? videoPositionFraction;
  final ThumbnailFallbackBuilder placeholderBuilder;
  final ThumbnailFallbackBuilder errorBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = ThumbnailRequest.fromMedia(
      media,
      thumbnailSize: bucket,
      diskCacheEnabled: ref.watch(thumbnailDiskCacheEnabledProvider),
      bookmarkData: bookmarkData,
      videoPositionFraction: videoPositionFraction,
    );
    final thumbnail = ref.watch(thumbnailProvider(request));

    return thumbnail.when(
      data: (result) => _DecodedThumbnailImage(
        result: result,
        decodeWidth: decodeWidth,
        decodeHeight: decodeHeight,
        fit: fit,
        errorBuilder: errorBuilder,
      ),
      loading: () => placeholderBuilder(context),
      error: (_, __) => errorBuilder(context),
    );
  }
}

/// Decodes the thumbnail payload clamped to the displayed bucket.
///
/// The [ResizeImagePolicy.fit] clamp bounds GPU memory without changing the
/// intrinsic aspect ratio; [Image.fit] then paints the box as before.
class _DecodedThumbnailImage extends StatelessWidget {
  const _DecodedThumbnailImage({
    required this.result,
    required this.decodeWidth,
    required this.decodeHeight,
    required this.fit,
    required this.errorBuilder,
  });

  final ThumbnailResult result;
  final int decodeWidth;
  final int decodeHeight;
  final BoxFit fit;
  final ThumbnailFallbackBuilder errorBuilder;

  @override
  Widget build(BuildContext context) {
    Widget errorBuilderCallback(
      BuildContext context,
      Object error,
      StackTrace? stackTrace,
    ) {
      return errorBuilder(context);
    }

    final ImageProvider<Object> provider = switch (result.payload) {
      FileThumbnailPayload(:final path) => FileImage(File(path)),
      MemoryThumbnailPayload(:final bytes) => MemoryImage(bytes),
    };
    return Image(
      image: ResizeImage(
        provider,
        width: decodeWidth,
        height: decodeHeight,
        policy: ResizeImagePolicy.fit,
      ),
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: errorBuilderCallback,
    );
  }
}
