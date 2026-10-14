import '../../../duplicates/domain/entities/duplicate_scan_progress.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../entities/similar_media_history_snapshot.dart';
import '../entities/similar_media_mode.dart';
import '../entities/similar_media_query.dart';
import '../entities/similar_media_search_result.dart';
import '../entities/similar_media_update.dart';

/// Repository boundary for native descriptions, cache, ranking, and history.
abstract interface class SimilarMediaRepository {
  String? get storageWarning;

  Future<SimilarMediaSearchResult> search(
    SimilarMediaQuery query, {
    List<MediaEntity>? candidates,
    bool retryFailed = false,
    DuplicateScanCancellation? cancellation,
    void Function(SimilarMediaUpdate update)? onUpdate,
  });

  Future<List<SimilarMediaHistorySnapshot>> loadHistory(String profileId);

  Future<void> saveHistory(
    SimilarMediaHistorySnapshot snapshot, {
    int limit = 20,
  });

  Future<void> clearHistory(String profileId);

  Future<SimilarMediaMode?> loadLastMode(String profileId);

  Future<void> saveLastMode(String profileId, SimilarMediaMode mode);
}
