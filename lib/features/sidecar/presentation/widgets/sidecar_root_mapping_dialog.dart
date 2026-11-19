import 'package:flutter/material.dart';

import '../../../media_library/domain/entities/directory_entity.dart';
import '../../domain/entities/sidecar_backup.dart';
import '../../domain/entities/sidecar_import_preparation.dart';

/// Pure selection reconciliation for preparation changes.
///
/// Keeps a previous manual selection only when its saved path is still
/// unmatched, its target root still exists, AND its target is not
/// auto-mapped by the new preparation (an auto-mapped id is already
/// reserved; keeping a manual selection on it would let Load submit the
/// same root twice, which import rejects). Everything else resets to null
/// (skip). Unit-tested directly: the widget's [didUpdateWidget] path is
/// unreachable through showDialog since each preparation gets one dialog.
///
/// Callers must treat preparation lists as immutable snapshots: identity
/// comparison drives invalidation, so in-place mutation of the same list
/// would go stale undetected.
@visibleForTesting
Map<String, String?> reconcileRootSelections({
  required Map<String, String?> previous,
  required List<SidecarBackupRoot> unmatchedRoots,
  required List<DirectoryEntity> currentRoots,
  required Map<String, String?> automaticRootMappings,
}) {
  final validIds = <String>{for (final root in currentRoots) root.id};
  final autoIds = automaticRootMappings.values.toSet();
  final reconciled = <String, String?>{};
  for (final root in unmatchedRoots) {
    final selected = previous[root.originalPath];
    reconciled[root.originalPath] =
        (selected != null &&
                validIds.contains(selected) &&
                !autoIds.contains(selected))
            ? selected
            : null;
  }
  return reconciled;
}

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

  static const DropdownMenuItem<String> _skipItem = DropdownMenuItem<String>(
    value: _skipValue,
    child: Text('Skip this folder'),
  );

  /// Dialog-lifetime selection state shared by every (lazily built) row.
  ///
  /// Rows are stateless views over this map: reserving, releasing, and
  /// retaining selections all flow through [setState] here, so an offscreen
  /// row's choice still reserves its root in every other instantiated row.
  late Map<String, String?> _selectedRootIds;

  /// Centralized reservation set derived from automatic mappings plus every
  /// current selection. Updated only when selections or the preparation
  /// change, never reallocated per build or per row.
  late Set<String> _reservedRootIds;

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
  late Map<String, DropdownMenuItem<String>> _cachedRootItems;
  late List<DirectoryEntity> _currentRootsSnapshot;

  @override
  void initState() {
    super.initState();
    _selectedRootIds = <String, String?>{
      for (final root in widget.preparation.unmatchedRoots)
        root.originalPath: null,
    };
    _currentRootsSnapshot = List<DirectoryEntity>.unmodifiable(
      widget.preparation.currentRoots,
    );
    _cachedRootItems = _buildCachedRootItems(widget.preparation.currentRoots);
    _syncReservations();
  }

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

  /// Recomputes the dialog-lifetime reservation set without allocating in
  /// [build]. Call after any selection or preparation-identity change.
  void _syncReservations() {
    _reservedRootIds = <String>{
      ...widget.preparation.automaticRootMappings.values,
      for (final selected in _selectedRootIds.values)
        if (selected != null) selected,
    };
  }

  @override
  void didUpdateWidget(covariant _SidecarRootMappingDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rootsChanged = !identical(
      widget.preparation.currentRoots,
      oldWidget.preparation.currentRoots,
    );
    final unmatchedChanged = !identical(
      widget.preparation.unmatchedRoots,
      oldWidget.preparation.unmatchedRoots,
    );
    final automaticChanged = !identical(
      widget.preparation.automaticRootMappings,
      oldWidget.preparation.automaticRootMappings,
    );
    if (rootsChanged) {
      _currentRootsSnapshot = List<DirectoryEntity>.unmodifiable(
        widget.preparation.currentRoots,
      );
      _cachedRootItems = _buildCachedRootItems(
        widget.preparation.currentRoots,
      );
    }
    if (rootsChanged || unmatchedChanged || automaticChanged) {
      // One reconciliation for any preparation-identity change: retains
      // selections that are still unmatched, target live roots, and avoid
      // auto-mapped ids; everything else (removed roots, auto-mapped
      // targets, dropped paths) resets to skip so Load can never submit
      // a duplicate or dangling mapping.
      final reconciled = reconcileRootSelections(
        previous: _selectedRootIds,
        unmatchedRoots: widget.preparation.unmatchedRoots,
        currentRoots: widget.preparation.currentRoots,
        automaticRootMappings: widget.preparation.automaticRootMappings,
      );
      _selectedRootIds
        ..clear()
        ..addAll(reconciled);
      _syncReservations();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Hoisted once per build and shared by every instantiated row (instead of
    // Theme.of per row per build).
    final textTheme = Theme.of(context).textTheme;
    final titleStyle = textTheme.titleSmall;
    final pathStyle = textTheme.bodySmall;
    // Explicitly bounded list viewport: keeps the lazy list bounded
    // inside the dialog on large screens while still fitting short
    // surfaces without overflow. (LayoutBuilder cannot be used here:
    // AlertDialog measures content intrinsically, which LayoutBuilder
    // does not support.) The explanatory text lives OUTSIDE the fixed
    // box (it sizes naturally and scrolls with the dialog), so the box
    // only needs room for rows: the reserve covers title, actions,
    // insets, and dialog padding, scaled by the ambient text scaler so
    // large accessibility text does not push chrome past the reserve;
    // the floor keeps one row visible on very short landscape phones.
    // The ListView below stays bounded by this box, so it never hits
    // an unbounded-height viewport exception.
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final listHeight =
        (MediaQuery.sizeOf(context).height - 216.0 * textScale)
            .clamp(80.0, 520.0)
            .toDouble();
    final unmatched = widget.preparation.unmatchedRoots;
    return AlertDialog(
      title: const Text('Map Library Folders'),
      // Scrollable as a last resort: on very short screens the content
      // can exceed the available height; scrolling the dialog then beats
      // a layout overflow. On normal screens nothing scrolls (content
      // fits), so the lazy list keeps its own viewport.
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Some folders have moved since this backup was created. '
            'Choose the current library folder for each saved folder, or '
            'skip it.',
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: 560,
            height: listHeight,
            child: ListView.builder(
                itemCount: unmatched.length,
                itemBuilder: (context, index) {
                  final savedRoot = unmatched[index];
                  return _SidecarRootMappingRow(
                    key: ValueKey<String>(
                      'sidecar-root-mapping-row-${savedRoot.originalPath}',
                    ),
                    fieldKey: ValueKey<String>(
                      'sidecar-root-mapping-${savedRoot.originalPath}',
                    ),
                    savedName: savedRoot.name,
                    savedPath: savedRoot.originalPath,
                    titleStyle: titleStyle,
                    pathStyle: pathStyle,
                    fieldValue:
                        _selectedRootIds[savedRoot.originalPath] ?? _skipValue,
                    items: _itemsFor(savedRoot.originalPath),
                    onChanged: (value) {
                      setState(() {
                        _selectedRootIds[savedRoot.originalPath] =
                            value == _skipValue ? null : value;
                        _syncReservations();
                      });
                    },
                  );
                },
              ),
            ),
          ],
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
  /// instantiated row (not just an edited row) reflects the latest
  /// centralized reservations on the next build. The row's own selection is
  /// always retained.
  ///
  /// Reads the centralized [_reservedRootIds] (derived once per selection or
  /// preparation change, O(A + U)); per-row filtering over the dialog-local
  /// snapshot stays O(C) per instantiated row instead of O(U * C) for all
  /// rows on every build.
  List<DropdownMenuItem<String>> _itemsFor(String savedPath) {
    final ownSelected = _selectedRootIds[savedPath];
    return <DropdownMenuItem<String>>[
      _skipItem,
      for (final currentRoot in _currentRootsSnapshot)
        if (currentRoot.id == ownSelected ||
            !_reservedRootIds.contains(currentRoot.id))
          _cachedRootItems[currentRoot.id]!,
    ];
  }
}

/// Stateless view over dialog-lifetime state for one lazily built row.
///
/// Holds no selection or reservation state of its own: [fieldValue], [items],
/// and [onChanged] are all driven by [_SidecarRootMappingDialogState], so
/// updating one instantiated row refreshes reservations across every other
/// instantiated row on the next dialog build.
class _SidecarRootMappingRow extends StatelessWidget {
  const _SidecarRootMappingRow({
    super.key,
    required this.fieldKey,
    required this.savedName,
    required this.savedPath,
    required this.titleStyle,
    required this.pathStyle,
    required this.fieldValue,
    required this.items,
    required this.onChanged,
  });

  final Key fieldKey;
  final String savedName;
  final String savedPath;
  final TextStyle? titleStyle;
  final TextStyle? pathStyle;
  final String fieldValue;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(savedName, style: titleStyle),
          const SizedBox(height: 2),
          Text(savedPath, style: pathStyle),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: fieldKey,
            // FormField reads initialValue only at initState (and reset),
            // so each instantiated row keeps its own display state.
            // Selections stay consistent because a row's id changes only
            // through that row's own onChanged (the field already shows
            // the picked value); cross-preparation resets go through
            // didUpdateWidget reconciliation (unreachable in the
            // single-preparation showDialog flow). (The deprecated
            // `value` alias maps to initialValue; pass initialValue
            // directly.)
            initialValue: fieldValue,
            isExpanded: true,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Current library folder',
            ),
            items: items,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
