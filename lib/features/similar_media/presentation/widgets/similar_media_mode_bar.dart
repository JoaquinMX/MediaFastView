import 'package:flutter/material.dart';

import '../../domain/entities/similar_media_mode.dart';

/// Segmented control for the two independent similarity recipes.
class SimilarMediaModeBar extends StatelessWidget {
  const SimilarMediaModeBar({
    super.key,
    required this.mode,
    required this.onChanged,
    this.enabled = true,
  });

  final SimilarMediaMode mode;
  final ValueChanged<SimilarMediaMode> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 460) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ModeChoice(
                mode: SimilarMediaMode.visual,
                selected: mode == SimilarMediaMode.visual,
                enabled: enabled,
                onChanged: onChanged,
              ),
              _ModeChoice(
                mode: SimilarMediaMode.subject,
                selected: mode == SimilarMediaMode.subject,
                enabled: enabled,
                onChanged: onChanged,
              ),
            ],
          );
        }
        return SegmentedButton<SimilarMediaMode>(
          segments: const [
            ButtonSegment<SimilarMediaMode>(
              value: SimilarMediaMode.visual,
              icon: Icon(Icons.auto_awesome_motion_outlined),
              label: Text('Visual similarity'),
            ),
            ButtonSegment<SimilarMediaMode>(
              value: SimilarMediaMode.subject,
              icon: Icon(Icons.category_outlined),
              label: Text('Subject & scene'),
            ),
          ],
          selected: <SimilarMediaMode>{mode},
          onSelectionChanged: enabled
              ? (selection) {
                  if (selection.isNotEmpty) {
                    onChanged(selection.first);
                  }
                }
              : null,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            textStyle: WidgetStatePropertyAll(theme.textTheme.labelLarge),
          ),
        );
      },
    );
  }
}

class _ModeChoice extends StatelessWidget {
  const _ModeChoice({
    required this.mode,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final SimilarMediaMode mode;
  final bool selected;
  final bool enabled;
  final ValueChanged<SimilarMediaMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      avatar: Icon(
        mode == SimilarMediaMode.visual
            ? Icons.auto_awesome_motion_outlined
            : Icons.category_outlined,
      ),
      label: Text(mode.label),
      selected: selected,
      onSelected: enabled ? (_) => onChanged(mode) : null,
    );
  }
}

/// Human-readable explanation for the selected recipe.
String similarMediaModeHelp(SimilarMediaMode mode) {
  return switch (mode) {
    SimilarMediaMode.visual =>
      'Find related colors, shapes, and composition using Vision feature prints.',
    SimilarMediaMode.subject =>
      'Find shared recognized subjects and scenes. Vision categories are limited.',
  };
}
