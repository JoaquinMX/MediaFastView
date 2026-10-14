import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/services/bookmark_service.dart';
import '../../../duplicates/domain/entities/image_lookup_source.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../thumbnails/presentation/media_thumbnail.dart';
import '../../domain/entities/similar_media_match.dart';

/// Side-by-side evidence viewer for the source and the selected match.
class SimilarMediaCompareDialog extends StatelessWidget {
  const SimilarMediaCompareDialog({
    super.key,
    required this.source,
    this.sourceTimestampMs,
    required this.match,
  });

  final ImageLookupSource source;
  final int? sourceTimestampMs;
  final SimilarMediaMatch match;

  @override
  Widget build(BuildContext context) {
    final sourceMedia = _sourceEntity(source);
    return AlertDialog(
      title: const Text('Compare matching moments'),
      content: SizedBox(
        width: math.min(
          760.0,
          math.max(0.0, MediaQuery.sizeOf(context).width - 48),
        ),
        child: SingleChildScrollView(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 520;
              final children = [
                _EvidencePane(
                  title: 'Source · ${source.name}',
                  media: sourceMedia,
                  timestampMs: match.sourceTimestampMs ?? sourceTimestampMs,
                  durationMs: match.sourceDurationMs,
                ),
                _EvidencePane(
                  title: 'Match · ${match.media.name}',
                  media: match.media,
                  timestampMs: match.candidateTimestampMs,
                  durationMs: match.candidateDurationMs,
                ),
              ];
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    children[0],
                    const SizedBox(height: 16),
                    children[1],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: children[0]),
                  const SizedBox(width: 14),
                  Expanded(child: children[1]),
                ],
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  MediaEntity _sourceEntity(ImageLookupSource source) {
    return MediaEntity(
      id: source.path,
      path: source.path,
      name: source.name,
      type: source.mediaType,
      size: source.size,
      lastModified: source.lastModified,
      tagIds: const <String>[],
      directoryId: '',
      bookmarkData: source.bookmarkData,
    );
  }
}

class _EvidencePane extends StatelessWidget {
  const _EvidencePane({
    required this.title,
    required this.media,
    required this.timestampMs,
    required this.durationMs,
  });

  final String title;
  final MediaEntity media;
  final int? timestampMs;
  final int? durationMs;

  @override
  Widget build(BuildContext context) {
    final fraction =
        media.type == MediaType.video &&
            timestampMs != null &&
            durationMs != null &&
            durationMs! > 0
        ? (timestampMs! / durationMs!).clamp(0.0, 1.0).toDouble()
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 1.45,
          child: media.type == MediaType.video
              ? _VideoEvidence(media: media, timestampMs: timestampMs)
              : MediaThumbnail(
                  media: media,
                  fit: BoxFit.contain,
                  videoPositionFraction: fraction,
                  placeholderBuilder: (context) =>
                      const Center(child: CircularProgressIndicator()),
                  errorBuilder: (context) =>
                      const Center(child: Icon(Icons.broken_image_outlined)),
                ),
        ),
        if (timestampMs != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Evidence at ${_formatMilliseconds(timestampMs!)}'),
          ),
      ],
    );
  }

  String _formatMilliseconds(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}

class _VideoEvidence extends StatefulWidget {
  const _VideoEvidence({required this.media, required this.timestampMs});

  final MediaEntity media;
  final int? timestampMs;

  @override
  State<_VideoEvidence> createState() => _VideoEvidenceState();
}

class _VideoEvidenceState extends State<_VideoEvidence> {
  VideoPlayerController? _controller;
  VideoPlayerController? _pendingController;
  bool _bookmarkAcquired = false;
  bool _bookmarkReleased = false;
  bool _disposed = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    VideoPlayerController? controller;
    try {
      if (widget.media.bookmarkData != null) {
        await BookmarkService.instance.startAccessingBookmark(
          widget.media.bookmarkData!,
        );
        if (_disposed) {
          await BookmarkService.instance.stopAccessingBookmark(
            widget.media.bookmarkData!,
          );
          return;
        }
        _bookmarkAcquired = true;
      }
      controller = VideoPlayerController.file(File(widget.media.path));
      _pendingController = controller;
      await controller.initialize();
      if (_disposed || !mounted) {
        return;
      }
      final timestamp = widget.timestampMs;
      if (timestamp != null) {
        await controller.seekTo(Duration(milliseconds: timestamp));
      }
      if (_disposed || !mounted) {
        return;
      }
      _pendingController = null;
      setState(() => _controller = controller);
      controller = null;
    } catch (error) {
      if (mounted && !_disposed) setState(() => _error = error);
    } finally {
      final pending = controller;
      if (identical(_pendingController, pending)) {
        _pendingController = null;
      }
      if (pending != null && !_disposed) {
        await pending.dispose();
      }
      if (_disposed || _error != null) {
        await _releaseBookmark();
      }
    }
  }

  Future<void> _releaseBookmark() async {
    if (!_bookmarkAcquired || _bookmarkReleased) return;
    _bookmarkReleased = true;
    final bookmark = widget.media.bookmarkData;
    if (bookmark != null) {
      await BookmarkService.instance.stopAccessingBookmark(bookmark);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final controller = _controller;
    final pendingController = _pendingController;
    _controller = null;
    _pendingController = null;
    if (controller != null) unawaited(controller.dispose());
    if (pendingController != null && pendingController != controller) {
      unawaited(pendingController.dispose());
    }
    unawaited(_releaseBookmark());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_error != null) {
      return Center(child: Text('Could not open video: $_error'));
    }
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: VideoProgressIndicator(controller, allowScrubbing: true),
          ),
          Center(
            child: IconButton.filled(
              onPressed: () => setState(() {
                controller.value.isPlaying
                    ? controller.pause()
                    : controller.play();
              }),
              icon: Icon(
                controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
