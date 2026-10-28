import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/features/collections/application/collection_selection.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_entity.dart';
import 'widgets/save_to_collection_dialog.dart';

export 'package:media_fast_view/features/collections/application/collection_selection.dart';

/// Saves a frozen selection while the operation that produced it keeps running.
Future<void> saveToCollection(
  BuildContext context,
  WidgetRef ref, {
  required Iterable<CollectionSelectionItem> items,
  required String source,
  bool partialResults = false,
  bool displayedResults = false,
  int? resultLimit,
}) async {
  final profileId = ref.read(activeProfileIdProvider);
  final repository = ref.read(collectionsRepositoryProvider);
  final catalog = ref.read(libraryMediaCatalogProvider);
  bool profileIsCurrent() =>
      context.mounted && ref.read(activeProfileIdProvider) == profileId;
  CollectionSelectionSnapshot? snapshot;
  try {
    final resolvedSnapshot = await CollectionSelectionResolver(catalog)
        .resolveForSave(
          profileId: profileId,
          items: items,
          source: source,
          partialResults: partialResults,
          displayedResults: displayedResults,
          resultLimit: resultLimit,
        );
    snapshot = resolvedSnapshot;
    if (!context.mounted || !profileIsCurrent()) {
      return;
    }
    if (resolvedSnapshot.assetCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No indexed library images or videos are available to save.',
          ),
        ),
      );
      return;
    }
    final saved = await showDialog<CollectionEntity>(
      context: context,
      builder: (_) => SaveToCollectionDialog(
        profileId: profileId,
        snapshot: resolvedSnapshot,
        repository: repository,
        profileIsCurrent: profileIsCurrent,
        save: ({required snapshot, collectionId, name}) async {
          if (!profileIsCurrent()) {
            throw StateError('The active profile changed.');
          }
          return repository.saveManualCollectionPages(
            profileId: profileId,
            collectionId: collectionId,
            name: name,
            pages: snapshot.assetPages(),
            expectedAssetCount: snapshot.assetCount,
            provenance: snapshot.provenance,
            isSnapshotCurrent: () =>
                profileIsCurrent() && snapshot.isSnapshotCurrent,
          );
        },
      ),
    );
    if (saved != null && context.mounted && profileIsCurrent()) {
      ref.read(collectionsRevisionProvider.notifier).state++;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved ${resolvedSnapshot.assetCount} files to ${saved.name}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save collection: $error')),
      );
    }
  } finally {
    await snapshot?.dispose();
  }
}

/// Lets virtualized result cards report explicit selections to their screen.
class CollectionResultSelectionScope extends InheritedWidget {
  const CollectionResultSelectionScope({
    super.key,
    required this.selectedMediaIds,
    required this.onChanged,
    required super.child,
  });

  final Set<String> selectedMediaIds;
  final void Function(CollectionSelectionItem item, bool selected) onChanged;

  static CollectionResultSelectionScope? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CollectionResultSelectionScope>();

  @override
  bool updateShouldNotify(CollectionResultSelectionScope oldWidget) =>
      selectedMediaIds != oldWidget.selectedMediaIds;
}
