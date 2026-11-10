import '../entities/media_entity.dart';
import '../entities/media_query.dart';

/// Additive cached-query capability for media repositories.
///
/// Implemented alongside [MediaRepository], never instead of it: legacy list
/// APIs keep working unchanged while paged callers get bounded reads with
/// global ordering and a stable generation marker.
abstract interface class PagedMediaRepository {
  /// Selects one page of [query] with global ordering (unique-id tie-breaker)
  /// applied before the page slice — never a per-page-only sort.
  Future<MediaPage> queryMediaPage(MediaQuery query);

  /// Counts the rows matching [query] across all pages.
  Future<int> countMedia(MediaQuery query);

  /// Resolves media rows by id without loading the whole library.
  ///
  /// Bounded to [maxResolvedIds] entries per call.
  /// Throws [ArgumentError] when [ids] holds more than [maxResolvedIds]
  /// entries. Unknown ids are skipped; rows invisible to the active profile
  /// resolve to nothing.
  Future<List<MediaEntity>> resolveMediaByIds(List<String> ids);

  /// Maximum ids a single [resolveMediaByIds] call accepts.
  static const int maxResolvedIds = 256;

  /// Maximum candidates a filtered or whole-library query evaluates.
  ///
  /// Single-directory pages read their directory through the index and never
  /// approach this; every other query shape stops evaluating after this many
  /// candidates and reports the partial window through
  /// [MediaPage.isTruncated]. A bounded cap with an explicit signal, never a
  /// silent truncation.
  static const int maxGeneralCandidates = 5000;
}
