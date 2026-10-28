import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_fast_view/features/collections/application/collection_analysis_lifecycle.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';

import 'collection_analysis_providers.dart';
import 'collections_providers.dart';
import 'library_catalog_events.dart';
import 'repository_providers.dart';

final collectionAnalysisLifecycleProvider =
    Provider<CollectionAnalysisLifecycle>((ref) {
      final database = ref.watch(isarDatabaseProvider);
      final identity = ref.watch(collectionIdentityCoordinatorProvider);
      final collections = ref.watch(collectionsRepositoryProvider);
      final lifecycle = CollectionAnalysisLifecycle(
        coordinator: ref.watch(collectionAnalysisCoordinatorProvider),
        recoverMoves: identity.recover,
        refreshVisibility: identity.refreshVisibility,
        resumeSubjectCandidateBootstraps: (profileId) => collections
            .resumePendingSubjectCandidateBootstraps(profileId: profileId),
        catalogStreams: () async {
          final isar = await database.open();
          return <Stream<void>>[
            isar.collection<MediaCollection>().watchLazy(),
            isar.collection<DirectoryCollection>().watchLazy(),
          ];
        },
        scopeChanges: ref
            .watch(libraryCatalogEventBusProvider)
            .scopeChanges
            .map((event) => event.profileIds),
      );
      ref.onDispose(lifecycle.dispose);
      return lifecycle;
    });

final collectionLifecycleStatusProvider =
    StreamProvider<CollectionLifecycleState>(
      (ref) => ref.watch(collectionAnalysisLifecycleProvider).watchState(),
    );
