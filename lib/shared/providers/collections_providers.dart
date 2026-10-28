import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:media_fast_view/core/services/file_transfer_result.dart';

import 'package:media_fast_view/features/collections/application/collection_identity_coordinator.dart';
import 'package:media_fast_view/features/collections/application/collection_subject_projection_adapter.dart';
import 'package:media_fast_view/features/collections/data/catalog/isar_library_media_catalog.dart';
import 'package:media_fast_view/features/collections/data/identity/isar_collection_move_evidence_store.dart';
import 'package:media_fast_view/features/collections/data/identity/collection_directory_identity_reconciler.dart';
import 'package:media_fast_view/features/collections/data/repositories/isar_collections_repository.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/repositories/collections_repository.dart';
import 'package:media_fast_view/features/favorites/data/repositories/favorites_repository_impl.dart';
import 'package:media_fast_view/features/media_library/data/repositories/directory_repository_impl.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/reconcile_transferred_media_use_case.dart';
import 'package:media_fast_view/features/profiles/domain/profile_scoped_sources.dart';
import 'profile_providers.dart';
import 'repository_providers.dart';
import 'collection_analysis_providers.dart';

/// Organization repositories live independently of active routes and history.
final isarCollectionsRepositoryProvider = Provider<IsarCollectionsRepository>((
  ref,
) {
  final repository = IsarCollectionsRepository(
    ref.watch(isarDatabaseProvider),
    catalog: ref.watch(libraryMediaCatalogProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

final collectionsRepositoryProvider = Provider<CollectionsRepository>(
  (ref) => ref.watch(isarCollectionsRepositoryProvider),
);

final peopleOrganizationRepositoryProvider =
    Provider<PeopleOrganizationRepository>(
      (ref) => ref.watch(isarCollectionsRepositoryProvider),
    );

final libraryMediaCatalogProvider = Provider<LibraryMediaCatalog>((ref) {
  final catalog = IsarLibraryMediaCatalog(
    ref.watch(isarDatabaseProvider),
    bookmarks: ref.watch(bookmarkServiceProvider),
  );
  ref.onDispose(catalog.dispose);
  return catalog;
});

final collectionSubjectProjectionAdapterProvider =
    Provider<CollectionSubjectProjectionAdapter>((ref) {
      final profiles = ref.watch(profileRepositoryProvider);
      return CollectionSubjectProjectionAdapter(
        catalog: ref.watch(libraryMediaCatalogProvider),
        collections: ref.watch(collectionsRepositoryProvider),
        projections: ref.watch(isarCollectionsRepositoryProvider),
        profileExists: (profileId) async => (await profiles.getProfiles()).any(
          (profile) => profile.id == profileId,
        ),
      );
    });

final collectionIdentityCoordinatorProvider =
    Provider<CollectionIdentityCoordinator>((ref) {
      final database = ref.watch(isarDatabaseProvider);
      final profiles = ref.watch(profileRepositoryProvider);
      final bookmarks = ref.watch(bookmarkServiceProvider);
      final permissions = ref.watch(permissionServiceProvider);
      final localDirectories = ref.watch(localDirectoryDataSourceProvider);
      final filesystemMedia = ref.watch(filesystemMediaDataSourceProvider);
      final repository = ref.watch(isarCollectionsRepositoryProvider);
      final analysis = ref.watch(collectionAnalysisCoordinatorProvider);
      final catalog = ref.watch(libraryMediaCatalogProvider);
      return CollectionIdentityCoordinator(
        moveEvidence: ref.watch(collectionMoveEvidenceStoreProvider),
        collections: repository,
        journal: repository,
        catalog: catalog,
        bookmarks: bookmarks,
        profileExists: (profileId) async => (await profiles.getProfiles()).any(
          (profile) => profile.id == profileId,
        ),
        reconcileCatalog: (profileId, source, result, bookmark) async {
          final sources = ProfileScopedSources.forProfile(database, profileId);
          final directories = DirectoryRepositoryImpl(
            sources.directories,
            localDirectories,
            bookmarks,
            permissions,
            sources.media,
            filesystemMedia,
          );
          final reconciled =
              await ReconcileTransferredMediaUseCase(
                sources.media,
                FavoritesRepositoryImpl(sources.favorites),
                directories,
                bookmarks,
                resolveDestinationDirectory: (path, bookmarkData) async =>
                    (await catalog.resolveDestinationDirectory(
                      path: path,
                      bookmarkData: bookmarkData,
                    ))?.path,
                subtreePages: sources.media.streamMediaUnderPath,
                directoryTreeReconciler: CollectionDirectoryIdentityReconciler(
                  database,
                  remapAnalysisScopes: analysis.remapDirectoryScopeIds,
                ).reconcileTree,
              )(
                source: source,
                transfer: result,
                destinationDirectoryPath: p.dirname(result.destinationPath),
                mode: TransferMode.move,
                destinationBookmarkData: bookmark,
              );
          return reconciled.media;
        },
      );
    });

final collectionMoveEvidenceStoreProvider =
    Provider<IsarCollectionMoveEvidenceStore>(
      (ref) => IsarCollectionMoveEvidenceStore(ref.watch(isarDatabaseProvider)),
    );

/// UI refreshes after committed organization writes, independent of search state.
final collectionsRevisionProvider = StateProvider<int>((ref) => 0);
