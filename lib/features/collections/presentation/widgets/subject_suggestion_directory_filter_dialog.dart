import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:media_fast_view/features/collections/domain/analysis/subject_directory_filter.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

/// Selects one or more profile-visible folders for suggestion browsing.
class SubjectSuggestionDirectoryFilterDialog extends ConsumerStatefulWidget {
  const SubjectSuggestionDirectoryFilterDialog({
    super.key,
    required this.profileId,
    required this.initialPaths,
  });

  final String profileId;
  final List<String> initialPaths;

  static Future<List<String>?> show(
    BuildContext context, {
    required String profileId,
    required List<String> initialPaths,
  }) {
    return showDialog<List<String>>(
      context: context,
      builder: (_) => SubjectSuggestionDirectoryFilterDialog(
        profileId: profileId,
        initialPaths: initialPaths,
      ),
    );
  }

  @override
  ConsumerState<SubjectSuggestionDirectoryFilterDialog> createState() =>
      _SubjectSuggestionDirectoryFilterDialogState();
}

class _SubjectSuggestionDirectoryFilterDialogState
    extends ConsumerState<SubjectSuggestionDirectoryFilterDialog> {
  late Set<String> _selectedPaths = <String>{
    ...canonicalSubjectDirectoryPaths(widget.initialPaths),
  };
  DirectoryEntity? _activeRoot;
  String? _currentPath;

  @override
  Widget build(BuildContext context) {
    final activeProfileId = ref.watch(activeProfileIdProvider);
    final rootsAsync = ref.watch(trackedDirectoriesProvider);
    final mediaSize = MediaQuery.sizeOf(context);
    final contentWidth = (mediaSize.width - 48).clamp(220.0, 460.0).toDouble();
    final contentHeight = (mediaSize.height * 0.62)
        .clamp(260.0, 420.0)
        .toDouble();

    if (activeProfileId != widget.profileId) {
      return AlertDialog(
        title: const Text('Folder filter'),
        content: const Text(
          'The active profile changed. Close this picker and choose folders '
          'from the current profile.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    }

    return AlertDialog(
      title: const Text('Filter suggestions by folder'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      content: SizedBox(
        width: contentWidth,
        height: contentHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Matches from any selected folder, including its subfolders.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            _buildBreadcrumb(),
            const Divider(height: 1),
            Expanded(
              child: _currentPath == null
                  ? _buildRootList(rootsAsync)
                  : _buildSubdirectoryList(),
            ),
            const Divider(height: 1),
            _buildSelectedSummary(context),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('subject-directory-filter-clear-selection'),
          onPressed: _selectedPaths.isEmpty
              ? null
              : () => setState(_selectedPaths.clear),
          child: const Text('Clear'),
        ),
        FilledButton(
          key: const Key('subject-directory-filter-apply'),
          onPressed: () => Navigator.of(
            context,
          ).pop(canonicalSubjectDirectoryPaths(_selectedPaths)),
          child: const Text('Apply'),
        ),
      ],
    );
  }

  Widget _buildBreadcrumb() {
    final root = _activeRoot;
    final currentPath = _currentPath;
    if (root == null || currentPath == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('Library folders'),
      );
    }

    final relative = p.relative(currentPath, from: root.path);
    final segments = relative == '.' ? <String>[] : p.split(relative);
    return Row(
      children: <Widget>[
        IconButton(
          tooltip:
              'Back to ${segments.isEmpty ? 'library folders' : 'parent folder'}',
          onPressed: _goUp,
          icon: const Icon(Icons.arrow_back),
        ),
        Expanded(
          child: Text(
            <String>[root.name, ...segments].join(' / '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }

  Widget _buildRootList(AsyncValue<List<DirectoryEntity>> rootsAsync) {
    return rootsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Could not load library folders.'),
            TextButton(
              onPressed: () => ref.invalidate(trackedDirectoriesProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (roots) {
        if (roots.isEmpty) {
          return const Center(
            child: Text('No folders are available in this profile.'),
          );
        }
        return ListView.builder(
          key: const Key('subject-directory-filter-root-list'),
          itemCount: roots.length,
          itemBuilder: (context, index) {
            final root = roots[index];
            return _folderTile(
              path: root.path,
              name: root.name,
              onOpen: () => setState(() {
                _activeRoot = root;
                _currentPath = root.path;
              }),
            );
          },
        );
      },
    );
  }

  Widget _buildSubdirectoryList() {
    final root = _activeRoot!;
    final currentPath = _currentPath!;
    final query = SubdirectoryQuery(
      path: currentPath,
      bookmarkData: root.bookmarkData,
    );
    final childrenAsync = ref.watch(subdirectoriesProvider(query));

    return childrenAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Could not read this folder.'),
            TextButton(
              onPressed: () => ref.invalidate(subdirectoriesProvider(query)),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (children) {
        if (children.isEmpty) {
          return const Center(child: Text('No subfolders here.'));
        }
        return ListView.builder(
          key: ValueKey<String>(
            'subject-directory-filter-children-$currentPath',
          ),
          itemCount: children.length,
          itemBuilder: (context, index) {
            final child = children[index];
            return _folderTile(
              path: child,
              name: p.basename(child),
              onOpen: () => setState(() => _currentPath = child),
            );
          },
        );
      },
    );
  }

  Widget _folderTile({
    required String path,
    required String name,
    required VoidCallback onOpen,
  }) {
    final selected = _selectedPaths.contains(path);
    final coveredByParent = _selectedPaths.any(
      (selectedPath) =>
          selectedPath != path &&
          isPathInSubjectDirectoryFilter(path, <String>[selectedPath]),
    );
    return Tooltip(
      message: path,
      child: ListTile(
        key: ValueKey<String>('subject-directory-filter-folder-$path'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Checkbox(
          value: selected || coveredByParent,
          onChanged: coveredByParent
              ? null
              : (value) => _togglePath(path, value ?? false),
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: coveredByParent
            ? const Text('Included by selected parent folder')
            : null,
        trailing: IconButton(
          tooltip: 'Browse subfolders of $name',
          onPressed: onOpen,
          icon: const Icon(Icons.chevron_right),
        ),
        onTap: coveredByParent ? onOpen : () => _togglePath(path, !selected),
      ),
    );
  }

  Widget _buildSelectedSummary(BuildContext context) {
    final paths = canonicalSubjectDirectoryPaths(_selectedPaths);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: paths.isEmpty
          ? const Text('No folder filter selected.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${paths.length} folder${paths.length == 1 ? '' : 's'} selected',
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: paths.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final path = paths[index];
                      return InputChip(
                        key: ValueKey<String>(
                          'subject-directory-filter-selected-$path',
                        ),
                        label: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 180),
                          child: Text(
                            path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        onDeleted: () => setState(() {
                          _selectedPaths.remove(path);
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  void _goUp() {
    final root = _activeRoot;
    final current = _currentPath;
    if (root == null || current == null) {
      return;
    }
    if (current == root.path) {
      setState(() {
        _activeRoot = null;
        _currentPath = null;
      });
      return;
    }
    final parent = p.dirname(current);
    setState(() => _currentPath = parent);
  }

  void _togglePath(String path, bool selected) {
    setState(() {
      if (selected) {
        _selectedPaths.add(path);
      } else {
        _selectedPaths.remove(path);
      }
      _selectedPaths = <String>{
        ...canonicalSubjectDirectoryPaths(_selectedPaths),
      };
    });
  }
}
