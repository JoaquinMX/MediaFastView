import 'package:flutter/material.dart';

import '../../../duplicates/domain/entities/image_lookup_source.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../thumbnails/presentation/media_thumbnail.dart';
import '../../domain/entities/similar_media_mode.dart';
import 'similar_media_mode_bar.dart';

/// Source identity and the current mode explanation shown above results.
class SimilarMediaSourceHeader extends StatelessWidget {
  const SimilarMediaSourceHeader({
    super.key,
    required this.source,
    required this.mode,
    required this.onChoose,
    this.timestampMs,
  });

  final ImageLookupSource? source;
  final SimilarMediaMode mode;
  final VoidCallback onChoose;
  final int? timestampMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = source;
    if (selected == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Icon(
                Icons.add_photo_alternate_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Choose one image or video to begin a search.'),
              ),
              FilledButton.tonalIcon(
                onPressed: onChoose,
                icon: const Icon(Icons.folder_open),
                label: const Text('Choose'),
              ),
            ],
          ),
        ),
      );
    }

    final media = _mediaEntity(selected);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 420;
            final preview = SizedBox(
              width: narrow ? 104 : 128,
              height: narrow ? 70 : 86,
              child: MediaThumbnail(
                media: media,
                fit: BoxFit.cover,
                placeholderBuilder: (context) => const ColoredBox(
                  color: Colors.black12,
                  child: Center(child: CircularProgressIndicator()),
                ),
                errorBuilder: (context) => const ColoredBox(
                  color: Colors.black12,
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
            );
            final details = Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Searching with', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 3),
                  Text(
                    selected.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${selected.mediaType.label} · ${similarMediaModeHelp(mode)}',
                    maxLines: narrow ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    timestampMs == null
                        ? selected.path
                        : '${selected.path} · Current frame ${_formatMilliseconds(timestampMs!)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            );
            final choose = OutlinedButton.icon(
              onPressed: onChoose,
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Choose another'),
            );
            if (narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [preview, const SizedBox(width: 12), details]),
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerRight, child: choose),
                ],
              );
            }
            return Row(
              children: [preview, const SizedBox(width: 14), details, choose],
            );
          },
        ),
      ),
    );
  }

  MediaEntity _mediaEntity(ImageLookupSource source) {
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

  String _formatMilliseconds(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
