import 'dart:math';

import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/media_repository.dart';
import '../../../media_library/domain/use_cases/get_media_use_case.dart';
import '../../../../core/services/logging_service.dart';

/// Use case that resolves and persists media needed by favorites features.
class FavoriteMediaUseCase {
  const FavoriteMediaUseCase(this._mediaRepository, this._getMediaUseCase);

  /// Maximum number of concurrent repository lookups for cache misses.
  ///
  /// Misses are resolved in sequential chunks of this size so a large
  /// favorites list cannot fan out into unbounded concurrent scans.
  static const int resolveMissingConcurrency = 8;

  final MediaRepository _mediaRepository;
  final GetMediaUseCase _getMediaUseCase;

  /// Retrieves media entities for the given [favoriteIds].
  ///
  /// Reads the cache with a single bulk snapshot, then resolves only the
  /// missing ids through the repository with bounded concurrency. The
  /// returned list is deduped and follows the requested order; ids that
  /// cannot be resolved are skipped. Repository errors propagate to the
  /// caller.
  Future<List<MediaEntity>> resolveMediaForFavorites(
    List<String> favoriteIds,
  ) async {
    if (favoriteIds.isEmpty) {
      return const <MediaEntity>[];
    }

    // One bulk snapshot of the cache regardless of batch size. Never issue
    // one repository scan per favorite: `getMediaById` walks the whole
    // cache, so per-id lookups would scale with the favorites count.
    final storedMedia = await _mediaRepository.getAllMedia();
    final storedById = <String, MediaEntity>{
      for (final media in storedMedia) media.id: media,
    };

    // Dedupe while preserving the requested order.
    final seen = <String>{};
    final orderedIds = <String>[];
    for (final id in favoriteIds) {
      if (seen.add(id)) {
        orderedIds.add(id);
      }
    }

    final missingIds = <String>[
      for (final id in orderedIds)
        if (!storedById.containsKey(id)) id,
    ];
    if (missingIds.isNotEmpty) {
      LoggingService.instance.info(
        'Resolving ${missingIds.length} missing favorites via repository '
        '(${storedById.length} served from cache)',
      );
      final fetched = await _resolveMissing(missingIds);
      for (final media in fetched) {
        storedById[media.id] = media;
      }
    }

    LoggingService.instance.info(
      'Resolved media for ${orderedIds.length} favorites '
      '(${storedById.length} cached entries available)',
    );

    final resolved = <MediaEntity>[];
    for (final id in orderedIds) {
      final media = storedById[id];
      if (media != null) {
        resolved.add(media);
      }
    }
    return resolved;
  }

  /// Resolves cache misses in sequential chunks of bounded concurrency.
  Future<List<MediaEntity>> _resolveMissing(List<String> missingIds) async {
    final resolved = <MediaEntity>[];
    for (
      var start = 0;
      start < missingIds.length;
      start += resolveMissingConcurrency
    ) {
      final end = min(start + resolveMissingConcurrency, missingIds.length);
      final chunk = missingIds.sublist(start, end);
      final fetched = await Future.wait(chunk.map(_getMediaUseCase.byId));
      for (final media in fetched) {
        if (media != null) {
          resolved.add(media);
        }
      }
    }
    return resolved;
  }

  /// Persists [media] to the underlying repository for offline use.
  Future<void> persistMedia(MediaEntity media) {
    return persistMediaBatch(<MediaEntity>[media]);
  }

  /// Persists [media] with a single upsert call.
  ///
  /// No-op for an empty list.
  Future<void> persistMediaBatch(List<MediaEntity> media) {
    if (media.isEmpty) {
      return Future<void>.value();
    }
    return _mediaRepository.upsertMedia(media);
  }
}
