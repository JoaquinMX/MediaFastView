import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/similar_media/data/repositories/similar_media_repository_impl.dart';
import '../../features/similar_media/data/services/native_similar_media_bridge.dart';
import '../../features/similar_media/data/services/similar_media_cache_store.dart';
import '../../features/similar_media/data/services/similar_media_file_metadata_reader.dart';
import '../../features/similar_media/data/services/similar_media_history_store.dart';
import '../../features/similar_media/domain/repositories/similar_media_repository.dart';
import '../../features/similar_media/domain/use_cases/find_similar_media_use_case.dart';
import '../../features/similar_media/presentation/view_models/similar_media_view_model.dart';
import 'active_profile_provider.dart';
import 'duplicate_providers.dart';
import 'repository_providers.dart';
import 'settings_providers.dart';
import 'media_analysis_providers.dart';

/// Persistent native descriptions and suppression diagnostics.
final similarMediaCacheStoreProvider = Provider<SimilarMediaCacheStore>(
  (ref) => SimilarMediaCacheStore(),
);

/// Persistent profile-scoped result snapshots.
final similarMediaHistoryStoreProvider = Provider<SimilarMediaHistoryStore>(
  (ref) => SimilarMediaHistoryStore(),
);

final similarMediaNativeBridgeProvider = Provider<SimilarMediaNativeBridge>(
  (ref) => NativeSimilarMediaBridge(),
);

final similarMediaFileMetadataReaderProvider =
    Provider<SimilarMediaFileMetadataReader>(
      (ref) => const LocalSimilarMediaFileMetadataReader(),
    );

/// Settings are intentionally provider-overridable until the settings screen
/// gains the similar-media history controls.
final similarMediaHistoryEnabledProvider = Provider<bool>(
  (ref) => ref.watch(imageLookupHistoryEnabledProvider),
);
final similarMediaHistoryLimitProvider = Provider<int>((ref) => 20);

final similarMediaRepositoryProvider = Provider<SimilarMediaRepository>((ref) {
  return SimilarMediaRepositoryImpl(
    profileId: ref.watch(activeProfileIdProvider),
    mediaRepository: ref.watch(mediaRepositoryProvider),
    directoryRepository: ref.watch(directoryRepositoryProvider),
    nativeBridge: ref.watch(similarMediaNativeBridgeProvider),
    cacheStore: ref.watch(similarMediaCacheStoreProvider),
    historyStore: ref.watch(similarMediaHistoryStoreProvider),
    metadataReader: ref.watch(similarMediaFileMetadataReaderProvider),
    mediaAnalysisRepository: ref.watch(mediaAnalysisRepositoryProvider),
  );
});

final findSimilarMediaUseCaseProvider = Provider<FindSimilarMediaUseCase>(
  (ref) => FindSimilarMediaUseCase(ref.watch(similarMediaRepositoryProvider)),
);

/// Route-independent VM; active-profile changes recreate it and dispose the
/// old VM, which cancels its in-flight native operation through [dispose].
final similarMediaViewModelProvider =
    StateNotifierProvider<SimilarMediaViewModel, SimilarMediaViewState>((ref) {
      return SimilarMediaViewModel(
        profileId: ref.watch(activeProfileIdProvider),
        findSimilarMedia: ref.watch(findSimilarMediaUseCaseProvider),
        repository: ref.watch(similarMediaRepositoryProvider),
        filePicker: ref.watch(mediaLookupFilePickerProvider),
        isHistoryEnabled: () => ref.read(imageLookupHistoryEnabledProvider),
        loadLastMode: ref.read(similarMediaHistoryStoreProvider).loadLastMode,
        saveLastMode: ref.read(similarMediaHistoryStoreProvider).saveLastMode,
        historyLimit: ref.watch(similarMediaHistoryLimitProvider),
      );
    });
