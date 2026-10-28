import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'package:media_fast_view/features/collections/application/collection_selection.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';

/// Selects indexed media in bounded catalog pages for an existing collection.
class AddCollectionMembersDialog extends StatefulWidget {
  const AddCollectionMembersDialog({
    super.key,
    required this.profileId,
    required this.collectionId,
    required this.repository,
    required this.catalog,
  });

  final String profileId;
  final String collectionId;
  final CollectionsRepository repository;
  final LibraryMediaCatalog catalog;

  @override
  State<AddCollectionMembersDialog> createState() =>
      _AddCollectionMembersDialogState();
}

class _AddCollectionMembersDialogState
    extends State<AddCollectionMembersDialog> {
  static const int _pageSize = 128;

  final TextEditingController _searchController = TextEditingController();
  final CollectionMemberSelection _selected = CollectionMemberSelection();
  final List<LibraryCatalogAsset> _assets = <LibraryCatalogAsset>[];
  final List<LibraryCatalogCursor?> _pageStarts = <LibraryCatalogCursor?>[null];
  LibraryCatalogCursor? _nextCursor;
  int _pageIndex = 0;
  int? _catalogGeneration;
  bool _hasMore = true;
  bool _loading = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPage(after: null, pageIndex: 0);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return AlertDialog(
      title: const Text('Add library files'),
      content: SizedBox(
        width: (size.width - 48).clamp(280.0, 720.0).toDouble(),
        height: (size.height - 180).clamp(300.0, 620.0).toDouble(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'Filter loaded files',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: 'Clear filter',
                  onPressed: _searchController.clear,
                  icon: const Icon(Icons.clear),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Text('${_selected.length} selected'),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Reload library files',
                      onPressed: _loading || _saving ? null : _reload,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Expanded(child: _buildAssets()),
            Row(
              children: <Widget>[
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _pageIndex > 0 && !_loading && !_saving
                      ? _loadPreviousPage
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    _loading ? 'Loading…' : 'Page ${_pageIndex + 1}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Next page',
                  onPressed:
                      _hasMore && _nextCursor != null && !_loading && !_saving
                      ? _loadNextPage
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving || _selected.isEmpty ? null : _save,
          child: _saving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Add selected'),
        ),
      ],
    );
  }

  Widget _buildAssets() {
    final query = _searchController.text.trim().toLowerCase();
    final visible = _assets
        .where(
          (asset) =>
              query.isEmpty ||
              asset.name.toLowerCase().contains(query) ||
              asset.path.toLowerCase().contains(query),
        )
        .toList(growable: false);
    if (visible.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (visible.isEmpty && _assets.isEmpty && !_hasMore && _pageIndex == 0) {
      return const Center(
        child: Text('No indexed images or videos are visible in this profile.'),
      );
    }
    if (visible.isEmpty && _assets.isEmpty) {
      return const Center(
        child: Text('No files on this page. Try another page.'),
      );
    }
    if (visible.isEmpty) {
      return const Center(child: Text('No loaded files match this filter.'));
    }
    return ListView.builder(
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final asset = visible[index];
        final key = _pathKey(asset.path);
        final selected = _selected.containsPath(key);
        final media = _toMedia(asset);
        return CheckboxListTile(
          key: ValueKey<String>('add-asset-$key'),
          value: selected,
          onChanged: _saving ? null : (_) => _toggle(key, asset),
          controlAffinity: ListTileControlAffinity.leading,
          secondary: SizedBox(
            width: 52,
            height: 52,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: MediaThumbnail(
                media: media,
                placeholderBuilder: (_) => const _MediaPlaceholder(),
                errorBuilder: (_) => const _MediaPlaceholder(),
              ),
            ),
          ),
          title: Text(asset.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            asset.path,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      },
    );
  }

  void _toggle(String key, LibraryCatalogAsset asset) {
    setState(() => _selected.toggle(asset));
  }

  Future<void> _loadNextPage() async {
    final after = _pageIndex + 1 < _pageStarts.length
        ? _pageStarts[_pageIndex + 1]
        : _nextCursor;
    if (_loading || !_hasMore || after == null) {
      return;
    }
    await _loadPage(after: after, pageIndex: _pageIndex + 1);
  }

  Future<void> _loadPreviousPage() async {
    if (_loading || _pageIndex == 0) {
      return;
    }
    final previousPageIndex = _pageIndex - 1;
    await _loadPage(
      after: _pageStarts[previousPageIndex],
      pageIndex: previousPageIndex,
    );
  }

  Future<void> _loadPage({
    required LibraryCatalogCursor? after,
    required int pageIndex,
  }) async {
    if (_loading) {
      return;
    }
    final expectedGeneration = _catalogGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.catalog.pageVisibleMedia(
        profileId: widget.profileId,
        after: after,
        limit: _pageSize,
      );
      if (!mounted) {
        return;
      }
      if (widget.catalog.generation != page.generation ||
          (expectedGeneration != null &&
              expectedGeneration != page.generation)) {
        _resetAfterCatalogChange();
        return;
      }
      setState(() {
        _assets.clear();
        final seen = <String>{};
        for (final asset in page.assets) {
          final key = _pathKey(asset.path);
          if (seen.add(key)) {
            _assets.add(asset);
          }
        }
        _pageIndex = pageIndex;
        if (pageIndex >= _pageStarts.length) {
          _pageStarts.add(after);
        }
        _nextCursor = page.nextCursor;
        _catalogGeneration ??= page.generation;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not load library files: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _resetAfterCatalogChange() {
    setState(() {
      _assets.clear();
      _selected.clear();
      _pageStarts
        ..clear()
        ..add(null);
      _pageIndex = 0;
      _nextCursor = null;
      _catalogGeneration = null;
      _hasMore = false;
      _error = 'The library changed. Reload the list before continuing.';
    });
  }

  Future<void> _reload() async {
    setState(() {
      _assets.clear();
      _selected.clear();
      _pageStarts
        ..clear()
        ..add(null);
      _pageIndex = 0;
      _nextCursor = null;
      _catalogGeneration = null;
      _hasMore = true;
      _error = null;
    });
    await _loadPage(after: null, pageIndex: 0);
  }

  Future<void> _save() async {
    // Freeze only the small identity tuple before any asynchronous catalog or
    // repository work. Current metadata is reloaded in bounded pages below.
    final selected = _selected.freeze();
    final catalogGeneration = _catalogGeneration;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (catalogGeneration == null ||
          widget.catalog.generation != catalogGeneration) {
        throw const _StaleCollectionCatalogException(
          'The library changed. Reload the list before adding files.',
        );
      }
      _ensureSnapshotCurrent(catalogGeneration);
      await widget.repository.addExplicitMemberPages(
        profileId: widget.profileId,
        collectionId: widget.collectionId,
        pages: selected.currentAssetPages(
          catalog: widget.catalog,
          profileId: widget.profileId,
          isSnapshotCurrent: () =>
              mounted && widget.catalog.generation == catalogGeneration,
        ),
        expectedAssetCount: selected.length,
        provenance: 'collection-detail-add',
        isSnapshotCurrent: () =>
            mounted && widget.catalog.generation == catalogGeneration,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is _StaleCollectionCatalogException
              ? error.message
              : 'Could not add these files: $error',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _ensureSnapshotCurrent(int expectedGeneration) {
    if (!mounted || widget.catalog.generation != expectedGeneration) {
      throw const _StaleCollectionCatalogException(
        'The library changed. Reload the list before adding files.',
      );
    }
  }

  MediaEntity _toMedia(LibraryCatalogAsset asset) => MediaEntity(
    id: asset.mediaId,
    path: asset.path,
    name: asset.name,
    type: asset.type,
    size: asset.size,
    lastModified: asset.lastModified,
    tagIds: asset.tagIds,
    directoryId: asset.directoryId,
    bookmarkData: asset.bookmarkData,
  );

  String _pathKey(String path) => p.normalize(path);
}

final class _StaleCollectionCatalogException implements Exception {
  const _StaleCollectionCatalogException(this.message);

  final String message;
}

class _MediaPlaceholder extends StatelessWidget {
  const _MediaPlaceholder();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: const Center(child: Icon(Icons.image_outlined)),
  );
}
