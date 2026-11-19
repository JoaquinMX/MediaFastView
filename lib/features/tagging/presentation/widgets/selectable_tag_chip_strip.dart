import 'package:flutter/material.dart';

import '../../../../shared/widgets/hover_scroll_view.dart';
import '../../domain/entities/tag_entity.dart';
import 'tag_chip.dart';

/// Shared horizontal strip for displaying selectable tag chips.
///
/// This widget encapsulates the selection handling and layout for the
/// horizontally scrolling chip rows that appear across the app (e.g. media
/// library filters, directory filters). It keeps the tag chip visuals
/// consistent and centralises overflow behaviours.
class SelectableTagChipStrip extends StatelessWidget {
  const SelectableTagChipStrip({
    super.key,
    required this.tags,
    required this.selectedTagIds,
    required this.onSelectionChanged,
    this.onTagTapped,
    this.maxChipsToShow,
    this.showAllChip = true,
    this.allChipLabel = 'All',
    this.allChipColor = const Color(0xFF9E9E9E),
    this.onOverflowPressed,
  });

  /// Full list of tags available for selection.
  final List<TagEntity> tags;

  /// Currently selected tag identifiers.
  final List<String> selectedTagIds;

  /// Callback invoked when the selection changes.
  final ValueChanged<List<String>> onSelectionChanged;

  /// Callback invoked when a tag chip is tapped. When provided, selection
  /// changes are delegated to this callback instead of the internal toggling
  /// logic, allowing alternative behaviours (e.g. bulk tag assignment).
  final Future<void> Function(TagEntity tag, bool isSelected)? onTagTapped;

  /// Maximum number of chips to render inline before showing an overflow chip.
  final int? maxChipsToShow;

  /// Whether to render the "All" chip that clears the selection.
  final bool showAllChip;

  /// Label used for the "All" chip.
  final String allChipLabel;

  /// Background colour used for the "All" chip when not selected.
  final Color allChipColor;

  /// Callback invoked when the overflow chip is tapped.
  final VoidCallback? onOverflowPressed;

  /// The placeholder All chip's tag; nobody reads its date, so one shared
  /// timestamp avoids a clock call on every strip build.
  static final DateTime _allChipCreatedAt =
      DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Widget build(BuildContext context) {
    // One lookup structure per build: display membership checks below are O(1)
    // each, so rendering C chips over S selected ids costs O(C+S) instead of
    // O(C*S). The ordered [selectedTagIds] list still owns the callback order.
    final selectedIds = Set<String>.of(selectedTagIds);
    final displayTags = _tagsToDisplay();
    final showOverflowChip =
        maxChipsToShow != null && tags.length > maxChipsToShow!;
    final remainingCount =
        showOverflowChip ? tags.length - maxChipsToShow! : 0;

    return HoverScrollView(
      scrollDirection: Axis.horizontal,
      physics: const ClampingScrollPhysics(),
      child: Row(
        children: [
          if (showAllChip) ...[
            _buildAllChip(selectedIds.isEmpty),
            const SizedBox(width: 8),
          ],
          ...displayTags.map(
            (tag) {
              final isSelected = selectedIds.contains(tag.id);
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TagChip(
                  tag: tag,
                  selected: isSelected,
                  compact: true,
                  onTap: onTagTapped != null
                      ? () => onTagTapped!(tag, isSelected)
                      : () => _toggleTagSelection(tag.id, selectedIds),
                ),
              );
            },
          ),
          if (showOverflowChip && remainingCount > 0) ...[
            const SizedBox(width: 8),
            ActionChip(
              label: Text('+$remainingCount'),
              onPressed: onOverflowPressed,
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHighest,
              labelStyle: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<TagEntity> _tagsToDisplay() {
    if (maxChipsToShow != null && tags.length > maxChipsToShow!) {
      return tags.take(maxChipsToShow!).toList();
    }
    return tags;
  }

  Widget _buildAllChip(bool isAllSelected) {
    return TagChip(
      tag: TagEntity(
        id: '__all__',
        name: allChipLabel,
        color: allChipColor.toARGB32(),
        createdAt: _allChipCreatedAt,
      ),
      selected: isAllSelected,
      compact: true,
      onTap: () => onSelectionChanged(const []),
    );
  }

  void _toggleTagSelection(String tagId, Set<String> selectedIds) {
    final newSelection = List<String>.from(selectedTagIds);
    if (selectedIds.contains(tagId)) {
      newSelection.remove(tagId);
    } else {
      newSelection.add(tagId);
    }
    onSelectionChanged(newSelection);
  }
}
