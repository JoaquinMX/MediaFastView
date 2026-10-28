import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:media_fast_view/features/media_analysis/data/repositories/media_analysis_repository_impl.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_repository.dart';
import 'collections_providers.dart';
import 'similar_media_providers.dart';

/// Foreground searches and opted-in background work share compatible preparation.
final mediaAnalysisRepositoryProvider = Provider<MediaAnalysisRepository>((
  ref,
) {
  final projection = ref.watch(collectionSubjectProjectionAdapterProvider);
  return MediaAnalysisRepositoryImpl(
    nativeBridge: ref.watch(similarMediaNativeBridgeProvider),
    cache: ref.watch(similarMediaCacheStoreProvider),
    metadataReader: ref.watch(similarMediaFileMetadataReaderProvider),
    projectionSink: projection,
    projectionIdentityResolver: projection.resolveIdentity,
  );
});
