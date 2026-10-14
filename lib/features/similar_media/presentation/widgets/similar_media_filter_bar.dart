import 'package:flutter/material.dart';

import '../../../media_library/domain/entities/media_entity.dart';

/// Filter for the media kinds shown in the virtual result list.
class SimilarMediaFilterBar extends StatelessWidget {
  const SimilarMediaFilterBar({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  final MediaType? filter;
  final ValueChanged<MediaType?> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 460) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _FilterChoice(
                label: 'All media',
                icon: Icons.perm_media_outlined,
                selected: filter == null,
                onSelected: () => onChanged(null),
              ),
              _FilterChoice(
                label: 'Images',
                icon: Icons.image_outlined,
                selected: filter == MediaType.image,
                onSelected: () => onChanged(MediaType.image),
              ),
              _FilterChoice(
                label: 'Videos',
                icon: Icons.movie_outlined,
                selected: filter == MediaType.video,
                onSelected: () => onChanged(MediaType.video),
              ),
            ],
          );
        }
        return SegmentedButton<MediaType?>(
          segments: const [
            ButtonSegment<MediaType?>(value: null, label: Text('All media')),
            ButtonSegment<MediaType?>(
              value: MediaType.image,
              icon: Icon(Icons.image_outlined),
              label: Text('Images'),
            ),
            ButtonSegment<MediaType?>(
              value: MediaType.video,
              icon: Icon(Icons.movie_outlined),
              label: Text('Videos'),
            ),
          ],
          selected: <MediaType?>{filter},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              onChanged(selection.first);
            }
          },
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
        );
      },
    );
  }
}

class _FilterChoice extends StatelessWidget {
  const _FilterChoice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      avatar: Icon(icon),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}
