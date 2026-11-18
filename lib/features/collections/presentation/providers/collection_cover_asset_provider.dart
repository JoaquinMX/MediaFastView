import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';
import 'package:media_fast_view/shared/providers/collections_providers.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';

/// Reusable catalog scope for one cover photo resolution.
///
/// Collection covers stay authorized per card (membership plus face
/// assignment), while the underlying profile-visible media resolution is
/// shared: every card scoped to the same value below reuses one in-flight or
/// mounted catalog read, regardless of collection id.
typedef CollectionCoverAssetQuery = ({
  String profileId,
  String path,
  String rootDirectoryIdsKey,
});

/// Emits catalog generations that can change cover visibility or revisions.
///
/// This mirrors the face-media generation watcher with a collections-local
/// subscription so shared cover assets refresh on library changes without
/// depending on people UI providers.
final collectionCoverCatalogGenerationProvider =
    StreamProvider.autoDispose<int>((ref) {
      final database = ref.watch(isarDatabaseProvider);
      final changes = StreamController<int>();
      final subscriptions = <StreamSubscription<void>>[];
      var generation = 0;
      var disposed = false;

      void publishChange(void _) {
        if (!disposed) {
          changes.add(++generation);
        }
      }

      unawaited(() async {
        try {
          final isar = await database.open();
          if (disposed) {
            return;
          }
          subscriptions.add(
            isar.collection<MediaCollection>().watchLazy().listen(
              publishChange,
            ),
          );
          subscriptions.add(
            isar.collection<DirectoryCollection>().watchLazy().listen(
              publishChange,
            ),
          );
          subscriptions.add(
            isar.collection<TagCollection>().watchLazy().listen(publishChange),
          );
          changes.add(generation);
        } catch (error, stackTrace) {
          if (!disposed) {
            changes.addError(error, stackTrace);
          }
        }
      }());

      ref.onDispose(() {
        disposed = true;
        for (final subscription in subscriptions) {
          unawaited(subscription.cancel());
        }
        unawaited(changes.close());
      });
      return changes.stream;
    });

/// Resolves one profile-visible cover asset shared across collection ids.
///
/// Keyed only by the catalog scope, so cards from different collections that
/// point at the same photo share a single resolution. Membership and face
/// checks stay in the per-card cover provider; this provider never authorizes
/// a collection membership or a face crop.
final collectionCoverAssetProvider = FutureProvider.autoDispose
    .family<LibraryCatalogAsset?, CollectionCoverAssetQuery>((
      ref,
      query,
    ) async {
      final catalog = ref.watch(libraryMediaCatalogProvider);
      // Watch the generation once. Returning while it is loading lets the
      // next stream emission rerun this provider exactly once; awaiting
      // `.future` as well would cause both the await and watch to retrigger.
      final catalogGeneration = ref.watch(
        collectionCoverCatalogGenerationProvider,
      );
      if (!catalogGeneration.hasValue) {
        return null;
      }
      final roots = query.rootDirectoryIdsKey.isEmpty
          ? const <String>[]
          : query.rootDirectoryIdsKey.split('\u0001');
      final observedGeneration = catalog.generation;
      final visible = await catalog.resolvePaths(
        profileId: query.profileId,
        paths: <String>[query.path],
        rootDirectoryIds: roots,
      );
      if (catalog.generation != observedGeneration) {
        return null;
      }
      return visible[query.path];
    });
