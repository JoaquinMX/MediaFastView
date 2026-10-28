import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:media_fast_view/features/collections/application/collection_media_viewer_source.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_types.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/add_collection_members_dialog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_member_tile.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/collection_name_dialog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/locate_collection_member_dialog.dart';
import 'package:media_fast_view/features/collections/presentation/widgets/subject_collection_review_panel.dart';
import 'package:media_fast_view/features/full_screen/presentation/screens/full_screen_viewer_screen.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';

/// Paged member browser and organization controls for one collection.
class CollectionDetailScreen extends ConsumerStatefulWidget {
  const CollectionDetailScreen({
    super.key,
    required this.collectionId,
    this.initialNeedsReview = false,
  });

  final String collectionId;
  final bool initialNeedsReview;

  @override
  ConsumerState<CollectionDetailScreen> createState() =>
      _CollectionDetailScreenState();
}

class _CollectionDetailScreenState
    extends ConsumerState<CollectionDetailScreen> {
  static const int _pageSize = 100;

  CollectionEntity? _collection;
  final List<CollectionMember> _members = <CollectionMember>[];
  final Map<String, String> _selectedRevisions = <String, String>{};
  final List<String?> _pageStarts = <String?>[null];
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _selectionMode = false;
  late bool _showSubjectReview;
  String? _error;
  int _requestGeneration = 0;
  int _totalCount = 0;
  int _availableCount = 0;

  @override
  void initState() {
    super.initState();
    _showSubjectReview = widget.initialNeedsReview;
    Future<void>.microtask(_reload);
  }

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    ref.listen<String>(activeProfileIdProvider, (previous, next) {
      if (previous != next) {
        _reload();
      }
    });
    ref.listen<int>(collectionsRevisionProvider, (previous, next) {
      if (previous != next) {
        _reload();
      }
    });

    final collection = _collection;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          collection?.name ?? 'Collection',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: collection == null
            ? const <Widget>[]
            : _buildActions(collection),
      ),
      body: _buildBody(context, profileId, collection),
    );
  }

  List<Widget> _buildActions(CollectionEntity collection) {
    final isPerson = collection.kind == CollectionKind.person;
    if (_selectionMode) {
      return <Widget>[
        IconButton(
          tooltip: 'Cancel selection',
          onPressed: () => setState(() {
            _selectionMode = false;
            _selectedRevisions.clear();
          }),
          icon: const Icon(Icons.close),
        ),
        IconButton(
          tooltip: 'Remove selected from collection',
          onPressed: _selectedRevisions.isEmpty ? null : _removeSelected,
          icon: const Icon(Icons.remove_circle_outline),
        ),
      ];
    }
    return <Widget>[
      if (!isPerson && _members.isNotEmpty)
        IconButton(
          tooltip: 'Select members',
          onPressed: () => setState(() => _selectionMode = true),
          icon: const Icon(Icons.checklist),
        ),
      if (!isPerson)
        IconButton(
          tooltip: 'Add library files',
          onPressed: _addMembers,
          icon: const Icon(Icons.add_photo_alternate_outlined),
        ),
      PopupMenuButton<String>(
        tooltip: 'Collection options',
        onSelected: (value) => switch (value) {
          'rename' when !isPerson => _renameCollection(),
          'delete' => _deleteCollection(),
          _ => null,
        },
        itemBuilder: (context) => <PopupMenuEntry<String>>[
          if (!isPerson)
            const PopupMenuItem<String>(
              value: 'rename',
              child: Text('Rename collection'),
            ),
          const PopupMenuItem<String>(
            value: 'delete',
            child: Text('Delete collection'),
          ),
        ],
        icon: const Icon(Icons.more_vert),
      ),
    ];
  }

  Widget _buildBody(
    BuildContext context,
    String profileId,
    CollectionEntity? collection,
  ) {
    if (_loading && collection == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error case final error?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (collection == null) {
      return const Center(
        child: Text('This collection is unavailable in the active profile.'),
      );
    }
    return Column(
      children: <Widget>[
        if (collection.kind == CollectionKind.subject)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SegmentedButton<bool>(
              segments: const <ButtonSegment<bool>>[
                ButtonSegment<bool>(
                  value: false,
                  label: Text('Confirmed'),
                  icon: Icon(Icons.photo_library_outlined),
                ),
                ButtonSegment<bool>(
                  value: true,
                  label: Text('Needs review'),
                  icon: Icon(Icons.fact_check_outlined),
                ),
              ],
              selected: <bool>{_showSubjectReview},
              onSelectionChanged: (selection) =>
                  setState(() => _showSubjectReview = selection.single),
            ),
          ),
        if (collection.kind == CollectionKind.subject && _showSubjectReview)
          Expanded(
            child: SubjectCollectionReviewPanel(
              profileId: profileId,
              collection: collection,
            ),
          )
        else ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '$_totalCount members · $_availableCount available',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    if (collection.coverAssetId != null)
                      const Tooltip(
                        message: 'A collection cover is selected',
                        child: Icon(Icons.image_outlined),
                      ),
                  ],
                ),
                if (_pageStarts.length > 1 || _hasMore)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: <Widget>[
                        TextButton.icon(
                          key: const Key('collection-previous-page'),
                          onPressed: _pageStarts.length > 1 && !_loadingMore
                              ? _loadPreviousPage
                              : null,
                          icon: const Icon(Icons.chevron_left),
                          label: const Text('Previous'),
                        ),
                        Text('Page ${_pageStarts.length}'),
                        TextButton.icon(
                          key: const Key('collection-next-page'),
                          onPressed: _hasMore && !_loadingMore
                              ? _loadNextPage
                              : null,
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Next'),
                        ),
                      ],
                    ),
                  ),
                if (_loadingMore) const LinearProgressIndicator(minHeight: 2),
              ],
            ),
          ),
          Expanded(child: _buildMembers(context, profileId, collection)),
        ],
      ],
    );
  }

  Widget _buildMembers(
    BuildContext context,
    String profileId,
    CollectionEntity collection,
  ) {
    if (_members.isEmpty && !_loadingMore && !_hasMore) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.photo_library_outlined, size: 48),
              const SizedBox(height: 12),
              Text(
                collection.kind == CollectionKind.person
                    ? 'No confirmed photos in this person collection.'
                    : 'This collection is empty.',
                textAlign: TextAlign.center,
              ),
              if (collection.kind != CollectionKind.person) ...<Widget>[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _addMembers,
                  icon: const Icon(Icons.add),
                  label: const Text('Add library files'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return CustomScrollView(
      key: ValueKey<String>('collection-members-page-${_pageStarts.length}'),
      slivers: <Widget>[
        if (_members.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
            sliver: SliverGrid.builder(
              itemCount: _members.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 360,
                mainAxisExtent: 245,
                crossAxisSpacing: 9,
                mainAxisSpacing: 9,
              ),
              itemBuilder: (context, index) {
                final member = _members[index];
                final isSelected = _selectedRevisions.containsKey(
                  member.asset.assetId,
                );
                return CollectionMemberTile(
                  key: ValueKey<String>('member-${member.asset.assetId}'),
                  profileId: profileId,
                  member: member,
                  coverSelected:
                      collection.coverAssetId == member.asset.assetId,
                  selectionMode: _selectionMode,
                  selected: isSelected,
                  allowOrganizationChanges:
                      collection.kind != CollectionKind.person,
                  onTap: _selectionMode
                      ? () => _toggleSelected(member)
                      : () => _openViewer(profileId, collection, member),
                  onLongPress: collection.kind == CollectionKind.person
                      ? null
                      : () => _enterSelection(member),
                  onSetCover: () => _setCover(member),
                  onRemove: () => _removeOne(member),
                  onLocate: () => _locateMember(member),
                );
              },
            ),
          ),
        if (_loading && _members.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }

  Future<void> _reload() async {
    final generation = ++_requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _members.clear();
      _pageStarts
        ..clear()
        ..add(null);
      _cursor = null;
      _hasMore = false;
      _totalCount = 0;
      _availableCount = 0;
      _selectedRevisions.clear();
      _selectionMode = false;
    });
    try {
      final repository = ref.read(collectionsRepositoryProvider);
      final collection = await repository.getCollection(
        profileId: profileId,
        collectionId: widget.collectionId,
      );
      if (!mounted || generation != _requestGeneration) {
        return;
      }
      if (collection == null) {
        setState(() {
          _collection = null;
          _loading = false;
        });
        return;
      }
      final page = await repository.getMembers(
        profileId: profileId,
        collectionId: widget.collectionId,
        limit: _pageSize,
      );
      if (!mounted || generation != _requestGeneration) {
        return;
      }
      setState(() {
        _collection = collection;
        _members.addAll(page.members);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _totalCount = page.totalCount;
        _availableCount = page.availableCount;
      });
    } catch (error) {
      if (mounted && generation == _requestGeneration) {
        setState(() => _error = 'Could not load collection: $error');
      }
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadNextPage() async {
    final cursor = _cursor;
    if (_loadingMore || !_hasMore || cursor == null) {
      return;
    }
    final nextPageStarts = <String?>[..._pageStarts, cursor];
    await _loadMemberPage(afterAssetId: cursor, pageStarts: nextPageStarts);
  }

  Future<void> _loadPreviousPage() async {
    if (_loadingMore || _pageStarts.length <= 1) {
      return;
    }
    final previousPageStarts = List<String?>.of(_pageStarts)..removeLast();
    await _loadMemberPage(
      afterAssetId: previousPageStarts.last,
      pageStarts: previousPageStarts,
    );
  }

  Future<void> _loadMemberPage({
    required String? afterAssetId,
    required List<String?> pageStarts,
  }) async {
    final generation = ++_requestGeneration;
    final profileId = ref.read(activeProfileIdProvider);
    setState(() => _loadingMore = true);
    try {
      final page = await ref
          .read(collectionsRepositoryProvider)
          .getMembers(
            profileId: profileId,
            collectionId: widget.collectionId,
            afterAssetId: afterAssetId,
            limit: _pageSize,
          );
      if (!mounted || generation != _requestGeneration) {
        return;
      }
      setState(() {
        _members
          ..clear()
          ..addAll(page.members);
        _pageStarts
          ..clear()
          ..addAll(pageStarts);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _totalCount = page.totalCount;
        _availableCount = page.availableCount;
        _selectedRevisions.clear();
        _selectionMode = false;
      });
    } catch (error) {
      if (mounted && generation == _requestGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load more members: $error')),
        );
      }
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _enterSelection(CollectionMember member) => setState(() {
    _selectionMode = true;
    _selectedRevisions[member.asset.assetId] = member.asset.revision;
  });

  void _toggleSelected(CollectionMember member) => setState(() {
    final assetId = member.asset.assetId;
    if (_selectedRevisions.containsKey(assetId)) {
      _selectedRevisions.remove(assetId);
    } else {
      _selectedRevisions[assetId] = member.asset.revision;
    }
    if (_selectedRevisions.isEmpty) {
      _selectionMode = false;
    }
  });

  Future<void> _removeOne(CollectionMember member) async {
    final remove = await _confirm(
      title: 'Remove from collection?',
      message:
          '“${member.asset.name}” will be removed from this collection. The original file will not be moved or deleted.',
      action: 'Remove',
    );
    if (!remove || !mounted) {
      return;
    }
    await _removeMembers(<String, String>{
      member.asset.assetId: member.asset.revision,
    });
  }

  Future<void> _removeSelected() async {
    final count = _selectedRevisions.length;
    final remove = await _confirm(
      title: 'Remove selected members?',
      message:
          '$count files will be removed from this collection. Their original files will remain untouched.',
      action: 'Remove $count',
    );
    if (!remove || !mounted) {
      return;
    }
    await _removeMembers(Map<String, String>.of(_selectedRevisions));
  }

  Future<void> _removeMembers(Map<String, String> revisionsByAssetId) async {
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .removeMembers(
            profileId: ref.read(activeProfileIdProvider),
            collectionId: widget.collectionId,
            revisionsByAssetId: revisionsByAssetId,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Removed ${revisionsByAssetId.length} members.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove members: $error')),
        );
      }
    }
  }

  Future<void> _setCover(CollectionMember member) async {
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .setCoverAsset(
            profileId: ref.read(activeProfileIdProvider),
            collectionId: widget.collectionId,
            assetId: member.asset.assetId,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not set collection cover: $error')),
        );
      }
    }
  }

  Future<void> _locateMember(CollectionMember member) async {
    if (member.asset.availability == CollectionAssetAvailability.available) {
      return;
    }
    final profileId = ref.read(activeProfileIdProvider);
    final requestGeneration = _requestGeneration;
    final catalog = ref.read(libraryMediaCatalogProvider);
    final selected = await showDialog<LibraryCatalogAsset>(
      context: context,
      builder: (_) =>
          LocateCollectionMemberDialog(profileId: profileId, catalog: catalog),
    );
    if (selected == null || !mounted) {
      return;
    }
    try {
      if (!_isLocateRequestCurrent(profileId, requestGeneration)) {
        throw const _StaleLocateSelectionException(
          'The active profile changed. Reopen Locate and choose a current file.',
        );
      }
      final catalogGeneration = catalog.generation;
      final currentAssets = await catalog.resolveMediaIds(
        profileId: profileId,
        mediaIds: <String>[selected.mediaId],
      );
      if (!_isLocateRequestCurrent(profileId, requestGeneration) ||
          catalog.generation != catalogGeneration) {
        throw const _StaleLocateSelectionException(
          'The profile or library changed. Reopen Locate and choose a current file.',
        );
      }
      final current = currentAssets[selected.mediaId];
      if (current == null ||
          current.mediaId != selected.mediaId ||
          p.normalize(current.path) != p.normalize(selected.path) ||
          current.revision != selected.revision) {
        throw const _StaleLocateSelectionException(
          'That file changed or is no longer visible in this profile. '
          'Reopen Locate and choose a current file.',
        );
      }
      if (!_isLocateRequestCurrent(profileId, requestGeneration) ||
          catalog.generation != catalogGeneration) {
        throw const _StaleLocateSelectionException(
          'The profile or library changed. Reopen Locate and choose a current file.',
        );
      }
      final replacementId = await ref
          .read(collectionsRepositoryProvider)
          .locateAsset(
            profileId: profileId,
            assetId: member.asset.assetId,
            currentAsset: CollectionAsset(
              mediaId: current.mediaId,
              path: current.path,
              revision: current.revision,
              type: current.type,
              size: current.size,
              lastModified: current.lastModified,
              directoryId: current.directoryId,
              tagIds: current.tagIds,
              bookmarkData: current.bookmarkData,
            ),
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              replacementId == member.asset.assetId
                  ? 'File reference updated.'
                  : 'File reference merged into the existing indexed identity.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is _StaleLocateSelectionException
                  ? error.message
                  : 'Could not locate file: $error',
            ),
          ),
        );
      }
    }
  }

  bool _isLocateRequestCurrent(String profileId, int requestGeneration) =>
      mounted &&
      requestGeneration == _requestGeneration &&
      ref.read(activeProfileIdProvider) == profileId;

  Future<void> _addMembers() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => AddCollectionMembersDialog(
        profileId: ref.read(activeProfileIdProvider),
        collectionId: widget.collectionId,
        repository: ref.read(collectionsRepositoryProvider),
        catalog: ref.read(libraryMediaCatalogProvider),
      ),
    );
    if (added == true && mounted) {
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
    }
  }

  Future<void> _renameCollection() async {
    final current = _collection;
    if (current == null) {
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (_) => CollectionNameDialog(
        title: 'Rename collection',
        initialValue: current.name,
        actionLabel: 'Save',
      ),
    );
    if (name == null || !mounted) {
      return;
    }
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .renameCollection(
            profileId: ref.read(activeProfileIdProvider),
            collectionId: widget.collectionId,
            name: name,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      await _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not rename collection: $error')),
        );
      }
    }
  }

  Future<void> _deleteCollection() async {
    final collection = _collection;
    if (collection == null) {
      return;
    }
    final remove = await _confirm(
      title: 'Delete “${collection.name}”?',
      message:
          'This removes the collection and its organization data. Original files will not be deleted.',
      action: 'Delete collection',
    );
    if (!remove || !mounted) {
      return;
    }
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .deleteCollection(
            profileId: ref.read(activeProfileIdProvider),
            collectionId: collection.id,
          );
      ref.read(collectionsRevisionProvider.notifier).state++;
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete collection: $error')),
        );
      }
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _openViewer(
    String profileId,
    CollectionEntity collection,
    CollectionMember member,
  ) async {
    final repository = ref.read(collectionsRepositoryProvider);
    final source = CollectionMediaViewerSource(
      profileId: profileId,
      collectionId: collection.id,
      collections: repository,
      catalog: ref.read(libraryMediaCatalogProvider),
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => FullScreenViewerScreen.collection(
          source: source,
          assetId: member.asset.assetId,
        ),
      ),
    );
    if (mounted) {
      await _reload();
    }
  }
}

final class _StaleLocateSelectionException implements Exception {
  const _StaleLocateSelectionException(this.message);

  final String message;
}
