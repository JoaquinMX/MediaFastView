import 'package:flutter/material.dart';

import '../../../media_library/domain/entities/directory_entity.dart';
import '../../domain/entities/sidecar_import_preparation.dart';

/// Prompts for moved library-root mappings before a portable backup is loaded.
Future<Map<String, String?>?> showSidecarRootMappingDialog(
  BuildContext context,
  SidecarImportPreparation preparation,
) {
  if (preparation.unmatchedRoots.isEmpty) {
    return Future<Map<String, String?>?>.value(<String, String?>{
      ...preparation.automaticRootMappings,
    });
  }
  return showDialog<Map<String, String?>>(
    context: context,
    builder: (context) => _SidecarRootMappingDialog(preparation: preparation),
  );
}

class _SidecarRootMappingDialog extends StatefulWidget {
  const _SidecarRootMappingDialog({required this.preparation});

  final SidecarImportPreparation preparation;

  @override
  State<_SidecarRootMappingDialog> createState() =>
      _SidecarRootMappingDialogState();
}

class _SidecarRootMappingDialogState extends State<_SidecarRootMappingDialog> {
  static const String _skipValue = '__skip__';

  late final Map<String, String?> _selectedRootIds = <String, String?>{
    for (final root in widget.preparation.unmatchedRoots)
      root.originalPath: null,
  };

  /// Dialog-lifetime cache: one immutable menu item per current root.
  ///
  /// Built once from a dialog-local snapshot of
  /// [SidecarImportPreparation.currentRoots]. Only the per-row filtered
  /// *lists* (which reuse these instances) are rebuilt on selection updates,
  /// so reserving/releasing a root is still reflected in every other row on
  /// the next build. The snapshot is explicitly invalidated in
  /// [didUpdateWidget] only when the currentRoots list identity changes, so a
  /// new preparation reusing the same list keeps the existing cache (the
  /// dialog is shown once per preparation via showDialog, so this path is
  /// not reached in practice).
  late Map<String, DropdownMenuItem<String>> _cachedRootItems =
      _buildCachedRootItems(widget.preparation.currentRoots);
  late List<DirectoryEntity> _currentRootsSnapshot =
      List<DirectoryEntity>.unmodifiable(widget.preparation.currentRoots);

  static Map<String, DropdownMenuItem<String>> _buildCachedRootItems(
    List<DirectoryEntity> roots,
  ) {
    return <String, DropdownMenuItem<String>>{
      for (final root in roots)
        root.id: DropdownMenuItem<String>(
          value: root.id,
          child: Text(
            '${root.name} — ${root.path}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    };
  }

  @override
  void didUpdateWidget(covariant _SidecarRootMappingDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(
      widget.preparation.currentRoots,
      oldWidget.preparation.currentRoots,
    )) {
      _currentRootsSnapshot =
          List<DirectoryEntity>.unmodifiable(widget.preparation.currentRoots);
      _cachedRootItems =
          _buildCachedRootItems(widget.preparation.currentRoots);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Derive every reserved id ONCE per build (O(A + U)): automatic mappings
    // plus all current selections. Per-row filtering below stays O(U * C)
    // but no longer re-derives the reserved set once per row (O(U * (A + U))).
    final reservedRootIds = <String>{
      ...widget.preparation.automaticRootMappings.values,
      for (final selected in _selectedRootIds.values)
        if (selected != null) selected,
    };
    return AlertDialog(
      title: const Text('Map Library Folders'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Some folders have moved since this backup was created. '
                'Choose the current library folder for each saved folder, or '
                'skip it.',
              ),
              const SizedBox(height: 20),
              for (final savedRoot in widget.preparation.unmatchedRoots) ...[
                Text(
                  savedRoot.name,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  savedRoot.originalPath,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: ValueKey<String>(
                    'sidecar-root-mapping-${savedRoot.originalPath}',
                  ),
                  initialValue:
                      _selectedRootIds[savedRoot.originalPath] ?? _skipValue,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Current library folder',
                  ),
                  items: _itemsFor(
                    savedRoot.originalPath,
                    reservedRootIds: reservedRootIds,
                  ),
                  onChanged: (value) {
                    setState(() {
                      _selectedRootIds[savedRoot.originalPath] =
                          value == _skipValue ? null : value;
                    });
                  },
                ),
                const SizedBox(height: 20),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(<String, String?>{
              ...widget.preparation.automaticRootMappings,
              ..._selectedRootIds,
            });
          },
          child: const Text('Load'),
        ),
      ],
    );
  }

  /// Filtered item list for one row. Reuses the dialog-lifetime cached
  /// [DropdownMenuItem] instances; only the list itself is rebuilt, so every
  /// row (not just an edited row) reflects the latest reservations on the
  /// next build. The row's own selection is always retained.
  ///
  /// [reservedRootIds] is derived once per [build] and shared across all rows
  /// (O(A + U)); per-row filtering over the dialog-local snapshot stays
  /// O(C) per row, O(U * C) for the dialog.
  List<DropdownMenuItem<String>> _itemsFor(
    String savedPath, {
    required Set<String> reservedRootIds,
  }) {
    final ownSelected = _selectedRootIds[savedPath];
    return <DropdownMenuItem<String>>[
      const DropdownMenuItem<String>(
        value: _skipValue,
        child: Text('Skip this folder'),
      ),
      for (final currentRoot in _currentRootsSnapshot)
        if (currentRoot.id == ownSelected ||
            !reservedRootIds.contains(currentRoot.id))
          _cachedRootItems[currentRoot.id]!,
    ];
  }
}
