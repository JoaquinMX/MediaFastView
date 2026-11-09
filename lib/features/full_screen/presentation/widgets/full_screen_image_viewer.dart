import 'package:flutter/material.dart';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../../shared/widgets/zoom_pan_viewer.dart';
import 'full_screen_image_provider.dart';

/// Full-screen image viewer with zoom and pan capabilities.
///
/// Decode width is bounded by [fullScreenDecodeWidth] from the constrained
/// logical viewport width x device pixel ratio; display and precaching share
/// the identical [fullScreenImageProvider] key so one cache entry serves both.
/// The width recomputes on viewport/DPR changes via [LayoutBuilder] +
/// [MediaQuery]. Fitting stays [BoxFit.contain]; zoom and the error surface
/// are unchanged.
///
/// P3 contract: [activeMediaId] is the optional active-player input. It is a
/// no-op for still images (there is no player to gate) and defaults to null,
/// so this widget behaves sanely whether or not P3's input has landed.
class FullScreenImageViewer extends StatelessWidget {
  const FullScreenImageViewer({
    super.key,
    required this.media,
    this.onToggleControls,
    this.cacheWidthOverride,
    this.activeMediaId,
  });

  final MediaEntity media;
  final VoidCallback? onToggleControls;

  /// Test/override hook for the decode width. Null (default) derives it from
  /// the viewport and DPR.
  final int? cacheWidthOverride;

  /// P3 active-player input. Optional no-op for images; defaults to null.
  final String? activeMediaId;

  @override
  Widget build(BuildContext context) {
    return ZoomPanViewer(
      minScale: 1.0,
      maxScale: 4.0,
      onToggleControls: onToggleControls,
      child: Center(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewportWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
            final cacheWidth =
                cacheWidthOverride ??
                fullScreenDecodeWidth(
                  viewportWidth: viewportWidth,
                  devicePixelRatio: devicePixelRatio,
                );
            return Image(
              image: fullScreenImageProvider(media, cacheWidth: cacheWidth),
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                return const Center(
                  child: Text(
                    'Failed to load image',
                    style: TextStyle(color: Colors.white),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
