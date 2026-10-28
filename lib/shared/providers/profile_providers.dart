import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/duplicates/domain/repositories/image_lookup_history_repository.dart';
import '../../features/profiles/data/isar/isar_profile_data_source.dart';
import '../../features/profiles/data/repositories/profile_repository_impl.dart';
import '../../features/profiles/domain/entities/profile_entity.dart';
import '../../features/profiles/domain/profile_scoped_sources.dart';
import '../../features/profiles/domain/repositories/profile_repository.dart';
import '../../features/profiles/domain/use_cases/create_profile_use_case.dart';
import '../../features/profiles/domain/use_cases/delete_profile_use_case.dart';
import '../../features/profiles/domain/use_cases/get_profiles_use_case.dart';
import '../../features/profiles/domain/use_cases/rename_profile_use_case.dart';
import '../../features/profiles/domain/use_cases/set_directory_profiles_use_case.dart';
import 'repository_providers.dart';
import 'duplicate_providers.dart';
import 'image_lookup_link_providers.dart';
import 'similar_media_providers.dart';
import 'library_catalog_events.dart';
import 'collection_analysis_providers.dart';
import 'collections_providers.dart';

/// Kept out of `repository_providers.dart`, which is already the biggest file in
/// the app. Nothing here is profile-scoped: this is the layer that hands profiles
/// out, so it must not depend on the active one.
final isarProfileDataSourceProvider = Provider<IsarProfileDataSource>(
  (ref) => IsarProfileDataSource(ref.watch(isarDatabaseProvider)),
);

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepositoryImpl(ref.watch(isarProfileDataSourceProvider)),
);

final getProfilesUseCaseProvider = Provider<GetProfilesUseCase>(
  (ref) => GetProfilesUseCase(ref.watch(profileRepositoryProvider)),
);

final createProfileUseCaseProvider = Provider<CreateProfileUseCase>(
  (ref) => CreateProfileUseCase(ref.watch(profileRepositoryProvider)),
);

final renameProfileUseCaseProvider = Provider<RenameProfileUseCase>(
  (ref) => RenameProfileUseCase(ref.watch(profileRepositoryProvider)),
);

/// Binds data sources to an arbitrary profile, not the active one.
///
/// Deleting a profile and reassigning a directory both operate on a profile the
/// user is usually not standing in, so they cannot use the provider-wired data
/// sources.
final profileScopedSourcesBuilderProvider =
    Provider<ProfileScopedSourcesBuilder>((ref) {
      final database = ref.watch(isarDatabaseProvider);
      return (profileId) =>
          ProfileScopedSources.forProfile(database, profileId);
    });

final deleteProfileUseCaseProvider = Provider<DeleteProfileUseCase>((ref) {
  final history = ref.watch(imageLookupHistoryRepositoryProvider);
  final assets = ref.watch(imageLookupAssetStoreProvider.future);
  final collections = ref.watch(isarCollectionsRepositoryProvider);
  final collectionAnalysis = ref.watch(collectionAnalysisCoordinatorProvider);
  final moveEvidence = ref.watch(collectionMoveEvidenceStoreProvider);
  return DeleteProfileUseCase(
    ref.watch(profileRepositoryProvider),
    ref.watch(profileScopedSourcesBuilderProvider),
    cleanupCollections: (profileId) async {
      await collectionAnalysis.deleteProfile(profileId: profileId);
      await collections.deleteProfile(profileId: profileId);
      await moveEvidence.deleteProfile(profileId);
    },
    cleanupLookup: (profileId) async {
      if (history is ImageLookupProfileHistoryCleanup) {
        await (history as ImageLookupProfileHistoryCleanup).deleteProfile(
          profileId,
        );
      } else {
        await history.clear(profileId);
        await (await assets).deleteProfile(profileId);
      }
    },
    cleanupPreparationFailures: (profileId) async {
      final failures = ref.read(preparationFailureStoreProvider);
      final similarCache = ref.read(similarMediaCacheStoreProvider);
      final similarHistory = ref.read(similarMediaHistoryStoreProvider);
      await similarCache.deleteProfile(profileId);
      await similarHistory.deleteProfile(profileId);
      await failures.clearProfile(profileId);
    },
  );
});

final setDirectoryProfilesUseCaseProvider =
    Provider<SetDirectoryProfilesUseCase>(
      (ref) => SetDirectoryProfilesUseCase(
        ref.watch(profileScopedSourcesBuilderProvider),
        onScopeChanged: ref.watch(libraryCatalogEventBusProvider).scopeChanged,
      ),
    );

/// Every profile, in switcher order.
final profilesProvider = FutureProvider<List<ProfileEntity>>(
  (ref) => ref.watch(getProfilesUseCaseProvider)(),
);
