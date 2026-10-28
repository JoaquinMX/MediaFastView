import 'dart:io';

import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:media_fast_view/features/collections/data/analysis/collection_analysis_coordinator_impl.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_collection_analysis_cleanup_repository.dart';
import 'package:media_fast_view/features/collections/data/analysis/indexed_subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_collection_analysis_issue_repository.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_collection_analysis_preferences_repository.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_collection_analysis_scope_remapper.dart';
import 'package:media_fast_view/features/collections/data/analysis/isar_subject_evidence_index.dart';
import 'package:media_fast_view/features/collections/data/grouping/isar_people_face_analysis_cache.dart';
import 'package:media_fast_view/features/collections/data/grouping/people_grouping_service_impl.dart';
import 'package:media_fast_view/features/collections/data/grouping/isar_people_group_review_decision_repository.dart';
import 'package:media_fast_view/features/collections/data/people/method_channel_people_analysis_bridge.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_coordinator.dart';
import 'package:media_fast_view/features/collections/domain/analysis/collection_analysis_issue_repository.dart';
import 'package:media_fast_view/features/collections/domain/analysis/people_grouping_service.dart';
import 'package:media_fast_view/features/collections/domain/analysis/subject_suggestion_engine.dart';
import 'package:media_fast_view/features/collections/domain/people/people_analysis_bridge.dart';

import 'active_profile_provider.dart';
import 'collections_providers.dart';
import 'media_analysis_providers.dart';
import 'repository_providers.dart';
import 'similar_media_providers.dart';

final peopleAnalysisBridgeProvider = Provider<PeopleAnalysisBridge>(
  (ref) => MethodChannelPeopleAnalysisBridge(),
);

final peopleAnalysisCapabilitiesProvider =
    FutureProvider<PeopleAnalysisCapabilities>(
      (ref) => ref.watch(peopleAnalysisBridgeProvider).capabilities(),
    );

final collectionAnalysisIssueRepositoryProvider =
    Provider<CollectionAnalysisIssueRepository>(
      (ref) => IsarCollectionAnalysisIssueRepository(
        database: ref.watch(isarDatabaseProvider),
      ),
    );

final subjectEvidenceIndexProvider = Provider<IsarSubjectEvidenceIndex>(
  (ref) => IsarSubjectEvidenceIndex(database: ref.watch(isarDatabaseProvider)),
);

final peopleFaceAnalysisCacheProvider = Provider<IsarPeopleFaceAnalysisCache>(
  (ref) =>
      IsarPeopleFaceAnalysisCache(database: ref.watch(isarDatabaseProvider)),
);

final collectionAnalysisPreferencesRepositoryProvider =
    Provider<IsarCollectionAnalysisPreferencesRepository>(
      (ref) => IsarCollectionAnalysisPreferencesRepository(
        database: ref.watch(isarDatabaseProvider),
      ),
    );

final subjectSuggestionEngineProvider = Provider<SubjectSuggestionEngine>((
  ref,
) {
  final repository = ref.watch(isarCollectionsRepositoryProvider);
  return IndexedSubjectSuggestionEngine(
    projections: repository,
    analysis: repository,
    collections: repository,
    catalog: ref.watch(libraryMediaCatalogProvider),
    evidenceIndex: ref.watch(subjectEvidenceIndexProvider),
    metadataReader: ref.watch(similarMediaFileMetadataReaderProvider),
  );
});

final peopleGroupingServiceProvider = Provider<PeopleGroupingService>((ref) {
  final repository = ref.watch(isarCollectionsRepositoryProvider);
  return PeopleGroupingServiceImpl(
    bridge: ref.watch(peopleAnalysisBridgeProvider),
    metadataReader: ref.watch(similarMediaFileMetadataReaderProvider),
    faceCache: ref.watch(peopleFaceAnalysisCacheProvider),
    reviewDecisions: IsarPeopleGroupReviewDecisionRepository(
      database: ref.watch(isarDatabaseProvider),
    ),
    peopleRepository: repository,
    collectionsRepository: repository,
    analysisRepository: repository,
    catalog: ref.watch(libraryMediaCatalogProvider),
    indexDirectoryResolver: (profileId, rootScopeKey) async {
      // Profile IDs and scope keys are data, never filesystem path components.
      final profileKey = sha256.convert(utf8.encode(profileId)).toString();
      final scopeKey = sha256.convert(utf8.encode(rootScopeKey)).toString();
      final directory = Directory(
        p.join(
          (await getApplicationSupportDirectory()).path,
          'collections',
          'people_indexes',
          profileKey,
          scopeKey,
        ),
      );
      await directory.create(recursive: true);
      return directory.path;
    },
  );
});

/// One coordinator for the app, not one per route or history record.
final collectionAnalysisCoordinatorProvider =
    Provider<CollectionAnalysisCoordinator>((ref) {
      final repository = ref.watch(isarCollectionsRepositoryProvider);
      final coordinator = CollectionAnalysisCoordinatorImpl(
        analysisRepository: repository,
        collectionsRepository: repository,
        catalog: ref.watch(libraryMediaCatalogProvider),
        mediaAnalysis: ref.watch(mediaAnalysisRepositoryProvider),
        subjectEngine: ref.watch(subjectSuggestionEngineProvider),
        issues: ref.watch(collectionAnalysisIssueRepositoryProvider),
        preferences: ref.watch(collectionAnalysisPreferencesRepositoryProvider),
        scopeRemapper: IsarCollectionAnalysisScopeRemapper(
          database: ref.watch(isarDatabaseProvider),
        ),
        cleanup: IsarCollectionAnalysisCleanupRepository(
          database: ref.watch(isarDatabaseProvider),
        ),
        peopleGrouping: ref.watch(peopleGroupingServiceProvider),
        clearSharedVisionCache: ref
            .watch(similarMediaCacheStoreProvider)
            .deleteProfile,
        subjectCapabilityFailure: () async => Platform.isMacOS
            ? null
            : 'On-device subject analysis is not available on this platform.',
      );
      ref.onDispose(coordinator.dispose);
      return coordinator;
    });

final collectionAnalysisSelectionProvider = FutureProvider.autoDispose
    .family<CollectionAnalysisSelection?, String>(
      (ref, profileId) => ref
          .watch(collectionAnalysisCoordinatorProvider)
          .getSelection(profileId: profileId),
    );

final collectionAnalysisProgressProvider =
    StreamProvider.autoDispose<CollectionAnalysisProgress>(
      (ref) => ref
          .watch(collectionAnalysisCoordinatorProvider)
          .watchProgress(ref.watch(activeProfileIdProvider)),
    );
