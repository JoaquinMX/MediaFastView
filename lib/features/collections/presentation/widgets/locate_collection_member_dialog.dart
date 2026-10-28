import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';

/// Lets a user reconnect an unavailable member to one indexed profile file.
class LocateCollectionMemberDialog extends StatefulWidget {
  const LocateCollectionMemberDialog({
    super.key,
    required this.profileId,
    required this.catalog,
  });

  final String profileId;
  final LibraryMediaCatalog catalog;

  @override
  State<LocateCollectionMemberDialog> createState() =>
      _LocateCollectionMemberDialogState();
}

class _LocateCollectionMemberDialogState
    extends State<LocateCollectionMemberDialog> {
  static const int _pageSize = 128;

  final TextEditingController _searchController = TextEditingController();
  final List<LibraryCatalogAsset> _assets = <LibraryCatalogAsset>[];
  final List<LibraryCatalogCursor?> _pageStarts = <LibraryCatalogCursor?>[null];
  LibraryCatalogCursor? _nextCursor;
  int _pageIndex = 0;
  int? _catalogGeneration;
  bool _hasMore = true;
  bool _loading = false;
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
    final query = _searchController.text.trim().toLowerCase();
    final visible = _assets
        .where(
          (asset) =>
              query.isEmpty ||
              asset.name.toLowerCase().contains(query) ||
              asset.path.toLowerCase().contains(query),
        )
        .toList(growable: false);
    return AlertDialog(
      title: const Text('Locate file'),
      content: SizedBox(
        width: (size.width - 48).clamp(280.0, 720.0).toDouble(),
        height: (size.height - 180).clamp(300.0, 620.0).toDouble(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Choose a currently indexed file visible in this profile. '
              'No external path will be saved.',
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Filter loaded files',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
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
                      onPressed: _loading ? null : _reload,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        _loading
                            ? 'Loading profile files…'
                            : _assets.isEmpty && !_hasMore && _pageIndex == 0
                            ? 'No indexed files are visible in this profile.'
                            : _assets.isEmpty
                            ? 'No files on this page. Try another page.'
                            : 'No loaded files match this filter.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final asset = visible[index];
                        return ListTile(
                          key: ValueKey<String>('locate-${asset.mediaId}'),
                          title: Text(
                            asset.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            asset.path,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.link),
                          onTap: () => Navigator.of(context).pop(asset),
                        );
                      },
                    ),
            ),
            Row(
              children: <Widget>[
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _pageIndex > 0 && !_loading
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
                  onPressed: _hasMore && _nextCursor != null && !_loading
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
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
          if (seen.add(p.normalize(asset.path))) {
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
        setState(() => _error = 'Could not load indexed files: $error');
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
}
