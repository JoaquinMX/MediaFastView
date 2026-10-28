import 'package:flutter/material.dart';

import 'package:media_fast_view/features/collections/application/collection_selection.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';

typedef ManualCollectionSave =
    Future<CollectionEntity> Function({
      required CollectionSelectionSnapshot snapshot,
      String? collectionId,
      String? name,
    });

/// Reviews a frozen selection before an atomic manual collection save.
class SaveToCollectionDialog extends StatefulWidget {
  const SaveToCollectionDialog({
    super.key,
    required this.profileId,
    required this.snapshot,
    required this.repository,
    required this.save,
    required this.profileIsCurrent,
  });

  final String profileId;
  final CollectionSelectionSnapshot snapshot;
  final CollectionsRepository repository;
  final ManualCollectionSave save;
  final bool Function() profileIsCurrent;

  @override
  State<SaveToCollectionDialog> createState() => _SaveToCollectionDialogState();
}

class _SaveToCollectionDialogState extends State<SaveToCollectionDialog> {
  final TextEditingController _name = TextEditingController();
  final List<String?> _previousCursors = <String?>[];
  CollectionSummaryPage? _page;
  String? _cursor;
  String? _selectedId;
  bool _createNew = true;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final page = await widget.repository.pageCollections(
        profileId: widget.profileId,
        kind: CollectionKind.manual,
        afterCollectionId: _cursor,
        limit: 30,
      );
      if (mounted) {
        setState(() {
          _page = page;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load collections: $error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (widget.snapshot.assetCount == 0) {
      setState(() => _error = 'There are no indexed files to save.');
      return;
    }
    if (_saving || !widget.profileIsCurrent()) {
      setState(
        () => _error = 'The active profile changed. Open this selection again.',
      );
      return;
    }
    if ((_createNew && _name.text.trim().isEmpty) ||
        (!_createNew && _selectedId == null)) {
      setState(
        () => _error = _createNew
            ? 'Enter a collection name.'
            : 'Choose a manual collection.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final collection = await widget.save(
        snapshot: widget.snapshot,
        collectionId: _createNew ? null : _selectedId,
        name: _createNew ? _name.text.trim() : null,
      );
      if (mounted) {
        Navigator.of(context).pop(collection);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save collection: $error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('Save to collection'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '${snapshot.assetCount} unique library files${snapshot.displayedResults ? ' · displayed results' : ''}',
                ),
                if (snapshot.resultLimit case final limit?)
                  Text('Current search result limit: $limit'),
                if (snapshot.excludedCount > 0)
                  Text(
                    '${snapshot.excludedCount} unindexed or unsupported files excluded.',
                  ),
                if (snapshot.provenance.contains('Saved from partial results'))
                  const Text('Saved from partial results'),
                const SizedBox(height: 12),
                for (final asset in snapshot.previewAssets)
                  Text(
                    asset.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('Create new'),
                      selected: _createNew,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _createNew = true),
                    ),
                    ChoiceChip(
                      label: const Text('Choose existing'),
                      selected: !_createNew,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _createNew = false),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_createNew)
                  TextField(
                    controller: _name,
                    autofocus: true,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: 'Collection name',
                    ),
                    onSubmitted: (_) => _save(),
                  ),
                if (!_createNew) ...<Widget>[
                  if (_loading) const LinearProgressIndicator(),
                  SizedBox(
                    height: 160,
                    child: ListView.builder(
                      itemCount: _page?.collections.length ?? 0,
                      itemBuilder: (context, index) {
                        final summary = _page!.collections[index];
                        return ListTile(
                          selected: _selectedId == summary.collection.id,
                          title: Text(
                            summary.collection.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text('${summary.memberCount} files'),
                          trailing: _selectedId == summary.collection.id
                              ? const Icon(Icons.check)
                              : null,
                          onTap: _saving
                              ? null
                              : () => setState(
                                  () => _selectedId = summary.collection.id,
                                ),
                        );
                      },
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Previous collections',
                        icon: const Icon(Icons.chevron_left),
                        onPressed: _previousCursors.isEmpty || _loading
                            ? null
                            : () {
                                setState(() {
                                  _cursor = _previousCursors.removeLast();
                                  _loading = true;
                                });
                                _load();
                              },
                      ),
                      IconButton(
                        tooltip: 'Next collections',
                        icon: const Icon(Icons.chevron_right),
                        onPressed: _page?.hasMore != true || _loading
                            ? null
                            : () {
                                setState(() {
                                  _previousCursors.add(_cursor);
                                  _cursor = _page!.nextCursor;
                                  _loading = true;
                                });
                                _load();
                              },
                      ),
                    ],
                  ),
                ],
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _saving || snapshot.assetCount == 0 ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}
